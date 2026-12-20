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
