events={manual=true,short=true,long=true,turnstart=true,turnend=true,
    round=true,combatstart=true,combatend=true}
local function api() return PF1ResourceManager end

function recover(owner,event,id)
    if not Session.IsHost or api().isRewinding() then return {ok=false,reason="Host unavailable"} end
    local ops={}
    for key,r in pairs(RMStore.read(owner)) do
        if not id or id==key then
            for _,rule in RMStore.ordered(r.rules) do
                if rule.event==event then
                    local amount=rule.amount
                    local kind=amount and amount~="" and "restore" or "reset"
                    ops[#ops+1]={id=key,op=kind,amount=amount}
                end
            end
        end
    end
    if #ops==0 then return {ok=true,changes={}} end
    return api().transact({owner=owner,reason=event,operations=ops})
end

local function fire(owner,event)
    local result=recover(owner,event)
    if not result.ok then ChatManager.SystemMessage("Recovery: "..result.reason) end
end
local function everyone(event)
    for owner in pairs(RMStore.all()) do fire(owner,event) end
end
local function once(event,key,round)
    if api().isRewinding() or not next(RMStore.all()) then return end
    local clock=RMStore.clock()
    if not clock.active then
        clock.active=true
        everyone("combatstart")
    end
    local token=event.."|"..(key or "")
    round=round or DB.getValue(CombatManager.CT_ROUND,1)
    if clock[token]==round then return end
    clock[token]=round
    RMStore.save()
    return true
end
function turn(ct,event)
    if not ct then return end
    local actor=ActorManager.resolveActor(ct)
    local owner=actor and ActorManager.getCreatureNodeName(actor)
    if owner and once(event,owner) then fire(owner,event) end
end
function round(n)
    if once("round",nil,n) then everyone("round") end
end
function reset()
    local clock=RMStore.clock()
    if api().isRewinding() or not clock.active then return end
    for k in pairs(clock) do clock[k]=nil end
    RMStore.save()
    everyone("combatend")
end
function onInit()
    if not Session.IsHost then return end
    CombatManager.setCustomTurnStart(function(ct) turn(ct,"turnstart") end)
    CombatManager.setCustomTurnEnd(function(ct) turn(ct,"turnend") end)
    CombatManager.setCustomRoundStart(round)
    CombatManager.setCustomCombatReset(reset)
    local rest=GameManager.getFunction("onActorRest")
    GameManager.setFunction("onActorRest",function(actor,kind,...)
        local ok=rest(actor,kind,...)
        if ok and (kind=="short" or kind=="long") then fire(ActorManager.getCreatureNodeName(actor),kind) end
        return ok
    end)
end
