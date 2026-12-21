function available()
    local geo = PF1MapGeometry
    return PF1SpellTargeting.hasNativeCasting() and geo and geo.version == 1 and geo.teleportVersion == 2
        and type(geo.calculateTeleport) == "function" and type(geo.requestTeleport) == "function"
end

function advance(state)
    state.primary, state.primarySet = {}, {}
    for i, hit in ipairs(state.hits) do
        state.primary[i], state.primarySet[hit.path] = hit.path, true
    end
    state.autoRequest, state.message = nil, nil
    state.stage = state.settings.teleport
    if state.stage == "individual" then
        state.stage, state.index, state.saved = "map", 1, {}
    elseif state.stage == "swap" then
        state.picks, state.excluded = {}, {}
        state.settings.cap = #state.primary
    end
end

function project(state, vector)
    if not available() or type(vector) ~= "table" then return end
    local id = state.index and state.primary[state.index]
    local q = { anchor = id or state.source.path, tokens = id and { id } or state.primary }
    if vector.distance then
        if type(vector.distance) ~= "number" or (state.rangeFeet and vector.distance > state.rangeFeet) then return end
        q.distance, q.direction = vector.distance, vector.direction
    else
        q.position = vector.position
    end
    local plan = PF1MapGeometry.calculateTeleport(q)
    if not plan then return end
    local offset = { x = plan.dx * state.units, y = plan.dy * state.units }
    local valid = q.distance ~= nil or PF1SpellTargetRules.within({ x = 0, y = 0 }, offset, state.rangeFeet)
    return plan, valid
end

function preview(state, byPath)
    state.hits, state.ready, state.valid, state.projection = {}, false, false, nil
    state.origin, state.area, state.wallStatus, state.plan, state.reference = nil, nil, nil, nil, nil
    for i, path in ipairs(state.primary) do
        if not byPath[path] then return end
        state.hits[i] = byPath[path]
    end
    state.reference = state.hits[state.index] or state.source
    local vector = state.vector
    if not vector and state.cursor then
        local half = state.reference.cells / 2
        vector = { position = {
            x = (state.cursor.x - state.offsetX) / state.grid - half,
            y = (state.cursor.y - state.offsetY) / state.grid - half,
        } }
    end
    if not vector then return end
    state.projection, state.valid = project(state, vector)
    if not state.projection then return end
    local destination = state.projection.destination
    state.origin = { x = state.offsetX + (destination.x + destination.size/2)*state.grid,
        y = state.offsetY + (destination.y + destination.size/2)*state.grid, z = state.reference.z }
    if state.vector and state.valid then
        state.ready = true
        if not state.index then state.plan = state.projection end
    end
end

-- A confirmed row keeps its absolute Geo cell even when later picks change.
local function remember(state)
    state.saved[state.index] = { vector = state.vector, row = state.projection.tokens[1] }
end

function navigate(state, step)
    closeDirection()
    if state.ready then remember(state) end
    state.index = state.index + step
    local previous = state.saved[state.index]
    state.vector = previous and previous.vector or nil
    state.plan, state.message, state.previewKey = nil, nil, nil
end

function individualPlan(state)
    remember(state)
    local plan = { anchor = state.source.path, map = state.projection.map, tokens = {} }
    for i, id in ipairs(state.primary) do
        local choice = state.saved[i]
        if not choice or choice.row.id ~= id then return end
        plan.tokens[i] = choice.row
    end
    return plan
end

function closeDirection()
    local dialog = Interface.findWindow("pf1at_direction", "")
    if dialog then dialog.close() end
end

-- A zero translation gives both groups' original Geo grid anchors and sizes.
function swapPlan(state)
    if not available() or #state.primary ~= #state.hits or #state.hits == 0 then return end
    local ids, seen = {}, {}
    for i, path in ipairs(state.primary) do
        local other = state.hits[i].path
        if not state.visible[path] or not state.visible[other] or path == other or seen[path] or seen[other] then return end
        seen[path], seen[other] = true, true
        ids[#ids + 1], ids[#ids + 2] = path, other
    end
    local projection = PF1MapGeometry.calculateTeleport({
        tokens = ids, anchor = state.source.path, distance = 0, direction = 0,
    })
    if not projection then return end
    local plan = { anchor = projection.anchor, map = projection.map, pairs = {}, tokens = {} }
    for i, row in ipairs(projection.tokens) do
        plan.tokens[i] = { id = row.id, original = row.original }
    end
    for i = 1, #ids, 2 do
        local a, b = plan.tokens[i], plan.tokens[i + 1]
        plan.pairs[#plan.pairs + 1] = { a.id, b.id }
        a.requested = { x = b.original.x, y = b.original.y, size = a.original.size }
        b.requested = { x = a.original.x, y = a.original.y, size = b.original.size }
    end
    return plan
end

function survivors(plan, resisted)
    local ids = {}
    if plan.pairs then
        for _, pair in ipairs(plan.pairs) do
            if not resisted[pair[1]] and not resisted[pair[2]] then
                ids[#ids + 1], ids[#ids + 2] = pair[1], pair[2]
            end
        end
    else
        for _, row in ipairs(plan.tokens) do
            if not resisted[row.id] then ids[#ids + 1] = row.id end
        end
    end
    return ids
end

-- Only transmit the ordered choices and the cells reviewed on the client.
-- The host rebuilds the plan from its own spell settings and Geo projection.
function intent(state)
    local msg = { action = state.actionPath, map = state.map, mode = state.settings.teleport,
        rows = {}, vector = state.settings.teleport == "map" and state.vector or nil }
    for i, row in ipairs(state.plan.tokens) do
        msg.rows[i] = { id = row.id, x = row.requested.x, y = row.requested.y,
            vector = state.saved and state.saved[i].vector }
    end
    return msg
end

function rebuild(state, msg)
    local plan
    if msg.mode == "swap" then
        plan = swapPlan(state)
    elseif msg.mode == "map" then
        local projection, valid = project(state, msg.vector)
        if valid then plan = projection end
    elseif msg.mode == "individual" then
        plan = { map = msg.map, anchor = state.source.path, tokens = {} }
        for i, choice in ipairs(msg.rows) do
            state.index = i
            local projection, valid = project(state, choice.vector)
            if not valid or projection.map ~= msg.map then return end
            plan.tokens[i] = projection.tokens[1]
        end
    end
    if not plan or plan.map ~= msg.map or #plan.tokens ~= #msg.rows then return end
    for i, row in ipairs(plan.tokens) do
        local choice = msg.rows[i]
        if row.id ~= choice.id or row.requested.x ~= choice.x or row.requested.y ~= choice.y then return end
    end
    return plan
end
