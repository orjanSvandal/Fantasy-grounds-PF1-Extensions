-- Detached ability estimates. No rolls or effect/resource writes in planning.
local function chance(target,save,dc)
    if not save then return 1 end
    target.mcmSaves=target.mcmSaves or {}
    local cached=target.mcmSaves[save]
    if cached then return math.min(.95,math.max(.05,(dc-cached-1)/20)) end
    local sheet=ActorManager.getCreatureNode(target.native)
    if not sheet then return end
    local field=ActorManager.isPC(target.native) and "saves."..save..".total" or save.."save"
    local bonus=tonumber(DB.getValue(sheet,field,""))
    target.mcmSaves[save]=bonus
    if bonus then return math.min(.95,math.max(.05,(dc-bonus-1)/20)) end
end
function ready(n,a)
    if not a.price then return true end
    local rm=PF1ResourceManager
    if not rm or not rm.getAvailability then return false end
    local v=rm.getAvailability(a.price.owner,a.price.id,{actor=n.id})
    if not v.ok then return false,v.reason end
    return v.ready,v.remaining and ("Recharge "..v.remaining.." rounds") or ("Uses "..tostring(v.available))
end
function canWeb(n,t)
    local a=n.generated and n.generated.web
    return a and a.price and t.sizeCategory and n.sizeCategory and t.sizeCategory<=n.sizeCategory+1
        and not MCMEconomy.condition(t,"Entangled") and ready(n,a)
end
function stunSlot(r)
    for i,p in ipairs(r.profiles) do
        local step=r.steps[i]
        if p.name=="unarmed strike" and p.type~="ranged" and step and not step.grant then return i end
    end
end
function canStun(n,r,slot)
    local a=n.generated and n.generated.stunning
    if not a then return false end
    local first=stunSlot(r)
    return a.link and a.price and PF1AutoDamageLinks and PF1AutoDamageLinks.consequenceVersion
        and PF1ResourceManager and PF1ResourceManager.resolveImmediate and first and (not slot or slot==first)
        and DB.getValue(DB.findNode(n.id),"mcm.stunRound",-1)~=DB.getValue("combattracker.round",0)
        and ready(n,a)
end
function eligible(t,n,cache)
    if n and n.native then
        local fx=MCMEffects.snapshot(cache or {},n,t,{type="melee"})
        if fx.noCrit or fx.immune.stun or fx.immune.stunned or fx.immune.stunning or fx.immune.all then return false end
    end
    local typ=(t.creatureType or ""):lower()
    for _,k in ipairs({"undead","construct","ooze","plant","incorporeal"}) do
        if typ:find(k,1,true) then return false end
    end
    return not t.noCrit and not MCMEconomy.condition(t,"Stunned")
end
function pay(n,a)
    local rm=PF1ResourceManager
    local hold=rm.reserveUse({actor=n.id,source=a.path or "mcm:"..a.id,actionId=rm.newActionId(),uses={a.price}})
    assert(hold.reserved and not hold.duplicate,hold.reason or "Resource unavailable")
    local result=rm.commitUse(hold.ticket,"declare")
    if not result.committed or result.duplicate then rm.cancelUse(hold.ticket); error(result.reason or "Payment failed") end
    return hold.ticket
end
function declare(n,t,r,index,choice)
    if r.web then
        assert(index==1 and canWeb(n,t),"Web unavailable")
        pay(n,n.generated.web)
        return
    end
    if not (choice and choice.stun) or index~=(choice.stunSlot or 1) then return end
    assert(canStun(n,r,index) and eligible(t,n),"Stunning Fist no longer eligible")
    local a=n.generated.stunning
    pay(n,a)
    DB.setValue(DB.findNode(n.id),"mcm.stunRound","number",DB.getValue("combattracker.round",0))
    local step=r.steps[index]
    step.riders=step.riders or {}
    step.riders[#step.riders+1]=a.link
end
local function average(amount)
    if tonumber(amount) then return tonumber(amount) end
    local count,sides=amount:match("^(%d+)d(%d+)$")
    return count and tonumber(count)*(tonumber(sides)+1)/2 or 0
end
function utility(plan,t,a)
    local n=plan.npc
    if not n.generated or not a.outcome.components or not (a.attack.riders or a.feat.stun) then return end
    plan.riderCosts=plan.riderCosts or {}
    if a.attack.web or a.feat.stun then
        local def=a.attack.web and n.generated.web or n.generated.stunning
        if not plan.riderCosts[def.id] then
            local _,status=ready(n,def)
            plan.riderCosts[def.id]=status
        end
        a.availability=plan.riderCosts[def.id]
    end
    local total=0
    local function price(item,p)
        if item.kind=="condition" then
            if not MCMEconomy.condition(t,item.name) then total=total+p*plan.base end
        else total=total+p*math.min(plan.base,average(item.amount)) end
    end
    for i,step in ipairs(a.attack.steps) do
        local c=a.outcome.components[i]
        if c then
            if a.feat.stun and i==(a.feat.stunSlot or 1) then
                local stun=n.generated.stunning
                price(stun.link.items[1],c.hit*(chance(t,"fortitude",stun.dc) or 0))
            end
            for _,row in ipairs(step.riders or {}) do
                local p=c.hit
                if row.value=="affliction" then
                    local def=n.generated.poison
                    if not def or not def.link or def.link.key~=row.key then def=n.generated.disease end
                    local profile=def and def.profile
                    if profile then
                        if not plan.cases then
                            local rm=PF1ResourceManager
                            plan.cases=rm and rm.getAfflictions and rm.getAfflictions().cases or {}
                        end
                        local dc=profile.baseDC
                        for _,case in pairs(plan.cases) do
                            if case.target.ct==t.id and case.profile.key==row.key then
                                if profile.kind=="poison" then dc=case.dc or dc else p=0 end
                            end
                        end
                        if row.resource then
                            plan.doses=plan.doses or {}
                            if plan.doses[row.resource]==nil then
                                local v=PF1ResourceManager.getAvailability(n.id,row.resource,{actor=n.id})
                                plan.doses[row.resource]=v.ok and v.ready or false
                            end
                            if not plan.doses[row.resource] then p=0 end
                        end
                        if row.delivery=="injury" then p=math.min(p,1-(c.damage[0] or 0)) end
                        local fx=MCMEffects.snapshot(plan.cache,n,t,a.attack.profiles[i])
                        if p>0 and not fx.immune.all and not fx.immune[profile.kind] then
                            a.delivery=a.delivery or {}
                            local label=profile.kind=="poison" and "Poison" or "Disease"
                            a.delivery[label..(row.delivery=="injury" and " (injury, save)" or " (save)")]=true
                            if not profile.onset then
                                for _,item in ipairs(profile.effects.failure) do price(item,p*(chance(t,profile.save,dc) or 0)) end
                            end
                        end
                    end
                elseif row.value=="instant" then
                    for _,item in ipairs(row.items) do price(item,p*(chance(t,row.save,row.dc) or 0)) end
                end
            end
        end
    end
    if total>0 then a.control=(a.control or 0)+total; a.riderValue=total end
end

local function valid(n,a)
    if not a or not a.path or not PF1SpellTargetRules or not PF1SpellTargetRules.directionalTargets
        or not PF1SpellTargeting or not PF1SpellTargeting.castNative or not PF1AutoDamageCasts or not PF1AutoDamageCasts.executeTracked
        or not n.state.standard or n.state.bound or a.action~="standard" then return false end
    local c=DB.findNode(a.path)
    if not c or not MCMGeneration.unchanged(a) or DB.getValue(c,"savetype","")~=a.save or DB.getValue(c,"savedcmod",0)~=a.dc
        or DB.getValue(c,"pf1at.shape","")~=a.shape or DB.getValue(c,"pf1at.sizeFixed",0)~=a.range
        or a.price and DB.getValue(c,"pf1rmbound",0)~=1 then return false end
    return ready(n,a)
end
local function targets(n,a,pos,id)
    local geo=PF1MapGeometry
    local map=geo.getMap(n.map)
    local origin=geo.getActor(n.id)
    if not map or not map.actors or map.raised then return end
    local aim=map.actors[id]
    if not origin or not aim then return end
    local src={id=n.id,x=pos.x,y=pos.y,size=origin.size}
    for _,actor in pairs(map.actors) do
        if (origin.z or 0)~=(actor.z or 0) or (actor.elevation or 0)~=(origin.elevation or 0) then return end
    end
    local ids=PF1SpellTargetRules.directionalTargets(a.shape,a.range,src,aim,map.actors,map.units or 5)
    local selected,primary={},false
    for _,other in ipairs(ids or {}) do
        -- Never silently drop friendly fire or an ambiguous obstruction.
        if not MCMActor.opponent(other,n.map) then return end
        local cover=geo.cover(n.map,{x=pos.x,y=pos.y,size=origin.size},other,{ranged=true,ignoreSoft=true})
        if not cover or cover.kind~="none" then return end
        selected[#selected+1]=other
        if id==other then primary=true end
    end
    if primary then return selected end
end
function offer(plan,route,admit)
    local n=plan.npc
    local a=n.generated and n.generated.breath
    if not a or plan.owner.remainingMove or plan.template.allowRanged~=1 or n.grappleRake then return end
    if route and (not route.path or route.movement~="step" and (route.movement~="normal" or not n.state.full)) then return end
    if not plan.areas then
        local ok,status=valid(n,a)
        if not ok then plan.abilityNote="Breath Weapon unavailable - "..(status or "review action, dependencies and remaining actions") end
        plan.areas={ok=ok,status=status,seen={},count=0,results={}}
    end
    local cache=plan.areas
    if not cache.ok or cache.count>=32 then return end
    local pos=route and route.destination or n
    for _,t in ipairs(plan.targets) do
        local key=pos.x.."/"..pos.y.."/"..t.id
        if cache.count>=32 then break end
        if not cache.seen[key] then
            cache.seen[key]=true
            cache.count=cache.count+1
            local ids=targets(n,a,pos,t.id)
            if ids then
                local out={expected=0,effective=0,kill=0,partial=true}
                local known=true
                for _,id in ipairs(ids) do
                    local dst=plan.byID[id]
                    local result=cache.results[id]
                    if not result and dst then
                        local p=chance(dst,a.save,a.dc)
                        local fx=MCMEffects.snapshot(plan.cache,n,dst,{type="ranged"})
                        if p then result=MCMStats.area(plan.cache,a,dst,1-p,fx) end
                        cache.results[id]=result
                    end
                    if not result then known=false; break end
                    out.expected=out.expected+result.expected
                    out.effective=out.effective+result.effective
                    if t.id==id then out.kill=result.kill end
                end
                if known and out.expected>0 then
                    local item={actor=n.id,target=t.id,kind="breath",family=a.id,movement="stationary",
                        destination={x=pos.x,y=pos.y},cost=0,rank=3,outcome=out,area=ids,ability=a,availability=cache.status}
                    if route then
                        for _,k in ipairs({"movement","destination","cost","path","snapshot","distance","options","checks","safe",
                            "movementRisk","provocations","partnerExposure","fast","unknownRisk"}) do item[k]=route[k] end
                    end
                    admit(plan,item)
                end
            end
        end
    end
end
function cast(n,item,done)
    local a=n.generated and n.generated.breath
    assert(valid(n,a) and a.path==item.ability.path,"Ability unavailable")
    local ids=targets(n,a,n,item.target)
    assert(ids and table.concat(ids,"/")==table.concat(item.area,"/"),"Area targets changed")
    local chosen={source=n.id,actors={}}
    for i,id in ipairs(ids) do chosen.actors[i]=assert(ActorManager.resolveActor(DB.findNode(id))) end
    return PF1AutoDamageCasts.executeTracked(a.path,ids,function(context)
        MCMModifiers.ownCast(context,n.native)
        local function launch()
            assert(PF1SpellTargeting.castNative(a.path,nil,chosen),"Native cast failed")
        end
        if a.price then
            local result=PF1ResourceManager.dispatchPaid(pay(n,a),a.path,launch)
            assert(result.ok,result.reason)
        else launch() end
        return true
    end,done)
end
