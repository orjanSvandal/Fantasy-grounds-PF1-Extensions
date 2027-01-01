-- One intervention per routine. Each branch retains the native attack slot
-- and compares the same initiative window before and after the intervention.
local function copy(v)
    local r={}
    for k,x in pairs(v) do r[k]=x end
    return r
end
local function has(a,name)
    return (a.feats or ""):find(name,1,true)~=nil
end
local function prob(bonus,dc,skill)
    local p=(21+bonus-dc)/20
    return math.max(skill and 0 or .05,math.min(skill and 1 or .95,p))
end
local function between(n,t,ally)
    if not (n.init and t.init and ally.init) then return false end
    if n.init>t.init then return n.init>ally.init and ally.init>t.init end
    return n.init<t.init and (ally.init<n.init or ally.init>t.init)
end

-- Attack opportunity after movement. Only forecast known routines, and
-- distinguish a single swing from unrestricted iterative output.
function response(plan,t,d)
    local st=t.state
    if not st.standard then return 0,0 end
    plan.responses=plan.responses or {}
    local key=t.id.."/"..d
    local prior=plan.responses[key]
    if prior then return prior[1],prior[2],prior[3] end
    local best,single,prone=0,0,0
    for _,r in ipairs(MCMDanger.routines(t)) do
        local p=r.profile
        local here=d>=(p.min or 0) and d<=r.max
        local move=st.walk and st.full and d<=r.max+st.remaining
        local charge=false
        if not here and not move and st.charge and r.melee and d<=st.chargeBudget+r.max
            and d==t.distance and PF1MapGeometry.chargeOptions then
            local report=PF1MapGeometry.chargeOptions(t.id,{targets={plan.npc.id},profiles={p},
                speed=st.speed,maximum=st.chargeBudget,budget=st.chargeBudget})
            for _,row in pairs(report and report.charges or {}) do
                if row.available then charge=true end
            end
        end
        local possible=here or move or charge
        if possible and r.equipped~=false then
            local one={key=r.key.."/first",line=r.line,steps={r.steps[1]},profiles={r.profiles[1]}}
            t.forecast=t.forecast or {}
            if MCMEconomy.weapon(st,one,false) then
                local out=MCMStats.compare(t.forecast,t,one,plan.self,{distance=d,charge=charge})
                single=math.max(single,out.effective or 0)
                if here and MCMEconomy.weapon(st,r,false) then
                    out=MCMStats.compare(t.forecast,t,r,plan.self,{distance=d})
                    best=math.max(best,out.effective or 0)
                    if r.melee or r.profiles[1].name:find("crossbow") then
                        local down=MCMStats.compare(t.forecast,t,r,plan.self,{distance=d,penalty=r.melee and -4 or 0})
                        prone=math.max(prone,down.effective or 0)
                    end
                end
            end
        end
    end
    best=math.max(best,single)
    plan.responses[key]={best,single,prone}
    return best,single,prone
end

local function change(s,kind,melee,t)
    local x=copy(s)
    if kind=="Trip" then x.prone=true; x.penalty=(x.penalty or 0)+(melee and 4 or -4)
    elseif kind=="Blind" then x.denied=true
        -- Blinded AC penalty plus the unseen attacker bonus used by effects.lua.
        x.penalty=(x.penalty or 0)+2+((melee and t.blindFight) and 0 or 2)
    elseif kind=="Grapple" then x.grip=true; x.penalty=(x.penalty or 0)-2
    elseif kind=="Pin" then x.denied=true; x.penalty=(x.penalty or 0)+4
    elseif kind=="Feint" and melee then x.denied=true
    elseif kind=="Flank" and melee then x.flank=true end
    return x
end

local function support(plan,t)
    plan.support=plan.support or {}
    if plan.support[t.id] then return plan.support[t.id] end
    local result={}
    plan.helpers=plan.helpers or {}
    for _,id in ipairs(plan.partners) do
        local ally=plan.helpers[id]
        if not ally then
            local ok,value=pcall(MCMActor.read,id)
            ally=ok and value or false
            plan.helpers[id]=ally
        end
        if ally and (ally.state.react or between(plan.npc,t,ally)) then
            local distance=PF1MapGeometry.measure(ally.map,id,t.id,"distance")
            local b={id=id,base=0,Trip=0,Blind=0,Flank=0,Feint=0,aoo=0}
            local ctx={forecast=true}
            for _,r in ipairs(ally.attacks) do
                if distance and distance<=r.max and distance>=r.profile.min then
                    ctx.partners=ctx.partners or MCMPlan.partners(ally)
                    local s=MCMPlan.details(ally,r,t,{x=ally.x,y=ally.y,size=ally.size},ctx.partners,ctx)
                    if s then
                        local out=MCMStats.compare(ctx,ally,r,t,s)
                        if ally.state.react and r.melee and not r.full and MCMDanger.available(id) then
                            b.aoo=math.max(b.aoo,out.effective or 0)
                        end
                        if between(plan.npc,t,ally) and MCMEconomy.weapon(ally.state,r,false) then
                            b.base=math.max(b.base,out.effective or 0)
                            for _,kind in ipairs({"Trip","Blind","Flank","Feint"}) do
                                local nextS={}
                                for i,v in ipairs(s) do nextS[i]=change(v,kind,r.profiles[i].type=="melee",t) end
                                b[kind]=math.max(b[kind],MCMStats.compare(ctx,ally,r,t,nextS).effective or 0)
                            end
                        end
                    end
                end
            end
            result[#result+1]=b
        end
    end
    plan.support[t.id]=result
    return result
end

function position(plan,a,t)
    if plan.template.horizon==0 or plan.template.rule~=0 then return end
    local d=a.scenarios[1].distance or t.distance
    a.response,a.single,a.down=response(plan,t,d)
    a.defense=response(plan,t,t.distance)-a.response
    if a.flank then
        a.ally=0
        for _,b in ipairs(support(plan,t)) do
            if a.partners[b.id] then a.ally=a.ally+b.Flank-b.base end
        end
    end
end

function redundant(m,t)
    local c=t.applied or t.state.conditions
    if m.kind=="Trip" then return c.Prone end
    if m.kind=="Blind" then return c.Blinded end
    if m.kind=="Pin" then return c.Pinned end
    if m.kind=="Feint" then return t.denied or c.Blinded end
    if m.kind=="Grapple" then return c.Pinned or c.Grappled end
    return false
end

function feintModifier(t)
    if t.mindless or t.intelligence==0 then return end
    if t.intelligence==1 or t.intelligence==2 then return -8 end
    return t.creatureType=="other" and -4 or 0
end

function feintDC(t)
    local base=t.bab and t.wis and (t.bab+t.wis)
    if not base and not t.sense then return end
    return 10+math.max(base or -100,t.sense or -100)
end

-- Escape and release are relationship actions. Neither requires an
-- available weapon slot (a pinned creature may still attempt escape).
function grappleOptions(plan,t)
    local n=plan.npc
    if not n.state.bound or not t.state.bound or n.state.blocked then return {} end
    local owns=MCMResolve.held(n,t)
    local escape=not owns and MCMResolve.controller(t,n)
    local list={}
    local function option(kind,m)
        local a={actor=n.id,target=t.id,movement="stationary",kind=kind,special=m,
            family=kind,rank=8,cost=0,routeCost=0,destination=n}
        list[#list+1]=a
        return a
    end
    if owns then
        option("Release",{kind="Release",cost="free",alone=true,chance=1})
        return list
    end
    if not escape or not t.cmd or n.state.conditions.Nauseated then return list end
    local pinned=n.state.conditions.Pinned
    local bound=0
    for _,r in ipairs(n.attacks) do
        if MCMEconomy.weapon(n.state,r) then
            local sc=MCMPlan.details(n,r,t,n,plan.partners,plan.cache)
            if sc then bound=math.max(bound,MCMStats.compare(plan.cache,n,r,t,sc).effective or 0) end
        end
    end
    local recovered=math.max(0,plan.base-bound)
    local base=MCMCMB.defense(t,"grapple",0)
    local function check(kind,skill)
        local m={kind=kind,cost="standard",alone=true,pair=escape,skill=skill,baseDC=base}
        local dice
        if skill then
            m.bonus=n.escapeArtist
            m.modifier,dice=MCMEffects.skill(n,"escape artist","dexterity")
        else
            m.bonus,m.stat=MCMCMB.base(n,nil,m,plan.rules)
        end
        local fx=MCMCMB.modifiers(plan,t,m.stat or "dexterity")
        m.dc=base+fx.defense
        if not skill then
            m.modifier=fx.attack+MCMFeats.maneuver(n,t,MCMEffects.snapshot(plan.cache,n,t,{type="melee"}))
            dice=fx.dice
        end
        m.chance=MCMStats.maneuverChance(plan.cache,m.bonus+m.modifier,m.dc,dice,skill~=nil)
        local a=option(kind,m)
        a.control=m.chance*recovered
        return a
    end
    local cmb
    if n.cmb and MCMResolve.available() then
        cmb=check("Escape")
        if not pinned and not t.state.conditions.Pinned and EffectManager.setEffectSource and
            not (t.traits or ""):find("immune to grapple") and not (t.traits or ""):find("cannot be grappled") and
            not (t.traits or ""):find("freedom of movement") and not MCMEconomy.condition(t,"Freedom of Movement",n) then
            local reverse=check("Reverse")
            -- A reversal retains both penalties but prevents the former
            -- controller's maintenance and may disrupt its casting.
            local _,single=response(plan,t,t.distance)
            local maintain=t.cmb and plan.self.cmd and
                prob(MCMCMB.base(t,nil,{kind="Maintain",maintain=true},{}),MCMCMB.defense(plan.self,"grapple",0)) or .5
            local loss=maintain*math.max(single,recovered)
            reverse.control=reverse.special.chance*loss
            if n.abilities.constrict then
                local zero=MCMStats.empty(t)
                reverse.outcome=MCMStats.mix(zero,MCMStats.constrict(plan.cache,n,t,zero),reverse.special.chance)
            end
        end
    end
    if n.escapeArtist and MCMModifiers.skillReady() then
        local art=check("Escape","Escape Artist")
        if cmb then
            -- Preserve both rows for the GM. Only the better check
            -- represents escape in automatic or randomized selection.
            local weaker=art.special.chance>cmb.special.chance and cmb or art
            weaker.manualOnly=true
        end
    end
    return list
end

local function proposals(plan,a,t,feat,follow,grabHit)
    local n,r=plan.npc,a.attack
    local list={}
    local c=t.applied or t.state.conditions
    local traits=t.traits or ""
    local function offer(kind,cost,slot)
        if cost=="replace" and not MCMWeapons.replaceable(r,slot) then return end
        if not follow and r.onlySlot and not (cost=="replace" and slot==r.onlySlot or cost=="standard" and not r.full) then return end
        if kind=="Feint" and feat and feat.key~="" and (cost=="standard" or cost=="replace" and #r.steps==1) then return end
        if not follow and slot and r.steps[slot].grant then return end
        if not follow and not MCMEconomy.cost(n.state,cost) then return end
        if cost=="move" and (r.full or a.stand or a.movement=="normal" or not n.state.full) then return end
        if cost=="standard" and r.full then return end
        local m={kind=kind,cost=cost,slot=slot or 1,alone=cost=="standard",afterHit=follow~=nil,grab=grabHit}
        if kind=="Feint" then
            m.dc=feintDC(t)
            if not m.dc then return end
            m.modifier=feintModifier(t)
            if not m.modifier then return end
            if not plan.bluff then
                local value,dice=MCMEffects.skill(n,"bluff","charisma")
                plan.bluff={bonus=n.bluff+value,dice=dice}
            end
            m.bonus=plan.bluff.bonus+m.modifier
            m.extended=has(n,"greater feint") or cost=="replace" and slot==1 and r.full and has(n,"improved two-weapon feint")
            m.shared=has(n,"greater feint")
            if cost=="replace" and #r.steps==1 then m.alone=true end
        else
            local name=kind=="Blind" and "dirty trick" or kind=="Trip" and "trip" or "grapple"
            local improved=has(n,"improved "..name)
            m.maintain=kind=="Pin" or kind=="Damage" or kind=="Maintain" or kind=="Swallow Whole"
            m.provokes=not follow and not plan.rules.noProvoke and not improved and not m.maintain and t.state.react
                and MCMDanger.available(t.id) and MCMDanger.threats(plan.cache,n,a.destination)[t.id]==true
            local legs=tonumber(traits:match("(%d+)%s+legs")) or (traits:find("quadruped") and 4 or 2)
            m.legs=kind=="Trip" and math.max(0,legs-2)*2 or 0
            m.bonus,m.stat=MCMCMB.base(n,r,m,plan.rules)
            local key=t.id.."/cmb/"..m.stat
            local fx=plan.cache[key] or MCMCMB.modifiers(plan,t,m.stat)
            plan.cache[key]=fx
            local pos=a.scenarios[m.slot]
            m.baseDC=MCMCMB.defense(t,name,m.legs)
            m.dc=m.baseDC+fx.defense
            local offense=MCMFeats.maneuver(n,t,MCMEffects.snapshot(plan.cache,n,t,{type="melee"}),feat)
            m.modifier=fx.attack+offense+(pos.flank and not fx.noFlank and 2 or 0)-math.max(fx.cover,pos.cover or 0)
                +(a.stand and 4 or 0)
            m.chance,m.severe=MCMStats.maneuverChance(plan.cache,m.bonus+m.modifier,m.dc,fx.dice)
            m.greater=kind=="Blind" and has(n,"greater dirty trick")
            m.greaterTrip=kind=="Trip" and has(n,"greater trip")
            m.backfire=kind=="Trip" and not plan.rules.noBackfire
        end
        if kind=="Feint" then m.chance=MCMStats.maneuverChance(plan.cache,m.bonus,m.dc,plan.bluff.dice,true) end
        list[#list+1]=m
    end
    if not follow and r.profiles[1].type=="melee" and n.bluff and MCMModifiers.skillReady()
        and not t.denied and not c.Blinded and feintModifier(t) and n.feintTarget~=t.id then
        local improved=has(n,"improved feint") and n.state.full and not a.stand and a.movement~="normal"
        if improved then offer("Feint","move") end
        if plan.rules.replace then
            if not improved and not r.full and not MCMWeapons.replaceable(r,1) then offer("Feint","standard") end
            for i,p in ipairs(r.profiles) do
                if p.type=="melee" then offer("Feint","replace",i) end
            end
        else
            if not improved then offer("Feint","standard") end
            if has(n,"two-weapon feint") and r.full and #r.steps>1 and
                (r.steps[2].attack.offhand or r.line:lower():find("off.hand") or r.profiles[1].name~=r.profiles[2].name) then
                offer("Feint","replace",1)
            end
        end
    end
    if not n.cmb or plan.rules.replace and n.recordedCMB==nil or not t.cmd or not MCMResolve.available() or traits:find("incorporeal") or traits:find("swarm") then return list end
    local snapshot=MCMEffects.snapshot(plan.cache,n,t,r.profiles[follow or 1])
    if not follow and snapshot.conceal>0 or snapshot.immune.all then return list end
    local held=MCMResolve.held(n,t)
    if not follow and held and r.melee and not r.onlySlot then
        local cost=has(n,"greater grapple") and not r.full and n.state.full and "move" or "standard"
        if a.movement=="stationary" then
            offer("Maintain",cost)
            if not c.Pinned then offer("Pin",cost) end
            local p=r.profiles[1]
            if p.name=="bite" and MCMResolve.canSwallow(n,t) and ActionDamageD20 and ActionDamageD20.getRoll then
                offer("Swallow Whole","standard")
            end
            if (p.category=="natural" or p.name=="unarmed strike" or p.name=="dagger" or r.steps[1].attack.light)
                and ActionDamageD20 and ActionDamageD20.getRoll then offer("Damage",cost) end
        end
    end
    local sizeOK=(t.body.size or 1)<=math.max(2,n.size*2)
    if t.sizeCategory and plan.self.sizeCategory then
        sizeOK=sizeOK and t.sizeCategory<=plan.self.sizeCategory+1
    end
    local trip=not snapshot.immune.trip and not c.Prone and not traits:find("cannot be tripped") and not traits:find("immune to trip")
        and not traits:find("legless") and not traits:find("ooze") and sizeOK
    local canGrip=not snapshot.immune.grapple and not snapshot.immune.grappled and not c.Pinned and not c.Grappled
        and not t.state.bound and not n.state.bound and not traits:find("freedom of movement")
        and not MCMEconomy.condition(t,"Freedom of Movement",n) and not traits:find("immune to grapple") and not traits:find("cannot be grappled")
    if follow then
        if grabHit then
            local step=r.steps[follow]
            local fits=(t.body.size or 1)<=(n.size or 1)
            if t.sizeCategory and n.sizeCategory then
                fits=t.sizeCategory<=(step.grabLimit or n.sizeCategory+(step.grabLarger and 1 or 0))
            elseif step.grabLimit then fits=false end
            if canGrip and fits then offer("Grapple","free",follow) end
        elseif trip and not c.Flying and not t.state.conditions.Flying and not snapshot.immune.prone and not traits:find("cannot be knocked prone") then
            offer("Trip","free",follow)
            if list[1] then list[1].backfire=false end
        end
        return list
    end
    local blind=not snapshot.immune.blinded and not snapshot.immune.blind and not c.Blinded and not traits:find("blindsight") and not traits:find("sightless")
        and not traits:find("immune to blind")
    local grab=canGrip
        and a.scenarios[1].distance<=(n.baseReach or n.reach or 0)
    if r.melee then
        if trip and not r.full and not MCMWeapons.replaceable(r,1) then offer("Trip","standard") end
        if blind then offer("Blind","standard") end
        if grab then offer("Grapple","standard") end
    end
    for i,p in ipairs(r.profiles) do
        if p.type=="melee" then
            if trip then offer("Trip","replace",i) end
            if blind and (plan.rules.replace or i==1 and r.full and has(n,"quick dirty trick")) then offer("Blind","replace",i) end
            if grab and plan.rules.replace then offer("Grapple","replace",i) end
        end
    end
    return list
end

local function branch(plan,a,t,m,feat)
    local before,after={},{}
    local r=a.attack
    local first=true
    for i,v in ipairs(a.scenarios) do
        local skip=m.alone or m.cost=="replace" and i==m.slot
        local eligible=not skip
        local melee=r.profiles[i].type=="melee"
        before[i]=copy(v)
        before[i].skip=skip
        after[i]=before[i]
        if eligible and (m.kind~="Feint" or (first or m.extended) and melee) then
            after[i]=change(v,m.kind,melee,t)
            if melee then first=false end
        end
    end
    if m.kind=="Grapple" then
        for i,v in ipairs(after) do
            if not v.skip and not MCMEconomy.usableBound(r,i) then
                after[i]=copy(v)
                after[i].skip=true
            end
        end
    end
    local miss=MCMStats.compare(plan.cache,plan.npc,r,t,before,feat)
    local hit=MCMStats.compare(plan.cache,plan.npc,r,t,after,feat)
    if miss.unknown or hit.unknown then
        local item=copy(a)
        item.special,item.family,item.outcome=m,m.kind,{unknown=true,partial=true}
        return item
    end
    if m.kind=="Damage" or m.kind=="Swallow Whole" then hit=MCMStats.withDamage(plan.cache,plan.npc,r,t,hit,feat) end
    if not hit then return end
    if m.kind=="Grapple" or m.maintain then
        hit=MCMStats.constrict(plan.cache,plan.npc,t,hit)
    end
    local b=copy(a)
    b.special,b.family=m,m.kind
    if m.kind=="Trip" and m.backfire then
        local reverse={}
        for i,s in ipairs(before) do
            reverse[i]=copy(s)
            if not s.skip and r.profiles[i].type=="melee" and not plan.npc.state.prone then reverse[i].penalty=(s.penalty or 0)-4 end
        end
        local severe=MCMStats.compare(plan.cache,plan.npc,r,t,reverse,feat)
        local chance=m.severe
        miss=MCMStats.mix(miss,severe,chance/(1-m.chance))
    end
    m.onSuccess,m.onFailure=hit.expected,miss.expected
    b.outcome=MCMStats.mix(miss,hit,m.chance)
    local alive=m.chance*(1-(hit.kill or 0))
    local denial,extra,follow=0,0,0
    local output,single=a.response or 0,a.single or 0
    if m.kind=="Trip" then
        local stand=t.state.move and (t.state.one and 0 or single) or 0
        local prone=a.down or 0
        local rise=stand>=prone and t.state.move
        denial=output-math.max(prone,stand)
        for _,ally in ipairs(support(plan,t)) do
            extra=extra+ally.Trip-ally.base+(rise and ally.aoo or 0)
        end
        if rise and plan.npc.state.react and MCMDanger.available(plan.npc.id) then
            follow=MCMDanger.profile(plan,plan.self,nil,t).expected
        end

    elseif m.kind=="Blind" then
        local blind=output*(t.blindFight and .75 or .5)
        local remove=m.greater and 0 or t.state.full and single or 0
        denial=output-math.max(blind,remove)
        m.duration=(m.greater and 2.5 or 1)+math.max(0,math.floor((10.5+m.bonus+m.modifier-m.dc)/5))
        for _,ally in ipairs(support(plan,t)) do extra=extra+ally.Blind-ally.base end
        if m.duration>1 and blind>remove then follow=(hit.effective-miss.effective) end
    elseif m.kind=="Feint" then
        if m.shared then for _,ally in ipairs(support(plan,t)) do extra=extra+ally.Feint-ally.base end end
        if m.alone then
            local base=MCMStats.compare(plan.cache,plan.npc,r,t,a.scenarios,feat)
            local nextHit=MCMStats.compare(plan.cache,plan.npc,r,t,{change(a.scenarios[1],"Feint",true)},feat)
            follow=nextHit.effective-base.effective
        end
    else
        -- The maintenance circumstance bonus does not raise the
        -- concentration DC or become part of the controller's CMD.
        local dc=10+m.bonus-(m.maintain and 5 or 0)+(t.spellLevel or 0)
        local fail=t.concentration and 1-prob(t.concentration,dc,true) or .5
        local escape=.5
        if t.cmb and plan.self.cmd then
            local bonus=MCMCMB.base(t,nil,{kind="Escape"},{})
            escape=prob(bonus,MCMCMB.defense(plan.self,"grapple",0))
        end
        local spell=t.caster and math.max(output,plan.base) or 0
        local after=math.max(single,spell*(1-fail))
        if m.kind=="Pin" or t.state.conditions.Pinned then after=0 end
        -- Existing conditions already affect the live response. Do not
        -- award initiation utility again for each damage/maintenance roll.
        if not m.maintain or m.kind=="Pin" then
            denial=math.max(output,spell)-math.max(after,escape*single)
        end
        if m.kind=="Grapple" and plan.npc.state.react and MCMDanger.available(plan.npc.id) then
            local lost=MCMDanger.profile(plan,plan.self,nil,t)
            if not lost.fallback then denial=denial-lost.expected*(1-escape) end
        end
    end
    local room=math.max(0,(t.hp or math.huge)-hit.effective)
    b.ally=(a.ally or 0)+alive*math.min(room,extra)
    b.control=(b.control or 0)+alive*denial
    b.futureValue=alive*math.min(math.max(0,room-math.max(0,extra)),follow)
    return b
end

-- Printed "plus trip" uses the same size, immunity, CMD and feat facts
-- as voluntary Trip, but never spends a slot, provokes or trips the attacker.
function onHitTrip(n,r,i,t,pos,feat,cache)
    if not r.steps[i].trip or not n.track or not t.body or not n.state or not t.state then return end
    local plan={npc=n,rules=MCMEconomy.options(),cache=cache or {},self=n}
    return proposals(plan,{attack=r,scenarios={[i]=pos}},t,feat,i)[1]
end

function onHitGrab(n,r,i,t,pos,feat,cache)
    if not r.steps[i].grab or not n.track or not t.body or not n.state or not t.state then return end
    local plan={npc=n,rules=MCMEconomy.options(),cache=cache or {},self=n}
    return proposals(plan,{attack=r,scenarios={[i]=pos}},t,feat,i,true)[1]
end

-- Each hit owns its continuation. A second rider, if printed, sees
-- conditions and ownership after the first check and all its reactions.
function followHits(a,index,read,dispatch,done)
    local step=a.attack.steps[index]
    local cursor=0
    local function advance()
        while cursor<2 do
            cursor=cursor+1
            local check=cursor==1 and step.trip and onHitTrip or cursor==2 and step.grab and onHitGrab
            if check then
                local n=read()
                if not MCMActor.opponent(a.target,n.map) then break end
                local r=MCMPlan.routine(n,a)
                local t=MCMActor.target(a.target,n)
                local view={key=r.key,full=r.full,steps={r.steps[index]},profiles={r.profiles[index]}}
                local sc=MCMPlan.details(n,view,t,n,MCMPlan.partners(n),nil,nil,true)
                if not sc then break end
                local m=check(n,r,index,t,sc[1])
                if m then
                    local resumed=false
                    return dispatch(n,t,m,function()
                        if resumed then return end
                        resumed=true
                        advance()
                    end)
                end
            end
        end
        done()
    end
    advance()
end

function generate(plan,a,t,feat)
    local items={}
    local maintenanceOnly=plan.template.rule~=0
    if not a.attack.hasMelee or maintenanceOnly and not (plan.npc.state.bound and MCMResolve.held(plan.npc,t)) then return items end
    for _,m in ipairs(proposals(plan,a,t,feat)) do
        local item=(not maintenanceOnly or m.maintain) and branch(plan,a,t,m,feat)
        if item then
            item.feat,item.bab=feat,plan.npc.bab
            if m.kind=="Swallow Whole" then item.manualOnly=true end
            items[#items+1]=item
            if not item.outcome.unknown and m.maintain and m.cost=="move" and plan.npc.state.swift and has(plan.npc,"rapid grappler")
                and m.kind=="Damage" then
                local again=copy(m)
                again.cost="swift"
                local combined=copy(item)
                combined.special=copy(m)
                combined.special.follow=again
                local success=MCMStats.compare(plan.cache,plan.npc,a.attack,t,a.scenarios,feat)
                local once=MCMStats.withDamage(plan.cache,plan.npc,a.attack,t,success,feat)
                once=MCMStats.constrict(plan.cache,plan.npc,t,once)
                local twice=MCMStats.withDamage(plan.cache,plan.npc,a.attack,t,once,feat)
                twice=MCMStats.constrict(plan.cache,plan.npc,t,twice)
                local follow=MCMStats.mix(once,twice,again.chance)
                combined.special.onSuccess=follow.expected
                combined.outcome=MCMStats.mix(success,follow,m.chance)
                items[#items+1]=combined
            end
        end
    end
    return items
end
