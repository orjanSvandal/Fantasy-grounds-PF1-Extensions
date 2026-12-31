local offers={}
function paused() return next(offers)~=nil end
local function lifecycle(stage,info)
    if stage=="opened" then offers[info.id]=true
    elseif stage=="committing" then
        assert(not PF1ResourceManager.hasOutstandingWork(),"Unsettled Resource Manager action")
    else
        offers[info.id]=nil
        if stage=="cancelled" and not paused() then RMAffliction.pump() end
        if stage=="failed" then ChatManager.SystemMessage("Resource Manager: check the restored tracker before resuming.") end
    end
end
function capture()
    local data=RMStore.snapshot()
    data.activeOwners={}
    for _,rows in pairs(data.records) do
        for id,r in pairs(rows) do
            if r.managed and r.managed.actor and RMPolicy.valid(r.managed.actor) then data.activeOwners[id]=true end
        end
    end
    return data
end
function validate(data)
    if data.version~=2 or not data.state or not data.records then return false,"Incompatible RM state" end
    if data.state.pending and data.state.pending.request then return false,"Checkpoint has unsettled native work" end
    for _,c in pairs(data.state.cases) do
        if not c.suspended and not RMPolicy.valid(c.target) then return false,"Affliction target changed" end
    end
    for _,rows in pairs(data.records) do
        for id,r in pairs(rows) do
            if data.activeOwners[id] and not RMPolicy.valid(r.managed.actor) then return false,"Resource owner changed" end
        end
    end
    return true
end
function onTabletopInit()
    if not Session.IsHost then return end
    local rw=PF1CombatRewind
    if rw and rw.participantVersion and rw.participantVersion()==1 then
        local rm=PF1ResourceManager
        assert(rw.registerParticipant("pf1rm",{capture=capture,validate=validate,
            restore=rm.restoreParticipant,busy=rm.hasOutstandingWork}),"RM rewind participant unavailable")
        rw.subscribeLifecycle(lifecycle)
    end
end
