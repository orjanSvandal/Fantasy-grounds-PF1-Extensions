-- FGU can evaluate named scripts before globals such as math are available.
-- Load the actual manifest entries in that state, then supply the runtime.
local packages = {
    {"PF1-Auto-Damage", "PF1 Auto Damage"},
    {"PF1-Combat-Rewind", "PF1 Combat Rewind"},
    {"PF1-Map-Geometry-Manager", "PF1 Map & Geometry Manager"},
    {"PF1-Power-Words", "PF1 Power Words"},
    {"PF1-Skill-Checks", "PF1 Skill Checks"},
    {"PF1-Spell-Targeting", "PF1 Spell Targeting"},
    {"PF1-Wall-Draw", "PF1 Wall Draw"},
}
local scripts = 0
for _,package in ipairs(packages) do
    local dir = "extensions/" .. package[1] .. "/src/"
    local handle = assert(io.open(dir .. "extension.xml"))
    local manifest = handle:read("*a")
    handle:close()
    local title = assert(manifest:match("<properties>.-<name>(.-)</name>")):gsub("&amp;", "&")
    local version = assert(manifest:match("<version>(.-)</version>"))
    local announcement, grid
    for name,path in manifest:gmatch('<script name="([^"]+)" file="([^"]+)"') do
        local env = {}
        setfenv(assert(loadfile(dir .. path)), env)()
        setmetatable(env, {__index = _G})
        if path == "scripts/announce_version.lua" then announcement = env end
        if name == "MGGrid" then grid = env end
        scripts = scripts + 1
    end
    if package[1] == "PF1-Map-Geometry-Manager" then
        local map = grid.new({id = "startup"})
        assert(grid.distance(map, grid.point(0,0), grid.point(2,2)) == 15)
    end
    assert(title == package[2], "Unexpected launcher title for " .. package[1])
    local messages = {}
    announcement.Comm = { addChatMessage = function(message) table.insert(messages, message.text) end }
    announcement.onTabletopInit()
    announcement.onTabletopInit()
    assert(#messages == 1 and messages[1] == title .. " v" .. version .. " loaded.", title)
end
print("Passed restricted startup for " .. scripts .. " named scripts and " .. #packages .. " PF1 launcher titles")
