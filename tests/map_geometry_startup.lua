-- FGU can evaluate named scripts before globals such as math are available.
-- Load the map extension in that state, then supply the runtime.
local dir = "extensions/PF1-Map-Geometry-Manager/src/"
local handle = assert(io.open(dir .. "extension.xml"))
local manifest = handle:read("*a")
handle:close()
local title = assert(manifest:match("<properties>.-<name>(.-)</name>")):gsub("&amp;", "&")
local version = assert(manifest:match("<version>(.-)</version>"))
assert(title == "PF1 Map & Geometry Manager")

local scripts = {}
for name,path in manifest:gmatch('<script name="([^"]+)" file="([^"]+)"') do
    local env = {}
    setfenv(assert(loadfile(dir .. path)), env)()
    scripts[name] = env
end
for _,env in pairs(scripts) do setmetatable(env, {__index = _G}) end

local grid = scripts.MGGrid
local map = grid.new({id = "startup"})
assert(grid.distance(map, grid.point(0,0), grid.point(2,2)) == 15)

local messages = {}
scripts.MGVersion.Comm = { addChatMessage = function(message) table.insert(messages, message.text) end }
scripts.MGVersion.onTabletopInit()
scripts.MGVersion.onTabletopInit()
assert(#messages == 1 and messages[1] == title .. " v" .. version .. " loaded.")
print("Passed restricted startup and launcher title checks for " .. title)
