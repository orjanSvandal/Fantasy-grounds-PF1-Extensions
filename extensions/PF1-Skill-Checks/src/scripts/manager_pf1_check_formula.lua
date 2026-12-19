-- Small stat expression parser shared by the roll, defense, and effect caps.
-- A formula is a list of signed sums separated by |. The highest complete sum wins.
local tAbilities = {
    str = "strength", strength = "strength", dex = "dexterity", dexterity = "dexterity",
    con = "constitution", constitution = "constitution", int = "intelligence", intelligence = "intelligence",
    wis = "wisdom", wisdom = "wisdom", cha = "charisma", charisma = "charisma",
}
local tScores = { bab = true, ac = true, cmd = true, cmb = true }
-- Keep Feint's editable preset and the fallback calculation in sync.
local sFeintFormula = "10 + BAB + WIS | 10 + Trained(Sense Motive)"

local function trim(sText)
    return (sText:gsub("^%s+", ""):gsub("%s+$", ""))
end

function getFeintFormula()
    return sFeintFormula
end

-- SIZE takes an optional signed numeric multiplier. Read it within the term
-- so multiplication is applied before addition and alternative selection.
local function readSizeTerm(text, nEnd)
    local nFactorStart = text:match("^%s*[*xX]%s*()", nEnd) or text:match("^%s*×%s*()", nEnd)
    if not nFactorStart then return { kind = "size", factor = 1 }, nEnd end
    local sFactor, nNext = text:match("^([+-]?[%d.]+[eE][+-]?%d+)()", nFactorStart)
    if not sFactor then sFactor, nNext = text:match("^([+-]?[%d.]+)()", nFactorStart) end
    local nFactor = PF1SkillRolls.finite(sFactor)
    if not nFactor then return nil, "Enter a numeric multiplier after SIZE *, such as SIZE * 4." end
    return { kind = "size", factor = nFactor }, nNext
end

-- Read one term from the front of the remaining text and return the next index.
-- Balanced parentheses keep a skill specialty within its own Skill or Trained
-- argument. Only known term names have a meaning.
local function readTerm(text)
    local count, sides, after = text:match("^(%d*)[dD](%d+)()")
    if count then
        count = count == "" and 1 or tonumber(count)
        sides = tonumber(sides)
        if count < 1 or count > 100 or sides < 2 or sides > 1000 then
            return nil, "Use 1–100 dice with 2–1000 sides, such as 1d20."
        end
        return { kind = "dice", count = count, die = "d" .. sides }, after
    end
    local nNumber, nNext = text:match("^(%d+)()")
    if nNumber then
        local nValue = PF1SkillRolls.finite(nNumber)
        if nValue then return { kind = "number", value = nValue }, nNext end
        return nil, "The number in the formula is too large."
    end
    local key, arg, nAfter = text:match("^(%a+)%s*(%b())()")
    if key then
        key, arg = key:lower(), trim(arg:sub(2, -2))
        if (key == "skill" or key == "trained") and arg ~= "" then return { kind = key, value = arg }, nAfter end
        if key == "cl" and arg ~= "" then return { kind = key, value = arg }, nAfter end
        return nil, "Use Skill(name), Trained(name), or CL(spell class)."
    end
    local lower = text:lower()
    local nAfterCasterLevel = lower:match("^caster%s+level%f[^%a]()")
    if nAfterCasterLevel then return { kind = "cl" }, nAfterCasterLevel end
    local nAfterCharacterLevel = lower:match("^character%s+level%f[^%a]()")
    if nAfterCharacterLevel then return { kind = "level" }, nAfterCharacterLevel end
    local name, nEnd = text:match("^(%a+)()")
    if name then
        local sKey = name:lower()
        if sKey == "cl" or sKey == "casterlevel" then return { kind = "cl" }, nEnd end
        if sKey == "lvl" or sKey == "level" or sKey == "characterlevel" then return { kind = "level" }, nEnd end
        if sKey == "size" then return readSizeTerm(text, nEnd) end
        if tAbilities[sKey] then return { kind = "ability", value = tAbilities[sKey] }, nEnd end
        if tScores[sKey] then
            if not PF1FG.supportsCheckStat(sKey) then return nil, name:upper() .. " is unavailable in 3.5E." end
            return { kind = sKey }, nEnd
        end
    end
    return nil, "Unknown formula term. Use + Term to see the available choices."
end

-- Build lists of typed terms without using Lua evaluation. Empty add-on formulas
-- have no terms and evaluate to zero. A trailing operator is a validation error.
function parse(sFormula)
    local remaining = trim(sFormula or "")
    if remaining == "" then return {} end
    local choices, terms, diceCount = {}, {}, 0
    while true do
        local sign, body = remaining:match("^([+-]?)%s*(.*)$")
        local term, nNext = readTerm(body)
        if not term then return nil, nNext end
        if term.kind == "dice" then
            diceCount = diceCount + term.count
            if diceCount > 100 then return nil, "Use up to 100 dice per formula." end
            choices.hasDice = true
        end
        term.sign = sign == "-" and -1 or 1
        terms[#terms + 1] = term
        remaining = trim(body:sub(nNext))
        local operator = remaining:sub(1, 1)
        if operator == "" or operator == "|" then
            choices[#choices + 1] = terms
            if operator == "" then return choices end
            remaining, terms = trim(remaining:sub(2)), {}
        elseif operator ~= "+" and operator ~= "-" then
            return nil, "Join terms with + or -, and separate alternatives with |."
        end
    end
end

-- The actor is the side being evaluated and the other actor supplies defense
-- context when relevant. Tags, range, touch, and a captured spell class CL are
-- passed by the roll builder when those values exist.
local function getValue(term, actor, other, context)
    local kind = term.kind
    if kind == "number" then return term.value end
    if kind == "skill" or kind == "trained" then
        return PF1SkillRolls.getSkillBonus(actor, term.value, kind == "trained")
    end
    if kind == "cl" then
        return PF1SkillRolls.getCasterLevel(actor, term.value, context.casterLevel)
    end
    if kind == "size" then
        local nSize, err = PF1SkillRolls.getSizeSteps(actor)
        if not nSize then return nil, err end
        return PF1SkillRolls.finite(nSize * term.factor), "The size modifier is too large."
    end
    if kind == "ac" then
        return (PF1SkillRolls.getAC(other, actor, 0, context.tags, false, context.range, context.touch)), "AC is unavailable."
    end
    if kind == "cmd" then return (PF1SkillRolls.getCMD(other, actor, 0, context.tags, false)), "CMD is unavailable." end
    if kind == "cmb" then
        local roll, err = PF1SkillRolls.makeCheck(actor, "cmb", "CMB", 0)
        return roll and roll.nMod or nil, err
    end
    local manager = ActorManager35E or ActorManager2
    if kind == "ability" and manager and manager.getAbilityBonus then
        return manager.getAbilityBonus(actor, term.value), "The ability modifier is unavailable."
    end
    if kind == "bab" and manager and manager.getAbilityScore then
        return manager.getAbilityScore(actor, "bab"), "BAB is unavailable."
    end
    if kind == "level" and manager and manager.getAbilityScore then
        -- The shared 3.5E actor manager reads the total level from a PC and the
        -- level from hit dice for NPC records, as it does for native effects.
        return manager.getAbilityScore(actor, "level"), "Character level is unavailable."
    end
    return nil, "The ruleset stat calculator is unavailable."
end

function hasDice(formula)
    if not (formula or ""):find("[dD]%d") then return false end
    local choices = parse(formula)
    return choices and choices.hasDice or false
end

-- Pair a positive skill bonus with one positive d20 in the same sum. The
-- native skill roll supplies both the bonus and die, including effect dice.
local function prepareSum(terms, actor, other, context)
    local sum = { total = 0, rolls = {} }
    local skills, dice = {}, {}
    for _, term in ipairs(terms) do
        if term.kind == "dice" then
            dice[#dice + 1] = term
        else
            local value, reason = getValue(term, actor, other, context)
            value = PF1SkillRolls.finite(value)
            if not value then return nil, reason, term.kind == "cl" or not reason end
            sum.total = sum.total + term.sign * value
            if term.sign == 1 and (term.kind == "skill" or term.kind == "trained") then
                skills[#skills + 1] = { name = term.value, bonus = value }
            end
        end
    end
    local nextSkill = 1
    for _, term in ipairs(dice) do
        local count = term.count
        while term.sign == 1 and term.die == "d20" and count > 0 and skills[nextSkill] do
            local skill = skills[nextSkill]
            local roll, err = PF1SkillRolls.makeCheck(actor, "skill", skill.name, 0)
            if not roll then return nil, err end
            sum.total = sum.total - skill.bonus
            sum.rolls[#sum.rolls + 1] = { roll = roll, sign = 1 }
            nextSkill, count = nextSkill + 1, count - 1
        end
        if count > 0 then
            local pool = {}
            for i = 1, count do pool[i] = term.die end
            local roll = makeRoll(actor, "Formula " .. count .. term.die, 0, pool)
            sum.rolls[#sum.rolls + 1] = { roll = roll, sign = term.sign }
        end
    end
    return sum
end

-- Prepare every available alternative before launching dice. A missing trained
-- skill or caster level skips that sum without consuming effects or rolling.
local function prepare(formula, actor, other, context)
    local choices, err = parse(formula)
    if not choices then return nil, err end
    if #choices == 0 then return { { total = 0, rolls = {} } } end
    local sums, unavailable = {}, nil
    for _, terms in ipairs(choices) do
        local sum, reason, optional = prepareSum(terms, actor, other, context or {})
        if sum then
            sums[#sums + 1] = sum
        elseif optional then
            unavailable = unavailable or reason
        else
            return nil, reason
        end
    end
    if #sums == 0 then return nil, unavailable or "No formula alternative is available for this creature." end
    return sums
end

local function highest(sums)
    local best
    for _, sum in ipairs(sums) do
        if not best or sum.total > best then best = sum.total end
    end
    if not PF1SkillRolls.finite(best) then return nil, "The formula total is too large." end
    return best
end

function evaluate(formula, actor, other, context)
    local sums, err = prepare(formula, actor, other, context)
    if not sums then return nil, err end
    for _, sum in ipairs(sums) do
        if #sum.rolls > 0 then return nil, "Dice require a Roll or Against formula." end
    end
    return highest(sums)
end

-- Serialize native rolls so each callback updates only its own alternative.
function resolve(formula, actor, other, context, launch, finish)
    local sums, err = prepare(formula, actor, other, context)
    if not sums then return finish(nil, err) end
    local index, position = 1, 1
    local function advance()
        while sums[index] do
            local sum = sums[index]
            local pending = sum.rolls[position]
            if pending then
                position = position + 1
                pending.roll.tags = context.tags
                return launch(pending.roll, function(total)
                    sum.total = sum.total + pending.sign * total
                    advance()
                end)
            end
            index, position = index + 1, 1
        end
        return finish(highest(sums))
    end
    advance()
end

-- Use the actor's configured d20 when available. The custom roll type allows a
-- plain stat comparison to resolve without invoking native AC or spell resistance.
function makeRoll(actor, label, modifier, pool)
    pool = pool or { "d20" }
    local dice = DiceRollManager and DiceRollManager.getActorDice and DiceRollManager.getActorDice(pool, actor)
    return { sType = "pf1formula", sDesc = label, aDice = dice or pool, nMod = modifier }
end
