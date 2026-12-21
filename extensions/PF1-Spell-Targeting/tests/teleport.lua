-- Run from the repository root with Lua 5.1. Geo projection is real.
-- The tabletop, roll handlers, OOB transport and request sink are simulated.
local function module(path, globals)
    local env = setmetatable(globals or {}, { __index = _G })
    setfenv(assert(loadfile("extensions/" .. path .. ".lua")), env)()
    return env
end
local geo = "PF1-Map-Geometry-Manager/src/scripts/"
local at = "PF1-Spell-Targeting/src/scripts/"
Session = { IsHost = true, RulesetName = "PFRPG" }
MGGrid = module(geo .. "grid")
MGRegistry = { maps = { room = { id = "room", units = 5 } }, actors = {} }
for i, id in ipairs({ "caster", "a", "b", "c", "d" }) do
    MGRegistry.actors[id] = { id = id, map = "room", x = (i-1)*3, y = i, size = id == "b" and 2 or 1 }
end
MGTeleport = module(geo .. "teleport")
PF1SpellTargetRules = module(at .. "target_rules")
PF1SpellTargeting = module(at .. "manager_spell_targeting")
PF1SpellTeleport = module(at .. "teleport")
local t = PF1SpellTeleport
assert(not t.available())
PF1MapGeometry = { version = 1, calculateTeleport = function() end, requestTeleport = function() end }
assert(not t.available())
PF1MapGeometry = module(geo .. "api")
assert(t.available())
local config = PF1SpellTargetRules.read()
config.shape, config.rangeMode, config.countMode = "teleport", "close", "cl"
config.countStep, config.countCap = 2, 4
local settings = assert(PF1SpellTargetRules.resolve(config, 10, "", 5))
assert(settings.selfOnly and settings.teleport == "map" and settings.range == 50 and settings.cap == 4)
local state = { source = { path = "caster", cells = 1, x = 25, y = 75 }, grid = 50, units = 5,
    rangeFeet = 50, offsetX = 10, offsetY = 20, settings = settings, cursor = { x = 235, y = 95 },
    visible = {}, hits = { { path = "a" }, { path = "b" }, { path = "c" } } }
for id in pairs(MGRegistry.actors) do state.visible[id] = { path = id } end
t.advance(state)
t.preview(state, state.visible)
assert(state.valid and not state.ready and state.projection.dx == 4 and state.projection.dy == 0)
assert(#state.projection.tokens[2].footprint == 4)
state.vector = { position = state.projection.destination }
t.preview(state, state.visible)
local map = assert(state.plan)
assert(map.anchor == "caster" and map.tokens[1].requested.x == 7 and map.tokens[3].requested.x == 13)
assert(not t.project(state, { distance = 51, direction = 0 }))
local _, valid = t.project(state, { position = { x = 11, y = 1 } })
assert(not valid)
local south = assert(t.project(state, { distance = 20, direction = 180 }))
assert(south.dx == 0 and south.dy == 4)
state.primary = { "caster" }
local self = assert(t.project(state, { distance = 20, direction = 0 }))
assert(self.dy == -4 and self.tokens[1].id == "caster")
state.primary = { "a", "b" }
state.hits = { state.visible.c }
assert(not t.swapPlan(state))
state.hits[2] = state.visible.a
assert(not t.swapPlan(state))
state.hits[2] = state.visible.c
assert(not t.swapPlan(state))
state.hits[2] = state.visible.d
local swap = assert(t.swapPlan(state))
assert(swap.tokens[3].requested.x == 12 and swap.tokens[3].requested.size == 2)
assert(swap.tokens[4].requested.x == 6 and swap.tokens[4].requested.size == 1)
assert(table.concat(t.survivors(swap, { a = true })) == "bd")
assert(#t.survivors(swap, { a = true, d = true }) == 0)
state.primary, state.hits = { "a" }, { state.visible.b }
assert(#t.swapPlan(state).pairs == 1)

local events, requests, handlers, messages, checks = {}, {}, {}, {}, {}
ActorManager = { getCTNodeName = function(id) return id end, getOwner = function() return "owner" end }
GameManager = { addEventFunction = function(name, fn) events[name] = fn end }
Comm = { addChatMessage = function(msg) table.insert(messages, msg.text) end }
OOBManager = {}
local receive
DB = { addHandler = function(path, event, fn)
    assert(path == "charsheet.*.pf1at_teleport_cast" and event == "onUpdate")
    receive = fn
end }
ActionsManager = {
    getResultHandler = function(name) return handlers[name] end,
    registerResultHandler = function(name, fn) handlers[name] = fn end,
    createActionMessage = function() return {} end,
}
handlers.cast = function() end
handlers.attack = function() end
handlers.castclc = function(source, target)
    if target == "b" then
        local roll = { sType = "clc" }
        events.onActionPostTargeting(source, { { target } }, { roll })
        checks[target] = roll
        return true
    end
end
handlers.clc = function(source, target, roll)
    ActionsManager.createActionMessage(source, roll).text = roll.message
end
local inline
PF1MapGeometry.requestTeleport = function(request, callback)
    assert(Session.IsHost and request.destinations and not request.position and not request.distance)
    assert(PF1MapGeometry.calculateTeleport(request))
    table.insert(requests, { q = request, finish = callback })
    if inline then callback({ status = "completed" }) end
    return "operation"
end
local cast = module(at .. "teleport_cast")
cast.onTabletopInit()
local function dispatch(plan, save)
    local rolls = { { sType = "cast" }, { sType = "castclc" } }
    if save then rolls[3] = { sType = "castsave", sDesc = "[WILL DC 20]" } end
    local ids = t.survivors(plan, {})
    local count = #requests
    cast.dispatch(plan, function()
        events.onActionPostTargeting("caster", { ids }, rolls)
        for _, id in ipairs(ids) do
            handlers.cast("caster", id, rolls[1])
            handlers.castclc("caster", id, rolls[2])
        end
        assert(#requests == count)
        return true
    end)
    return function(id, result)
        events.onSavePostResolve(id, "caster", { sSaveDesc = rolls[3].sDesc, sResult = result })
    end
end
local first = dispatch(map, true)
local second = dispatch(self, true)
first("a", "success")
first("b", "failure")
first("c", "failure")
first("a", "failure")
assert(#requests == 0)
-- Token movement while saving must not shift the original destination.
MGRegistry.actors.c.x = 10
checks.b.message = "[FAILURE]"
handlers.clc("caster", "b", checks.b)
handlers.clc("caster", "b", checks.b)
first("c", "failure")
assert(#requests == 1 and table.concat(requests[1].q.tokens) == "c")
assert(PF1MapGeometry.calculateTeleport(requests[1].q).tokens[1].requested.x == 13)
MGRegistry.actors.c.x = 9
requests[1].finish({ status = "cancelled" })
requests[1].finish({ status = "failed" })
assert(#messages == 1)
second("caster", "critsuccess")
assert(#requests == 1)
inline = true
dispatch(self, false)
assert(#requests == 2)
local third = dispatch(map, true)
checks.b.message = "[SUCCESS]"
handlers.clc("caster", "b", checks.b)
third("b", "failure")
third("c", "critfailure")
assert(#requests == 2)
third("a", "failure")
assert(#requests == 3 and table.concat(requests[3].q.tokens) == "abc")
local request = PF1MapGeometry.requestTeleport
PF1MapGeometry.requestTeleport = function() return nil, "busy" end
dispatch(self, false)
assert(messages[#messages]:find("failed"))
PF1MapGeometry.requestTeleport = request
local stale = dispatch(self, true)
cast.onClose()
stale("caster", "failure")
assert(#requests == 3)
print("Passed Geo projection, Swap planning, native phase simulation and one-shot submission")

-- Use the actual controller and preview renderer with simulated map controls.
local noop = function() end
local function control()
    local c = { visible = false }
    c.setVisible = function(value) c.visible = value end
    c.setValue = function(value) c.value = value end
    c.getValue = function() return c.value end
    c.setText = c.setValue
    c.getSize = function() return 800, 320 end
    c.addBitmapWidget = function() return setmetatable({}, { __index = function() return noop end }) end
    return setmetatable(c, { __index = function() return noop end })
end
local window = setmetatable({}, { __index = function(w, key)
    w[key] = control()
    return w[key]
end })
local image, tokens = {}, {}
for id, data in pairs(MGRegistry.actors) do
    tokens[id] = { path = id, getContainerNode = function() return "room" end,
        getPosition = function() return (data.x + data.size/2)*50, (data.y + data.size/2)*50 end }
end
image.getTokens = function() return tokens end
image.getViewpoint = function() return 400, 160, 1 end
image.getGridOffset = function() return 0, 0 end
image.getGridType = function() return "square" end
image.getGridSize = function() return 50 end
Image = { getDistanceBaseUnits = function() return 5 end }
ImageManager = { getImageControl = function() return image, window end }
CombatManager = { getTokenFromCT = function(id) return tokens[id] end, getCTFromToken = function(tok) return tok.path end }
TargetingManager = { getFullTargets = function() return {} end, notifyAddTarget = noop, removeTarget = noop }
ActorManager.resolveActor = function(id) return id end
ActorManager.getCTNode = function() return "caster" end
ActorManager.getCreatureNode = ActorManager.resolveActor
local values = { type = "cast", ["pf1at.shape"] = "teleport", ["pf1at.rangeMode"] = "fixed",
    ["pf1at.rangeFixed"] = 50, ["pf1at.faction"] = "all" }
DB = { getValue = function(id, key, default)
    if key == "space" then return MGRegistry.actors[id].size*5 end
    return values[key] or default
end, getPath = ActorManager.resolveActor, findNode = ActorManager.resolveActor, getChild = noop,
    getChildList = function() return {} end }
Interface = { findWindow = noop }
PF1SpellTargetSuggestions = { readInformation = function() return {} end, isSpread = noop }
PF1SpellTargetPreview = module(at .. "target_preview")
PF1SpellTargetGraphics = module(at .. "target_graphics")
PF1SpellTargetWallMap = { capture = noop }
PF1SpellTeleportCast = cast
Token = { getDistanceBetween = function() return 15 end }
local manager, input = PF1SpellTargeting, window.pf1at_map_capture
local action = "charsheet.caster.spell.cast"
local function open()
    assert(manager.start(action, function()
        local ids = TargetingManager.getFullTargets("caster")
        local rolls = { { sType = "cast" }, { sType = "castclc" } }
        events.onActionPostTargeting("caster", { ids }, rolls)
        for _, id in ipairs(ids) do
            handlers.cast("caster", id, rolls[1])
            handlers.castclc("caster", id, rolls[2])
        end
        return true
    end))
end
open()
assert(window.pf1at_map_marked.visible)
manager.motion(input, 125, 75)
assert(not window.pf1at_map_confirm.visible)
manager.click(input, 125, 75)
assert(window.pf1at_map_confirm.visible)
manager.confirm(input)
assert(#requests == 4 and requests[4].q.destinations.caster.x == 2)
values["pf1at.participants"] = "targets"
open()
manager.click(input, 175, 125)
manager.click(input, 475, 225)
manager.confirm(input)
assert(window.pf1at_map_marked.visible)
manager.click(input, 225, 75)
manager.confirm(input)
assert(#requests == 5 and table.concat(requests[5].q.tokens) == "ac")
values["pf1at.destination"] = "swap"
open()
manager.click(input, 175, 125)
manager.confirm(input)
manager.click(input, 175, 125)
assert(not window.pf1at_map_confirm.visible)
manager.click(input, 475, 225)
assert(window.pf1at_map_confirm.visible)
manager.confirm(input)
assert(#requests == 6 and requests[6].q.destinations.c.x == 3 and requests[6].q.destinations.a.x == 9)
values["pf1at.destination"] = "individual"
open()
manager.click(input, 175, 125)
manager.click(input, 475, 225)
manager.confirm(input)
assert(window.pf1at_map_status.value:find("Destination for Combatant (1/2)", 1, true))
manager.click(input, 225, 125)
manager.confirm(input)
assert(window.pf1at_map_reset.value == "Back" and window.pf1at_map_status.value:find("(2/2)", 1, true))
local submit
Interface.openWindow = function() return { load = function(_, fn) submit = fn end } end
manager.castMarked(input)
assert(submit({ direction = 90, distance = 10 }))
manager.reset(input)
manager.click(input, 325, 125)
manager.confirm(input)
assert(#requests == 6 and window.pf1at_map_confirm.value == "Cast")
manager.confirm(input)
assert(#requests == 7)
local q = requests[7].q
assert(q.anchor == "caster" and q.destinations.a.x == 6 and q.destinations.c.x == 11 and q.destinations.c.y == 4)
local pairsSave = dispatch(swap, true)
pairsSave("a", "failure")
pairsSave("d", "failure")
pairsSave("c", "success")
pairsSave("b", "failure")
assert(#requests == 7)
checks.b.message = "[SUCCESS]"
handlers.clc("caster", "b", checks.b)
assert(#requests == 8 and table.concat(requests[8].q.tokens) == "bd")
assert(requests[8].q.destinations.b.x == 12 and requests[8].q.destinations.d.x == 6)
assert(not requests[8].q.destinations.a and not requests[8].q.destinations.c)
dispatch(swap, false)
checks.b.message = "[SUCCESS]"
handlers.clc("caster", "b", checks.b)
assert(#requests == 9 and table.concat(requests[9].q.tokens) == "acbd")
print("Passed simulated map clicks, Self, Targets, Swap review and Cast handoff")

local selected
local dialog = module("PF1-Spell-Targeting/src/campaign/teleport_direction", {
    degrees = control(), distance = control(), compass = control(), slider = control(), hint = control(), close = noop,
})
dialog.load(50, function(vector) selected = vector; return true end)
for _, point in ipairs({ { 90, 0, 0 }, { 180, 90, 90 }, { 90, 180, 180 }, { 0, 90, 270 }, { 135, 45, 45 } }) do
    dialog.point(point[1], point[2])
    dialog.confirm()
    assert(selected.direction == point[3])
    state.primary = { "caster" }
    local projection = t.project(state, { distance = 10, direction = selected.direction })
    assert(projection.dx == math.floor((point[1]-90)/45 + 0.5))
    assert(projection.dy == math.floor((point[2]-90)/45 + 0.5))
end
dialog.slide(150)
dialog.confirm()
assert(selected.direction == 45 and selected.distance == 25)
dialog.distance.setValue("51")
dialog.confirm()
assert(selected.distance == 25)
dialog.degrees.setValue("-12.5")
dialog.distance.setValue("40.5")
dialog.update()
dialog.confirm()
assert(selected.direction == 347.5 and selected.distance == 40.5)
print("Passed simulated compass and slider input, range limit and fractional edits")

-- Simulate a player picking another player's PC and an NPC. The client can
-- only post intent. The host reads its own action, binds actual native targets
-- and collects both saves before it can submit a request.
local sheet = "charsheet.caster"
action = sheet .. ".spellset.id-1.levels.level2.spells.id-1.actions.id-1"
local ally, npc = "combattracker.list.ally", "combattracker.list.npc"
for id, key in pairs({ [ally] = "a", [npc] = "c" }) do
    local body = MGRegistry.actors[key]
    body.id = id
    MGRegistry.actors[id], tokens[id] = body, tokens[key]
    tokens[key], MGRegistry.actors[key] = nil, nil
    tokens[id].path = id
end
for _, token in pairs(tokens) do token.isVisible = function() return true end end
MGNative = { visibleActor = function(id) return MGRegistry.actors[id], MGRegistry.maps.room end }
CombatManager.getTokenVisibilityFromCT = function(id) return id == npc end
ActorManager.isPC = function(id) return id ~= npc end
ActorManager.isOwner = function(id) return id == "caster" end
ActorManager.getOwner = function(id)
    if id == "caster" or id == sheet then return "owner" end
    if id == ally then return "another" end
end
ActorManager.getCreatureNode = function(id) return id == "caster" and sheet or id end
DB.getChild = function(path, key)
    if path == action and key == "........." then return sheet end
end
DB.isOwner = function(id) return id == sheet end
DB.getOwner = ActorManager.getOwner
DB.getParent = function() return sheet end
DB.setValue = function(node, name, _, value)
    assert(node == sheet and name == "pf1at_teleport_cast")
    values[name] = value
end
local packet, result, onReply, saveRoll, casts = nil, nil, nil, nil, 0
Utility = {
    encodeJSON = function(msg) packet = msg; return "encoded" end,
    decodeJSON = function(value) assert(value == "encoded"); return packet end,
}
OOBManager.registerOOBMsgHandler = function(_, fn) onReply = fn end
Comm.deliverOOBMessage = function(msg, owner)
    assert(owner == "owner" and not msg.tokens and not msg.destinations)
    result = msg
end
SpellManager = { onSpellAction = function(_, path)
    assert(Session.IsHost and path == action)
    casts = casts + 1
    local ids = TargetingManager.getFullTargets("caster")
    assert(ids[1] == ally and ids[2] == npc and #ids == 2)
    local rolls = { { sType = "cast", sActionPath = path }, { sType = "castsave", sDesc = "[FORT DC 15]" } }
    events.onActionPostTargeting("caster", { ids }, rolls)
    for _, id in ipairs(ids) do handlers.cast("caster", id, rolls[1]) end
    saveRoll = { sSaveDesc = rolls[2].sDesc, sResult = "failure" }
end }
local client = module(at .. "teleport_cast")
Session.IsHost = false
client.onTabletopInit()
local function playerCast(mode)
    values["pf1at.destination"], result = mode, nil
    Session.IsHost, PF1SpellTeleportCast = false, client
    assert(manager.start(action, function() error("player must not roll twice") end))
    manager.click(input, 175, 125)
    if mode ~= "swap" then manager.click(input, 475, 225) end
    manager.confirm(input)
    if mode == "swap" then
        manager.click(input, 475, 225)
    else
        manager.click(input, 225, 75)
        if mode == "individual" then
            manager.confirm(input)
            manager.castMarked(input)
            assert(submit({ distance = 15, direction = 180 }))
        end
    end
    manager.confirm(input)
    assert(values.pf1at_teleport_cast == "encoded")
    Session.IsHost, PF1SpellTeleportCast = true, cast
end
inline = false
playerCast("individual")
assert(casts == 0 and #requests == 9)
receive({})
receive({})
assert(casts == 1 and not result and #requests == 9)
events.onSavePostResolve(npc, "caster", saveRoll)
assert(#requests == 9)
saveRoll.sResult = "success"
events.onSavePostResolve(ally, "caster", saveRoll)
events.onSavePostResolve(ally, "caster", saveRoll)
assert(#requests == 10 and not result)
assert(requests[10].q.destinations[npc].y == 7 and not requests[10].q.destinations[ally])
requests[10].finish({ status = "cancelled" })
requests[10].finish({ status = "completed" })
assert(result.status == "cancelled")
onReply(result)
assert(messages[#messages]:find("cancelled"))
inline = true
playerCast("map")
receive({})
assert(casts == 2)
events.onSavePostResolve(ally, "caster", saveRoll)
events.onSavePostResolve(npc, "caster", saveRoll)
assert(result.status == "completed" and #requests == 11)
assert(requests[11].q.destinations[ally].x == 7 and requests[11].q.destinations[npc].x == 13)
playerCast("swap")
receive({})
assert(casts == 3)
events.onSavePostResolve(ally, "caster", saveRoll)
saveRoll.sResult = "success"
events.onSavePostResolve(npc, "caster", saveRoll)
assert(result.status == "resisted" and #requests == 11)
playerCast("swap")
packet.rows[1].x = 999
receive({})
assert(result.status == "rejected" and casts == 3 and #requests == 11)
playerCast("map")
packet.action = "charsheet.other.actions.id-1"
receive({})
assert(result.status == "rejected" and casts == 3 and #requests == 11)
print("Passed mixed-owner player targeting, host-only Cast, save filtering, cancellation and invalid intent")
