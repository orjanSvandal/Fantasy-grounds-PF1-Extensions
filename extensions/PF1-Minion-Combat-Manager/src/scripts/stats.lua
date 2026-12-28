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

local function damage(cache,step,crit,extra,t,power)
    local base=step.damage.clauses[1]
    local clauses={}
    for _,c in ipairs(step.damage.clauses) do clauses[#clauses+1]=c end
    for _,c in ipairs(t.extra) do
        if (not c.critical or crit) and not (c.precision and t.noPrecision) then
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
            if extra then for j=1,extra.count do g.terms[#g.terms+1]=extra.sides end end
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

function precision(n,ref,i,t,s,fx)
    fx=fx or MCMEffects.snapshot({},n,t,ref.profiles[i])
    if not n.sneak or fx.noPrecision or fx.conceal>0 then return false end
    local ranged=ref.profiles[i].type=="ranged"
    if ranged and (not s.distance or s.distance>30) then return false end
    if not (fx.denied or s.denied or (not ranged and s.flank and not fx.noFlank and not t.noFlank)) then return false end
    local step=ref.steps[i]
    local clauses=step.damage and step.damage.clauses
    if not clauses or not clauses[1] or ref.line:lower():find("sneak") or
        fx.precision or (n.effects or ""):match("sneak attack[^;]*;%s*dmg:") then return false,true end
    for i,c in ipairs(clauses) do
        local kind=(c.dmgtype or ""):lower()
        local ambiguous=i>1 and #(c.dice or {})>0 and (kind=="" or kind==(clauses[1].dmgtype or ""):lower())
        if kind:find("precision") or ambiguous then return false,true end
    end
    return true
end

local function add(dist,d,p)
    for x,q in pairs(d) do dist[x]=(dist[x] or 0)+p*q end
end

local function component(ctx,n,ref,t,i,s,bonus,fx,feat)
    local step=ref.steps[i]
    local a=step.attack
    local flat=s.denied or fx.denied
    local touch=a.touch or s.touch
    local ac=t.ac
    if touch then ac=t.touch
    elseif flat then ac=t.flat or t.ac end
    local modifier=tonumber(a.modifier)
    if not ac or not modifier or not (step.damage and step.damage.clauses and step.damage.clauses[1]) then return end
    ac=ac+(touch and fx.touchAC or flat and fx.flatAC or fx.ac)
    local flank=s.flank and not fx.noFlank and not t.noFlank and ref.profiles[i].type=="melee"
    local power=feat and feat[ref.profiles[i].type] and n.power or 0
    local adjust=fx.atk-power+(flank and 2 or 0)+(s.penalty or 0)-math.max(s.cover or 0,fx.cover)+(s.charge and 2 or 0)
    local key=table.concat({ref.key,t.id,i,ac,adjust,bonus and 1 or 0,power},"/")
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
    local amount=power>0 and power*MCMFeats.multiplier(ref,i) or 0
    ctx.damage=ctx.damage or {}
    local damageKey=table.concat({ref.key,t.id,i,amount,bonus and 1 or 0},"/")
    local cached=ctx.damage[damageKey]
    if not cached then
        cached={damage(ctx.dice,step,false,bonus and n.sneak,fx,amount),
            damage(ctx.dice,step,true,bonus and n.sneak,fx,amount)}
        if not cached[1] or not cached[2] then return end
        ctx.damage[damageKey]=cached
    end
    local normal,critical=cached[1],cached[2]
    local d={[0]=1-hit*visible}
    add(d,normal,(hit-confirmed)*visible)
    add(d,critical,confirmed*visible)
    local c={hit=hit*visible,critical=confirmed*visible,damage=d,mean=mean(d),sneak=bonus,adjust=adjust}
    c.perHit=c.hit>0 and c.mean/c.hit or 0
    ctx.parts[key]=c
    return c
end

function evaluate(ctx,n,ref,t,scenarios,without,feat)
    ctx.dice,ctx.parts=ctx.dice or {},ctx.parts or {}
    local cap=t.hp and t.hp+1 or math.huge
    local out={components={},distribution={[0]=1},expected=0,partial=t.partial or not t.hp or (n.effects or "")~=""}
    for i=1,#ref.steps do
        local s=scenarios[i] or scenarios
        local c,bonus,ambiguous
        if s.skip then
            c={hit=0,critical=0,mean=0,damage={[0]=1}}
        else
            local fx=MCMEffects.snapshot(ctx,n,t,ref.profiles[i])
            bonus,ambiguous=precision(n,ref,i,t,s,fx)
            if ambiguous then out.partial=true; out.ambiguous=true end
            bonus=bonus and not without
            c=component(ctx,n,ref,t,i,s,bonus,fx,feat)
        end
        if not c then out.unknown=true; out.partial=true; return out end
        out.components[i]=c
        out.sneak=out.sneak or bonus
        out.expected=out.expected+c.mean
        if i==1 and cap==math.huge then out.distribution=c.damage
        else out.distribution=combine(out.distribution,c.damage,cap) end
    end
    out.effective=mean(out.distribution)
    out.kill=t.hp and (out.distribution[cap] or 0)
    out.effective=out.effective-(out.kill or 0)
    return out
end

function compare(ctx,n,ref,t,scenarios,feat)
    ctx.outcomes=ctx.outcomes or {}
    local parts={ref.key,t.id,feat and feat.key or ""}
    for i,p in ipairs(ref.profiles) do
        local s=scenarios[i] or scenarios
        parts[#parts+1]=table.concat({s.denied and 1 or 0,s.touch and 1 or 0,s.flank and 1 or 0,
            s.skip and 1 or 0,s.charge and 1 or 0,s.cover or 0,s.penalty or 0,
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
            if b then top=math.max(top or b,b) end
        end
        if top then
            local t={id="base/"..ref.key,ac=top+9,touch=top+9}
            local out=evaluate(ctx,neutral,ref,t,{},true)
            if not out.unknown then best=math.max(best,out.expected) end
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
    add(d,a.distribution,1-p)
    add(d,b.distribution,p)
    return {expected=a.expected*(1-p)+b.expected*p,effective=a.effective*(1-p)+b.effective*p,
        kill=a.kill and b.kill and a.kill*(1-p)+b.kill*p,distribution=d,
        sneak=a.sneak or b.sneak,partial=a.partial or b.partial}
end

-- Grapple damage has no second attack roll and cannot critically hit.
function withDamage(ctx,n,ref,t,prior)
    local fx=MCMEffects.snapshot(ctx,n,t,ref.profiles[1])
    local d=damage(ctx.dice,ref.steps[1],false,nil,fx,0)
    if not d then return end
    local cap=t.hp and t.hp+1 or math.huge
    local dist=combine(prior.distribution,d,cap)
    local kill=t.hp and (dist[cap] or 0)
    return {expected=prior.expected+mean(d),effective=mean(dist)-(kill or 0),distribution=dist,kill=kill}
end
