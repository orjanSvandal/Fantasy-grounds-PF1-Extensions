function available()
    local geo = PF1MapGeometry
    return PF1SpellTargeting.hasNativeCasting() and geo and geo.version == 1 and geo.teleportVersion == 2
        and type(geo.calculateTeleport) == "function" and type(geo.requestTeleport) == "function"
end

-- Geo owns snapping and footprint sizes. A zero translation gives the actual
-- caster origin even if the caster is absent from the selected group.
function placement(state)
    if state.placement then return state.placement end
    local id = state.source.path
    local zero = PF1MapGeometry.calculateTeleport({ tokens = { id }, anchor = id, direction = 0, distance = 0 })
    if not zero then return end
    local diag = Interface and Interface.getDistanceDiagMult and Interface.getDistanceDiagMult()
    state.placement = { cell = zero.tokens[1].original, z = state.source.z or 0, map = zero.map,
        limit = state.rangeFeet, grid = state.grid, units = state.units,
        diag = diag == "*" and "*" or tonumber(diag) or 1.5 }
    return state.placement
end

-- Hypothetical distances follow the public Geo rangedAttack estimate. Native
-- Token.getDistanceBetween requires two live tokens and is used for selection.
function distance(p, cell, z)
    local a = p.cell
    local dx = math.max(0, cell.x - a.x - a.size + 1, a.x - cell.x - cell.size + 1)
    local dy = math.max(0, cell.y - a.y - a.size + 1, a.y - cell.y - cell.size + 1)
    local dz = math.abs((z or 0) - p.z) / p.grid
    if p.diag == "*" then return math.sqrt(dx*dx + dy*dy + dz*dz) * p.units end
    local longest = math.max(dx, dy, dz)
    local second = dx + dy + dz - longest - math.min(dx, dy, dz)
    return (longest + (p.diag == 1 and 0 or math.floor(second/2))) * p.units
end

function checkPlacement(state, plan)
    local p = placement(state)
    if not p or p.map ~= plan.map then return false end
    plan.placement, plan.farthest = p, 0
    for _, row in ipairs(plan.tokens) do
        local actor = state.visible[row.id]
        if not actor then return false end
        local d = distance(p, row.requested, actor.z)
        plan.farthest = math.max(d, plan.farthest)
    end
    return not p.limit or plan.farthest <= p.limit
end

-- Horizontal interval of legal cursor anchors at grid row y. Every mover
-- constrains the interval by its own offset, footprint and elevation.
function placementSpan(state, y)
    local p, plan = state.placement, state.projection
    local left, right = -math.huge, math.huge
    for _, row in ipairs(plan.tokens) do
        local dx = row.requested.x - plan.destination.x
        local cell = { x = p.cell.x, y = y + row.requested.y - plan.destination.y, size = row.requested.size }
        local z = state.visible[row.id].z
        if distance(p, cell, z) > p.limit then return end
        local lo, hi = 0, math.floor(p.limit / p.units)
        while lo < hi do
            local mid = math.ceil((lo + hi)/2)
            cell.x = p.cell.x + p.cell.size - 1 + mid
            if distance(p, cell, z) <= p.limit then lo = mid else hi = mid - 1 end
        end
        left = math.max(left, p.cell.x - cell.size + 1 - lo - dx)
        right = math.min(right, p.cell.x + p.cell.size - 1 + lo - dx)
        if left > right then return end
    end
    return left, right + 1
end

-- The displacement can cross the caster. The slider spans a conservative
-- bound on travel. The snapped endpoint, not the slider, decides legality.
function travelLimit(state)
    local p, ref = placement(state), state.index and state.reference or state.hits[1]
    if not p or not p.limit or not ref then return end
    local offset = math.max(math.abs(ref.x-state.source.x), math.abs(ref.y-state.source.y))/state.grid
    local span = p.limit/p.units + offset + (ref.cells + p.cell.size)/2
    return math.ceil(span * math.sqrt(2) * p.units)
end

function begin(state)
    state.primary, state.primarySet = {}, {}
    if state.settings.teleport == "individual" then
        state.stage, state.saved = "individual", {}
    end
    if not state.settings.firstSelf then return end
    if state.saved then
        selectCreature(state, state.source.path)
    else
        state.picks[1] = state.source.path
        if state.settings.cap == 1 then
            state.hits = { state.source }
            advance(state)
        end
    end
end

function selectCreature(state, id)
    if state.primarySet[id] then return "Already selected. Use Undo to revise the last choice." end
    if #state.primary >= (state.settings.cap or math.huge) then return "Maximum targets selected. Press Cast." end
    local i = #state.primary + 1
    state.primary[i], state.primarySet[id] = id, true
    state.stage, state.index, state.message, state.showWalls = "map", i, nil, false
end

function accept(state, vector)
    if not state.index then state.vector = vector; return end
    local i, row = state.index, state.projection.tokens[1]
    if not state.valid or row.id ~= state.primary[i] or i ~= #state.saved + 1 then return end
    state.saved[i], state.picks[i] = { vector = vector, row = row, map = state.projection.map }, row.id
    state.stage, state.index, state.reference, state.projection = "individual", nil, nil, nil
    state.vector, state.plan, state.message, state.previewKey = nil, nil, nil, nil
end

function undo(state)
    closeDirection()
    state.directionSession, state.message, state.previewKey = nil, nil, nil
    state.vector, state.plan, state.projection, state.reference = nil, nil, nil, nil
    if state.index then
        if state.index == 1 and state.settings.firstSelf then return end
        state.primarySet[table.remove(state.primary)] = nil
        state.stage, state.index = "individual", nil
    elseif #state.saved > 0 then
        state.stage, state.index = "map", #state.saved
        table.remove(state.saved)
        table.remove(state.picks)
    end
end

function advance(state)
    state.primary, state.primarySet = {}, {}
    for i, hit in ipairs(state.hits) do
        state.primary[i], state.primarySet[hit.path] = hit.path, true
    end
    state.autoRequest, state.message = nil, nil
    state.stage = state.settings.teleport
    if state.stage == "swap" then
        state.picks, state.excluded = {}, {}
        state.settings.cap = #state.primary
    end
end

function project(state, vector)
    if not available() or type(vector) ~= "table" then return end
    local id = state.index and state.primary[state.index]
    local q = { anchor = id or state.source.path, tokens = id and { id } or state.primary }
    if vector.distance ~= nil then
        if type(vector.distance) ~= "number" or vector.distance < 0 or not (vector.distance < math.huge)
            or type(vector.direction) ~= "number" or not (math.abs(vector.direction) < math.huge) then return end
        q.distance, q.direction = vector.distance, vector.direction
    else
        q.position = vector.position
    end
    local plan = PF1MapGeometry.calculateTeleport(q)
    if not plan then return end
    return plan, checkPlacement(state, plan)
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
    if state.vector and state.valid and not state.index then
        state.ready, state.plan = true, state.projection
    end
end

function individualPlan(state)
    if state.index or #state.saved == 0 or #state.saved ~= #state.primary then return end
    local plan = { anchor = state.source.path, map = state.saved[1].map, tokens = {} }
    for i, id in ipairs(state.primary) do
        local choice = state.saved[i]
        if not choice or choice.row.id ~= id then return end
        plan.tokens[i] = choice.row
    end
    if checkPlacement(state, plan) then return plan end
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
    if checkPlacement(state, plan) then return plan end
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
    local p = state.plan.placement
    msg.origin = { x = p.cell.x, y = p.cell.y, size = p.cell.size, z = p.z }
    for i, row in ipairs(state.plan.tokens) do
        msg.rows[i] = { id = row.id, x = row.requested.x, y = row.requested.y,
            vector = state.saved and state.saved[i].vector }
    end
    return msg
end

function rebuild(state, msg)
    local p, origin = placement(state), msg.origin
    if not p or type(origin) ~= "table" or origin.x ~= p.cell.x or origin.y ~= p.cell.y
        or origin.size ~= p.cell.size or origin.z ~= p.z then return end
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
    if checkPlacement(state, plan) then return plan end
end
