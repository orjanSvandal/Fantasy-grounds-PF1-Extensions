-- One owner. Every asynchronous continuation captures that owner and is consumed once.
local live,serial,queue,draining=nil,0,{},false
local skipped={}
local holding=false
-- Host preflight snapshot. A detached picker or parked continuation can
-- be discarded without resuming it. A suspended Geo job is still active.
function running() return live~=nil end
function rewindStatus()
    if MCMManual.busy() then return false,"Manual attack pending" end
    if not Session.IsHost then return false,"host only" end
    local e=live
    if MCMModifiers.busy() then return false,"native roll pending" end
    if not e then return true end
    if e.movement or e.cancelCheck or e.leases or e.effectReady then return false,e.stage end
    if holding and (e.stage=="GM selection" or e.stage=="Paused" and e.resume) then return true end
    return false,e.stage
end

function resetSkips() skipped={} end

local function active(e)
    local node=CombatManager.getActiveCT()
    return live==e and node and DB.getPath(node)==e.actor and MCMActor.hostile(node) and (e.preflight or MCMActor.canAct(node))
end

local function stage(e,value)
    e.stage,e.elapsed=value,0
    MCMTurn.log(e,value)
    if holding and value=="Paused" and rewindStatus() then MCMUI.closeExecution()
    elseif e.auto or e.action then MCMUI.status(e) end
end

local function release(e,why)
    live=nil
    if e.effectReady then
        GameManager.removeEventFunction("onEffectDelayedUpdateComplete",e.effectReady)
        e.effectReady=nil
    end
    if e.cancelCheck then pcall(e.cancelCheck) end
    if e.movement then pcall(PF1MapGeometry.cancelMovement,e.movement,why or "Stopped") end
    MCMAcrobatics.release(e)
    pcall(MCMUI.closeExecution)
end

local interruptions={
    ["Grapple ended"]="the grapple has ended",
    ["Grapple changed"]="the grapple has changed",
    ["Rake no longer available"]="the opening grapple has changed",
    ["Cannot stand"]="the minion can no longer stand",
    ["Maneuver no longer available"]="the maneuver is no longer available",
    ["Unexpected attack position"]="the minion changed position",
    ["Movement no longer legal"]="movement is no longer legal",
    ["Destination missed"]="the planned destination was not reached",
    ["Speed changed"]="the minion's speed changed",
    ["Condition already active"]="the target already has this condition",
    ["Knocked prone"]="the minion was knocked prone",
    ["Prone is still active"]="the minion is still prone",
    ["Moved during stand declaration"]="the minion changed position",
    ["Mover unavailable"]="the minion is incapacitated",
    ["NPC unavailable or unable to act"]="the minion is incapacitated",
    ["NPC no longer active or able to act"]="the minion is incapacitated or no longer active",
    ["Remaining action restricted"]="the remaining action is no longer legal",
    ["Attack position no longer legal"]="the attack position is no longer legal",
    ["Stale plan"]="the combat state changed",
    ["Reaction cancelled"]="the reaction was cancelled",
    ["Movement restricted"]="the minion can no longer move",
    ["Movement allowance changed"]="movement allowance changed",
    ["Route changed during Acrobatics"]="the route changed during Acrobatics",
    ["Invalid path"]="the planned route is no longer valid",
    ["Actor, geometry or target changed"]="the planned route is no longer valid",
}
local function interruption(key)
    if interruptions[key] then return interruptions[key] end
    for _,name in ipairs({"Target unavailable","Target removed","Target removed or ineligible","Maneuver target lost","Invalid target","Target changed"}) do
        if key==name then return "the target is no longer available" end
    end
end

function cancel(reason,failed)
    local e=live
    if not e then return end
    local previous=e.stage
    release(e,reason)
    e.stage=failed and "Failed" or "Cancelled"
    MCMTurn.log(e,e.stage,reason)
    if failed then
        local raw=tostring(reason)
        local message=interruption(raw:match(":%d+: (.+)$") or raw)
        if message then
            local kind=previous:find("Movement") and "Movement" or "Action"
            MCMTurn.tell(kind.." interrupted: "..message..". Manual control.")
        else MCMTurn.tell(previous.." - "..raw..". Manual control.") end
    end
end

function removed(id)
    MCMUtility.forget(id)
    local e=live
    if not e or not e.action then return end
    if e.action.target==id then return cancel("Target removed",true) end
    for _,check in ipairs(e.action.checks or {}) do
        if check.id==id then return cancel("Reactor removed",true) end
    end
end

local function guard(e,fn)
    if live~=e then return end
    local ok,err=pcall(fn)
    if not ok and live==e then cancel(err,true) end
end

-- A timer only schedules work. It never acknowledges a roll or a step.
local function later(seconds,fn)
    if not Timer or not Timer.start then return false end
    local armed,inline=false,false
    local ok,value=pcall(Timer.start,seconds,function()
        if not armed then inline=true; return end
        armed=false
        fn()
    end)
    armed=ok and value~=false and not inline
    return armed
end

local function enqueue(e,fn)
    queue[#queue+1]={e,fn}
    if draining then return end
    draining=true
    local count=0
    while #queue>0 do
        local job=table.remove(queue,1)
        count=count+1
        if count>512 then cancel("Synchronous turn limit",true); queue={}; break end
        guard(job[1],job[2])
    end
    draining=false
end

local function deferred(e,fn)
    local function run() enqueue(e,fn) end
    if not later(.01,run) then run() end
end

local function waiting()
    if PF1AutoDamage and PF1AutoDamage.awaitingChoice and PF1AutoDamage.awaitingChoice() then return true end
    for _,event in pairs(PF1TR.api.pending()) do
        if next(event.prompts or {}) or (event.job and event.job.manual) then return true end
    end
    return false
end

local function watchdog(e)
    if not later(1,function()
        guard(e,function()
            assert(active(e),"NPC no longer active or able to act")
            if e.action and e.action.target then assert(DB.findNode(e.action.target),"Target removed") end
            if e.stage~="Paused" and e.stage~="GM selection" and not waiting() then
                e.elapsed=e.elapsed+1
                assert(e.elapsed<(e.stage=="Movement" and 60 or 120),"Technical timeout")
            end
            watchdog(e)
        end)
    end) then MCMTurn.log(e,"No timer","Use /mcm stop for missing callbacks") end
end

local function boundary(e,fn)
    assert(active(e),"NPC no longer active or able to act")
    if e.pause then
        e.resume=fn
        stage(e,"Paused")
    elseif EffectManager and EffectManager.isDelayedUpdate and EffectManager.isDelayedUpdate() then
        -- Native addEffectByTable queues and returns nil inside a modifier
        -- batch. Wait before dispatch, never retry an ambiguous write.
        assert(GameManager and GameManager.addEventFunction and GameManager.removeEventFunction,"Missing effect completion event")
        stage(e,"Waiting for effects")
        local function ready()
            if live~=e or e.effectReady~=ready or EffectManager.isDelayedUpdate() then return end
            GameManager.removeEventFunction("onEffectDelayedUpdateComplete",ready)
            e.effectReady=nil
            deferred(e,function() boundary(e,fn) end)
        end
        e.effectReady=ready
        GameManager.addEventFunction("onEffectDelayedUpdateComplete",ready)
    elseif next(PF1TR.api.pending()) then
        e.afterReactions=fn
        stage(e,"Waiting for reactions")
    else fn() end
end

function reaction(event,context,_,problem)
    local e=live
    if not e then return end
    if event=="completed" and problem then return cancel("Reaction failed - "..tostring(problem),true) end
    if event~="finished" then return end
    guard(e,function()
        assert(not context.abort and not context.cancelled,"Reaction cancelled")
        MCMTurn.log(e,"Reaction complete",context.id)
        local fn=e.afterReactions
        if fn and not next(PF1TR.api.pending()) then
            e.afterReactions=nil
            deferred(e,function() boundary(e,fn) end)
        end
    end)
end

function control(command)
    local e=live
    if not e or not Session.IsHost then return end
    guard(e,function()
        if command=="abort" then cancel("GM abort")
        elseif command=="pause" and not e.pause then
            e.pause=true
            MCMTurn.log(e,"Pause requested")
            MCMUI.status(e)
            if e.afterReactions then
                local fn=e.afterReactions
                e.afterReactions=nil
                boundary(e,fn)
            end
        elseif command=="resume" and e.resume and not holding then
            local fn=e.resume
            e.pause,e.resume=nil,nil
            MCMTurn.log(e,"Resume")
            boundary(e,fn)
        end
    end)
end

function holdForRewind()
    if holding then return end
    holding=true
    local e=live
    if not e then return end
    if e.stage~="GM selection" then control("pause") end
    if rewindStatus() then MCMUI.closeExecution() end
end

function endRewindHold()
    holding=false
    local e=live
    if not e then return end
    guard(e,function()
        if not active(e) then return cancel("Rewind changed actor") end
        if e.stage=="GM selection" then MCMUI.select(e)
        else MCMUI.status(e) end
    end)
end

local function fresh(e)
    local npc=MCMActor.read(e.actor)
    assert(not npc.missingVerdict,"Auto Damage 1.8.11 required for hit-dependent abilities")
    assert(npc.map==e.npc.map and npc.token==e.npc.token and npc.size==e.npc.size,"Actor or map changed")
    assert(PF1MapGeometry.freshness(npc.map)=="valid","Geometry unavailable")
    return npc
end

local function advance(e)
    release(e)
    MCMTurn.log(e,"Advance turn")
    local ok,why=pcall(CombatManager.nextActor)
    if not ok then MCMTurn.tell("Turn advancement failed - "..tostring(why)) end
end

local function finish(e)
    stage(e,"Completion")
    deferred(e,function()
        boundary(e,function()
            fresh(e)
            assert(not e.action.target or DB.findNode(e.action.target),"Target removed")
            MCMUtility.remember(e.action,e.succeeded)
            advance(e)
        end)
    end)
end

-- A departure has its own Geo/TRM event. A stand or maneuver has no
-- departure. Publish the exact PF1 opportunity for registered responders.
local function provoke(e,phase,source,target,fn,risks)
    local api=PF1TR.api
    if not api.publish or not api.has or not api.has("mcm_provoke",phase) then return fn() end
    local request={event="mcm_provoke",phase=phase,source=source,target=target,map=e.npc.map,
        metadata={kind=e.action.special and e.action.special.kind,execution=e.id}}
    if risks then
        request.candidates=MCMDanger.registrations(request,risks)
        if not next(request.candidates) then return fn() end
    end
    stage(e,"Waiting for reactions")
    local done=false
    local id,why=api.publish(request,function(event)
        if done or live~=e then return end
        done=true
        deferred(e,function()
            assert(not event.cancelled and not event.abort,"Opportunity interrupted")
            boundary(e,fn)
        end)
    end)
    assert(id,why)
end

local attack,afterEscape
local function maneuver(e,n,index,m,continueHit)
    local a=e.action
    local t
    if m.pair then t=MCMActor.target(a.target,n)
    else
        local ignored
        ignored,t=MCMPlan.recheck(n,a,m.afterHit and m.slot or nil)
    end
    assert(not MCMSpecial.redundant(m,t),"Condition already active")
    if m.provokes and not e.provoked and t.state.react and MCMDanger.available(t.id)
        and MCMDanger.threats({},n,n)[t.id] then
        e.provoked=true
        return provoke(e,"maneuver",n.id,a.target,function() attack(e,index) end)
    end
    -- The resolved hit already paid for its rider, even on the last
    -- committed Full Attack slot. Never reopen the ordinary action ledger.
    assert(m.afterHit or m.kind=="Escape" and n.state.conditions.Pinned or MCMEconomy.cost(MCMEconomy.state(n,e.spent),m.cost) or
        m.cost=="replace" and e.spent.full,"Maneuver no longer available")
    if m.cost=="replace" then MCMEconomy.spend(e.spent,a.attack.full and "full" or "standard")
    else MCMEconomy.spend(e.spent,m.cost) end
    if not m.afterHit then e.specialDone=true end
    stage(e,m.kind)
    local done=false
    MCMResolve.dispatch(e,n,t,m,function(result)
        if done or live~=e then return end
        done,e.cancelCheck=true,nil
        deferred(e,function()
            assert(result.status=="resolved" and type(result.success)=="boolean",result.message or result.status)
            boundary(e,function()
                local now=fresh(e)
                assert(MCMActor.opponent(t.id,now.map),"Maneuver target lost")
                local target=MCMActor.target(t.id,now)
                stage(e,"Resolving "..m.kind)
                local applied=false
                MCMResolve.apply(e,now,target,m,result,function(receipt)
                    if applied or live~=e then return end
                    applied,e.cancelCheck=true,nil
                    deferred(e,function()
                        assert(receipt.status=="resolved",receipt.message or "Missing result")
                        e.succeeded=result.success
                        boundary(e,function()
                            if not MCMActor.opponent(t.id,now.map) then return finish(e) end
                            if result.success and m.kind=="Swallow Whole" then
                                local owner=fresh(e)
                                MCMResolve.swallow(owner,MCMActor.target(t.id,owner))
                            end
                            if result.success and m.follow then
                                local current=fresh(e)
                                if MCMEconomy.state(current,e.spent).swift and MCMResolve.held(current,MCMActor.target(t.id)) then
                                    return maneuver(e,current,index,m.follow)
                                end
                            end
                            local function advance()
                                if continueHit then return continueHit() end
                                if result.success and m.kind=="Escape" then return afterEscape(e) end
                                if m.alone then return finish(e) end
                                attack(e,index)
                            end
                            if result.success and m.greaterTrip then return provoke(e,"greaterTrip",t.id,n.id,advance) end
                            advance()
                        end)
                    end)
                end,function(nextDamage)
                    if live~=e then return end
                    deferred(e,function()
                        boundary(e,function()
                            stage(e,"Constrict")
                            nextDamage()
                        end)
                    end)
                end)
            end)
        end)
    end)
end

attack=function(e,index)
    local a=e.action
    if a.kind=="breath" then
        local npc=fresh(e)
        assert(not e.castStarted and npc.x==a.destination.x and npc.y==a.destination.y
            and MCMEconomy.state(npc,e.spent).standard,"Ability interrupted")
        e.castStarted=true
        MCMEconomy.spend(e.spent,"standard")
        stage(e,"Waiting for breath saves and damage")
        local done=false
        local id,why=MCMActive.cast(npc,a,function(_,problem)
            if live~=e or done then return end
            done=true
            deferred(e,function()
                assert(not problem,problem)
                finish(e)
            end)
        end)
        assert(id,why)
        return
    end
    if not a.attack or index>#a.attack.steps then
        if e.afterRake then
            local resume=e.afterRake
            e.afterRake=nil
            return resume()
        end
        return finish(e)
    end
    local npc=fresh(e)
    assert(not e.stood or not npc.state.prone,"Knocked prone")
    assert(npc.x==a.destination.x and npc.y==a.destination.y,"Unexpected attack position")
    local targetNode=DB.findNode(a.target)
    if (e.spent.standard or a.attack.freeRake) and targetNode and ActorHealthManager.isDyingOrDead(targetNode) then
        -- We reached this boundary only after the previous component and
        -- its reactions completed. Do not retarget the remaining full attack.
        MCMTurn.log(e,"Resolved target defeat",a.target)
        return finish(e)
    end
    assert(MCMActor.opponent(a.target,npc.map),"Target removed or ineligible")
    if a.movement=="charge" then
        -- Grab can restrict movement after a completed Pounce approach.
        local landed=a.pounce and e.spent.slot and npc.state.bound
        assert(e.charge and e.spent.charging and (npc.state.charge or landed) and (not a.pounce or npc.abilities.pounce)
            and npc.state.chargeBudget>=a.cost,"Charge interrupted")
    end
    if a.attack.haste and not e.spent.haste then
        if MCMPlan.routine(npc,a).haste~=a.attack.haste then e.spent.haste=true end
    end
    if index==a.attack.haste and e.spent.haste then return finish(e) end
    local paid=a.special and a.special.cost=="replace" and a.special.slot
    if e.spent.full and npc.state.bound and not MCMEconomy.usableBound(a.attack,index) then
        return attack(e,index+1)
    end
    if a.attack.freeRake then
        local t=MCMActor.target(a.target,npc)
        if npc.state.conditions.Pinned or npc.state.blocked or not (MCMResolve.held(npc,t) or MCMResolve.controller(t,npc)) then return finish(e) end
    elseif not MCMEconomy.remaining(npc,e.spent,a.attack,index,paid) then
        MCMTurn.log(e,"Remaining action restricted",index)
        if not e.spent.standard and not e.replanned and not e.specialDone and not a.path and not e.provoked and not e.rangedIndex and npc.state.standard then
            e.replanned=true
            npc.state=MCMEconomy.state(npc,e.spent)
            local plan=MCMPlan.generate(npc,e,e.plan.template)
            local nextAction=MCMUtility.select(plan)
            if nextAction and nextAction.target==a.target and nextAction.attack and not nextAction.path and not nextAction.stand then
                e.plan,e.action,e.specialDone=plan,nextAction,false
                return attack(e,1)
            end
        end
        return finish(e)
    end
    if a.special and not e.specialDone then return maneuver(e,npc,index,a.special) end
    if a.special and a.special.cost=="replace" and a.special.slot==index then return attack(e,index+1) end
    local p=a.attack.profiles[index]
    if p.type=="ranged" and e.rangedIndex~=index then
        e.rangedIndex=index
        MCMPlan.recheck(npc,a,index)
        local risks=MCMDanger.ranged({},npc,p,npc)
        if next(risks) then
            return provoke(e,"ranged",npc.id,a.target,function() attack(e,index) end,risks)
        end
    end
    if not a.attack.freeRake then
        MCMEconomy.spend(e.spent,a.attack.full and "full" or "standard")
        assert(not e.spent.slot or index>e.spent.slot,"Attack slot already committed")
        e.spent.slot=index
    end
    if a.attack.haste==index then e.spent.haste=true end
    local ref,step=MCMPlan.dispatchStep(npc,a,index)
    stage(e,"Attack "..index.."/"..#ref.steps)
    MCMTurn.log(e,"Native dispatch",step.label)
    local done=false
    assert(not (a.feat and a.feat.vital and (a.special or a.movement=="charge")),"Invalid Attack action")
    if ref.web or a.feat and a.feat.stun then MCMActive.declare(npc,MCMActor.target(a.target,npc),ref,index,a.feat) end
    local pending=MCMAbilities.prepare(npc,a.target,ref,index,a.feat)
    local function completed(id,problem,verdict)
        if done or live~=e then return end
        done=true
        deferred(e,function()
            assert(not problem,problem)
            assert(MCMAbilities.record(pending,id,verdict),"NPC attack outcome unavailable")
            local target=DB.findNode(a.target) and MCMActor.target(a.target)
            if target and target.hp and e.startHP and target.hp<e.startHP then e.succeeded=true end
            MCMTurn.log(e,"Auto Damage complete",id)
            boundary(e,function()
                if pending and verdict.hit and (step.trip or step.grab) and MCMActor.opponent(a.target,npc.map) then
                    return MCMSpecial.followHits(a,index,function() return fresh(e) end,
                        function(now,target,m,resume) maneuver(e,now,index+1,m,resume) end,
                        function() attack(e,index+1) end)
                end
                attack(e,index+1)
            end)
        end)
    end
    local id,why=MCMModifiers.call(npc.native,"attack",PF1AutoDamage.executeNPCStep,npc.native,ActorManager.resolveActor(a.target),
        step,ref.full,completed)
    assert(id,why)
    if not done and live==e then stage(e,"Waiting for attack and damage") end
end

local function validate(e,opt)
    local v,why=PF1MapGeometry.validatePath(e.actor,e.action.path,opt)
    if not v or not v.valid or v.freshness~="valid" then
        MCMTurn.log(e,"Path validation",why or v and v.reason)
        error("Invalid path")
    end
end

local function move(e,npc)
    local a=e.action
    stage(e,"Movement validation")
    if a.attack then MCMPlan.recheck(npc,a) end
    local st=MCMEconomy.state(npc,e.spent)
    assert(MCMEconomy.legal(st,a),"Movement restricted")
    local budget=st.remaining
    if a.movement=="step" then
        assert(budget>5 and a.attack and a.cost==5,"Invalid five-foot step")
        budget=5
    elseif a.movement=="charge" then
        assert(not a.pounce or npc.abilities.pounce,"Pounce unavailable")
        assert(PF1MapGeometry.measure(npc.map,npc.id,a.target,"sight"),"Charge sight changed")
        budget=st.chargeBudget
    elseif a.movement=="double" then budget=budget*2 end
    assert(not a.attack or not a.attack.full or a.movement=="step" or a.pounce,"Invalid full attack movement")
    assert(a.movement~="double" or not a.attack,"No attack after double movement")
    local opt={}
    for key,value in pairs(a.options) do opt[key]=value end
    assert(opt.budget<=budget and opt.type==a.movement and a.cost<=opt.budget,"Movement allowance changed")
    opt.map=npc.map
    opt.context={execution=e.id,stateSource=e.actor,parentAction=opt.execution}
    -- Conditional is a search partition, never permission to bypass an
    -- opportunity. Validate it first, even when no check could be offered.
    if opt.conditional or a.checks then
        validate(e,opt)
        opt.conditional,opt.safe=nil,false
    end
    if a.checks then
        -- Validate against the original snapshot before changing any leases.
        -- Now request the identical route under the new epoch. Failed checks
        -- must allow real leave reactions through the normal movement channel.
        assert(not npc.restricted and npc.speed==e.npc.speed,"Acrobatics no longer legal")
        stage(e,"Threat suppression")
        MCMAcrobatics.suppress(e)
        opt.snapshot=nil
    end
    opt.allowed=function(_,event)
        if live~=e then return false,"Execution cancelled" end
        local current=MCMActor.movementState(npc,e.spent)
        if not current then return false,"Mover unavailable" end
        if current.prone then return false,"Knocked prone" end
        if not MCMActor.opponent(a.target,npc.map) then return false,"Target unavailable" end
        local allowance=a.movement=="charge" and current.chargeBudget or current.remaining*(a.movement=="double" and 2 or 1)
        return active(e) and MCMEconomy.legal(current,a) and a.cost<=allowance
            and event.freshness=="valid"
            and (not a.checks or (event.terrain==1 and event.terrainStatus~="unavailable")),
            "Actor, geometry or target changed"
    end
    opt.before=function(event,resume)
        e.elapsed=0
        if e.pause or next(PF1TR.api.pending()) then
            boundary(e,function()
                local current=fresh(e)
                assert(current.speed==npc.speed,"Speed changed")
                if a.attack then MCMPlan.recheck(current,a) end
                local status=assert(PF1MapGeometry.getMovementStatus(event.movementID))
                local remaining={}
                for key,value in pairs(opt) do remaining[key]=value end
                remaining.start,remaining.budget,remaining.snapshot=event.index,status.remaining,nil
                validate(e,remaining)
                stage(e,"Movement")
                assert(resume(true),"Movement continuation expired")
            end)
            return "suspend"
        end
    end
    validate(e,opt)
    if a.movement=="charge" then
        assert(not e.charge,"Cannot apply Charge penalty")
        MCMAbilities.beginCharge(npc)
        e.charge=true
    end
    stage(e,"Movement")
    local anchors={}
    for _,p in ipairs(a.path) do anchors[#anchors+1]=p.x..","..p.y end
    if a.checks then MCMTurn.acro(e,"Executing locked path",table.concat(anchors," "))
    else MCMTurn.log(e,"Path",table.concat(anchors," ")) end
    local done=false
    local id,why=PF1MapGeometry.executeMovement(e.actor,a.path,opt,function(result)
        if done or live~=e then return end
        done,e.movement=true,nil
        MCMAcrobatics.release(e)
        deferred(e,function()
            if result.status=="interrupted" then
                MCMTurn.log(e,"Geo interruption",result.reason)
                error(interruption(result.reason) and result.reason or "Invalid path")
            end
            assert(result.status=="completed",result.reason or result.status)
            MCMEconomy.spend(e.spent,a.movement,a.cost)
            MCMTurn.log(e,"Movement complete",result.cost)
            boundary(e,function()
                local now=fresh(e)
                assert(now.x==a.destination.x and now.y==a.destination.y,"Destination missed")
                assert(MCMActor.opponent(a.target,now.map),"Target unavailable")
                attack(e,1)
            end)
        end)
    end)
    assert(id,why)
    if not done then
        if live==e then e.movement=id else PF1MapGeometry.cancelMovement(id,"Execution cancelled") end
    end
end

local function checks(e,index)
    local a=e.action
    local n=fresh(e)
    assert(MCMActor.opponent(a.target,n.map),"Target changed")
    assert(PF1MapGeometry.isCurrent(a.snapshot),"Route changed during Acrobatics")
    assert(not n.restricted and n.speed==e.npc.speed,"Movement no longer legal")
    if a.attack then MCMPlan.recheck(n,a) end
    validate(e,a.options)
    local check=a.checks[index]
    if not check then return move(e,n) end
    stage(e,"Acrobatics "..index.."/"..#a.checks)
    local done=false
    local function resolved(result)
        if done or live~=e then return end
        done,e.cancelCheck=true,nil
        deferred(e,function()
            MCMTurn.acro(e,"Result "..check.id,tostring(result.status).." dc="..tostring(result.dc).." success="..tostring(result.success).." "..tostring(result.message or ""))
            assert(result.status~="cancelled","Acrobatics cancelled")
            assert(result.status=="resolved" and type(result.success)=="boolean",result.message or "Acrobatics error")
            check.success=result.success
            boundary(e,function() checks(e,index+1) end)
        end)
    end
    MCMTurn.acro(e,"Skill Checks request",check.id..(check.fast and " full" or " half").." planned DC="..tostring(check.dc).." Acrobatics vs CMD modifier=0 defenseModifier="..check.adjust.." opposed=false")
    local stop,why=MCMAcrobatics.dispatch(n,check,resolved)
    if not done then
        assert(type(stop)=="function",why or "Skill provider unavailable")
        if live==e then e.cancelCheck=stop else stop() end
    end
end

local function execute(e,a)
    e.action=a
    if e.remainingMove then
        assert(a.kind=="end" or not a.attack and not a.special and (a.stand or a.movement=="normal"),"Move only")
    else e.spent={} end
    stage(e,"Action selected")
    if a.checks then MCMTurn.acro(e,"Locked route",a.options.execution.." cost="..a.cost.." checks="..#a.checks) end
    if MCMTurn.debugEnabled() then MCMTurn.log(e,"Selected",MCMUI.describe(a).." / "..MCMUI.detail(a)) end
    boundary(e,function()
        local npc=fresh(e)
        if a.kind=="end" then return finish(e) end
        assert(MCMPlan.current(e.plan,npc),"Stale plan")
        if a.kind~="stand" then
            assert(MCMActor.opponent(a.target,npc.map),"Invalid target")
            e.startHP=e.plan.byID[a.target].hp
        end
        if a.opening then
            assert(MCMAbilities.rakeReady(npc,MCMActor.target(a.target,npc),true),"Rake no longer available")
            e.action=a.opening
            e.afterRake=function()
                e.action=a
                a.activated=a.opening.activated
                local now=fresh(e)
                if not MCMActor.opponent(a.target,now.map) or now.state.blocked or now.state.conditions.Pinned then return finish(e) end
                assert(now.x==npc.x and now.y==npc.y,"Unexpected attack position")
                if a.special and a.special.pair then return maneuver(e,now,1,a.special) end
                if not MCMEconomy.legal(MCMEconomy.state(now,e.spent),a) then return finish(e) end
                MCMResolve.start(now,a)
                return attack(e,1)
            end
            return attack(e,1)
        end
        if a.special and a.special.pair then return maneuver(e,npc,1,a.special) end
        if a.kind=="Release" then
            assert(MCMResolve.held(npc,MCMActor.target(a.target,npc)),"Grapple ended")
            MCMResolve.release(npc)
            return finish(e)
        end
        if a.rage then MCMModes.activate(DB.findNode(npc.id)) end
        MCMResolve.start(npc,a)
        local function proceed()
            if a.checks then checks(e,1)
            elseif a.path then move(e,fresh(e)) else attack(e,1) end
        end
        if a.stand then
            assert(npc.state.stand,"Cannot stand")
            -- TRM owns the declared stand opportunity while Prone is live.
            -- Condition observers receive the subsequent native change.
            local prone=MCMResolve.proneRecords(npc)
            provoke(e,"stand",npc.id,nil,function()
                stage(e,"Stand up")
                local current=fresh(e)
                assert(current.x==npc.x and current.y==npc.y,"Moved during stand declaration")
                assert(not current.state.prone or MCMResolve.proneRecords(current)==prone,"Knocked prone")
                MCMResolve.stand(current)
                e.stood=true
                MCMEconomy.spend(e.spent,"move")
                a.stand=nil
                deferred(e,function()
                    boundary(e,function()
                        local now=fresh(e)
                        local state=MCMEconomy.state(now,e.spent)
                        assert(not state.prone,"Knocked prone")
                        if not a.attack then return finish(e) end
                        assert(MCMActor.opponent(a.target,now.map),"Target unavailable")
                        assert(now.x==npc.x and now.y==npc.y,"Moved during stand declaration")
                        assert(MCMEconomy.legal(state,a),"Remaining action restricted")
                        MCMPlan.recheck(now,a)
                        -- Removing Prone can invalidate Geo's search epoch.
                        -- Keep the exact step, validate against the live map.
                        if a.path then
                            local options={}
                            for k,v in pairs(a.options) do options[k]=v end
                            options.snapshot=nil
                            a.options=options
                        end
                        proceed()
                    end)
                end)
            end)
        else proceed() end
    end)
end

local function planningActor(e,n)
    if e.remainingMove then n.state=MCMEconomy.state(n,e.spent) end
    return n
end

afterEscape=function(e)
    local n=fresh(e)
    if n.state.bound or not MCMEconomy.state(n,e.spent).move then return finish(e) end
    e.remainingMove=true
    stage(e,"Planning")
    e.npc=planningActor(e,n)
    e.plan=MCMPlan.generate(n,e,e.plan.template)
    local nextAction=e.plan.actions[1]
    if not nextAction or nextAction.kind=="end" then return finish(e) end
    if e.auto then return execute(e,nextAction) end
    e.action=nil
    MCMUI.closeExecution()
    stage(e,"GM selection")
    MCMUI.select(e)
end

function choose(id,index)
    local e=live
    if holding or not e or e.id~=id or e.stage~="GM selection" or not Session.IsHost then return end
    guard(e,function()
        if not index then return cancel("Manual control") end
        execute(e,assert(e.plan.actions[index],"Invalid selection"))
    end)
end

function update(id,template,more)
    local e=live
    if holding or not e or e.id~=id or e.stage~="GM selection" or not Session.IsHost then return end
    guard(e,function()
        local n=planningActor(e,fresh(e))
        local old=#e.plan.groups
        if more and MCMPlan.current(e.plan,n) then
            MCMPlan.more(e.plan)
        else
            e.npc=n
            e.plan=MCMPlan.generate(n,e,template or e.plan.template)
            old=0
        end
        MCMUI.refresh(old)
    end)
end

function navigate(id,command)
    local e=live
    if holding or not Session.IsHost or not e or e.id~=id or e.stage~="GM selection" then return end
    guard(e,function()
        local node=CombatManager.getActiveCT()
        if not node or DB.getPath(node)~=e.actor then return cancel("Turn changed") end
        if command=="back" and e.remainingMove then return cancel("Manual remaining movement") end
        if command=="back" then
            cancel("Back")
            MCMUI.configure(node,false,true,e.plan.template)
        elseif command=="reset" then
            local n=planningActor(e,MCMActor.read(e.actor))
            e.npc=n
            e.plan=MCMPlan.generate(n,e,e.plan.template)
            MCMUI.refresh(0)
        end
    end)
end

function start(actor,auto,template)
    if holding or live or not Session.IsHost or MCMManual.busy() then return end
    MCMManual.discard()
    serial=serial+1
    local e={id=serial,actor=actor,auto=auto,preflight=true,stage="Planning",elapsed=0}
    live=e
    guard(e,function()
        if MCMTurn.traceAcro() then
            local ok,why=MCMAcrobatics.available()
            if not ok then MCMTurn.acro(e,"Unavailable",why) end
        end
        assert(PF1TR and PF1TR.version==1 and PF1TR.api and PF1TR.api.pending and PF1TR.api.subscribe,
            "Check Trigger & Reaction API")
        assert(not MCMModifiers.busy(),"Previous native action still pending")
        PF1TR.api.subscribe("mcm",function(...) if live==e then reaction(...) end end)
        if auto then MCMUI.status(e) end
        watchdog(e)
        deferred(e,function()
            boundary(e,function()
                local reason=MCMActor.incapacitated(CombatManager.getActiveCT())
                if reason then
                    MCMTurn.log(e,"Skip",reason)
                    if skipped[actor] then return cancel("No actionable combatant in cycle") end
                    skipped[actor]=true
                    return advance(e)
                end
                resetSkips()
                e.preflight=nil
                assert(PF1MapGeometry and PF1MapGeometry.version==1 and PF1MapGeometry.executeMovement
                    and PF1MapGeometry.rangedWeapon and PF1MapGeometry.rangedAttack
                    and PF1MapGeometry.attackEligibility and PF1MapGeometry.tacticalSearch and PF1MapGeometry.continueTactical and PF1MapGeometry.hypothetical and PF1MapGeometry.isCurrent
                    and PF1MapGeometry.validatePath and PF1MapGeometry.cancelMovement and PF1MapGeometry.getMovementStatus
                    and PF1AutoDamageRecords and PF1AutoDamageRecords.npcChoices
                    and PF1AutoDamage and PF1AutoDamage.executeNPCStep and PF1AutoDamage.awaitingChoice and PF1AutoDamage.npcReady and PF1AutoDamage.npcReady(),
                    "Check Geometry, Trigger & Reaction and Auto Damage versions and settings")
                assert(MCMModifiers.ready(),"Native modifier isolation unavailable")
                local d=PF1AutoDamageData
                assert(d and d.getRollContext and d.onContextClosed and d.actorId and d.isActive,
                    "Enable Auto Damage 1.8.4 or newer for isolated NPC rolls")
                local api=PF1AutoDamageMechanics
                assert(api and api.version==1 and api.snapshot and api.evaluate and api.evaluateRoutine,
                    "Auto Damage mechanics v1 required. Enable Auto Damage 1.8.4 or newer.")
                stage(e,"Planning")
                e.npc=MCMActor.read(actor)
                assert(not e.npc.missingVerdict,"Auto Damage 1.8.11 required for hit-dependent abilities")
                local n=e.npc
                MCMTurn.log(e,"NPC",table.concat({n.name,n.source,n.map,n.x,n.y,n.size,n.health,
                    tostring(n.speed),tostring(n.reach),#n.entries,tostring(n.caster)},"/"))
                local startTime=os.clock()
                e.plan=MCMPlan.generate(n,e,template)
                MCMTurn.log(e,"Planning ms",math.floor((os.clock()-startTime)*1000))
                if MCMTurn.debugEnabled() then
                    for _,a in ipairs(e.plan.actions) do MCMTurn.log(e,"Available",MCMUI.describe(a).." / "..MCMUI.detail(a)) end
                end
                if auto then execute(e,assert(MCMUtility.select(e.plan),e.plan.reason or "No supported action"))
                else
                    stage(e,"GM selection")
                    MCMUI.select(e)
                end
            end)
        end)
    end)
end
