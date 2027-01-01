-- Host-only CT reconciliation, independent of automation and map readiness.
-- Run after native post-add. A native condition always wins, even if temporary.
local rules={}
local function register(name,recognizes)
    rules[#rules+1]={name=name,recognizes=recognizes}
end

register("Staggered",function(text)
    for entry in text:lower():gmatch("[^,;\n]+") do
        local term=entry:gsub("%s*%(ex%)%s*",""):match("^%s*(.-)%s*%.?%s*$")
        if term=="staggered" then return true end
    end
    return false
end)

local function applicable(node)
    return Session.IsHost and node and not ActorManager.isPC(node) and ActorManager.isRecordType(node,"npc")
        and not (PF1CombatRewind and PF1CombatRewind.isRestoring and PF1CombatRewind.isRestoring())
end

local function present(actor,rule)
    return EffectManager.hasCondition(actor,rule.name,{bIgnoreExpire=true})
end

local function apply(actor,rule)
    -- Native duration zero persists with the CT record. No removal of
    -- external effects, ownership transfer, or change to a temporary timer.
    EffectManager.addEffectByTable(actor,{sName=rule.name,nDuration=0,bSkipAnnounce=true})
end

local waiting={}
function reconcile(node,original)
    if not applicable(node) then return end
    local id=DB.getPath(node)
    waiting[id]=nil
    local text=DB.getValue(node,"specialqualities","")
    if text=="" then
        local _,source=DB.getValue(node,"sourcelink","","")
        original=original or (source and source~="" and DB.findNode(source))
        if original then text=DB.getValue(original,"specialqualities","") end
    end
    for _,rule in ipairs(rules) do
        if rule.recognizes(text) then
            local actor=ActorManager.resolveActor(node)
            if present(actor,rule) then
                -- Recheck if an existing effect subsequently expires.
                waiting[id]=true
            else
                apply(actor,rule)
            end
        end
    end
end

function existing()
    if not Session.IsHost or not CombatManager.getAllCombatantNodes then return end
    waiting={}
    for _,node in pairs(CombatManager.getAllCombatantNodes("npc")) do reconcile(node) end
end

local function changed(list)
    local node=DB.getParent(list)
    if node and waiting[DB.getPath(node)] then reconcile(node) end
end

local function active(field)
    changed(DB.getParent(DB.getParent(field)))
end

local prior,wrapper
local function handlers(fn)
    local path="combattracker.list.*.effects"
    fn(path,"onChildDeleted",changed)
    fn(path..".*.isactive","onUpdate",active)
end

function onTabletopInit()
    if not Session.IsHost or wrapper or not CombatRecordManager then return end
    local cm=CombatRecordManager
    prior=cm.getRecordTypePostAddCallback("npc")
    local previous=prior
    wrapper=function(info)
        local result
        if previous then result=previous(info) end
        reconcile(info.nodeCT,info.nodeRecord)
        if MCMGeneration then MCMGeneration.added(info.nodeCT,info.nodeRecord) end
        return result
    end
    cm.setRecordTypePostAddCallback("npc",wrapper)
    handlers(DB.addHandler)
    existing()
end

function onTabletopClose()
    if not wrapper then return end
    handlers(DB.removeHandler)
    local cm=CombatRecordManager
    if cm.getRecordTypePostAddCallback("npc")==wrapper then cm.setRecordTypePostAddCallback("npc",prior) end
    wrapper,prior,waiting=nil,nil,{}
end
