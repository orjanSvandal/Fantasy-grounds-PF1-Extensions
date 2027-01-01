local once,seen,debugging={},nil,false
local temporary={}
local acroDebug=false
local offers,detached,destination,committing={},nil,nil,nil
local subscription
local function restoring()
    return PF1CombatRewind and PF1CombatRewind.isRestoring and PF1CombatRewind.isRestoring()
end
local function blocked()
    return next(offers) or committing or restoring()
end

function suspended() return not not blocked() end
function traceAcro() return debugging or acroDebug end

function acro(e,event,detail)
    if traceAcro() then
        Debug.console("MCM Acrobatics",e.id,e.actor,event,tostring(detail or ""))
    end
end

function tell(message)
    Comm.addChatMessage({font="systemfont",text="Minions - "..message})
end

function log(e,event,detail)
    if debugging then
        Debug.console("MCM",e.id,e.actor,event,tostring(detail or ""))
    end
end

local function protect(fn)
    local ok,err=pcall(fn)
    if not ok then tell("Turn setup failed - "..tostring(err)) end
end

local function current(node)
    return node and node==CombatManager.getActiveCT()
end

function mode(node)
    return once[DB.getPath(node)] or DB.getValue(node,"mcm.mode","")
end

local function warning(node)
    return DB.getValue(node,"mcm.ack",0)==0 and MCMActor.caster(node)
end

local function launch(node,choice)
    local id=DB.getPath(node)
    local template=temporary[id]
    once[id],temporary[id]=nil,nil
    if choice=="semi" or choice=="auto" then MCMRun.start(id,choice=="auto",template) end
end

function configure(node)
    protect(function()
        if not blocked() and MCMActor.hostile(node) then MCMUI.configure(node,warning(node),false) end
    end)
end

function apply(id,choice,remember,group,ack,initial,template)
    protect(function()
        if blocked() then return end
        local node=DB.findNode(id)
        if not MCMActor.hostile(node) then return end
        if ack then DB.setValue(node,"mcm.ack","number",1) end
        for _,other in pairs(CombatManager.getCombatantNodes()) do
            if other==node or (group and MCMActor.hostile(other) and MCMActor.identical(node,other)) then
                local key=DB.getPath(other)
                temporary[key]=not remember and template or nil
                if template and remember then MCMTemplates.remember({id=key},template) end
                DB.setValue(other,"mcm.mode","string",remember and choice or "")
                once[DB.getPath(other)]=not remember and choice~="" and choice or nil
            end
        end
        if current(node) then
            if initial then launch(node,choice)
            else MCMRun.cancel("Configuration changed") end
        end
    end)
end

local function started(node,skipped)
    if restoring() or committing or skipped or not current(node) or seen==node then return end
    destination=nil
    if next(offers) then
        detached=nil
        MCMRun.cancel("Turn changed during rewind offer")
        return
    end
    seen=node
    if MCMModes then protect(function() MCMModes.upkeep(node) end) end
    MCMAbilities.startTurn(node)
    MCMRun.cancel("New turn")
    MCMUI.closeConfig()
    if not MCMActor.hostile(node) then return MCMRun.resetSkips() end
    local choice=mode(node)
    if choice=="manual" then MCMRun.resetSkips(); return launch(node,choice) end
    local warn=warning(node)
    if choice=="" or warn and not MCMActor.incapacitated(node) then MCMUI.configure(node,warn,true)
    else launch(node,choice) end
end

local function invalidate(reason)
    if MCMGeneration then MCMGeneration.cancel() end
    MCMRun.cancel(reason)
    MCMUI.closeConfig()
    MCMRun.resetSkips()
    MCMUtility.clearHistory()
    MCMManual.discard()
    seen,detached,destination,once,temporary=nil,nil,nil,{},{}
end

local function matches(point)
    local node=CombatManager.getActiveCT()
    return node and DB.getPath(node)==point.active and DB.getValue("combattracker.round",0)==point.round and node
end

local function lifecycle(stage,info)
    if not Session.IsHost then return end
    if stage=="opened" then
        if not next(offers) then
            detached=MCMUI.detachConfig()
            MCMRun.holdForRewind()
        end
        offers[info.id]=true
    elseif stage=="cancelled" then
        offers[info.id]=nil
        if not blocked() then
            MCMRun.endRewindHold()
            local saved=detached
            detached=nil
            if saved then MCMUI.restoreConfig(saved) end
        end
    elseif stage=="committing" then
        local safe,reason=MCMRun.rewindStatus()
        if not safe then error("Minion action still pending: "..reason) end
        committing=info.id
        MCMAbilities.clear()
        invalidate("Rewind commit")
    elseif stage=="completed" or stage=="failed" then
        offers[info.id]=nil
        local committed=committing==info.id
        committing=nil
        invalidate("Rewind "..stage)
        if committed and stage=="completed" then MCMQualities.existing() end
        if MCMGeneration then MCMGeneration.reconcile() end
        if not next(offers) then MCMRun.endRewindHold() end
        if stage=="failed" then
            tell("Rewind stopped. Review the tracker before continuing. "..tostring(info.reason or ""))
        elseif committed then
            local node=matches(info)
            seen=node
            if MCMActor.hostile(node) and mode(node)~="manual" then
                destination=info
                tell("Rewind restored "..DB.getValue(node,"name","NPC")..". After reactions, use Minion Control > Re-evaluate Turn or /mcm fresh only if the entire turn is unspent. Otherwise continue manually.")
            end
        end
    end
end

-- Rewind does not snapshot the action ledger. Only an explicit host command
-- certifies an unspent turn. Never roll inside a lifecycle notification.
function canRefresh(id)
    return Session.IsHost and not blocked() and destination~=nil and destination.active==id
        and MCMActor.hostile(matches(destination)) and MCMRun.rewindStatus()
end

local function freshTurn()
    if blocked() or not destination then return end
    local node=matches(destination)
    if not MCMActor.hostile(node) then destination=nil; return end
    if not canRefresh(DB.getPath(node)) then return end
    if PF1TR and PF1TR.api and next(PF1TR.api.pending()) or
        PF1AutoDamage and PF1AutoDamage.awaitingChoice and PF1AutoDamage.awaitingChoice() then
        return tell("Finish pending reactions and damage before /mcm fresh.")
    end
    destination,seen=nil,nil
    started(node,false)
end

function refreshTurn(id)
    protect(function()
        if canRefresh(id) then freshTurn() end
    end)
end

function onTabletopInit()
    if not Session.IsHost then return end
    local rw=PF1CombatRewind
    if rw and rw.lifecycleVersion==1 and rw.subscribeLifecycle and rw.unsubscribeLifecycle then
        if rw.subscribeLifecycle(lifecycle) then subscription=rw end
    end
    if PF1TR and PF1TR.api and PF1TR.api.registerEvent then
        PF1TR.api.registerEvent("mcm_provoke",{stand={},maneuver={},greaterTrip={},ranged={}})
    end
    CombatManager.setCustomTurnStart(function(node,skipped)
        protect(function() started(node,skipped) end)
    end)
    CombatManager.setCustomTurnEnd(function(node)
        if MCMGeneration then MCMGeneration.cancel() end
        MCMManual.discard()
        if node==seen then destination=nil; seen=nil; MCMRun.cancel("Turn ended"); MCMUI.closeConfig() end
    end)
    CombatManager.addAllCombatantFieldChangeHandler("active","onUpdate",function()
        protect(function()
            if seen and not current(seen) then
                destination=nil
                seen=nil
                MCMRun.cancel("Active combatant changed")
                MCMUI.closeConfig()
            end
        end)
    end)
    CombatManager.setCustomPreDeleteCombatantHandler(function(node)
        if MCMGeneration then MCMGeneration.cancel(node); MCMGeneration.reminders(node) end
        MCMManual.removed(DB.getPath(node))
        MCMAbilities.forget(DB.getPath(node))
        MCMRun.removed(DB.getPath(node))
        temporary[DB.getPath(node)]=nil
        once[DB.getPath(node)]=nil
        if seen==node then seen=nil; MCMRun.cancel("Actor removed"); MCMUI.closeConfig() end
    end)
    Comm.registerSlashHandler("mcm",function(_,value)
        if value=="stop" then MCMGeneration.cancel(); MCMManual.discard(); destination=nil; MCMRun.cancel("GM stop")
        elseif value:match("^abilities") then protect(function() MCMGeneration.command(CombatManager.getActiveCT(),value) end)
        elseif value=="fresh" then protect(freshTurn)
        elseif value=="debug on" or value=="debug off" then debugging=value=="debug on"; tell(value)
        elseif value=="acro on" or value=="acro off" then acroDebug=value=="acro on"; tell(value)
        else tell("/mcm debug on | debug off | acro on | acro off | fresh | stop") end
    end,"Minion Combat Manager")
end

function onTabletopClose()
    if Session.IsHost then
        if subscription then subscription.unsubscribeLifecycle(lifecycle); subscription=nil end
        offers,committing={},nil
        MCMAbilities.clear()
        invalidate("Tabletop closed")
        MCMRun.endRewindHold()
        if PF1TR and PF1TR.api then PF1TR.api.subscribe("mcm",nil) end
    end
end

function debugEnabled() return debugging end
