-- A distribution maps integer damage to probability. Keep means uncapped
-- and combine only the surviving HP buckets plus one absorbing defeat bucket.
local function combine(left,right,cap)
    local out={}
    for x,p in pairs(left) do
        if x>=cap then out[cap]=(out[cap] or 0)+p
        else
            for y,q in pairs(right) do
                local z=math.min(x+y,cap)
                out[z]=(out[z] or 0)+p*q
            end
        end
    end
    return out
end

local function mean(d)
    local sum=0
    for x,p in pairs(d) do sum=sum+x*p end
    return sum
end

local function dice(cache,terms)
    table.sort(terms)
    local key=table.concat(terms,",")
    if cache[key] then return cache[key] end
    local dist={[0]=1}
    local width=0
    for _,sides in ipairs(terms) do
        if sides<2 or sides>100 or width+sides>2000 then return end
        local nextDist,sum={},0
        for x=1,width+sides do
            sum=sum+(dist[x-1] or 0)-(dist[x-sides-1] or 0)
            if sum>0 then nextDist[x]=sum/sides end
        end
        dist,width=nextDist,width+sides
    end
    cache[key]=dist
    return dist
end

function maneuverChance(cache,bonus,dc,terms,skill)
    local sides={}
    for _,die in ipairs(terms) do
        local value=tonumber((type(die)=="table" and die.type or die):match("^d(%d+)$"))
        if value then sides[#sides+1]=value end
    end
    cache.dice=cache.dice or {}
    local chance,severe=0,0
    for extra,p in pairs(dice(cache.dice,sides) or {[0]=1}) do
        local need=dc-bonus-extra
        chance=chance+p*math.min(skill and 1 or .95,math.max(skill and 0 or .05,(21-need)/20))
        severe=severe+p*math.min(.95,math.max(0,(need-10)/20))
    end
    return chance,severe
end

local function damage(cache,step,crit,extra,t,power,tier,rider,repeatWeapon)
    if step.noWeaponDamage then return {[0]=1} end
    local base=step.damage.clauses[1]
    local clauses={}
    for _,c in ipairs(step.damage.clauses) do clauses[#clauses+1]=c end
    if tier then clauses[#clauses+1]=MCMAbilities.clause(base,tier) end
    if rider then clauses[#clauses+1]=MCMAbilities.clause(base,nil,rider) end
    for _,c in ipairs(t.extra) do
        if (not c.critical or crit) and not (c.precision and (t.noPrecision or repeatWeapon)) then
            local multiply=not c.critical and not c.precision and #(c.dice or {})==0
            clauses[#clauses+1]={modifier=c.modifier,dice=c.dice,dmgtype=c.dmgtype,
                mult=multiply and (base.mult or 2) or 1}
        end
    end
    local groups={}
    for i,c in ipairs(clauses) do
        local kind=(c.dmgtype or ""):lower()
        local group="physical"
        for _,element in ipairs({"acid","cold","electricity","fire","sonic","force","positive","negative"}) do
            if kind:find("%f[%a]"..element.."%f[%A]") and not (element=="cold" and kind:find("cold iron")) then group=element; break end
        end
        local g=groups[group] or {terms={},mod=0}
        groups[group]=g
        local times=crit and (tonumber(c.mult) or (i==1 and 2 or 1)) or 1
        if times<1 or times>10 or (not c.modifier and not c.dice) then return end
        g.mod=g.mod+times*(tonumber(c.modifier) or 0)
        for _,die in ipairs(c.dice or {}) do
            local sides=tonumber(((type(die)=="table" and die.type or die) or ""):match("^d(%d+)$"))
            if not sides then return end
            for j=1,times do g.terms[#g.terms+1]=sides end
        end
        if i==1 then
            g.main=true
            g.mod=g.mod+power*times
            if extra then
                g.mod=g.mod+(extra.modifier or 0)
                for _,term in ipairs(extra.dice) do g.terms[#g.terms+1]=tonumber(term:match("^d(%d+)$")) end
            end
        end
    end
    local all={[0]=1}
    for k,g in pairs(groups) do
        local dr=k=="physical" and t.dr or (t.resist or {})[k]
        local tags=(base.dmgtype or ""):lower()
        if k=="physical" then
            for _,rule in ipairs(t.reductions or {}) do
                local bypass=false
                for _,tag in ipairs(rule.remainder or {}) do
                    if tag~="-" and tag~="" and tags:find(tag,1,true) then bypass=true end
                end
                if not bypass then dr=math.max(dr or 0,rule.mod) end
            end
        end
        if k=="physical" then
            for _,kind in ipairs({"slashing","piercing","bludgeoning"}) do
                if t.immune[kind] and tags:find(kind,1,true) then dr=math.huge end
            end
        end
        if t.immune.all or t.immune[k] then dr=math.huge end
        local roll=dice(cache,g.terms)
        if not roll then return end
        local adjusted={}
        for x,p in pairs(roll) do
            local y=math.max(0,math.max(g.main and 1 or 0,x+g.mod)-(dr or 0))
            adjusted[y]=(adjusted[y] or 0)+p
        end
        all=combine(all,adjusted,math.huge)
    end
    return all
end

local function add(dist,d,p)
    for x,q in pairs(d) do dist[x]=(dist[x] or 0)+p*q end
end

local function component(ctx,n,ref,t,i,s,bonus,fx,offense,tier,rider,gap)
    local step=ref.steps[i]
    local a=step.attack
    local flat=s.denied or fx.denied
    local touch=a.touch or s.touch
    local ac=t.ac
    if touch then ac=t.touch
    elseif flat then ac=t.flat or t.ac end
    local modifier=tonumber(a.modifier)
    if not ac or not modifier or not (step.noWeaponDamage or step.damage and step.damage.clauses and step.damage.clauses[1]) then return end
    ac=ac+(touch and fx.touchAC or flat and fx.flatAC or fx.ac)
    local flank=s.flank and not fx.noFlank and not t.noFlank and ref.profiles[i].type=="melee"
    local amount=(tier and n.abilities.devastating or 0)+offense.damage.modifier+(not n.printedPBSDamage and s.damageBonus or 0)+(gap or 0)
    local adjust=fx.atk+(not n.printedPBSAttack and s.attackBonus or 0)+offense.attack.modifier+(flank and 2 or 0)+(s.penalty or 0)-math.max(s.cover or 0,fx.cover)+(s.charge and 2 or 0)
    -- Share clean component distributions across identical defenses.
    -- Always evaluate target-specific facts first. Keep complex defense,
    -- extra damage and attack dice under their own target identity.
    local shared=not fx.dr and not next(fx.immune) and not next(fx.resist)
        and not next(fx.extra) and not (fx.reductions and next(fx.reductions))
        and not next(fx.attackDice)
    local damageKey=table.concat({n.id or "",ref.key,shared and "" or t.id,i,ref.manyshot==i and "bow" or "",gap or 0,amount,bonus and 1 or 0,tier or 0,rider and rider.name or ""},"/")
    local key=table.concat({damageKey,ac,adjust,fx.conceal,fx.crit or 20,fx.cc,fx.keen and 1 or 0,fx.noCrit and 1 or 0},"/")
    if ctx.parts[key] then return ctx.parts[key] end
    local terms={}
    for _,die in ipairs(fx.attackDice) do
        local sides=tonumber((type(die)=="table" and die.type or die):match("^d(%d+)$"))
        if not sides then return end
        terms[#terms+1]=sides
    end
    local rolls=dice(ctx.dice,terms)
    if not rolls then return end
    local crit=math.max(2,math.min(tonumber(a.crit) or 20,fx.crit or 20))
    if fx.keen then crit=math.max(2,2*crit-21) end
    local hit,confirmed=0,0
    for bonusRoll,chance in pairs(rolls) do
        local threshold=21+modifier+adjust+bonusRoll-ac
        local h=math.min(.95,math.max(.05,threshold/20))
        local threat=math.min(h,(21-crit)/20)
        hit=hit+chance*h
        if not fx.noCrit then confirmed=confirmed+chance*threat*math.min(.95,math.max(.05,(threshold+fx.cc)/20)) end
    end
    local visible=1-fx.conceal
    ctx.damage=ctx.damage or {}
    local cached=ctx.damage[damageKey]
    if not cached then
        cached={damage(ctx.dice,step,false,bonus,fx,amount,tier,rider),
            damage(ctx.dice,step,true,bonus,fx,amount,tier,rider)}
        if not cached[1] or not cached[2] then return end
        if ref.manyshot==i then
            -- The final link repeats the clean weapon. Condition both
            -- damage distributions on ONE hit, then mix in the miss mass.
            ctx.arrows=ctx.arrows or {}
            local arrow=ctx.arrows[step]
            if not arrow then
                local links=MCMAbilities.arrow(step)
                local apps=assert(PF1AutoDamageMechanics.damageApplications({
                    damage=step.damage,extraDamage=links,offense=step.offense}))
                arrow=apps[#apps]
                ctx.arrows[step]=arrow
            end
            local second=damage(ctx.dice,arrow,false,nil,fx,amount-(gap or 0),nil,nil,true)
            if not second then return end
            for j=1,2 do cached[j]=combine(cached[j],second,math.huge) end
        end
        ctx.damage[damageKey]=cached
    end
    local normal,critical=cached[1],cached[2]
    local d={[0]=1-hit*visible}
    add(d,normal,(hit-confirmed)*visible)
    add(d,critical,confirmed*visible)
    local c={hit=hit*visible,critical=confirmed*visible,damage=d,mean=mean(d),sneak=not not bonus,adjust=adjust}
    c.perHit=c.hit>0 and c.mean/c.hit or 0
    ctx.parts[key]=c
    return c
end

function empty(t)
    return {distribution={[0]=1},expected=0,effective=0,kill=t.hp and 0}
end

function append(t,prior,extra)
    if prior.unknown or extra.unknown then return {unknown=true,partial=true} end
    local cap=t.hp and t.hp+1 or math.huge
    local dist=combine(prior.distribution,extra.distribution,cap)
    local kill=t.hp and (dist[cap] or 0)
    return {levels=(prior.levels or 0)+(extra.levels or 0),riders=prior.riders,expected=prior.expected+extra.expected,effective=mean(dist)-(kill or 0),distribution=dist,
        kill=kill,partial=prior.partial or extra.partial,sneak=prior.sneak or extra.sneak,components=prior.components}
end

local function squeeze(ctx,n,t)
    ctx.squeeze=ctx.squeeze or {}
    local key=n.id.."/"..t.id
    if not ctx.squeeze[key] then
        local fx=MCMEffects.snapshot(ctx,n,t,{type="melee"})
        ctx.dice=ctx.dice or {}
        local d=damage(ctx.dice,{damage=n.abilities.constrict},false,nil,fx,0,nil,nil,true)
        if not d then return end
        ctx.squeeze[key]={distribution=d,expected=mean(d)}
    end
    return ctx.squeeze[key]
end

function constrict(ctx,n,t,prior)
    if not (n.abilities and n.abilities.constrict) then return prior end
    local extra=squeeze(ctx,n,t)
    if not extra then return {unknown=true,partial=true} end
    return append(t,prior,extra)
end

local function note(out,name)
    out.riders=out.riders or {}
    out.riders[name]=true
end

-- Conservative, read-only screening. Resource Manager adjudicates delivery.
local function drainable(n,t,fx)
    if fx.immune.all then return false end
    if fx.drainable==nil then
        local kind=t.native and DB.getValue(DB.findNode(t.id),"type",""):lower() or ""
        local ward=EffectManager and EffectManager.hasText and t.native and EffectManager.hasText(t.native,"Death Ward",
            {bIgnoreExpire=true,rTarget=n.native,tActionTags={"energydrain","negative"}})
        fx.drainable=not (ward or kind:match("%f[%a]undead%f[%A]") or kind:match("%f[%a]construct%f[%A]"))
        for tag in pairs(fx.immune) do
            local k=tag:gsub("[^a-z]","")
            if k=="energydrain" or k=="negativeenergy" or k:match("^negativelevels?$") then fx.drainable=false end
        end
    end
    return fx.drainable
end

function evaluate(ctx,n,ref,t,scenarios,without,feat)
    ctx.dice,ctx.parts=ctx.dice or {},ctx.parts or {}
    local cap=t.hp and t.hp+1 or math.huge
    local out={components={},distribution={[0]=1},expected=0,partial=ref.uncertainHaste or t.partial or not t.hp or (n.effects or "")~=""}
    local states
    if n.track and (ref.grab or ref.trip or n.abilities.rend or n.abilities.tw or ref.full and n.abilities.gap) then states={{state=MCMAbilities.initial(n,t.id),dist={[0]=1}}} end
    for i=1,#ref.steps do
        local s=scenarios[i] or scenarios
        local c,bonus,ambiguous,fx
        if s.skip then
            c={hit=0,critical=0,mean=0,damage={[0]=1}}
        else
            fx=MCMEffects.snapshot(ctx,n,t,ref.profiles[i])
            if ref.steps[i].riders then
                for _,row in ipairs(ref.steps[i].riders) do
                    if row.value=="instant" and not fx.immune.all then
                        for _,item in ipairs(row.items or {}) do
                            local label=({abilityDamage="damage",abilityDrain="drain",abilityPenalty="penalty"})[item.kind]
                            if label and not fx.immune[label=="drain" and "ability drain" or "ability damage"] then
                                note(out,item.ability.." "..label..(row.save and " (save)" or ""))
                            elseif item.name and not fx.immune[item.name:lower()] and not MCMEconomy.condition(t,item.name) then
                                note(out,item.name)
                            end
                        end
                    end
                end
            end
            local result=MCMFeats.evaluate(n,ref,i,t,s,fx,feat,without)
            bonus=result.damage.precision
            ambiguous=result.mechanics.sneakAttack.status=="ambiguous"
            if #result.missing>0 or #result.warnings>0 then out.partial=true end
            if ambiguous then out.partial=true; out.ambiguous=true end
            local tier=feat and feat.vital
            if not states then
                c=component(ctx,n,ref,t,i,s,bonus,fx,result,tier)
            else
                -- Split miss mass before convolution. A successful hit reduced
                -- to zero damage still advances hit-dependent abilities.
                local nextStates={}
                local function merge(h,d)
                    local k=MCMAbilities.stateKey(h)
                    local row=nextStates[k] or {state=h,dist={}}
                    add(row.dist,d,1)
                    nextStates[k]=row
                end
                c={damage={},mean=0,hit=0,critical=0,adjust=0,sneak=not not bonus}
                local trip=not s.prone and ref.trip and MCMSpecial.onHitTrip(n,ref,i,t,s,feat,ctx)
                local grab=not s.grip and ref.grab and MCMSpecial.onHitGrab(n,ref,i,t,s,feat,ctx)
                if trip then note(out,"Trip") end
                if grab then note(out,n.abilities.constrict and "Grab + Constrict" or "Grab") end
                for _,row in pairs(states) do
                    if row.state.grip and not MCMEconomy.usableBound(ref,i) then
                        merge(row.state,row.dist)
                    else
                        local h,rider,gap=MCMAbilities.transition(n,ref,i,row.state,true)
                        if rider then note(out,rider.name) end
                        if gap and gap>0 then note(out,"Hammer the Gap") end
                        local pos=s
                        if h.prone and not s.prone then
                            pos={}
                            for k,v in pairs(s) do pos[k]=v end
                            pos.penalty=(s.penalty or 0)+(ref.profiles[i].type=="melee" and 4 or -4)
                        end
                        if h.grip then
                            if pos==s then pos={}; for k,v in pairs(s) do pos[k]=v end end
                            pos.penalty=(pos.penalty or 0)-2
                        end
                        local part=component(ctx,n,ref,t,i,pos,bonus,fx,result,tier,rider,gap)
                        if not part then out.unknown=true; out.partial=true; return out end
                        local weight=0
                        for _,q in pairs(row.dist) do weight=weight+q end
                        c.hit,c.critical=c.hit+weight*part.hit,c.critical+weight*part.critical
                        c.adjust=c.adjust+weight*part.adjust
                        c.mean=c.mean+weight*part.mean
                        add(c.damage,part.damage,weight)
                        local hit={}
                        add(hit,part.damage,1)
                        hit[0]=math.max(0,hit[0]-(1-part.hit))
                        local landed=combine(row.dist,hit,cap)
                        local function fork(state,dist,key,m,emit)
                            if not m or state[key] then return emit(state,dist) end
                            local extra=key=="grip" and n.abilities.constrict and squeeze(ctx,n,t)
                            if not extra and i==#ref.steps then return emit(state,dist) end
                            local success,failure,changed={},{},{}
                            add(success,dist,m.chance)
                            add(failure,dist,1-m.chance)
                            if extra then
                                -- This mass is already conditioned on both the hit and
                                -- the grapple check. Defeat is an absorbing bucket.
                                for hp,mass in pairs(success) do
                                    if hp<cap then c.mean=c.mean+mass*extra.expected end
                                end
                                success=combine(success,extra.distribution,cap)
                            end
                            for k,v in pairs(state) do changed[k]=v end
                            changed[key]=true
                            emit(changed,success)
                            emit(state,failure)
                        end
                        fork(h,landed,"prone",trip,function(state,dist)
                            fork(state,dist,"grip",grab,merge)
                        end)
                        local miss={}
                        add(miss,row.dist,1-part.hit)
                        merge(MCMAbilities.transition(n,ref,i,row.state,false),miss)
                    end
                end
                states=nextStates
                c.perHit=c.hit>0 and c.mean/c.hit or 0
            end
        end
        if not c then out.unknown=true; out.partial=true; return out end
        local drain=ref.steps[i].energyDrain
        if drain and not s.skip then
            if ctx.drainReady==nil then ctx.drainReady=not not MCMCatalog.energyReady() end
            if ctx.drainReady and drainable(n,t,fx) then
                -- Confirmed critical probability is already included in hit.
                out.levels=(out.levels or 0)+drain.levels*(c.hit+(drain.criticalMultiplier-1)*c.critical)
                note(out,"Energy Drain")
            elseif not ctx.drainReady then out.partial=true end
        end
        out.components[i]=c
        out.sneak=out.sneak or not not bonus
        out.expected=out.expected+c.mean
        if not states and not s.skip then
            if i==1 and cap==math.huge then out.distribution=c.damage
            else out.distribution=combine(out.distribution,c.damage,cap) end
        end
    end
    if states then
        out.distribution={}
        for _,row in pairs(states) do add(out.distribution,row.dist,1) end
    end
    out.effective=mean(out.distribution)
    out.kill=t.hp and (out.distribution[cap] or 0)
    out.effective=out.effective-(out.kill or 0)
    return out
end

function compare(ctx,n,ref,t,scenarios,feat)
    ctx.outcomes=ctx.outcomes or {}
    local parts={n.id or "",ref.key,t.id,feat and feat.key or ""}
    for i,p in ipairs(ref.profiles) do
        local s=scenarios[i] or scenarios
        parts[#parts+1]=s.skip and "paid" or table.concat({s.denied and 1 or 0,s.touch and 1 or 0,s.flank and 1 or 0,
            s.grip and 1 or 0,s.prone and 1 or 0,s.charge and 1 or 0,s.attackBonus or 0,s.damageBonus or 0,s.cover or 0,s.penalty or 0,
            p.type=="ranged" and s.distance and s.distance<=30 and 1 or 0},",")
    end
    local key=table.concat(parts,"/")
    if ctx.outcomes[key] then return ctx.outcomes[key] end
    local outcome=evaluate(ctx,n,ref,t,scenarios,false,feat)
    if n.sneak and outcome.sneak then outcome.base=evaluate(ctx,n,ref,t,scenarios,true,feat) end
    ctx.outcomes[key]=outcome
    return outcome
end

-- A fixed baseline for the whole decision. Never substitute this AC for a target.
function reference(n)
    local best,ctx=0,{}
    local neutral={id="reference",effects=""}
    for _,ref in ipairs(n.attacks or {}) do
        local top
        for _,step in ipairs(ref.steps) do
            local b=tonumber(step.attack.modifier)
            if b and not step.grant then top=math.max(top or b,b) end
        end
        if top then
            local t={id="base/"..ref.key,ac=top+9,touch=top+9}
            local out=evaluate(ctx,neutral,ref,t,ref.haste and {[ref.haste]={skip=true}} or {},true)
            if not out.unknown then best=math.max(best,out.expected+5*(out.levels or 0)) end
        end
    end
    return best>0 and best or 1
end

function incoming(distributions,hp)
    local total={[0]=1}
    for _,v in ipairs(distributions) do
        local d={[0]=1-v.chance}
        add(d,v.damage,v.chance)
        total=combine(total,d,hp+1)
    end
    local fall=total[hp+1] or 0
    return (mean(total)-fall)/math.max(1,hp),fall,total
end

function mix(a,b,p)
    local d={}
    local riders
    if a.riders or b.riders then
        riders={}
        if p<1 then for k in pairs(a.riders or {}) do riders[k]=true end end
        if p>0 then for k in pairs(b.riders or {}) do riders[k]=true end end
    end
    add(d,a.distribution,1-p)
    add(d,b.distribution,p)
    return {levels=(a.levels or 0)*(1-p)+(b.levels or 0)*p,riders=riders,expected=a.expected*(1-p)+b.expected*p,effective=a.effective*(1-p)+b.effective*p,
        kill=a.kill and b.kill and a.kill*(1-p)+b.kill*p,distribution=d,
        sneak=a.sneak or b.sneak,partial=a.partial or b.partial}
end

-- Grapple damage has no second attack roll and cannot critically hit.
function withDamage(ctx,n,ref,t,prior,feat)
    local fx=MCMEffects.snapshot(ctx,n,t,ref.profiles[1])
    local adjustment=MCMFeats.evaluate(n,ref,1,t,{},fx,feat,true).damage.modifier
    local d=damage(ctx.dice,ref.steps[1],false,nil,fx,adjustment)
    if not d then return end
    local cap=t.hp and t.hp+1 or math.huge
    local dist=combine(prior.distribution,d,cap)
    local kill=t.hp and (dist[cap] or 0)
    return {expected=prior.expected+mean(d),effective=mean(dist)-(kill or 0),distribution=dist,kill=kill}
end

-- One immediate save per creature. Mitigation applies after halving.
function area(cache,a,t,success,fx)
    cache.dice=cache.dice or {}
    local terms={}
    for i=1,a.dice do terms[i]=a.sides end
    local base=dice(cache.dice,terms)
    if not base then return end
    local dist={}
    local function appendDamage(value,mass)
        local amount=math.max(0,value-(fx.resist[a.damageType] or 0))
        if fx.immune[a.damageType] or fx.immune.all then amount=0 end
        dist[amount]=(dist[amount] or 0)+mass
    end
    for x,p in pairs(base) do
        appendDamage(x+a.mod,p*(1-success))
        appendDamage(a.half and math.floor((x+a.mod)/2) or 0,p*success)
    end
    return append(t,empty(t),{expected=mean(dist),distribution=dist,partial=true})
end
