-- Simulate an image DB and the two ways a host can get native occluders.
-- Use the actual companion XML and the real manager's redraw/cleanup paths.
local base = "extensions/PF1-Wall-Draw/"
local path = "pf1walldraw.walls.id-00001"
local wall = { map = "image.id-00001.image", manual_map = 1, columns_count = 3, levels = 1,
    selected_column = 2, selected_level = 1, maxhp = 1, size = 50, grid = 50, sight_mode = "Wall" }
local maps = { [path] = wall, [wall.map] = { path = wall.map }, pf1walldraw = {} }
for i, points in ipairs({ "-30,40 20,40", "20,40 70,40", "70,40 100,80" }) do
    wall["columns.c" .. i] = { path = points, col = i, ["panels.p1"] = { hp = 1 } }
end

local record = { path = "image.id-00001" }
local stage, file, imports, nextId = nil, "", 0, 0
local original = "<layer><id>0</id><type>image</type><name>Existing map</name>" ..
    "<occluders><occluder><id>0</id><points>0,0,10,20</points></occluder></occluders></layer>"
local layers = { [0] = original }
local function imageXML()
    local list = {}
    for id = 0, nextId do list[#list + 1] = layers[id] end
    return '<image type="image"><uselos>on</uselos><layers>' .. table.concat(list) ..
        '</layers><tokens><token><id>5</id></token></tokens></image>'
end
local stuck
local env = setmetatable({
    Session = { IsHost = true, RulesetName = "PFRPG" },
    Module = { getModuleInfo = function() return {} end },
    PF1SpellTargeting = { wallPlacementApiVersion = 7, registerWallPlacementProvider = function() return true end,
        hasNativeCasting = function() return false end },
    File = {
        getCampaignFolder = function() return "campaign" end,
        openTextFile = function() return file end,
        saveTextFile = function(_, value) file = "\239\187\191" .. value:gsub("\n", "\r\n") .. "\r\n" end,
    },
    DB = {
        getValue = function(node, field, default) return node[field] or default end,
        setValue = function(node, field, _, value) node[field] = value end,
        getPath = function(node) return node.path end,
        findNode = function(name) return maps[name] end,
        getName = function() return "image" end,
        getParent = function() return record end,
        getChild = function(node, field) return node[field] end,
        createChild = function() stage = { path = "pf1walldraw.id-00001" }; return stage end,
        deleteNode = function(node)
            if node == stage then stage = nil else assert(node == wall); maps[path] = nil end
        end,
        export = function(_, name, tag)
            local data = name == record.path and imageXML() or (name == stage.path and stage.data)
            file = '<root version="4.6"><' .. tag .. '>' .. data .. '</' .. tag .. '></root>'
        end,
    },
    Image = {
        addLayerPaintStroke = function() return 1 end,
        deleteLayer = function(_, id)
            if id == stuck then return false end
            assert(id > 0 and layers[id])
            layers[id] = nil
        end,
    },
}, { __index = _G })

local function script(name)
    local scope = setmetatable({}, { __index = env })
    setfenv(assert(loadfile(base .. "src/scripts/" .. name .. ".lua")), scope)()
    return scope
end
env.PF1WallDrawProfiles = script("wall_profiles")
env.PF1WallDrawGeometry = script("wall_geometry")
env.PF1WallDrawSight = script("wall_sight")
env.PF1WallDrawRender = script("wall_render")
local manager = script("manager_wall_draw")
local reader = {}
setfenv(assert(loadfile("extensions/PF1-Spell-Targeting/src/scripts/target_wall_map.lua")),
    setmetatable(reader, { __index = _G }))()
local function movementBarriers()
    local parsed = assert(reader.parse('<root version="4.6">' .. imageXML() .. '</root>'))
    return parsed.segments
end
manager.onTabletopInit()

local offset, missing = 0, false
local previousLayers, lastImageInsert
function env.Image.addLayer(_, kind, data)
    nextId = nextId + 1
    local body = ""
    if kind == "image" then
        if previousLayers then
            for id in previousLayers:gmatch("%d+") do assert(not layers[tonumber(id)]) end
            previousLayers = nil
        end
        local asset = assert(data.asset:match("^(.-)@PF1 Wall Art$"))
        local xml = assert(io.open(base .. "modules/PF1-Wall-Art/src/" .. asset:gsub("%.png$", ".xml")))
        local metadata = xml:read("*a"):match("<occluders>.-</occluders>")
        xml:close()
        if not metadata then
            assert(asset == "images/walls/stone_wall_v2.png" and data.w * wall.grid == 1)
            metadata = ""
        end
        if missing then metadata = "" end
        local r, scale = math.rad(data.angle), data.w * wall.grid / 128
        local c, s = math.cos(r), math.sin(r)
        body = string.format("<matrix>%g,%g,0,0,%g,%g,0,0,0,0,1,0,%g,%g,0,1</matrix>",
            c * scale, s * scale, -s, c, data.x + offset, -data.y) .. metadata
    end
    layers[nextId] = string.format("<layer><id>%d</id><type>%s</type>%s</layer>", nextId, kind, body)
    -- Record the geometry at image insertion, independently of later deletes.
    if kind == "image" then lastImageInsert = #movementBarriers() end
    return nextId
end

local function check(status, count)
    assert(wall.sight_status == status, wall.sight_status .. " " .. wall.sight_detail)
    local total = 0
    for id in wall.sight_layers:gmatch("%d+") do
        assert(layers[tonumber(id)]:find("<occluder>"))
        total = total + 1
    end
    assert(total == count and not stage and not file:find("<"))
    local expected = 1 + count + (wall.sight_guide >= 0 and 1 or 0)
    for id in pairs(layers) do if id ~= 0 then expected = expected - 1 end end
    assert(expected == 0 and layers[0] == original)
end

-- An export alone suffices for correctly transformed asset metadata, even
-- with no DB.import API. Redraw replaces the previous layers.
-- A single straight wall merges adjacent panels into one layer.
wall.columns_count = 2
assert(manager.redrawWall(path))
check("Native", 1)
local straight = movementBarriers()
assert(#straight == 2 and straight[2].ax == -30 and straight[2].bx == 70)
wall.columns_count = 3
for _, mode in ipairs({ "Wall", "Sight only", "Transparent barrier" }) do
    wall.sight_mode = mode
    assert(manager.redrawWall(path))
    check("Native", 2)
    local segments = movementBarriers()
    if mode == "Sight only" then
        assert(#segments == 1) -- only the existing map wall blocks movement
    else
        assert(#segments == 3 and segments[2].ay == 40 and segments[2].by == 40)
        assert(segments[3].ax == 70 and segments[3].ay == 40 and segments[3].bx == 100 and segments[3].by == 80)
    end
end
-- Track a failed deletion so the next redraw can remove it.
stuck = tonumber(wall.sight_layers:match("%d+"))
assert(not manager.redrawWall(path))
check("Retry", 1)
stuck = nil
assert(manager.changePanel(path, false))
check("Native", 2)
assert(imageXML():find(",-5,-40,0,1", 1, true)) -- shortened to the first intact panel
assert(manager.changePanel(path, true))
assert(imageXML():find(",20,-40,0,1", 1, true))
offset = 5
assert(manager.redrawWall(path))
check("Manual", 0)
assert(wall.sight_guide >= 0 and wall.sight_detail == "Map import unavailable")

local fail
function env.DB.import(_, name)
    local data = assert(file:match('(<image type="image">.-</image>)'))
    if name == stage.path then
        stage.data = fail == "stage" and data:gsub("Existing map", "Changed map") or data
    else
        assert(name == record.path)
        imports = imports + 1
        if fail == "live" then data = data:gsub("allow_vision", "allow_move"); fail = nil end
        for id, body in data:gmatch("<layer><id>(%d+)</id>(.-)</layer>") do
            layers[tonumber(id)] = "<layer><id>" .. id .. "</id>" .. body .. "</layer>"
        end
    end
end
-- Correct a misplaced asset. A host without the optional art module can
-- also use an empty layer and the intact centreline.
assert(manager.redrawWall(path))
check("Native", 1)
assert(imports == 1 and #movementBarriers() == 3)
env.Module = nil
env.Interface = { getAssetSize = function() return 128, 128 end }
offset = 0
assert(manager.redrawWall(path))
check("Native", 2)
missing = true
assert(manager.redrawWall(path))
check("Native", 1)
env.Interface = nil
env.Session.RulesetName = "3.5E"
assert(manager.redrawWall(path))
check("Native", 1)
assert(imageXML():find("-30.000000,-40.000000,70.000000,-40.000000", 1, true))
assert(imageXML():find("70.000000,-40.000000,100.000000,-80.000000", 1, true))
fail = "stage"
assert(manager.redrawWall(path))
check("Manual", 0)
assert(imports == 3 and wall.sight_detail == "LoS staging mismatch")
fail = "live"
assert(manager.redrawWall(path))
check("Manual", 0)
assert(imports == 5 and wall.sight_detail == "LoS update failed") -- includes rollback
wall.sight_mode = "Off"
assert(manager.redrawWall(path))
check("Off", 0)
wall.sight_mode = "Wall"
assert(manager.redrawWall(path))
check("Native", 1)
-- All segments of a ring stay separate. A fully breached wall has no LoS.
local ring = env.PF1WallDrawGeometry.trace({ columns = 3 },
    { shape = "circle", origin = { x = 50, y = 50 }, size = 25 }, 50)
for i, row in ipairs(ring.order) do
    wall["columns.c" .. i].path = env.PF1WallDrawGeometry.encodePath(row.points)
end
assert(manager.redrawWall(path))
check("Native", 1)
local _, count = layers[tonumber(wall.sight_layers)]:gsub("<occluder>", "")
assert(count == 48 and #movementBarriers() == 49)
for i = 1, 3 do wall["columns.c" .. i]["panels.p1"].hp = 0 end
assert(manager.redrawWall(path))
check("Clear", 0)
assert(lastImageInsert == 1)
assert(manager.changePanel(path, true))
check("Native", 1)
-- Module names qualify database paths but never XML field names.
local campaignPath = record.path
local module = "@Sample Maps"
local map = maps[wall.map]
wall.map = wall.map .. module
map.path, maps[wall.map] = wall.map, map
record.path = campaignPath .. module
env.DB.getName = function() return "image" .. module end
local export = env.DB.export
local copy, source
env.DB.createChildAndCopy = function(root, node)
    assert(node == record and root == maps.pf1walldraw and not copy)
    copy = { path = "pf1walldraw.id-00002", data = imageXML() }
    return copy
end
local deleteNode = env.DB.deleteNode
env.DB.deleteNode = function(node)
    if node == copy then copy = nil else deleteNode(node) end
end
env.DB.export = function(filename, target, tag)
    assert(target ~= campaignPath, "Lost the module suffix")
    if target == record or target == record.path then
        if target ~= source then return false end
        target = record.path
    elseif copy and (target == copy or target == copy.path) then
        file = '<root version="5.1"><' .. tag .. '>' .. copy.data .. '</' .. tag .. '></root>'
        return
    end
    return export(filename, target, tag)
end
local before = imports
env.Module = { getModuleInfo = function() return {} end }
env.Session.RulesetName = "PFRPG"
missing = false
source = record.path
assert(manager.redrawWall(path))
check("Native", 16)
source = record
assert(manager.redrawWall(path))
check("Native", 16)
source = nil
assert(manager.redrawWall(path))
check("Native", 16)
assert(not copy and imports == before)
-- A copy can verify native assets, but must never replace the live image.
missing = true
env.Image.addLayerPaintStroke = function() return true end
assert(manager.redrawWall(path))
check("Manual", 0)
assert(not copy and imports == before and wall.sight_detail == "Module LoS unverified")
env.DB.createChildAndCopy = nil
env.Image.addLayerPaintStroke = function(_, _, data) return data.fill ~= nil end
assert(manager.redrawWall(path))
check("Unavailable", 0)
assert(wall.sight_detail == "Map export refused" and imports == before)
env.Session.IsHost = false
assert(not manager.redrawWall(path) and not env.PF1WallDrawSight.available())
env.Session.IsHost = true
assert(manager.removeWall(path))
assert(not maps[path] and next(layers) == 0 and next(layers, 0) == nil)
print("Passed simulated Wall Draw LoS placement, verification, breach, rollback and cleanup")

-- Exercise the three removal routes after a breach on a module image.
-- Native onDelete can run after CoreRPG has already cleared the CT link.
local ctPath = "combattracker.list.id-00005"
local root = {}
maps["pf1walldraw.walls"] = root
local events, notices = {}, {}
local ct, token, deleting, deleted
env.Token = {
    addEventHandler = function(name, callback) events[name] = callback end,
    getToken = function(container, id)
        if container == wall.map and tonumber(id) == 33 then return token end
    end,
}
env.Interface = { findWindow = function() end }
env.EffectManager = { addEffectByTable = function() end }
env.CombatManager = {
    getTokenFromCT = function(node) return env.Token.getToken(node.tokenrefnode, node.tokenrefid) end,
    setCustomPreDeleteCombatantHandler = function(fn) events.preDelete = fn end,
}
env.TokenManager = { linkToken = function(node, replacement)
    assert(node == ct and not replacement)
    node.tokenrefnode, node.tokenrefid = "", ""
end }
env.DB.addHandler = function(_, _, fn) events.wounds = fn end
env.DB.getChildList = function(node)
    if node == root and maps[path] then return { wall } end
    return {}
end
env.DB.getParent = function(node) return node.parent or record end
env.DB.deleteNode = function(node)
    if node == ct then
        assert(maps[ctPath] == ct and ct.tokenrefnode == "")
        maps[ctPath] = nil
    else
        deleteNode(node)
    end
end
env.GameManager = { callEventFunctions = function(event, id)
    notices[#notices + 1] = {event, id, #movementBarriers()}
end }
env.PF1SpellTargeting.hasNativeCasting = function() return true end
local function setup(manual)
    maps[path] = wall
    wall.path, wall.name = path, "Stone"
    wall.layer, wall.sight_layers, wall.sight_guide = -1, "", -1
    wall.manual_map, wall.map_marker, wall.proxy = manual and 1 or 0, manual and 33 or -1, manual and "" or ctPath
    wall["columns.c1"].path = "0,30 50,30"
    wall["columns.c2"].path = "50,30 100,30"
    wall["columns.c3"].path = "100,30 150,30"
    for i = 1, 3 do wall["columns.c" .. i]["panels.p1"].hp = 1 end
    ct = { path = ctPath, pf1wd_wall = path, tokenrefnode = wall.map, tokenrefid = "33",
        pf1wd_hardness_synced = 1 }
    if not manual then maps[ctPath] = ct end
    deleting, deleted, notices = false, false, {}
    token = {
        getId = function() return 33 end,
        getContainerNode = function() return map end,
        getName = function() return "Stone" end,
        setPosition = function() end,
        delete = function()
            assert(not deleting and not deleted)
            deleting = true
            ct.tokenrefnode, ct.tokenrefid = "", ""
            events.onDelete(token)
            deleted = true
        end,
    }
    missing, source = false, record.path
    env.Image.addLayerPaintStroke = function() return true end
    manager = script("manager_wall_draw")
    manager.onTabletopInit()
    assert(manager.redrawWall(path))
    check("Native", 1)
    previousLayers = wall.sight_layers
    assert(manager.changePanel(path, false))
    assert(not previousLayers)
    check("Native", 2)
    assert(#notices == 2 and notices[2][3] == 3)
end
local function cleared()
    assert(lastImageInsert == 1)
    assert(not maps[path] and not maps[ctPath] and deleted)
    assert(next(layers) == 0 and next(layers, 0) == nil and layers[0] == original)
    local last = notices[#notices]
    assert(last[1] == "onPF1WallDrawSightChanged" and last[2] == wall.map and last[3] == 1)
end
for _, ruleset in ipairs({ "PFRPG", "3.5E" }) do
    env.Session.RulesetName = ruleset
    setup(false)
    assert(lastImageInsert == 3)
    assert(manager.removeWall(path))
    cleared()
    setup(false)
    assert(manager.changePanel(path, true))
    assert(lastImageInsert == 2)
    assert(manager.removeWall(path))
    cleared()
    setup(false)
    events.onDelete({getContainerNode = function() return {path = "other"} end, getId = token.getId})
    events.onDelete({getContainerNode = token.getContainerNode, getId = function() return 34 end})
    assert(maps[path] and maps[ctPath])
    env.Session.IsHost = false
    events.onDelete(token)
    env.Session.IsHost = true
    assert(maps[path] and maps[ctPath])
    token.delete()
    cleared()
    -- Also exercise the reverse callback order before native unlinking.
    setup(false)
    deleting = true
    events.onDelete(token)
    deleted = true
    cleared()
    setup(false)
    events.preDelete(ct)
    local lastId = nextId
    ct.wounds = 0
    events.wounds({parent = ct})
    assert(nextId == lastId and maps[ctPath] == ct)
    token.delete()
    maps[ctPath] = nil
    cleared()
    setup(true)
    token.delete()
    cleared()
    setup(true)
    -- A failed temporary layer cleanup stays owned until the next attempt.
    local normalDelete = env.Image.deleteLayer
    local refreshId = nextId + 1
    env.Image.deleteLayer = function(container, id)
        if id ~= refreshId then return normalDelete(container, id) end
    end
    assert(not manager.removeWall(path))
    assert(layers[refreshId] and wall.sight_layers == tostring(refreshId) and not deleted)
    env.Image.deleteLayer = normalDelete
    assert(manager.removeWall(path))
    cleared()
    setup(true)
    -- Simulate a successful native delete call which leaves an invisible layer.
    local remove = env.Image.deleteLayer
    local survivor = tonumber(wall.sight_layers:match("%d+"))
    env.Image.deleteLayer = function(container, id)
        if id == survivor then return end
        return remove(container, id)
    end
    assert(not manager.removeWall(path))
    assert(wall.sight_layers == tostring(survivor) and not deleted and maps[path])
    check("Retry", 1)
    env.Image.deleteLayer = remove
    assert(manager.removeWall(path))
    cleared()
end
print("Passed post-breach manager, token and CT cleanup, silent deletion failure and retry")
