-- The host owns both the native resolution context and the Geo operation.
local active, observing, installed
local pending, sequence = {}, 0
local field, reply = "pf1at_teleport_cast", "pf1at_teleport_result"

local function notify(text)
    Comm.addChatMessage({ font = "systemfont", text = "Spell Targeting — " .. text })
end

local outcomes = {
    cancelled = "Teleport cancelled.", failed = "Teleport failed.",
    resisted = "No eligible teleport targets remain.", completed = "Teleport completed.",
    rejected = "Could not confirm teleport choices on the GM map.",
}

local function report(owner, status)
    if owner then Comm.deliverOOBMessage({ type = reply, status = status }, owner) end
    if status ~= "completed" and status ~= "resisted" then notify(outcomes[status]) end
end

-- OOB messages have no authenticated sender in CoreRPG. Use the same
-- owner-writable sheet transport as Geo and send back only a private status.
function send(state, actor)
    if Session.IsHost or not ActorManager.isPC(actor) or not ActorManager.isOwner(actor) then
        return notify("Use an owned PC to initiate a teleport.")
    end
    local sheet = ActorManager.getCreatureNode(actor)
    if DB.getValue(sheet, field, "") ~= "" then return notify("A Cast is awaiting the GM.") end
    local ok, data = pcall(Utility.encodeJSON, PF1SpellTeleport.intent(state))
    if not ok or type(data) ~= "string" or #data > 65536 then return notify("Cannot encode teleport choices.") end
    local sent, result = pcall(DB.setValue, sheet, field, "string", data)
    if not sent or result == false then return notify("Could not send teleport choices.") end
    return true
end

local function receive(node)
    local sheet = DB.getParent(node)
    local data = DB.getValue(sheet, field, "")
    if data == "" then return end
    DB.setValue(sheet, field, "string", "")
    local owner = DB.getOwner(sheet)
    if not owner or owner == "" or type(data) ~= "string" or #data > 65536 then return end
    local ok, msg = pcall(Utility.decodeJSON, data)
    if ok and type(msg) == "table" then
        local accepted, started = pcall(PF1SpellTargeting.receiveTeleport, sheet, owner, msg)
        if accepted and started then return end
    end
    report(owner, "rejected")
end

-- Geo may recompute alternatives during GM review. Bound its search so
-- even a replacement alternative stays in range of the original caster.
-- A square of radius n cells contains every possible n-cell displacement.
local function safeRadius(p, cell, z, radius)
    local steps = math.floor(radius / p.units)
    local point = { size = cell.size }
    local function fits(n)
        for sx = -1, 1, 2 do
            for sy = -1, 1, 2 do
                point.x, point.y = cell.x + sx*n, cell.y + sy*n
                if PF1SpellTeleport.distance(p, point, z) > p.limit then return false end
            end
        end
        return true
    end
    if fits(steps) then return radius end
    local lo, hi = 0, steps - 1
    while lo < hi do
        local mid = math.ceil((lo + hi)/2)
        if fits(mid) then lo = mid else hi = mid - 1 end
    end
    return lo * p.units
end

local function legalBatch(plan, request)
    local geo = PF1MapGeometry
    local projected = geo.calculateTeleport(request)
    local p = plan.placement
    if not projected or projected.map ~= plan.map or not p then return false end
    local original = {}
    if p.limit and not plan.pairs then request.radius = math.min(30, 32*p.units) end
    for _, row in ipairs(plan.tokens) do original[row.id] = row.original end
    for _, row in ipairs(projected.tokens) do
        local node = DB.findNode(row.id)
        local token = node and CombatManager.getTokenFromCT(node)
        if not token then return false end
        local z = token.getHeight and token.getHeight() or 0
        if p.limit and PF1SpellTeleport.distance(p, row.requested, z) > p.limit then return false end
        if request.radius then request.radius = safeRadius(p, row.requested, z, request.radius) end
        if plan.pairs then
            -- A swap is meaningful only at the positions originally exchanged.
            local a, b = original[row.id], row.original
            if a.x ~= b.x or a.y ~= b.y or a.size ~= b.size then return false end
            if geo.mountedStatus then
                local link = geo.mountedStatus(row.id)
                if not link then return false end
                local rider = link
                if link.rider then rider = geo.mountedStatus(link.rider) end
                if not rider then return false end
                -- Geo checks mounted space. Refuse a split that would restore
                -- a larger, unchecked rider footprint on either side.
                if rider.mounted and rider.native.size > rider.effective.size then
                    local r, m = request.destinations[rider.id], request.destinations[rider.mount]
                    if not r or not m or r.x ~= m.x or r.y ~= m.y then return false end
                end
            end
        end
    end
    if plan.pairs then
        request.radius = 0
        local check = geo.validateTeleport and geo.validateTeleport(request)
        return check and check.valid
    end
    return true
end

local function submit(job)
    local plan = job.plan
    local ids = PF1SpellTeleport.survivors(plan, job.resisted)
    local owner = job.owner
    if #ids == 0 then return report(owner, "resisted") end
    if not Session.IsHost or not PF1SpellTeleport.available() then return report(owner, "failed") end
    if owner and ActorManager.getOwner(ActorManager.resolveActor(plan.anchor)) ~= owner then
        return notify("Caster ownership changed. Teleport cancelled.")
    end
    local request = { anchor = plan.anchor, tokens = ids, destinations = {} }
    for _, id in ipairs(ids) do
        local point = job.destinations[id]
        request.destinations[id] = { x = point.x, y = point.y }
    end
    local checked, legal = pcall(legalBatch, plan, request)
    if not checked or not legal then return report(owner, "failed") end
    local done = false
    local function finished(result)
        if done then return end
        done = true
        local status = result and result.status
        if status ~= "completed" and status ~= "cancelled" then status = "failed" end
        report(owner, status)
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
    if observing and observing.kind == "cast" and first and first.sType == "spellfailure"
        and ct(source) == observing.source then
        local job = pending[observing.id]
        if not job then return end
        job.failures = (job.failures or 0) + 1
        local phase = "failure" .. job.failures
        first.sPF1ATTeleport, first.sPF1ATPhase = job.id, phase
        job.waiting[job.plan.anchor] = job.waiting[job.plan.anchor] or {}
        job.waiting[job.plan.anchor][phase] = true
        job.remaining = job.remaining + 1
        return
    end
    -- Native castclc issues a new CLC roll only when SR applies.
    if observing and observing.kind == "castclc" and first and first.sType == "clc"
        and ct(source) == observing.source and groups[1] and ct(groups[1][1]) == observing.target then
        first.sPF1ATTeleport = observing.id
        observing.launched = true
        return
    end
    local job = active
    if not job or job.bound or not first or first.sType ~= "cast" or ct(source) ~= job.plan.anchor then return end
    if job.action and first.sActionPath and first.sActionPath ~= job.action then return end
    job.bound = true
    local targets = {}
    for _, group in ipairs(groups) do
        for _, actor in ipairs(group) do
            local id = ct(actor)
            if not job.destinations[id] or targets[id] then job.invalid = true; return end
            targets[id] = true
        end
    end
    for path in pairs(job.destinations) do
        if not targets[path] then job.invalid = true; return end
        job.waiting[path] = {}
    end
    local exempt = PF1SpellSaves.exemptions(source, groups, rolls, job.action) or {}
    for _, roll in ipairs(rolls) do
        local kind = roll.sType
        if kind == "cast" or kind == "castsave" or kind == "castclc" or kind == "attack" then
            roll.sPF1ATTeleport = job.id
            if kind == "castsave" then
                -- The ruleset creates a new defender roll across OOB. Only
                -- the save description is copied through to onSavePostResolve.
                roll.sDesc = roll.sDesc .. " [PF1AT " .. job.id .. "]"
            end
            for path, phases in pairs(job.waiting) do
                if kind ~= "castsave" or not exempt[path] then
                    if phases[kind] then job.invalid = true; return end
                    phases[kind] = true
                    job.remaining = job.remaining + 1
                end
            end
        end
    end
end

local function saveResolved(target, source, roll)
    if not Session.IsHost or not roll then return end
    local id = (roll.sSaveDesc or ""):match("%[PF1AT (h%d+)%]")
    if not id then return end
    local result = roll.sResult
    local affected = result == "failure" or result == "critfailure" or result == "half_failure"
    verdict(id, ct(source), ct(target), "castsave", affected)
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
    -- Other extensions can remove their own annotations from chat. Read
    -- the native verdict suffix without indexing by the original text length.
    if kind == "clc" then text = text:match("(%[[^%]]+%])%s*$") or "" end
    local affected = true
    if frame.launched then return result end
    if kind == "spellfailure" then
        local job = pending[id]
        if job and not (roll.nTarget and roll.nTotal and roll.nTotal > roll.nTarget) then
            for path in pairs(job.destinations) do job.resisted[path] = true end
        end
        verdict(id, frame.source, frame.source, roll.sPF1ATPhase, true)
        return result
    end
    if kind == "clc" then
        -- Native 3.5E writes the final SR comparison to its action message.
        kind = "castclc"
        affected = roll.sResult == "success" or text:find("[SUCCESS]", 1, true)
            or text:find("[SR OVERCOME]", 1, true) or text:find("[TARGET HAS NO SR]", 1, true)
    elseif kind == "cast" then
        affected = roll.sResult ~= "immune" and not text:find("[IMMUNE]", 1, true)
    elseif kind == "misschance" then
        kind, affected = "attack", roll.nTarget and ActionsManager.total(roll) > roll.nTarget
    elseif kind == "critconfirm" then
        kind = "attack" -- failure to confirm a critical is still a hit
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
    if not Session.IsHost then
        OOBManager.registerOOBMsgHandler(reply, function(msg)
            if outcomes[msg.status] then notify(outcomes[msg.status]) end
        end)
        installed = true
        return
    end
    local kinds = { "cast", "castclc", "clc", "attack" }
    for _, kind in ipairs(kinds) do
        if not ActionsManager.getResultHandler(kind) then return end
    end
    installed = true
    for _, kind in ipairs({ "critconfirm", "misschance", "spellfailure" }) do
        if ActionsManager.getResultHandler(kind) then kinds[#kinds + 1] = kind end
    end
    local launch = ActionsManager.roll
    if launch then
        ActionsManager.roll = function(source, targets, roll, ...)
            local frame = observing
            if frame and (frame.kind == "attack" or frame.kind == "critconfirm")
                and (roll.sType == "misschance" or roll.sType == "critconfirm")
                and ct(source) == frame.source and targets and #targets == 1 and ct(targets[1]) == frame.target then
                frame.launched, roll.sPF1ATTeleport = true, frame.id
            end
            return launch(source, targets, roll, ...)
        end
    end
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
    DB.addHandler("charsheet.*." .. field, "onUpdate", receive)
    local function removed(node)
        local path = DB.getPath(node)
        for id, job in pairs(pending) do
            if job.plan.anchor == path or job.destinations[path] then
                pending[id] = nil
                report(job.owner, "cancelled")
            end
        end
    end
    DB.addHandler("combattracker.list.*", "onDelete", removed)
    DB.addHandler("combattracker.list.*.tokenrefnode", "onUpdate", function(node) removed(DB.getParent(node)) end)
end

function ready()
    return installed
end

function dispatch(plan, cast, action, owner)
    if not Session.IsHost or not installed then return false end
    sequence = sequence + 1
    local id = "h" .. sequence
    local job = { id = id, plan = plan, owner = owner, action = action, destinations = {}, resisted = {}, waiting = {}, remaining = 0 }
    for _, row in ipairs(plan.tokens) do job.destinations[row.id] = row.requested end
    local old = active
    active, pending[id] = job, job
    local ok, success = pcall(cast)
    active = old
    if not ok or not success or not job.bound or job.invalid then
        pending[id] = nil
        return false
    end
    job.dispatched = true
    complete(job)
    return true
end

function onClose()
    active, observing, pending = nil, nil, {}
end
