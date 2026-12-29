-- Exercise the editor adapter against the existing string storage contract.
local root = "extensions/PF1-Map-Geometry-Manager/src/campaign/"
local xml = assert(io.open(root .. "ranged.xml")):read("*a")
local checkbox = assert(xml:match('<button_checkbox name="mg_nearest".-<script>(.-)</script>'))
local function open(data, owner, host)
    local value, readonly, handler
    local window = { getDatabaseNode = function() return data end }
    local field = {
        window = window, super = { onInit = function() end },
        Session = { IsHost = host },
        setReadOnly = function(v) readonly = v end,
        isReadOnly = function() return readonly end,
        getValue = function() return value end,
        DB = {
            getValue = function(n, k, d) return n[k] or d end,
            getPath = function(_, k) return k end,
            isOwner = function() return owner end,
            isReadOnly = function(n) return n.locked end,
            addHandler = function(_, _, f) handler = f end,
            removeHandler = function(_, _, f) assert(handler == f); handler = nil end,
            setValue = function(n, k, kind, v)
                assert(kind == "string" and k == "mg_target_distance" and type(v) == kind)
                assert(not readonly and n[k] ~= v)
                n[k] = v
                handler()
            end,
        },
    }
    window.mg_distance = field
    function field.setValue(v)
        if v ~= value then value = v; field.onValueChanged() end
    end
    setfenv(assert(loadfile(root .. "clear_shot_distance.lua")), setmetatable(field, {__index = _G}))()
    local box = {window = window, getValue = function() return data.mg_nearest end}
    setfenv(assert(loadstring(checkbox)), box)()
    field.onInit()
    function field.toggle(v)
        data.mg_nearest = v
        box.onValueChanged()
    end
    return field
end

local fresh = {}
local f = open(fresh, true, false)
assert(f.getValue() == 30 and not fresh.mg_nearest and not fresh.mg_target_distance)
f.toggle(1)
assert(fresh.mg_target_distance == "30")
f.setValue(1234)
assert(fresh.mg_target_distance == "1234")
f.setValue(0)
assert(fresh.mg_target_distance == "0")
f.onDoubleClick()
assert(fresh.mg_target_distance == "")
f.toggle(0)
f.toggle(1)
assert(fresh.mg_target_distance == "")
f.onClose()
for _, saved in ipairs({"", "0", "5.5", "0042", "1200"}) do
    local data = {mg_target_distance = saved, mg_range_steps = 3}
    local field = open(data, false, true)
    field.toggle(1)
    assert(data.mg_target_distance == saved and data.mg_range_steps == 3)
    assert(field.getValue() == (tonumber(saved) or -1))
    field.onClose()
end
local legacy = {mg_nearest = 1}
assert(open(legacy, true, false).getValue() == -1 and legacy.mg_target_distance == nil)
local observer = open(fresh, false, false)
observer.setValue(22)
assert(observer.isReadOnly() and fresh.mg_target_distance == "")
assert(open({locked = true}, true, true).isReadOnly())
print("Clear shot editor defaults, saved values, blank, zero and permissions passed")
