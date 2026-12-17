-- Duration uses the native PFRPG effect-action fields. The spell text only
-- supplies a suggested formula. The effect builder resolves that formula.
local defaults = { durdice = {}, durdicestat = "", durdicestatmax = 0, durmult = 1,
    durstat = "", dmaxstat = 0, durmod = 0, durunit = "" }
local nativeUnits = {
    round = "", rounds = "", rd = "", rds = "", rnd = "",
    minute = "minute", minutes = "minute", min = "minute", mins = "minute",
    hour = "hour", hours = "hour", hr = "hour", hrs = "hour",
    day = "day", days = "day", week = "day", weeks = "day",
}
local roundUnits = { minute = 10, hour = 600, day = 14400 }
local counts = { a = 1, an = 1, one = 1, two = 2, three = 3, four = 4, five = 5, six = 6, ten = 10 }
local levelStats = { [1] = "cl", [2] = "halfcl", [3] = "thirdcl" }
local abilities = { strength = true, dexterity = true, constitution = true,
    intelligence = true, wisdom = true, charisma = true }

local function trim(text)
    return (text or ""):match("^%s*(.-)%s*$")
end

function read(node)
    local formula = {}
    for field, default in pairs(defaults) do
        formula[field] = node and DB.getValue(node, field, default) or default
    end
    return formula
end

function write(node, formula)
    for field, default in pairs(defaults) do
        local kind = field == "durdice" and "dice" or type(default)
        DB.setValue(node, field, kind, formula[field] or default)
    end
end

local function parseRate(text)
    if text == "" then return "" end
    local rate = text:match("^/%s*(.+)$") or text:match("^per%s+(.+)$")
        or text:match("^for%s+every%s+(.+)$") or text:match("^every%s+(.+)$")
    if not rate then return end
    rate = rate:gsub("^caster%s+", ""):gsub("^(%w+)%s+caster%s+", "%1 ")
    if rate == "cl" or rate:match("^levels?$") or rate:match("^lvls?$") then return "cl" end
    local step = rate:match("^(%w+)%s+levels?$") or rate:match("^(%w+)%s+lvls?$")
    if step then return levelStats[tonumber(step) or counts[step]] end
    local ability = rate:match("(%a+)%s+modifier$")
    if ability and abilities[ability] then return ability end
end

-- Pull the unit out before looking for a plus. A plus inside "1d4+1 rounds"
-- belongs to that term, while "1d4 rounds + 1 round/level" has two terms.
local function parseTerm(text)
    for first, unit, last in text:gmatch("()(%a+)()") do
        local native = nativeUnits[unit]
        if native then
            local amount = trim(text:sub(1, first - 1))
            local tail = trim(text:sub(last):gsub("^%.", ""))
            local rate, rest = tail:match("^(.-)%s*%+%s*(.+)$")
            local stat = parseRate(trim(rate or tail))
            if not stat then return end
            local fixed, dice = tonumber(amount) or counts[amount], {}
            if not fixed then
                local expression = amount:gsub("%s", "")
                if not expression:match("^%d*d%d+$") and not expression:match("^%d*d%d+[%+%-]%d+$") then return end
                local convert = (DiceManager and DiceManager.convertStringToDice)
                    or (StringManager and StringManager.convertStringToDice)
                if not convert then return end
                dice, fixed = convert(expression)
                if not dice or #dice == 0 then return end
            end
            if unit == "week" or unit == "weeks" then
                if #dice > 0 then return end
                fixed = fixed*7
            end
            return native, stat, fixed, dice, rest
        end
    end
end

function suggest(duration)
    local text = trim(duration):lower():gsub("<[^>]+>", " "):gsub("\194\160", " "):gsub("&nbsp;", " ")
        :gsub("&#160;", " "):gsub("^%s*duration%s*:%s*", ""):gsub("%s*%([ds]%)", "")
    text = trim(text:gsub("[%.%s]+$", "")):gsub("^concentration%s*[,;]%s*up%s+to%s+", ""):gsub("^up%s+to%s+", "")
    local formula = read()
    if text == "permanent" or text == "instantaneous" then return formula end
    local unit
    while text do
        local termUnit, stat, fixed, dice, rest = parseTerm(text)
        if not termUnit then return end
        if unit and unit ~= termUnit then
            if #dice > 0 or #formula.durdice > 0 then return end
            local factor = roundUnits[unit] or 1
            formula.durmod, formula.durmult = formula.durmod*factor, formula.durmult*factor
            fixed, termUnit = fixed*(roundUnits[termUnit] or 1), ""
        end
        unit = termUnit
        if #dice > 0 then
            if #formula.durdice > 0 then return end
            formula.durdice, formula.durdicestat = dice, stat
        end
        if stat == "" then
            formula.durmod = formula.durmod + fixed
        elseif fixed ~= 0 then
            if (formula.durstat ~= "" and formula.durstat ~= stat) or fixed < 1 then return end
            formula.durmult = formula.durstat == stat and formula.durmult + fixed or fixed
            formula.durstat = stat
        end
        text = rest
    end
    formula.durunit = unit
    return formula
end

local function formulaNode(action, create)
    local spell = DB.getChild(action, "...")
    local name = DB.getName(action)
    if not spell then return end
    if create then
        local list = DB.createChild(spell, "pf1at_durations")
        return list and DB.createChild(list, name)
    end
    return DB.getChild(spell, "pf1at_durations." .. name)
end

function settings(action, details, legacyRounds)
    local saved = formulaNode(action)
    if saved then return read(saved) end
    if legacyRounds and legacyRounds >= 0 then
        local formula = read()
        formula.durmod = legacyRounds
        return formula
    end
    return suggest(details.duration)
end

function save(action, formula)
    local node = formulaNode(action, true)
    if not node then return false end
    write(node, formula)
    DB.setValue(node, "type", "string", "effect")
    return true
end

local function nativeDiceAndModifier(actor, node)
    if SpellManager and SpellManager.getActionEffectDuration then
        return SpellManager.getActionEffectDuration(actor, node)
    end
    if SpellManager and SpellManager.getSpellAction then
        local effect = SpellManager.getSpellAction(actor, node)
        if effect then return effect.aDice or {}, effect.nDuration or 0 end
    end
end

local function evaluateNative(action, actor, formula)
    local saved = formulaNode(action)
    if saved then return nativeDiceAndModifier(actor, saved) end
    -- The scratch action has the same ancestry as a native spell Effect row.
    local spell = DB.getChild(action, "...")
    local list = spell and DB.createChild(spell, "pf1at_duration_runtime")
    local node = list and DB.createChild(list)
    if not node then return end
    local ok, dice, modifier = pcall(function()
        write(node, formula)
        DB.setValue(node, "type", "string", "effect")
        return nativeDiceAndModifier(actor, node)
    end)
    DB.deleteNode(node)
    if #DB.getChildList(list) == 0 then DB.deleteNode(list) end
    if not ok then error(dice, 0) end
    return dice, modifier
end

function resolve(action, actor, details, legacyRounds, native)
    local formula = settings(action, details, legacyRounds)
    if not formula then return end
    local dice, modifier = formula.durdice, formula.durmod
    local scaled = formula.durstat ~= "" or (#dice > 0 and formula.durdicestat ~= "")
    if scaled then
        if not native then return end
        dice, modifier = evaluateNative(action, actor, formula)
        if not dice or type(modifier) ~= "number" then return end
    end
    local amount = modifier
    if #dice > 0 then
        local roll = (DiceManager and DiceManager.evalDice) or (StringManager and StringManager.evalDice)
        if not roll then return end
        amount = roll(dice, modifier)
    end
    if type(amount) ~= "number" or amount ~= amount or math.abs(amount) == math.huge then return end
    if not scaled and #dice == 0 and amount == 0 then return 0 end
    -- Pass rounds to the tracker. PFRPG can treat hours or days as permanent.
    local rounds = amount*(roundUnits[formula.durunit] or 1)
    if math.abs(rounds) == math.huge then return end
    return math.max(1, math.floor(rounds))
end
