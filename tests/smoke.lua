-- These checks use plain Lua 5.1 and do not load Fantasy Grounds.
local function loadPackage(path)
    local environment = setmetatable({}, { __index = _G })
    local chunk = assert(loadfile("extensions/" .. path))
    setfenv(chunk, environment)()
    return environment
end

local words = loadPackage("PF1-Power-Words/src/scripts/manager_stat_expression.lua")
local function stat(name)
    if name == "S.HD" then return 9 end
    if name == "T.HD" then return 4 end
end
assert(words.condition("[T.HD] >= {_ [S.HD] // 2 _}", stat) == true)
assert(words.condition("[T.HD] >= {_ [S.HD] / 2 _}", stat) == false)
assert(words.number("{_ 1 / 0 _}", stat) == nil)

local target = loadPackage("PF1-Spell-Targeting/src/scripts/target_rules.lua")
assert(target.readSpellRange("Close (25 ft. + 5 ft./2 levels)") == "close")
local mode, feet = target.readSpellRange("1 mile")
assert(mode == "fixed" and feet == 5280)
assert(target.readSpellRange("personal") == "fixed")

local wall = loadPackage("PF1-Wall-Draw/src/scripts/wall_geometry.lua")
local old = assert(wall.decodePath("1,2 3,4"))
assert(old[1].x == 1 and old[2].y == 4 and old[1].z == nil)
local elevated = { { x = 1, y = 2, z = 3 }, { x = 4, y = 5, z = 6 } }
local decoded = assert(wall.decodePath(wall.encodePath(elevated)))
assert(decoded[1].z == 3 and decoded[2].x == 4 and decoded[2].z == 6)
local profile = { length = 10, size = 5, columns = 2 }
local line = { shape = "line", origin = { x = 0, y = 0 }, size = 10, dx = 1, dy = 0 }
local trace = assert(wall.trace(profile, line, 5))
assert(#trace.order == 2 and trace.order[2].points[1].x == 5)
line.size = 11
assert(wall.trace(profile, line, 5) == nil)

print("Passed pure-Lua checks for Power Words, Spell Targeting, and Wall Draw")
dofile("tests/skill_checks_cast.lua")
dofile("tests/map_geometry_startup.lua")
dofile("tests/map_geometry.lua")
dofile("tests/map_geometry_native.lua")
dofile("tests/map_geometry_plans.lua")
dofile("tests/map_geometry_transitions.lua")
dofile("tests/map_geometry_ranged.lua")
dofile("tests/map_geometry_tactical.lua")
dofile("tests/wall_sight.lua")
dofile("tests/player_walls.lua")
