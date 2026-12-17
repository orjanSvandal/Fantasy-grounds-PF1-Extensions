local function trim(text)
    return text:match("^%s*(.-)%s*$")
end

local function splitSkill(text)
    local name, specialty = text:match("^(.-)%s*%((.+)%)$")
    if not name then name, specialty = text:match("^([^:]+):%s*(.+)$") end
    return trim(name or text), trim(specialty or "")
end

local function skills(actor)
    local entries = {}
    local creature = actor and ActorManager.getCreatureNode(actor)
    if not creature then return entries end
    -- An untrained PC skill can omit its rank field. NPC stat-block bonuses
    -- do not supply ranks, so only explicit NPC rank fields are usable.
    local default = ActorManager.isPC(actor) and 0 or nil
    for _, row in ipairs(DB.getChildList(creature, "skilllist") or {}) do
        local rank = DB.getValue(row, "ranks", default)
        local name, specialty = splitSkill(DB.getValue(row, "label", ""))
        if name ~= "" and type(rank) == "number" and rank >= 0 and rank < math.huge then
            local savedSpecialty = trim(DB.getValue(row, "sublabel", ""))
            if savedSpecialty ~= "" then specialty = savedSpecialty end
            local label = specialty ~= "" and (name .. " (" .. specialty .. ")") or name
            entries[label] = rank
        end
    end
    return entries
end

function names(actor)
    local result = {}
    for name in pairs(skills(actor)) do result[#result + 1] = name end
    table.sort(result, function(a, b) return a:lower() < b:lower() end)
    return result
end

function ranks(actor, name)
    if not name or name == "" then return nil, "Choose a skill in Area Targets." end
    local value = skills(actor)[name]
    if value ~= nil then return value end
    return nil, "No skill ranks are available for " .. name .. ". Choose a skill in Area Targets."
end
