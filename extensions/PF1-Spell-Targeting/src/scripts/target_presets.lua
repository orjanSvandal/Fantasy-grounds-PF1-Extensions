local rootPath = "pf1at_presets"

local function records()
    local root = DB.findNode(rootPath)
    return root and DB.getChildList(root) or {}
end

local function find(name)
    for _, row in ipairs(records()) do
        if DB.getValue(row, "name", ""):lower() == name:lower() then return row end
    end
end

function names()
    local list = {}
    for _, row in ipairs(records()) do
        local name = DB.getValue(row, "name", "")
        if name ~= "" then list[#list + 1] = name end
    end
    table.sort(list)
    return list
end

function read(name)
    local row = name and find(name)
    return row and PF1SpellTargetRules.read(row)
end

function save(name, config)
    if not Session.IsHost then return nil, "The GM saves map presets." end
    if name == "" then return nil, "Enter a name for the preset." end
    local root = DB.createNode(rootPath)
    local row = root and (find(name) or DB.createChild(root))
    if not row then return nil, "Could not save this map preset." end
    DB.setValue(row, "name", "string", name)
    PF1SpellTargetRules.save(row, config)
    return true
end
