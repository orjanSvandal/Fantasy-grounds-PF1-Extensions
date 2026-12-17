local function measure(base, rate, every, minimum)
    return { base = base or 0, rate = rate or 0, every = every or 1, minimum = minimum or 0 }
end

local function panels(edge, perLevel, fixed)
    return measure((fixed or 0)*edge^2, (perLevel or 1)*edge^2)
end

local function curtain(style, sight)
    return { edge = 5, height = measure(20), length = measure(0, 20), radius = measure(0, 5, 2),
        style = style, sight = sight }
end

local function ice(style)
    return { edge = 10, height = measure(10), area = panels(10), radius = measure(3, 1),
        ringHeight = measure(3, 1), thickness = measure(0, 1), hpPerInch = 3,
        breakDC = measure(15, 1), style = style, sight = "Wall" }
end

local presets = {
    ["wall of stone"] = { edge = 5, height = measure(5), area = panels(5), thickness = measure(0, 1, 4, 1),
        canHalve = true, hpPerInch = 15, hardness = 8, breakBase = 20, breakPerInch = 2,
        form = "Shapable", style = "stone", sight = "Wall" },
    ["wall of iron"] = { edge = 5, height = measure(10), area = panels(5), thickness = measure(0, 1, 4, 1),
        canHalve = true, hpPerInch = 30, hardness = 10, breakBase = 25, breakPerInch = 2, style = "iron", sight = "Wall" },
    ["wall of ice"] = ice("ice"),
    ["holy ice"] = ice("holy_ice"),
    ["unholy ice"] = ice("unholy_ice"),
    ["wall of force"] = { edge = 10, height = measure(10), area = panels(10), hpPerLevelPF1 = 20,
        hardnessPF1 = 30, style = "force", sight = "Transparent barrier" },
    ["wall of fire"] = curtain("fire", "Sight only"),
    ["wall of sound"] = curtain("sound"),
    ["wall of blindness/deafness"] = curtain("blindness"),
    ["blade barrier"] = curtain("blades"),
    ["wall of brine"] = { edge = 5, height = measure(0, 5), length = measure(0, 10), thickness = measure(60),
        form = "Shapable", style = "brine" },
    ["wind wall"] = { edge = 5, height = measure(0, 5), length = measure(0, 10), thickness = measure(24),
        form = "Shapable", style = "wind" },
    ["wall of mist"] = { edge = 5, height = measure(20), length = measure(0, 10), thickness = measure(12), style = "mist" },
    ["wall of nausea"] = { edge = 10, height = measure(10), area = panels(10), style = "nausea" },
    ["wall of split illumination"] = { edge = 5, height = measure(10), length = measure(0, 5), style = "split", sight = "Sight only" },
    ["wall of light"] = { edge = 5, height = measure(10), length = measure(0, 5), style = "light", sight = "Sight only" },
    ["wall of silver"] = { edge = 5, height = measure(20), length = measure(0, 20), style = "silver" },
    ["wall of bone"] = { edge = 5, height = measure(10), area = panels(5), thickness = measure(0, 1, 4, 1),
        canHalve = true, hpPerInch = 7, hardness = 4, breakBase = 15, breakPerInch = 2,
        form = "Shapable", style = "bone", sight = "Wall" },
    ["wall of clockwork"] = { edge = 5, height = measure(10), area = panels(5), thickness = measure(0, 1, 4, 1),
        canHalve = true, hpPerInch = 30, hardness = 9, breakBase = 25, breakPerInch = 2, style = "clockwork", sight = "Sight only" },
    ["wall of ectoplasm"] = { edge = 10, height = measure(10), area = panels(10), thickness = measure(0, 1),
        radius = measure(0, 1), ringHeight = measure(0, 1), hpPerInch = 2, style = "ectoplasm", sight = "Wall" },
    ["wall of lava"] = { edge = 5, height = measure(5), area = panels(5), thickness = measure(0, 1, 4, 1),
        hp = 90, hardness = 4, form = "Shapable", style = "lava", sight = "Sight only" },
    ["wall of thorns"] = { edge = 10, height = measure(10), area = panels(10), thickness = measure(120),
        canHalve = true, form = "Shapable", style = "thorns", sight = "Wall" },
    ["wall of suppression"] = { edge = 5, height = measure(5), area = panels(5, 2), thickness = measure(60),
        form = "Shapable", style = "suppression" },
    ["expeditious construction"] = { edge = 5, height = measure(3), length = measure(0, 10, 3, 10), thickness = measure(36),
        form = "Shapable", style = "earth" },
    ["stone shield (oread)"] = { edge = 5, height = measure(5), length = measure(5), thickness = measure(1),
        hp = 15, hardness = 8, style = "shield" },
    ["campfire wall"] = { edge = 5, height = measure(40), radius = measure(20), form = "Circle",
        style = "campfire", sight = "Sight only" },
    ["blast barrier"] = { edge = 5, height = measure(10), length = measure(20), thickness = measure(12), hp = 5,
        hpMode = "Per caster level", hpScope = "Whole wall", style = "rubble", sight = "Wall" },
    ["night of blades"] = { edge = 5, height = measure(10), length = measure(0, 10), style = "night" },
    ["illusory wall"] = { edge = 5, height = measure(10), length = measure(10), thickness = measure(12), style = "illusion" },
    ["scintillating wall"] = { edge = 10, height = measure(10), area = panels(10), style = "scintillating" },
    ["augmenting wall"] = { edge = 10, height = measure(20), area = panels(10), style = "augmenting" },
    ["flesh wall"] = { edge = 5, height = measure(10), area = panels(5), thickness = measure(24),
        hp = 12, form = "Shapable", style = "flesh", sight = "Wall" },
    ["rampart"] = { edge = 5, height = measure(10), length = measure(0, 10, 2), radius = measure(3, 1),
        thickness = measure(60), hp = 180, breakDC = measure(60), style = "rampart", sight = "Wall" },
    ["prismatic wall"] = { edge = 5, height = measure(0, 2), length = measure(0, 4), style = "prismatic", sight = "Sight only" },
}
presets["stone shield"] = presets["stone shield (oread)"]

local function nameKey(name)
    return (name or ""):gsub("%s*%b[]", ""):lower():match("^%s*(.-)%s*$")
end

function matchesSpell(name)
    local key = nameKey(name)
    return presets[key] ~= nil or key:match("^wall%s+of%s+%S") ~= nil
end

local steps = { one = 1, two = 2, three = 3, four = 4, five = 5, six = 6 }
local function levelStep(tail)
    local levels = tail:match("^[%.%s%-]*/%s*(.*)") or tail:match("^[%.%s%-]*per%s+(.*)")
    if not levels then return end
    levels = levels:gsub("^caster%s+", ""):gsub("^(%w+)%s+caster%s+", "%1 ")
    local rest = levels:match("^levels?%f[%A](.*)")
    if rest then return 1, rest end
    local count
    count, rest = levels:match("^(%w+)%s+levels?%f[%A](.*)")
    if count then return tonumber(count) or steps[count], rest end
end

local function normalize(text)
    return (text or ""):lower():gsub("<[^>]+>", " "):gsub("[\r\n]", " "):gsub("–", "-"):gsub("‑", "-")
end

local function inferDimension(text, label, unitKind)
    for value, unit, after in text:gmatch("(%d+%.?%d*)[%s%-]*(%a+)%.?()") do
        local feet = unit == "ft" or unit == "foot" or unit == "feet"
        local inches = unit == "in" or unit == "inch" or unit == "inches"
        if (feet or inches) and (unitKind == "inches" or feet) then
            local tail = text:sub(after)
            local every, rest = levelStep(tail)
            local descriptor, suffix = (rest or tail):match("^[%.%s%-]*(%a+)(.*)")
            if label[descriptor] then
                every = every or levelStep(suffix)
                local amount = tonumber(value)*(unitKind == "inches" and feet and 12 or 1)
                return every and measure(0, amount, every) or measure(amount)
            end
        end
    end
end

function presetFor(name, statLine, description)
    local known = presets[nameKey(name)]
    if known then return known end
    local text = normalize(statLine)
    local prose = normalize(description)
    local width = { long = true, wide = true, length = true }
    local tall = { high = true, tall = true, height = true }
    local edge, suffix = text:match("(%d+)[%s%.%-]*f[to][o]?t?[%s%.%-]*squares?%f[%A](.*)")
    edge = tonumber(edge)
    local every = edge and levelStep(suffix)
    return { edge = edge or 5, form = "Shapable", style = "stone", sight = "Off",
        area = every and measure(0, edge^2, every),
        length = inferDimension(text, width) or inferDimension(prose, width) or measure(),
        height = inferDimension(text, tall) or inferDimension(prose, tall) or measure(edge or 5),
        thickness = inferDimension(text, { thick = true }, "inches") or inferDimension(prose, { thick = true }, "inches") }
end

local function nonNegative(value)
    return type(value) == "number" and value >= 0 and value < math.huge
end

local function eval(value, cl, extra)
    if not value or not (nonNegative(value.base) and nonNegative(value.rate) and nonNegative(value.every)
        and value.every >= 1 and value.every % 1 == 0 and nonNegative(value.minimum)) then return end
    local result = math.max(value.minimum, value.base + value.rate*math.floor(cl/value.every) + (extra or 0))
    if nonNegative(result) then return result end
end

function manualPreset(units)
    return { edge = units, form = "Shapable", style = "stone", sight = "Wall",
        length = measure(4*units), height = measure(2*units), thickness = measure(units/5), radius = measure(2*units) }
end

function displayThickness(thickness)
    return nonNegative(thickness) and thickness or 0
end

function defaultStats(preset)
    if preset.hpPerLevelPF1 and Session.RulesetName == "PFRPG" then
        return preset.hpPerLevelPF1, "Per caster level", preset.hardnessPF1, "Whole wall"
    end
    if preset.hpPerInch then return preset.hpPerInch, "Per inch of thickness", preset.hardness or 0, "Per section" end
    return preset.hp or 0, preset.hpMode or "Fixed", preset.hardness or 0, preset.hpScope or "Per section"
end

local formulaKeys = { "length", "height", "thickness", "radius" }
local measureKeys = { "base", "rate", "every", "minimum" }
local settingKeys = { "form", "edge", "lengthMode", "radiusMode", "thin", "hp", "hpMode", "hpScope", "hardness", "sight" }

local function breakFormula(base, rate, every, minimum, perInch)
    local formula = measure(base, rate, every, minimum)
    formula.perInch = perInch or 0
    return formula
end

-- Persist the original spell allowance and express it in feet for the current
-- height. A saved custom length continues to use its own feet-based formula.
function lengthFormula(preset, casterLevel, fields)
    if fields.lengthMode ~= "Area budget" then return fields.length end
    local cl = nonNegative(casterLevel) and math.floor(casterLevel) or 0
    local height = eval(fields.height, cl)
    local allowance = fields.length
    if not height or height <= 0 or not eval(allowance, cl) then return end
    local factor = (fields.thin == 1 and preset.canHalve and 2 or 1)/height
    local length = measure(allowance.base*factor, allowance.rate*factor, allowance.every, allowance.minimum*factor)
    if eval(length, cl) then return length end
end

function defaults(preset, level)
    local hp, hpMode, hardness, hpScope = defaultStats(preset)
    local height = preset.height
    if preset.area and not (preset.radius and preset.form == "Circle") and level >= 1 then
        height = measure(math.min(eval(height, level), (eval(preset.area, level) or 0)/preset.edge))
    end
    local dc = preset.breakDC or measure(preset.breakBase)
    return { form = preset.form or "Straight", edge = preset.edge,
        lengthMode = preset.area and "Area budget" or "Formula", length = preset.area or preset.length or measure(),
        height = height, thickness = preset.thickness or measure(),
        radiusMode = preset.radius and "Formula" or "From length", radius = preset.radius or measure(),
        thin = 0, hp = hp, hpMode = hpMode, hpScope = hpScope, hardness = hardness, sight = preset.sight or "Off",
        breakDC = breakFormula(dc.base, dc.rate, dc.every, dc.minimum, preset.breakPerInch) }
end

function readSettings(spell, preset, level)
    local settings = defaults(preset, level)
    if not spell or DB.getValue(spell, "pf1wd.saved", 0) ~= 1 then return settings end
    for _, key in ipairs(settingKeys) do settings[key] = DB.getValue(spell, "pf1wd." .. key, settings[key]) end
    for _, field in ipairs(formulaKeys) do
        local stored = {}
        for _, key in ipairs(measureKeys) do
            stored[key] = DB.getValue(spell, "pf1wd." .. field .. "_" .. key, settings[field][key])
        end
        settings[field] = stored
    end
    local legacy = DB.getValue(spell, "pf1wd.breakDC", -1)
    if DB.getValue(spell, "pf1wd.breakDC_base", -1) == -1 and nonNegative(legacy) then
        settings.breakDC = breakFormula(legacy)
    end
    for key, default in pairs(settings.breakDC) do
        settings.breakDC[key] = DB.getValue(spell, "pf1wd.breakDC_" .. key, default)
    end
    return settings
end

function saveSettings(spell, settings)
    for _, key in ipairs(settingKeys) do DB.setValue(spell, "pf1wd." .. key, type(settings[key]), settings[key]) end
    for _, field in ipairs(formulaKeys) do
        for _, key in ipairs(measureKeys) do DB.setValue(spell, "pf1wd." .. field .. "_" .. key, "number", settings[field][key]) end
    end
    for key, value in pairs(settings.breakDC) do DB.setValue(spell, "pf1wd.breakDC_" .. key, "number", value) end
    DB.setValue(spell, "pf1wd.saved", "number", 1)
end

function placementProfile(preset, casterLevel, fields)
    local cl = nonNegative(casterLevel) and math.floor(casterLevel) or 0
    for _, key in ipairs(formulaKeys) do
        if not eval(fields[key], cl) then return nil, "Enter non-negative amounts and whole positive caster-level steps." end
    end
    local height = eval(fields.height, cl)
    local size = fields.edge
    if not nonNegative(size) or size <= 0 then return nil, "Enter a positive section size." end
    if not height or height <= 0 then return nil, "Enter a height formula that gives a positive result." end
    local thickness = eval(fields.thickness, cl)
    if not thickness then return nil, "Enter a valid thickness formula." end
    local thin = fields.thin == 1 and preset.canHalve
    if thin then thickness = thickness/2 end

    local length = eval(lengthFormula(preset, cl, fields), cl)
    if not length then return nil, "Enter a valid length formula." end
    local radius
    if fields.form == "Circle" then
        radius = fields.radiusMode == "From length" and length/(2*math.pi) or eval(fields.radius, cl)
        if not radius or radius <= 0 then return nil, "Enter a radius or length formula that gives a positive result." end
        length = 2*math.pi*radius
    end
    if not nonNegative(length) or length <= 0 then return nil, "Enter a length formula that gives a positive result." end
    local levels = math.ceil(height/size - 0.000000001)
    local columns = math.ceil(length/size - 0.000000001)
    local count = levels*columns
    if not nonNegative(count) or levels < 1 or columns < 1 then return nil, "Enter a valid number of wall sections." end

    local hp, hardness = fields.hp, fields.hardness
    if not nonNegative(hp) or not nonNegative(hardness) or hardness % 1 ~= 0 then
        return nil, "Enter non-negative HP and whole-number hardness."
    end
    local multiplier = fields.hpMode == "Per caster level" and cl
        or (fields.hpMode == "Per inch of thickness" and thickness or 1)
    hp = math.floor(hp*multiplier)
    if not nonNegative(hp) then return nil, "Enter a valid HP calculation." end
    local dc = fields.breakDC
    local breakDC = dc and nonNegative(dc.perInch) and eval(dc, cl, dc.perInch*thickness)
    if not nonNegative(breakDC) then return nil, "Enter a non-negative Break DC formula with a whole positive caster-level step." end
    return { size = size, height = height, length = length, count = count, levels = levels, columns = columns, maxLength = length,
        thickness = thickness, hp = math.max(1, hp), hardness = hardness, breakDC = breakDC, manualDamage = hp == 0,
        sharedHP = hp > 0 and fields.hpScope == "Whole wall", form = fields.form, radius = radius,
        style = preset.style, sight = fields.sight }
end
