-- The saved field is a string. Blank means no additional limit and zero is
-- a real limit. Keep the numeric control's blank sentinel out of the DB.
local node, path
local syncing = false

local function refresh()
    local text = DB.getValue(node, "mg_target_distance")
    local distance = tonumber(text)
    if text == nil and DB.getValue(node, "mg_nearest", 0) == 0 then
        distance = 30
    end
    syncing = true
    setValue(distance or -1)
    syncing = false
end

function onInit()
    super.onInit()
    node = window.getDatabaseNode()
    if not node then setReadOnly(true) return end
    setReadOnly(DB.isReadOnly(node) or not (Session.IsHost or DB.isOwner(node)))
    path = DB.getPath(node, "mg_target_distance")
    DB.addHandler(path, "onUpdate", refresh)
    refresh()
end

function onClose()
    if path then DB.removeHandler(path, "onUpdate", refresh) end
end

function onValueChanged()
    if not node or syncing or isReadOnly() then return end
    local value = getValue()
    DB.setValue(node, "mg_target_distance", "string", value < 0 and "" or tostring(value))
end

-- Apply a fresh weapon's displayed default only when the user opts in.
function enableDefault()
    if node and getValue() == 30 and DB.getValue(node, "mg_target_distance") == nil then
        onValueChanged()
    end
end

function onDoubleClick()
    if not isReadOnly() then setValue(-1) end
    return true
end
