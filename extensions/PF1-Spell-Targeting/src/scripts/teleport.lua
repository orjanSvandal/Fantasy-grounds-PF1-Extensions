function available()
    local geo = PF1MapGeometry
    return PF1SpellTargeting.hasNativeCasting() and geo and geo.version == 1
        and type(geo.calculateTeleport) == "function" and type(geo.requestTeleport) == "function"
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
    if not available() then return end
    local q = { anchor = state.source.path, tokens = state.primary }
    if vector.distance then
        if state.rangeFeet and vector.distance > state.rangeFeet then return end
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
    state.origin, state.area, state.wallStatus = nil, nil, nil
    for i, path in ipairs(state.primary) do
        if not byPath[path] then return end
        state.hits[i] = byPath[path]
    end
    local vector = state.vector
    if not vector and state.cursor then
        local half = state.source.cells / 2
        vector = { position = {
            x = (state.cursor.x - state.offsetX) / state.grid - half,
            y = (state.cursor.y - state.offsetY) / state.grid - half,
        } }
    end
    if not vector then return end
    state.projection, state.valid = project(state, vector)
    if not state.projection then return end
    state.origin = { x = state.source.x + state.projection.dx * state.grid,
        y = state.source.y + state.projection.dy * state.grid, z = state.source.z }
    if state.vector and state.valid then
        state.ready = true
        state.plan = state.projection
    end
end

function closeDirection()
    local dialog = Interface.findWindow("pf1at_direction", "")
    if dialog then dialog.close() end
end
