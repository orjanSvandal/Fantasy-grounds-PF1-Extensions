local once,seen,debugging={},nil,false
local temporary={}
local acroDebug=false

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
        if MCMActor.hostile(node) then MCMUI.configure(node,warning(node),false) end
    end)
end

function apply(id,choice,remember,group,ack,initial,template)
    protect(function()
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
    if skipped or not current(node) or seen==node then return end
    seen=node
    MCMRun.cancel("New turn")
    MCMUI.closeConfig()
    if not MCMActor.hostile(node) then return MCMRun.resetSkips() end
    local choice=mode(node)
    if choice=="manual" then MCMRun.resetSkips(); return launch(node,choice) end
    local warn=warning(node)
    if choice=="" or warn and not MCMActor.incapacitated(node) then MCMUI.configure(node,warn,true)
    else launch(node,choice) end
end

function onTabletopInit()
    if not Session.IsHost then return end
    if PF1TR and PF1TR.api and PF1TR.api.registerEvent then
        PF1TR.api.registerEvent("mcm_provoke",{stand={},maneuver={},greaterTrip={},ranged={}})
    end
    CombatManager.setCustomTurnStart(function(node,skipped)
        protect(function() started(node,skipped) end)
    end)
    CombatManager.setCustomTurnEnd(function(node)
        if node==seen then seen=nil; MCMRun.cancel("Turn ended"); MCMUI.closeConfig() end
    end)
    CombatManager.addAllCombatantFieldChangeHandler("active","onUpdate",function()
        protect(function()
            if seen and not current(seen) then
                seen=nil
                MCMRun.cancel("Active combatant changed")
                MCMUI.closeConfig()
            end
        end)
    end)
    CombatManager.setCustomPreDeleteCombatantHandler(function(node)
        MCMRun.removed(DB.getPath(node))
        temporary[DB.getPath(node)]=nil
        once[DB.getPath(node)]=nil
        if seen==node then seen=nil; MCMRun.cancel("Actor removed"); MCMUI.closeConfig() end
    end)
    Comm.registerSlashHandler("mcm",function(_,value)
        if value=="stop" then MCMRun.cancel("GM stop")
        elseif value=="debug on" or value=="debug off" then debugging=value=="debug on"; tell(value)
        elseif value=="acro on" or value=="acro off" then acroDebug=value=="acro on"; tell(value)
        else tell("/mcm debug on | debug off | acro on | acro off | stop") end
    end,"Minion Combat Manager")
end

function onTabletopClose()
    if Session.IsHost then
        MCMRun.cancel("Tabletop closed")
        if PF1TR and PF1TR.api then PF1TR.api.subscribe("mcm",nil) end
    end
end

function debugEnabled() return debugging end
