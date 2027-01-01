events={manual=true,short=true,long=true,turnstart=true,turnend=true,
    round=true,combatstart=true,combatend=true}
local function api() return PF1ResourceManager end

function recover(owner,event,id)
    if not Session.IsHost or api().isRewinding() then return {ok=false,reason="Host unavailable"} end
    local ops={}
    for key,r in pairs(RMStore.read(owner)) do
        if (not id or id==key) and (not r.managed or RMPolicy.valid(r.managed.actor)) then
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
    if api().isRewinding() then return end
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
local function mature(ct)
    local now=RMStore.extra().timeline.tick
    for owner,rows in pairs(RMStore.all()) do
        for id,row in pairs(rows) do
            local d=row.deadline
            if d and RMPolicy.valid(d.actor) and (d.due<now or
                (d.due==now and ((not d.actor and (ct==owner or not ct)) or (d.actor and d.actor.ct==ct)))) then
                local r=api().adjustRecharge(owner,id,{clear=true,reset=d.restore=="reset"},row.managed.revision)
                if not r.ok then ChatManager.SystemMessage("Recharge: "..r.reason) end
            end
        end
    end
end

function turn(ct,event,fast)
    if not ct or api().isRewinding() then return end
    local s=RMStore.extra()
    local noWork=not next(s.cases) and not s.pending and not next(s.queue)
    local idle=not next(RMStore.all()) and noWork
    if fast then
        if not RMPolicy.current().poisonDoses or (noWork and not s.timeline.active) then return end
        if s.timeline.closed and s.timeline.closed[DB.getPath(ct)] then return end
    end
    local path=DB.getPath(ct)
    local valid,owner=pcall(RMPolicy.owner,path)
    if not valid then return end
    if RMPoison then RMPoison.turn(path,event=="turnstart",fast) end
    if idle or fast then return end
    if once(event,path) then
        if event=="turnstart" then
            mature(path)
            if RMAffliction then RMAffliction.advance(path) end
        end
        fire(owner,event)
    end
end

-- The native fast turns precede the single authoritative round write.
-- Rebase on reset or a backward edit without manufacturing elapsed time.
function reconcile(n)
    if api().isRewinding() then return end
    local time=RMStore.extra().timeline
    n=n or DB.getValue(CombatManager.CT_ROUND,0)
    local delta=n-(time.round or n)
    if time.round==n then return end
    time.round=n
    time.tick=time.tick+math.max(0,delta)
    time.turns={}
    time.finished=nil
    time.closed,time.opened,time.active={},{},nil
    if RMPoison then RMPoison.refresh() end
    time.bulk=delta>1
    RMStore.save()
    if delta>0 then
        mature()
        if RMAffliction then RMAffliction.advance(nil,delta) end
    end
end
function round(n)
    reconcile(n)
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
    reconcile()
    DB.addHandler(CombatManager.CT_ROUND,"onUpdate",function() reconcile() end)
    CombatManager.setCustomTurnStart(function(ct,fast) turn(ct,"turnstart",fast) end)
    CombatManager.setCustomTurnEnd(function(ct,fast) turn(ct,"turnend",fast) end)
    CombatManager.setCustomRoundStart(round)
    CombatManager.setCustomCombatReset(reset)
    local rest=GameManager.getFunction("onActorRest")
    GameManager.setFunction("onActorRest",function(actor,kind,...)
        local ok=rest(actor,kind,...)
        if ok and (kind=="short" or kind=="long") then fire(ActorManager.getCreatureNodeName(actor),kind) end
        return ok
    end)
end
