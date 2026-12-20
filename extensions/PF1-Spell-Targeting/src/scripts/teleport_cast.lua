-- Only a confirmed local preview can create a pending operation. Native
-- callbacks contribute verdicts, never participants or coordinates.
local active, observing, installed
local pending, sequence = {}, 0
local saveReply = "pf1at_teleport_save"

local function notify(text)
    Comm.addChatMessage({ font = "systemfont", text = "Spell Targeting — " .. text })
end

local function submit(job)
    local plan = job.plan
    local ids = PF1SpellTeleport.survivors(plan, job.resisted)
    if #ids == 0 then return end
    if not PF1SpellTeleport.available() or plan.pairs then return notify("Teleport destination API unavailable.") end
    -- Geo 0.4.0 translates the surviving group. Verify the projection still
    -- matches every frozen destination before authorizing a single request.
    local request = { anchor = plan.anchor, position = plan.destination, tokens = ids }
    local projected = PF1MapGeometry.calculateTeleport(request)
    if not projected or projected.map ~= plan.map or #projected.tokens ~= #ids then
        return notify("Teleport map or participants changed.")
    end
    for _, row in ipairs(projected.tokens) do
        local intended = job.destinations[row.id]
        if not intended or intended.x ~= row.requested.x or intended.y ~= row.requested.y
            or intended.size ~= row.requested.size then
            return notify("Formation changed during resolution. Teleport cancelled.")
        end
    end
    local done = false
    local function finished(result)
        if done then return end
        done = true
        if result and result.status == "completed" then return end
        notify(result and result.status == "cancelled" and "Teleport cancelled." or "Teleport failed.")
    end
    local ok, operation = pcall(PF1MapGeometry.requestTeleport, request, finished)
    if not ok or not operation then finished() end
end

local function complete(job)
    if not job.dispatched or job.remaining ~= 0 or pending[job.id] ~= job then return end
    pending[job.id] = nil
    submit(job)
end

local function verdict(id, source, target, phase, affected)
    local job = pending[id]
    if not job or job.plan.anchor ~= source then return end
    local waiting = job.waiting[target]
    if not waiting or not waiting[phase] then return end
    waiting[phase] = nil
    if not affected then job.resisted[target] = true end
    job.remaining = job.remaining - 1
    complete(job)
end

local function ct(actor)
    return ActorManager.getCTNodeName(actor)
end

local function prepare(source, groups, rolls)
    local first = rolls[1]
    -- Native castclc issues a new CLC roll only when SR applies.
    if observing and observing.kind == "castclc" and first and first.sType == "clc"
        and ct(source) == observing.source and groups[1] and ct(groups[1][1]) == observing.target then
        first.sPF1ATTeleport = observing.id
        observing.launched = true
        return
    end
    local job = active
    if not job or job.bound or not first or first.sType ~= "cast" or ct(source) ~= job.plan.anchor then return end
    job.bound = true
    local targets = {}
    for _, group in ipairs(groups) do
        for _, actor in ipairs(group) do targets[ct(actor)] = true end
    end
    for path in pairs(job.destinations) do
        if not targets[path] then job.invalid = true; return end
        job.waiting[path] = {}
    end
    for _, roll in ipairs(rolls) do
        local kind = roll.sType
        if kind == "cast" or kind == "castsave" or kind == "castclc" or kind == "attack" then
            roll.sPF1ATTeleport = job.id
            if kind == "castsave" then
                -- The ruleset creates a new defender roll across OOB. Only
                -- the save description is copied through to onSavePostResolve.
                roll.sDesc = roll.sDesc .. " [PF1AT " .. job.id .. "]"
            end
            for _, phases in pairs(job.waiting) do
                if phases[kind] then job.invalid = true; return end
                phases[kind] = true
                job.remaining = job.remaining + 1
            end
        end
    end
end

local function saveResolved(target, source, roll)
    if not Session.IsHost or not roll then return end
    local id = (roll.sSaveDesc or ""):match("%[PF1AT ([hc]%d+)%]")
    if not id then return end
    local result = roll.sResult
    local affected = result == "failure" or result == "critfailure" or result == "half_failure"
    if id:sub(1, 1) == "h" then
        verdict(id, ct(source), ct(target), "castsave", affected)
    else
        local owner = ActorManager.getOwner(source)
        if owner and owner ~= "" and owner == ActorManager.getOwner(target) then
            Comm.deliverOOBMessage({ type = saveReply, id = id, source = ct(source), target = ct(target),
                affected = affected and "1" or "0" }, owner)
        end
    end
end

local function observe(kind, previous, source, target, roll, ...)
    local id = roll and roll.sPF1ATTeleport
    if not id or not pending[id] then return previous(source, target, roll, ...) end
    local old = observing
    local frame = { kind = kind, id = id, source = ct(source), target = ct(target), roll = roll }
    observing = frame
    local ok, result = pcall(previous, source, target, roll, ...)
    observing = old
    if not ok then pending[id] = nil; error(result, 0) end
    local text = frame.message and frame.message.text or ""
    if kind == "clc" then text = text:sub(#(roll.sDesc or "") + 1) end
    local affected = true
    if kind == "castclc" and frame.launched then return result end
    if kind == "clc" then
        -- Native 3.5E writes the final SR comparison to its action message.
        kind = "castclc"
        affected = roll.sResult == "success" or text:find("[SUCCESS]", 1, true)
            or text:find("[SR OVERCOME]", 1, true) or text:find("[TARGET HAS NO SR]", 1, true)
    elseif kind == "cast" then
        affected = roll.sResult ~= "immune" and not text:find("[IMMUNE]", 1, true)
    elseif kind == "attack" then
        affected = roll.sResult == "hit" or roll.sResult == "crit"
    end
    verdict(id, frame.source, frame.target, kind, affected)
    return result
end

function onTabletopInit()
    if installed or not PF1SpellTeleport.available() or not GameManager or not GameManager.addEventFunction
        or not ActionsManager or not ActionsManager.getResultHandler or not ActionsManager.registerResultHandler
        or not ActionsManager.createActionMessage or not OOBManager then return end
    local kinds = { "cast", "castclc", "clc", "attack" }
    for _, kind in ipairs(kinds) do
        if not ActionsManager.getResultHandler(kind) then return end
    end
    installed = true
    for _, kind in ipairs(kinds) do
        local previous = ActionsManager.getResultHandler(kind)
        ActionsManager.registerResultHandler(kind, function(...) return observe(kind, previous, ...) end)
    end
    local create = ActionsManager.createActionMessage
    ActionsManager.createActionMessage = function(source, roll, ...)
        local message = create(source, roll, ...)
        if observing and observing.roll == roll then observing.message = message end
        return message
    end
    GameManager.addEventFunction("onActionPostTargeting", prepare)
    GameManager.addEventFunction("onSavePostResolve", saveResolved)
    if not Session.IsHost then
        OOBManager.registerOOBMsgHandler(saveReply, function(msg)
            verdict(msg.id, msg.source, msg.target, "castsave", msg.affected == "1")
        end)
    end
end

function ready()
    return installed
end

function dispatch(plan, cast)
    sequence = sequence + 1
    local id = (Session.IsHost and "h" or "c") .. sequence
    local job = { id = id, plan = plan, destinations = {}, resisted = {}, waiting = {}, remaining = 0 }
    for _, row in ipairs(plan.tokens) do job.destinations[row.id] = row.requested end
    local old = active
    active, pending[id] = job, job
    local ok, success = pcall(cast)
    active = old
    if not ok or not success or not job.bound or job.invalid then
        pending[id] = nil
        return notify("Native Cast could not confirm the teleport targets.")
    end
    job.dispatched = true
    complete(job)
end

function onClose()
    active, observing, pending = nil, nil, {}
end
