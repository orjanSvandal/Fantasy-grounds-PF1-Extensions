local headers = { range = "range", area = "area", target = "targets", targets = "targets", ["target(s)"] = "targets",
    effect = "effect", duration = "duration", save = "save", ["saving throw"] = "save", ["saving throws"] = "save" }
local targetNouns = { ally = true, allies = true, animal = true, animals = true, creature = true, creatures = true,
    enemy = true, enemies = true, foe = true, foes = true, humanoid = true, humanoids = true, object = true,
    objects = true, spellcaster = true, spellcasters = true, subject = true, subjects = true, target = true,
    targets = true, undead = true }

local function clean(text)
    if type(text) ~= "string" then return "" end
    return text:gsub("&amp;", "&"):gsub("&nbsp;", " "):gsub("&#160;", " "):gsub("\194\160", " ")
        :gsub("&[nm]dash;", "-"):gsub("&#821[12];", "-")
        :gsub("–", "-"):gsub("—", "-"):gsub("‑", "-"):match("^%s*(.-)%s*$")
end

local function present(text)
    local value = clean(text)
    if value ~= "" then return value end
end

-- Older modules and spell formatting extensions may carry stat lines only in
-- the description. Read labeled fields, never arbitrary mentions in prose.
local function readHeaders(text, fields)
    if type(text) ~= "string" or text == "" then return end
    local lines = clean(text):gsub("<[bB][rR][^>]*>", "\n"):gsub("</[pPhH]>", "\n")
    lines = lines:gsub("<[bB]>%s*([%a%s%(%)]+)%s*:?%s*</[bB]>", function(label)
        local key = clean(label):lower()
        if headers[key] or key == "description" or key == "spell resistance" then
            return "\n" .. label .. " "
        end
        return label
    end):gsub("<[^>]+>", "")
    for line in lines:gmatch("[^;\r\n]+") do
        local part = clean(line)
        local lower = part:lower()
        if lower:match("^description%f[%A]") then break end
        local saveStart = lower:match("^saving%s+throws?%f[%A]%s*:?%s*()")
        if saveStart then
            fields.save = fields.save or present(part:sub(saveStart))
        else
            local label, value = part:match("^([%a%(%)]+)%s*:%s*(.*)$")
            if not label then label, value = part:match("^([%a%(%)]+)%s+(.+)$") end
            local key = label and headers[label:lower()]
            if key and not fields[key] then fields[key] = present(value) end
        end
    end
end

local function readSharedFields(spell, fields)
    fields.shared = true
    fields.rangeText = fields.range
    local range = fields.range:lower()
    if range:match("^self%f[%A]") then
        fields.range = "Personal"
        fields.area = fields.area or range:match("^self%s*%(([^)]+)%)")
    end
    if fields.duration then
        fields.duration = fields.duration:gsub("^[Cc]oncentration%s*,%s*", "")
    end
    if fields.area or fields.targets or fields.effect then return end
    local description = clean(DB.getValue(spell, "description", "")):gsub("<[^>]+>", " "):lower()
    if description == "" then
        description = clean(DB.getValue(spell, "description_full", "")):gsub("<[^>]+>", " "):lower()
    end
    local dimensions = "(%d+[%s%-]+foot[%s%-]+"
    for _, shape in ipairs({ "radius", "cone", "line", "sphere", "cube" }) do
        local area = description:match(dimensions .. shape .. "%f[%A])")
        if area then
            fields.area = area
            break
        end
    end
end

function readInformation(spell, shared)
    if not spell then return { range = "" } end
    local fields = {
        range = present(DB.getValue(spell, "range", "")),
        area = present(DB.getValue(spell, "area", "")),
        targets = present(DB.getValue(spell, "targets", "")) or present(DB.getValue(spell, "target", "")),
        effect = present(DB.getValue(spell, "effect", "")),
        duration = present(DB.getValue(spell, "duration", "")),
        save = present(DB.getValue(spell, "save", "")) or present(DB.getValue(spell, "savingthrow", "")),
        school = clean(DB.getValue(spell, "school", "")):lower(),
    }
    -- PFRPG Spellbook Extended shares Effect between several stat lines.
    -- Prefer the editable spell fields to the formatted reference copy.
    if not fields.range or not fields.duration or not fields.save or not (fields.area or fields.targets) then
        local summary = {}
        readHeaders(DB.getValue(spell, "description", ""), summary)
        readHeaders(DB.getValue(spell, "description_full", ""), summary)
        fields.range = fields.range or summary.range
        fields.duration = fields.duration or summary.duration
        fields.save = fields.save or summary.save
        if not (fields.area or fields.targets or fields.effect) then
            fields.area, fields.targets, fields.effect = summary.area, summary.targets, summary.effect
        end
        fields.effectHeader = summary.area and "area" or summary.targets and "targets" or summary.effect and "effect"
    end
    fields.range = fields.range or ""
    if shared then readSharedFields(spell, fields) end
    return fields
end

local function word(text, value)
    return text:find("%f[%a]" .. value .. "%f[%A]") ~= nil
end

local function effectListsTargets(info)
    if info.effectHeader then return info.effectHeader == "targets" end
    local text = clean(info.effect):lower()
    if text == "you" or text == "yourself" or word(text, "touched") then return true end
    local subschool = (info.school or ""):match("^conjuration%s*%(%s*(%a+)")
    if subschool == "summoning" or subschool == "calling" then return false end
    -- A shared Effect field can contain an unlabelled target description.
    local subject = text:match("^[^;,(]*")
    for noun in subject:gmatch("%a+") do
        if targetNouns[noun] then return true end
    end
    return false
end

function defaultFaction(info, shape)
    if shape ~= "targets" or info.area or not (info.targets or effectListsTargets(info)) then return "all" end
    return word(clean(info.save):lower(), "harmless") and "allies" or "enemies"
end

function isSpread(info)
    return word((info.area or ""):lower(), "spread") or word((info.effect or ""):lower(), "spread")
        or word((info.targets or ""):lower(), "spread")
end

local function shapeOf(text)
    if word(text, "ring") or word(text, "ringed") then return end
    local direction = text:gsub("%f[%a]line%s+of%s+sight%f[%A]", ""):gsub("%f[%a]line%s+of%s+effect%f[%A]", "")
    local cone = direction:find("%f[%a]cone%f[%A]")
    local line = direction:find("%f[%a]line%f[%A]")
    if line or cone then return (line and (not cone or line < cone)) and "line" or "cone" end
    if word(text, "burst") then return "burst" end
    if word(text, "radius") or word(text, "diameter") or word(text, "spread") or word(text, "emanation")
        or word(text, "circle") or word(text, "sphere") or word(text, "spherical") or word(text, "cylinder") then
        return "circle"
    end
end

local function number(text)
    return PF1SpellTargetRules.parseNumber(text)
end

function targetSpacing(info)
    local text = clean(info.targets or info.area or info.effect):lower()
    local clause = text:match("no%s+two%f[%A]([^;]*)")
    if clause then
        local distance = clause:match("more%s+than%s+(.+)%s+apart%f[%A]")
            or clause:match("farther%s+than%s+(.+)%s+apart%f[%A]")
            or clause:match("further%s+than%s+(.+)%s+apart%f[%A]")
        local mode, feet = PF1SpellTargetRules.readSpellRange(distance)
        if mode == "fixed" and feet > 0 then return feet, "pairwise" end
    end
    local distance, anchor = text:match("%f[%a]within%s+([%d%.,]+[%s%-]*%a+)%.?%s+of%s+the%s+(%a+)%s+target%f[%A]")
    if anchor == "primary" or anchor == "first" then
        local mode, feet = PF1SpellTargetRules.readSpellRange(distance)
        if mode == "fixed" and feet > 0 then return feet, "primary" end
    end
end

local function cubeArea(text)
    if not text:find("%(%s*s%s*%)") then return end
    local amount, edge, unit, tail = text:match("^(%w+)%s+([%d%.,]+)[%s%.%-]*(%a+)[%.%s%-]+cubes?%f[%A](.*)")
    if not amount then return end
    local count = number(amount)
    local _, feet = PF1SpellTargetRules.readSpellRange(edge .. " " .. unit)
    if count == nil or count <= 0 or not feet or feet <= 0 then return end
    local step = PF1SpellTargetRules.levelStep(tail)
    return { shape = "cubes", origin = "point", sizeMode = "fixed", sizeFixed = feet,
        countMode = step and "cl" or "fixed", countFixed = count,
        countStep = step or 1, countMultiplier = step and count or 1 }
end

local radiusWords = { radius = 1, diameter = 0.5, burst = 1, spread = 1, emanation = 1, circle = 1, sphere = 1 }
local lengthWords = { length = 1, long = 1 }

local function areaDimensions(text, shape)
    local size, mode, explicit, sizeStep
    local labels = (shape == "line" or shape == "cone") and lengthWords or radiusWords
    for first, digits, unit, last in text:gmatch("()(%d[%d.,]*)[%s%.%-]*([%a]+)()") do
        local _, feet = PF1SpellTargetRules.readSpellRange(digits .. " " .. unit)
        if feet and feet > 0 then
            local after = text:sub(last)
            local step, remainder = PF1SpellTargetRules.levelStep(after)
            local nextWord, tail = (remainder or after):match("^[%.%s%-]*(%a+)(.*)$")
            if nextWord == "in" then nextWord, tail = tail:match("^%s+(%a+)(.*)$") end
            local before = text:sub(1, first - 1):gsub("[%s:%-]+$", "")
            before = before:gsub("%s+up%s+to$", ""):gsub("%s+of$", ""):gsub("%s+is$", "")
            local previousWord = before:match("(%a+)$")
            local label = (labels[nextWord] or nextWord == shape) and nextWord or previousWord
            local factor = labels[label] or (label == shape and 1)
            if factor and nextWord ~= "wide" and nextWord ~= "width" and previousWord ~= "width" then
                step = step or PF1SpellTargetRules.levelStep(tail or "")
                local isExplicit = label == "radius" or label == "diameter" or label == "length" or label == "long"
                if not size or (isExplicit and not explicit) then
                    size, mode, explicit, sizeStep = feet * factor, step and "cl" or "fixed", isExplicit, step
                end
            end
        end
    end
    return size, mode, sizeStep
end

local function originOf(text, directional, range)
    text = text:gsub("centred", "centered")
    if range:match("^personal%f[%A]") or text:find("centered on you%f[%A]")
        or text:find("centered on yourself%f[%A]") or text:find("centered on the caster%f[%A]")
        or text:find("emanat%a* from you%f[%A]") then return "caster" end
    if (text:find("centered on") and word(text, "point")) or text:find("from a point")
        or text:find("between two points") then return "point" end
    if text:find("centered on a creature%f[%A]") or text:find("centered on the target%f[%A]")
        or text:find("around the creature%f[%A]") or text:find("around the target%f[%A]") then return "target" end
    return directional and "caster" or "point"
end

local function targetCount(text, config)
    local spec = text:gsub("^up%s+to%s+", "")
    local primary, secondary, tail = spec:match("^(%w+)%s+primary%s+target[%s,]+plus%s+(%w+)%s+secondary%s+targets?%f[%A](.*)$")
    if number(primary) == 1 then
        local count, step = number(secondary), PF1SpellTargetRules.levelStep(tail)
        if count and count > 0 and step then
            config.countMode, config.countBase, config.countStep, config.countMultiplier = "cl", 1, step, count
            local cap = number(tail:match("%f[%a]maximum%s+of%s+(%w+)") or tail:match("%f[%a]maximum%s+(%w+)"))
            if cap then config.countCap = 1 + cap end
            return
        end
    end
    if spec:find("%f[%a]plus%f[%A]") or spec:find("%f[%a]additional%f[%A]") then return end
    local amount, rest = spec:match("^(%w+)%s+(.*)$")
    local count = number(amount)
    if spec == "you" or spec == "yourself" or spec:match("^creature%s+touched%f[%A]") then
        config.countMode, config.countFixed = "fixed", 1
        return
    end
    if not count or count <= 0 or rest:match("^or%s+more%f[%A]") or rest:match("^%d")
        or PF1SpellTargetRules.readSpellRange(amount .. " " .. rest) then return end
    local phrase = rest:match("^[^;,(]*")
    for noun, ending in phrase:gmatch("(%a+)()") do
        if targetNouns[noun] then
            local after = phrase:sub(ending):gsub("^%s+touched%f[%A]", "")
            local step = PF1SpellTargetRules.levelStep(after)
            if step then
                config.countMode, config.countStep, config.countMultiplier = "cl", step, count
                local cap = spec:match("%f[%a]maximum%s+of%s+(%w+)") or spec:match("%f[%a]maximum%s+(%w+)")
                config.countCap = number(cap)
            else
                config.countMode, config.countFixed = "fixed", count
            end
            return
        end
    end
end

function suggest(info)
    local text = clean(info.area or info.targets or info.effect):lower()
    local range = (info.range or ""):lower()
    local cubes = cubeArea(text)
    if info.shared and not cubes then
        local edge = text:match("^(%d+)[%s%-]+foot[%s%-]+cube%f[%A]")
        if edge then
            cubes = { shape = "cubes", origin = "point", sizeMode = "fixed", sizeFixed = tonumber(edge),
                countMode = "fixed", countFixed = 1 }
        end
    end
    local config = cubes or { shape = shapeOf(text) or "targets" }
    for key, value in pairs(PF1SpellTargetRules.spellRangeConfig(range)) do config[key] = value end
    local rangeMode = config.rangeMode

    local note
    if config.shape == "targets" then
        config.origin = "caster"
        targetCount(text, config)
        if range:match("^personal%f[%A]") and not config.countMode then config.countMode, config.countFixed = "fixed", 1 end
        if text == "" then note = "The spell has no area or target text. Set a shape if needed."
        end
    elseif not cubes then
        local directional = config.shape == "line" or config.shape == "cone"
        config.origin = originOf(text, directional, range)
        local size, mode, step = areaDimensions(text, config.shape)
        -- Caster-centered spells often put the template size in Range, e.g.
        -- a cone-shaped burst with a 15-foot range. Placed areas keep it separate.
        if not size and (directional or config.origin == "caster") then
            if rangeMode == "close" or rangeMode == "medium" or rangeMode == "long" then config.sizeMode = rangeMode
            elseif rangeMode == "cl" then
                size, mode, step = config.rangeMultiplier, "cl", config.rangeStep
                config.sizeBase = config.rangeBase
            elseif rangeMode == "fixed" and config.rangeFixed > 0 then size, mode = config.rangeFixed, "fixed" end
        end
        if mode == "cl" then config.sizeMode, config.sizeStep, config.sizeMultiplier = mode, step, size
        elseif mode == "fixed" then config.sizeMode, config.sizeFixed = mode, size end
        if not config.sizeMode then
            config.shape, config.origin = "targets", "caster"
            note = "Check the spell text for the area shape and size."
        elseif text:find("+", 1, true) and word(text, "level") then
            note = "Check the caster-level formula for the area size."
        elseif word(text, "or") and (word(text, "line") or word(text, "cone") or word(text, "burst")) then
            note = "Check whether the spell offers alternate areas."
        elseif word(text, "cylinder") then note = "Circle shows the cylinder's footprint. Check its height separately."
        end
        targetCount(text, config)
    end

    if config.shape == "targets" then
        config.maxSpacing, config.spacingMode = targetSpacing(info)
        -- The cap is in the ordinary spell's description. Some modules put
        -- a bracketed marker after the spell name.
        local name = clean(info.name):lower():gsub("%s*%b[]$", "")
        if config.spacingMode == "primary" and config.countBase == 1 and not config.countCap
            and name == "chain lightning" then config.countCap = 21 end
    end
    config.faction = defaultFaction(info, config.shape)
    local exception = text:match("excluding%s+(.+)") or text:match("other%s+than%s+(.+)")
    if exception and (exception:match("^you%f[%A]") or exception:match("^yourself%f[%A]")
        or exception:match("^the caster%f[%A]")) then config.excludeSelf = 1 end
    if not note and config.rangeUnknown then note = "The casting range needs review." end
    if info.shared then
        config.faction = "all"
        if config.rangeUnknown or (rangeMode ~= "fixed" and rangeMode ~= "touch" and rangeMode ~= "unlimited") then
            config.rangeMode = "unlimited"
            note = "Check the casting range or enter a fixed distance."
        end
        if config.sizeMode and config.sizeMode ~= "fixed" then
            config.sizeMode, config.sizeFixed = "fixed", nil
            note = "Check the area size and enter a fixed distance."
        end
        if config.countMode == "cl" then
            config.countMode, config.countBase, config.countStep, config.countMultiplier, config.countCap = "fixed", nil, 1, 1, nil
            note = "Check the number of targets or cubes."
        end
    end
    return config, note
end
