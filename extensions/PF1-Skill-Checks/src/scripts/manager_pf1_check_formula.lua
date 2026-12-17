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
    local choices, terms = {}, {}
    while true do
        local sign, body = remaining:match("^([+-]?)%s*(.*)$")
        local term, nNext = readTerm(body)
        if not term then return nil, nNext end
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

-- Treat an untrained skill or unavailable caster level as an incomplete
-- alternative. Other stat errors are reported to the caller. A successful
-- alternative can still supply the value when a named class is missing.
function evaluate(sFormula, actor, other, context)
    local choices, err = parse(sFormula)
    if not choices then return nil, err end
    if #choices == 0 then return 0 end
    local best, sUnavailable
    for _, terms in ipairs(choices) do
        local total = 0
        for _, term in ipairs(terms) do
            local value, reason = getValue(term, actor, other, context or {})
            local nValue = PF1SkillRolls.finite(value)
            if not nValue then
                if reason and term.kind ~= "cl" then return nil, reason end
                sUnavailable = sUnavailable or reason
                total = nil
                break
            end
            total = total + term.sign * nValue
        end
        if total and (not best or total > best) then best = total end
    end
    return PF1SkillRolls.finite(best), sUnavailable or "No formula alternative is available for this creature."
end

-- Use the actor's configured d20 when available. The custom roll type allows a
-- plain stat comparison to resolve without invoking native AC or spell resistance.
function makeRoll(actor, label, modifier)
    local dice = DiceRollManager and DiceRollManager.getActorDice and DiceRollManager.getActorDice({ "d20" }, actor)
    return { sType = "pf1formula", sDesc = label, aDice = dice or { "d20" }, nMod = modifier }
end
