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
PF1MapGeometry = { version = 1 }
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
local south = assert(t.project(state, { distance = 20, direction = 90 }))
assert(south.dx == 0 and south.dy == 4)
state.primary = { "caster" }
local self = assert(t.project(state, { distance = 20, direction = 270 }))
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
checks.b.message = "[FAILURE]"
handlers.clc("caster", "b", checks.b)
handlers.clc("caster", "b", checks.b)
first("c", "failure")
assert(#requests == 1 and table.concat(requests[1].q.tokens) == "c")
assert(PF1MapGeometry.calculateTeleport(requests[1].q).tokens[1].requested.x == 13)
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
assert(#requests == 4 and requests[4].q.position.x == 2)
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
assert(#requests == 5 and messages[#messages]:find("Cast skipped"))
manager.stop(input)
print("Passed simulated map clicks, Self, Targets, Swap review and Cast handoff")

local selected
local dialog = module("PF1-Spell-Targeting/src/campaign/teleport_direction", {
    degrees = control(), distance = control(), compass = control(), slider = control(), hint = control(), close = noop,
})
dialog.load(50, function(vector) selected = vector; return true end)
dialog.point(90, 0)
dialog.slide(150)
dialog.confirm()
assert(selected.direction == 270 and selected.distance == 25)
dialog.distance.setValue("51")
dialog.confirm()
assert(selected.distance == 25)
dialog.degrees.setValue("-12.5")
dialog.distance.setValue("40.5")
dialog.update()
dialog.confirm()
assert(selected.direction == 347.5 and selected.distance == 40.5)
print("Passed simulated compass and slider input, range limit and fractional edits")

-- Switch to a second controller instance for the caster client. The GM
-- forwards the final save only to the common PC owner.
local hostSave, receive = events.onSavePostResolve
Session.IsHost = false
OOBManager.registerOOBMsgHandler = function(_, fn) receive = fn end
local client = module(at .. "teleport_cast")
client.onTabletopInit()
local rolls = { { sType = "cast" }, { sType = "castsave", sDesc = "[FORT DC 15]" } }
client.dispatch(self, function()
    events.onActionPostTargeting("caster", { { "caster" } }, rolls)
    handlers.cast("caster", "caster", rolls[1])
    return true
end)
assert(#requests == 5)
local reply
Comm.deliverOOBMessage = function(msg, owner) assert(owner == "owner"); reply = msg end
Session.IsHost = true
hostSave("caster", "caster", { sSaveDesc = rolls[2].sDesc, sResult = "failure" })
MGNative = { visibleActor = function(id) return MGRegistry.actors[id], MGRegistry.maps.room end }
Session.IsHost = false
receive(reply)
receive(reply)
assert(#requests == 6)
print("Passed simulated private save reply and duplicate delivery")
