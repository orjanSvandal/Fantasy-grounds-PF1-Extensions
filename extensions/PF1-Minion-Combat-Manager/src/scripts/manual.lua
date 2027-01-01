-- One host entry point for native CT and sheet attack lines. Leave
-- initiative, the target list and the manual modifier stack untouched.
local dragRequest,previousDrop,dropWrapper
local serial=0
local function reaction()
    return (ModifierManager and ModifierManager.getRawKey and ModifierManager.getRawKey("ATT_OPP"))
        or (Input and Input.isShiftPressed and Input.isShiftPressed())
end
local current
function busy() return current and current.running end
function discard()
    dragRequest=nil
    local job=current
    current=nil
    if job and job.cancelCheck then job.cancelCheck() end
    if job and job.window then job.window.close() end
end
function removed(id)
    if current and (current.action.actor==id or current.action.target==id) then discard() end
end
function closed()
    if current and not current.running then current=nil end
end

local function targets(n)
    if ModifierStack and ModifierStack.getTargeting and not ModifierStack.getTargeting() then return end
    local list=TargetingManager.getFullTargets(n.native)
    if list and #list==1 then
        local node=ActorManager.getCTNode(list[1])
        local id=node and DB.getPath(node)
        if id and MCMActor.opponent(id,n.map) then return id end
    end
end

local function protect(job,fn)
    if current~=job then return end
    local ok,why=pcall(fn)
    if not ok then
        discard()
        MCMTurn.tell("NPC attack stopped. "..tostring(why))
    end
end

local function canPounce(n,r)
    return r.full and r.melee and n.abilities.pounce and n.state.charge
        and EffectManager and type(EffectManager.addEffectByTable)=="function"
end

-- Keep the selected native alternative, including its own Haste ordering.
local function pounceRoutine(n,r)
    for _,variant in ipairs(n.rakes or {}) do
        if variant.key==r.key.."/rake" then return variant end
    end
    return r
end

-- The GM adjudicates the approach. Retain actual positional bonuses
-- when available, but a melee reach miss cannot veto a declared charge.
local function manualView(n,r,t,charge)
    local view=MCMPlan.details(n,r,t,n,MCMPlan.partners(n),nil,nil,true) or {}
    for i in ipairs(r.steps) do
        view[i]=view[i] or {denied=t.denied}
        view[i].charge=charge
    end
    return view
end

local function dispatch(job,index)
    local a=job.action
    if index>#a.attack.steps then
        if not job.afterRake then return discard() end
        job.action,job.afterRake=job.afterRake,nil
        job.action.activated=a.activated
        if not MCMActor.opponent(a.target,a.destination.map) then return discard() end
        return dispatch(job,1)
    end
    local n=MCMActor.read(a.actor)
    assert(not MCMTurn.suspended() and DB.findNode(a.actor)==job.node,"Attack source changed")
    local opponent=MCMActor.opponent(a.target,n.map)
    if index>1 and not opponent then return discard() end
    assert(opponent and (job.explicit or targets(n)==a.target),"Target changed")
    if index==1 and not job.reaction then assert(not reaction(),"Reaction or opportunity attack pending") end
    assert(a.pounce or n.x==a.destination.x and n.y==a.destination.y,"Position changed")
    assert(not n.missingVerdict,"NPC verdict API unavailable")
    local r=MCMPlan.routine(n,a)
    if index==a.attack.haste and r.haste~=index then return discard() end
    if index>1 and n.state.bound and not MCMEconomy.usableBound(r,index) then return dispatch(job,index+1) end
    assert(MCMEconomy.weapon(n.state,r,false,index),"Attack restricted")
    local t,scenarios
    if job.pounce then
        t=MCMActor.target(a.target,n)
        -- Recheck only the live slot, including any added Rake claw.
        local slot={key=r.key,full=true,steps={r.steps[index]},profiles={r.profiles[index]}}
        scenarios={[index]=manualView(n,slot,t,a.pounce)[1]}
        if a.pounce then
            if index==1 then
                assert(canPounce(n,r),"Pounce no longer available")
                MCMAbilities.beginCharge(n)
            end
            MCMAbilities.chargeAttack(r.steps[index])
        end
    else
        local ignored
        ignored,t,scenarios=MCMPlan.recheck(n,a,index,true)
    end
    if r.freeRake then
        if not (MCMResolve.held(n,t) or MCMResolve.controller(t,n)) then return discard() end
        if n.exemptRake then r.steps[index].attack.modifier=r.steps[index].attack.modifier+2 end
    end
    local fx=MCMEffects.snapshot({},n,t,r.profiles[index])
    MCMFeats.apply(n,a,r,index,t,scenarios[index],fx)
    MCMActive.declare(n,t,r,index,a.feat)
    local p=MCMAbilities.prepare(n,a.target,r,index,a.feat)
    local done=false
    local function closedStep(id,problem,verdict)
        if done or current~=job then return end
        done=true
        protect(job,function()
            assert(not problem,problem)
            assert(MCMAbilities.record(p,id,verdict),"Unknown attack outcome")
            if p and verdict.hit and (r.steps[index].trip or r.steps[index].grab) and MCMActor.opponent(a.target,n.map) then
                return MCMSpecial.followHits(a,index,function() return MCMActor.read(a.actor) end,
                    function(now,target,m,resume)
                        job.manual,job.npc,job.id=true,now,id
                        MCMResolve.dispatch(job,now,target,m,function(result)
                            protect(job,function()
                                job.cancelCheck=nil
                                assert(result.status=="resolved",m.kind.." unresolved")
                                MCMResolve.apply(job,MCMActor.read(a.actor),MCMActor.target(a.target,now),m,result,
                                    function(receipt)
                                        protect(job,function()
                                            assert(receipt.status=="resolved",receipt.message or "Damage unresolved")
                                            resume()
                                        end)
                                    end,function(nextDamage) protect(job,nextDamage) end)
                            end)
                        end)
                    end,function() dispatch(job,index+1) end)
            end
            dispatch(job,index+1)
        end)
    end
    -- Deliberately outside MCMModifiers.call. The GM owns manual modifiers.
    local id,why=PF1AutoDamage.executeNPCStep(n.native,t.native,r.steps[index],r.full,closedStep)
    assert(id,why)
end

function pick(i)
    local j=current
    if not j or j.running then return end
    if not i then return discard() end
    protect(j,function()
        i=i+(j.offset or 0)
        local v=assert(j.list[i])
        if j.pounce and j.window.pounce.getValue()==1 then
            j.action.attack,j.action.pounce=j.pounce,true
        end
        if v.alternate then j.action.attack=v.alternate end
        j.action.feat=v.feat
        j.running=true
        local w=j.window
        if w then
            if w.remember.getValue()==1 then
                -- Keep a shared preference shared when confirming it unchanged.
                local group=w.group.getValue()==1
                if i~=j.remembered or group then
                    MCMTemplates.attackPreference(j.node,j.key,(v.feat.vital or v.feat.stun) and "" or "use:"..v.feat.key,group)
                end
            else MCMTemplates.attackPreference(j.node,j.key,"",w.group.getValue()==1) end
            j.window=nil
            w.close()
        end
        if v.opening and not j.action.pounce then
            local n=MCMActor.read(j.action.actor)
            assert(MCMAbilities.rakeReady(n,MCMActor.target(j.action.target,n),true),"Grapple changed")
            j.afterRake,j.action=j.action,v.opening
        end
        dispatch(j,1)
    end)
end

local function offer(node,row,line,combo,kind,explicit)
    if not Session.IsHost or not MCMActor.hostile(node) or not MCMActor.canAct(node)
        or MCMTurn.suspended() or MCMRun.running() or not PF1AutoDamage or not PF1AutoDamage.npcReady
        or not PF1AutoDamage.npcReady() or not PF1MapGeometry or not PF1AutoDamageMechanics then return false end
    local responding=reaction()
    if current then return true end
    local n=MCMActor.read(DB.getPath(node))
    if n.missingVerdict then MCMTurn.tell("Auto Damage 1.8.11 required for hit-dependent abilities"); return false end
    local id=explicit or targets(n)
    if not id or not MCMActor.opponent(id,n.map) then return false end
    local _,_,combos=CombatManager2.parseAttackLine(n.native,line)
    local index
    for i,c in ipairs(combos or {}) do
        if table.concat(c,",")==table.concat(combo,",") then index=i; break end
    end
    local r
    for _,ref in ipairs(n.attacks) do
        if ref.line==line and ref.combo==index and
            (kind and ref.full==(kind=="fullatk") or not kind and row and ref.row==DB.getPath(row)) then
            if r then return false end
            r=ref
        end
    end
    if not r or not MCMEconomy.weapon(n.state,r,false) then
        if MCMTurn.debugEnabled() then Debug.console("MCM manual fallback",kind or "CT",line,index,
            r and "action restricted" or "no matching supported routine") end
        return false
    end
    for _,step in ipairs(r.steps) do
        if not step.noWeaponDamage and not (step.damage and step.damage.clauses and step.damage.clauses[1]) then return false end
    end
    if r.manyshot and (PF1AutoDamageMechanics.extraDamageVersion~=1 or not PF1AutoDamageMechanics.damageApplications) then
        MCMTurn.tell("Manyshot requires Auto Damage 1.9.0. Using native attack.")
        return false
    end
    local t=MCMActor.target(id,n)
    -- Only native control events enter here. A marked opportunity
    -- attack still needs its damage classification, never a feat prompt.
    if responding and not r.riders then return false end
    local choices=responding and {{key=""}} or MCMAbilities.choices(n,r,MCMFeats.alternatives(n,r),t)
    local relevant=r.grab or r.trip or n.abilities.rend or n.abilities.tw or (r.full and n.abilities.gap)
    local pounce=not responding and canPounce(n,r) and pounceRoutine(n,r)
    -- A printed Rapid Shot routine is fixed for this manual request.
    -- Keep all independent optional choices, such as Deadly Aim.
    local nativeOnly=(not r.alternate or r.rapid) and not r.riders and not r.rangeOverride and not pounce and #choices==1 and not (n.track and relevant) and not r.haste and not r.manyshot and not n.sneak
    if nativeOnly and not n.grappleRake then return false end
    if r.web and not MCMActive.canWeb(n,t) then MCMTurn.tell("Web unavailable"); return true end
    local scenarios=MCMPlan.details(n,r,t,n,MCMPlan.partners(n),nil,nil,true)
    if not scenarios and not pounce then
        if MCMTurn.debugEnabled() then Debug.console("MCM manual fallback","position",r.key,id) end
        return false
    end
    local plan={npc=n,choices={[r.key]=choices},cache={},base=MCMStats.reference(n),template=MCMTemplates.resolve(n)}
    local list=responding and {{feat=choices[1]}} or MCMObjectives.variants(plan,t,r,scenarios or {},true)
    if pounce then
        local charged=manualView(n,pounce,t,true)
        for _,v in ipairs(list) do
            v.charged=MCMStats.compare(plan.cache,n,pounce,t,charged,v.feat)
            if not scenarios then v.outcome={} end
        end
    end
    if not responding and n.grappleRake then
        for _,v in ipairs(list) do
            v.opening=MCMPlan.openingRake(n,t,{attack=r,feat=v.feat},plan.cache)
            if v.opening then v.outcome=MCMStats.append(t,v.outcome,v.opening.outcome) end
        end
        if nativeOnly and not list[1].opening then return false end
    end
    local j={node=node,reaction=responding,pounce=pounce,explicit=explicit,key=r.full and "full" or "single",list=list,action={actor=n.id,target=id,attack=r,bab=n.bab,
        destination={x=n.x,y=n.y,size=n.size}}}
    local pref=MCMTemplates.attackPreference(node,j.key)
    current=j
    if not pounce and #list==1 then pick(1); return true end
    for i,v in ipairs(list) do
        if not v.feat.vital and not v.feat.stun and pref=="use:"..v.feat.key then
            if not pounce and not Input.isControlPressed() then pick(i); return true end
            if pounce then j.remembered=i end
        end
    end
    local w=assert(Interface.openWindow("mcm_manual",""))
    if w.pounce then
        w.pounce.setValue(0)
        w.pounce.setVisible(not not pounce)
        w.pounceLabel.setVisible(not not pounce)
    end
    j.window=w
    if j.remembered then w.remember.setValue(1) end
    w.heading.setValue(n.name.." / "..r.label.." vs "..DB.getValue(DB.findNode(id),"name","target"))
    refreshChoices()
    return true
end

function nextChoices()
    local j=current
    if not j or j.running then return end
    j.offset=(j.offset or 0)+4
    if j.offset>=#j.list then j.offset=0 end
    refreshChoices()
end

function refreshChoices()
    local j=current
    if not j or j.running or not j.window then return end
    local w=j.window
    local charged=j.pounce and w.pounce.getValue()==1
    if w.nextChoices then w.nextChoices.setVisible(#j.list>4) end
    for i=1,4 do
        local index=i+(j.offset or 0)
        local v=j.list[index]
        w["choice"..i].setVisible(v~=nil)
        if v then
            local label=v.feat.key=="" and "Printed attack" or v.feat.key
            if not v.alternate and j.action.attack.rapid then label=label..' (printed Rapid Shot)' end
            if v.feat.vital then label="Attack action only - "..label end
            local out=charged and v.charged or v.outcome
            local c=out.components and out.components[1]
            if c and c.adjust then
                w["choice"..i].setTooltipText(string.format("First attack %+g net, %.1f%% hit, %.1f damage per hit. Excludes GM modifiers.",c.adjust,c.hit*100,c.perHit or 0))
            else w["choice"..i].setTooltipText("") end
            local prefix=j.remembered==index and "Saved: " or index==1 and not charged and "* " or ""
            w["choice"..i].setStateText(0,prefix..label..(out.expected and string.format("   %.1f expected damage",out.expected) or ""))
        end
    end
end

function intercept(node,row,line,combo,kind,explicit)
    local ok,handled=pcall(offer,node,row,line,combo,kind,explicit)
    if ok and handled then return true end
    -- Native damage fallback treats printed ability dice as hit points.
    -- Never send that fallback when no safe component could be bound.
    if MCMCatalog.hasLoss({atk=line}) then
        if not ok and current then discard() end
        MCMTurn.tell("Ability loss requires a supported NPC attack and target. Check A and the active extensions.")
        if not ok and MCMTurn.debugEnabled() then Debug.console("Minion ability loss",handled) end
        return true
    end
    if ok then return false end
    local owned=current~=nil
    if owned then discard() end
    if MCMTurn.debugEnabled() then Debug.console("Minion NPC options",handled) end
    return owned
end

-- Never guess between CT instances of a shared module record.
local function source(actor)
    local node=ActorManager.getCTNode(actor)
    if node then return node end
    local record=ActorManager.getCreatureNode(actor)
    if not record or not CombatManager.getAllCombatantNodes then return end
    local path=DB.getPath(record)
    if not path or path=="" then return end
    local found
    for _,candidate in pairs(CombatManager.getAllCombatantNodes("npc")) do
        if MCMActor.identity(candidate)==path then
            if found then return end
            found=candidate
        end
    end
    return found
end

local marker="sMCMNativeAttack"
local function tag(drag,value)
    local slot=drag.getSlot and drag.getSlot()
    drag.setSlot(1)
    if value then drag.setMetaData(marker,value) end
    local id=drag.getMetaData(marker)
    if slot then drag.setSlot(slot) end
    return id
end

function entry(native,actor,row,kind,line,drag,combo)
    if not Session.IsHost or not combo or not actor then return native(drag,combo) end
    local node=source(actor)
    if not node and MCMCatalog.hasLoss({atk=line}) then
        MCMTurn.tell("Use the source NPC's Combat Tracker entry for ability loss.")
        return true
    end
    if not node or not MCMActor.hostile(node) then return native(drag,combo) end
    if not drag then
        if intercept(node,row,line,combo,kind) then return true end
        return native(nil,combo)
    end
    -- Let the native control build its normal drag (including other drop
    -- destinations). No ability is committed before a CT/token target exists.
    local result=native(drag,combo)
    if dropWrapper and drag.getType()=="attack" and drag.getSlotCount()>0 then
        serial=serial+1
        dragRequest={node=node,row=row,kind=kind,line=line,combo=combo,id=tostring(serial)}
        tag(drag,dragRequest.id)
    end
    return result
end

function onTabletopInit()
    if not Session.IsHost or dropWrapper or not ActionsManager or not ActionsManager.actionDrop then return end
    previousDrop=ActionsManager.actionDrop
    local fallback=previousDrop
    dropWrapper=function(drag,target,...)
        if target and drag.getType()=="attack" and drag.getSlotCount()>0 then
            local id=tag(drag)
            if id and id~="" then
                local q=dragRequest
                if not q or q.id~=id then return true end -- duplicate or invalidated
                dragRequest=nil
                local dest=ActorManager.getCTNode(target)
                if dest and intercept(q.node,q.row,q.line,q.combo,q.kind,DB.getPath(dest)) then return true end
                if not dest and MCMCatalog.hasLoss({atk=q.line}) then
                    MCMTurn.tell("Ability loss requires a Combat Tracker target.")
                    return true
                end
            end
        end
        return fallback(drag,target,...)
    end
    ActionsManager.actionDrop=dropWrapper
end

function onTabletopClose()
    if dropWrapper and ActionsManager.actionDrop==dropWrapper then ActionsManager.actionDrop=previousDrop end
    previousDrop,dropWrapper=nil,nil
    discard()
end
