-- Tag only configured builders. Scalar metadata survives drag and dice encoding.
local function tag(action,node)
    if action and node and (DB.getValue(node,"pf1rmlinks","")~="" or DB.getValue(node,"pf1rmbound",0)==1) then
        action.sRMPath=DB.getPath(node)
    end
end
local function weapon(name)
    local previous=CharManager[name]
    CharManager[name]=function(node,...)
        local actor,action=previous(node,...)
        tag(action,node)
        return actor,action
    end
end
local function builder(manager,name)
    local previous=manager[name]
    manager[name]=function(actor,action,...)
        local roll=previous(actor,action,...)
        if roll and action then
            if action.sRMPath then roll.sRMPath=action.sRMPath
            elseif action.nodeAction then tag(roll,action.nodeAction) end
        end
        return roll
    end
end

local function signal(owner,id,event,index,target,outcome)
    RMBridge.send(owner,{cmd="signal",actionId=id,event=event,index=index,target=target,outcome=outcome})
end
local function resolved(source,target,roll)
    if not roll or not roll.sRMAction or roll.sType=="critconfirm" then return end
    local result=roll.sResult
    local outcome
    if result=="hit" or result=="crit" then outcome="hit"
    elseif result=="miss" or result=="fumble" then outcome="miss" end
    signal(ActorManager.getCreatureNodeName(source),roll.sRMAction,"result",
        tonumber(roll.nRMIndex),target and ActorManager.getCreatureNodeName(target) or "",outcome)
end

-- Capture targeting once, then give the previous actionRoll exactly those
-- groups. Never repeat targeting handlers or duplicate modifier processing.
local prepared={}
local function installGate()
    local groups=ActionsManager.getTargetingGroups
    ActionsManager.getTargetingGroups=function(source,targets,rolls,...)
        if rolls and prepared[rolls] then return prepared[rolls] end
        return groups(source,targets,rolls,...)
    end
    local dispatch=ActionsManager.actionRoll
    ActionsManager.actionRoll=function(source,targets,rolls,...)
        local path=rolls and rolls[1] and rolls[1].sRMPath
        if not path or not source or (not Session.IsHost and not ActorManager.isPC(source)) then
            return dispatch(source,targets,rolls,...)
        end
        if rolls.bRMSubmitted then return end
        rolls.bRMSubmitted=true
        local extra={...}
        local count=select and select("#",...) or #extra
        local owner=ActorManager.getCreatureNodeName(source)
        local layout=ActionsManager.getTargetingGroups(source,targets,rolls)
        local q={cmd="execute",path=path,targets={},rolls={},suppressed={},previewHold=rolls[1].bRMPreview,execution=rolls[1].sPF1ATExecution}
        local skips=rolls.tPF1ATExempt
        for _,group in RMStore.ordered(layout) do
            if #group==0 then q.targets[#q.targets+1]="" end
            for _,target in RMStore.ordered(group) do
                local name=ActorManager.getCreatureNodeName(target)
                q.targets[#q.targets+1]=name
                if skips and skips[ActorManager.getCTNodeName(target)] then q.suppressed[name]=true end
            end
        end
        for i,roll in RMStore.ordered(rolls) do q.rolls[i]=roll.sType end
        RMBridge.send(owner,q,function(r)
            if not r.ok then return end
            for i,roll in RMStore.ordered(rolls) do
                roll.sRMExecution=r.executionId or r.actionId
                roll.sRMAction,roll.nRMIndex=r.actionId,i
                roll.sRMAoO=r.aoo and "paid" or nil
            end
            prepared[rolls]=layout
            local expand=table.unpack or unpack
            local ok,why
            if count>0 and expand then
                ok,why=pcall(dispatch,source,targets,rolls,expand(extra,1,count))
            else
                ok,why=pcall(dispatch,source,targets,rolls)
            end
            prepared[rolls]=nil
            local success=ok and why~=false
            if r.actionId then signal(owner,r.actionId,success and "success" or "cancel") end
            if not success then RMBridge.report("Native dispatch failed. Check costs: "..tostring(why)) end
        end)
    end
end

function onInit()
    weapon("getWeaponAttackRollStructures")
    weapon("getWeaponDamageRollStructures")
    for _,manager in RMStore.ordered({ActionAttack,ActionDamageD20,ActionHealD20,ActionEffect,ActionCast}) do
        builder(manager,"getRoll")
    end
    builder(ActionSpell,"getCLCRoll")
    builder(ActionSpellSave,"getSaveVsRoll")
    installGate()
    -- A linked AoO debit has already used the native handler. Preserve all
    -- attack modifiers but skip its second notification on a Shift attack.
    local post=ActionAttack.onPostAttackResolve
    ActionAttack.onPostAttackResolve=function(source,target,roll,...)
        if roll.sRMAoO~="paid" or not roll.bOpportunity then return post(source,target,roll,...) end
        local opportunity=roll.bOpportunity
        roll.bOpportunity=false
        local ok,err=pcall(post,source,target,roll,...)
        roll.bOpportunity=opportunity
        if not ok then error(err,0) end
    end
    GameManager.addEventFunction("onAttackPostResolve",resolved)
    local previous=GameManager.getMultiKeyFunction("onActionPostResolve","")
    GameManager.setMultiKeyFunction("onActionPostResolve","",function(source,target,roll,...)
        if previous then previous(source,target,roll,...) end
        if roll.sType~="attack" and (roll.sType~="grapple" or not DataCommon.isPFRPG()) then
            resolved(source,target,roll)
        end
    end)
end
