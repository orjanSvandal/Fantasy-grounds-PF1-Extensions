-- Shared PFRPG and 3.5E roll and stat adapter. Both check workflows use this package to
-- resolve PC and NPC records, construct native rolls, and compare adjusted
-- defenses. Functions return numbers or roll data for the callers to resolve.
-- Build a native skill roll, with the same modifiers and result handlers.
local function trim(value)
    return (tostring(value or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function key(value)
    return (trim(value):lower():gsub("%s+", " "):gsub("%s*:%s*", ": "))
end

-- Normalize database values and message fields before arithmetic. Reject NaN and
-- infinity as well as missing or nonnumeric values.
function finite(value)
    local n = tonumber(value)
    if n and n == n and math.abs(n) < math.huge then return n end
end

local aSizeNames = { "fine", "diminutive", "tiny", "small", "medium", "large", "huge", "gargantuan", "colossal" }
local tSizeSteps, tSizeAbbreviations

-- Read the same category used by the ruleset's SIZE condition. Map the name
-- to steps from Medium and avoid relying on the native numeric encoding or
-- the token's space. Older rulesets can use the PC size or the NPC type line.
function getSizeSteps(rActor)
    if not rActor then return nil, "Choose a creature to calculate size." end
    -- The package is evaluated before the tabletop exposes ipairs. Build these
    -- lookups on the first size check, when Lua's runtime functions are available.
    if not tSizeSteps then
        tSizeSteps, tSizeAbbreviations = {}, {}
        for i, name in ipairs(aSizeNames) do
            tSizeSteps[name] = i - 5
            tSizeAbbreviations[name:sub(1, 1)] = i - 5
        end
    end
    local older = ActorManager35E or ActorManager2
    local isSize = (ActorCommonManager and ActorCommonManager.isCreatureSizeDnD3) or (older and older.isSize)
    if isSize then
        for _, name in ipairs(aSizeNames) do
            if isSize(rActor, name) then return tSizeSteps[name] end
        end
    end

    local node = ActorManager.getCreatureNode(rActor)
    if not node then return nil, "The creature's size is unavailable." end
    local sSize = key(DB.getValue(node, "size", ""))
    local nSize = tSizeSteps[sSize] or tSizeAbbreviations[sSize]
    if nSize then return nSize end
    if not ActorManager.isPC(rActor) then
        local sType = DB.getValue(node, "type", ""):lower():gsub("%b()", " ")
        for name in sType:gmatch("%a+") do
            if tSizeSteps[name] then return tSizeSteps[name] end
        end
    end
    return 0 -- The rulesets assume Medium when the creature has no size.
end

-- Accept both name formats used by skill sheets and stat blocks. Compare the
-- skill and its specialty together to distinguish entries such as Knowledge.
local function splitSkill(label)
    local main, sub = label:match("^(.-)%s*%((.+)%)$")
    if not main then main, sub = label:match("^([^:]+):%s*(.+)$") end
    return trim(main or label), sub and trim(sub) or ""
end

local function joinSkill(main, sub)
    if sub == "" then return main end
    return main .. " (" .. sub .. ")"
end

local function catalogSkill(name)
    for label, skill in pairs(DataCommon.skilldata or {}) do
        if key(label) == key(name) then return label, skill end
    end
end

-- Use the live skill entry when present, including custom labels and specialty
-- fields. Delegate the current bonus and training flag to CharManager.
local function getPCSkill(rActor, sSkill)
    local sourceLabel, sourceSub = splitSkill(sSkill)
    local sourceKey = key(joinSkill(sourceLabel, sourceSub))
    local nodeActor = ActorManager.getCreatureNode(rActor)
    local nodeSkill, sMain, sSub
    for _, node in ipairs(DB.getChildList(nodeActor, "skilllist") or {}) do
        local label, sub = splitSkill(DB.getValue(node, "label", ""))
        sub = trim(DB.getValue(node, "sublabel", sub))
        if key(joinSkill(label, sub)) == sourceKey then
            nodeSkill, sMain, sSub = node, label, sub
            break
        end
    end
    local standardLabel, standard = catalogSkill(sMain or sourceLabel)
    if not nodeSkill and not standard then return end
    sMain, sSub = sMain or standardLabel, sSub or sourceSub
    if sSub == "" and standard and standard.sublabeling then
        return nil, "Choose a specialty for " .. sMain .. "."
    end
    if not CharManager or not CharManager.getSkillValue then
        return nil, "The ruleset skill calculator is unavailable."
    end
    local nMod, bUntrained = CharManager.getSkillValue(rActor, sMain, sSub ~= "" and sSub or nil)
    local sAbility = (standard and standard.stat) or ""
    if nodeSkill then sAbility = DB.getValue(nodeSkill, "statname", sAbility) end
    return { label = joinSkill(sMain, sSub), mod = nMod, ability = sAbility, untrained = bUntrained, node = nodeSkill }
end

-- NPC skills are a free-form stat block field. Split only at top-level separators
-- so a single listed bonus can cover multiple specialties in parentheses.
local function npcClauses(sSkills)
    local aClauses, nDepth, nStart = {}, 0, 1
    for i = 1, #sSkills do
        local char = sSkills:sub(i, i)
        if char == "(" then
            nDepth = nDepth + 1
        elseif char == ")" then
            nDepth = math.max(0, nDepth - 1)
        elseif nDepth == 0 and (char == "," or char == ";" or char == "\n" or char == "\r") then
            aClauses[#aClauses + 1], nStart = sSkills:sub(nStart, i - 1), i + 1
        end
    end
    aClauses[#aClauses + 1] = sSkills:sub(nStart)
    return aClauses
end

-- Prefer the exact listed NPC modifier. A standard unlisted skill can fall back
-- to its governing ability, with the catalog's training rule preserved.
local function getNPCSkill(rActor, sSkill)
    local sMain, sSub = splitSkill(sSkill)
    local label, standard = catalogSkill(sMain)
    local nodeActor = ActorManager.getCreatureNode(rActor)
    local sSkills = DB.getValue(nodeActor, "skills", ""):gsub("−", "-"):gsub("–", "-")
    for _, clause in ipairs(npcClauses(sSkills)) do
        local sLabel, sMod, sNote = clause:match("^%s*(.-)%s*([+-]%s*%d+)(.*)$")
        if sLabel then
            local main, sub = splitSkill(sLabel)
            if key(main) == key(sMain) then
                for facet in (sub .. ","):gmatch("(.-),") do
                    if key(facet) == key(sSub) then
                        return { label = joinSkill(label or main, sSub), mod = tonumber((sMod:gsub("%s", ""))),
                            ability = standard and standard.stat, listed = true,
                            untrained = sNote:lower():find("%(%s*untrained%s*%)") ~= nil }
                    end
                end
            end
        end
    end
    if not standard then return end
    if standard.sublabeling and sSub == "" then return nil, "Choose a specialty for " .. label .. "." end
    local abilityManager = ActorManager35E or ActorManager2
    local nAbility = abilityManager and abilityManager.getAbilityBonus and abilityManager.getAbilityBonus(rActor, standard.stat)
    return { label = joinSkill(label, sSub), mod = nAbility, ability = standard.stat, untrained = standard.trainedonly }
end

-- A trained-only term requires a positive PC rank or a listed NPC bonus without
-- an untrained note. A missing trained bonus is reported as absent so a formula
-- such as Feint can still choose its other alternative.
function getSkillBonus(rActor, sSkill, bTrainedOnly)
    if not rActor then return nil, "A creature is required to calculate the skill bonus." end
    local bPC = ActorManager.isPC(rActor)
    local skill, sError
    if bPC then skill, sError = getPCSkill(rActor, sSkill) else skill, sError = getNPCSkill(rActor, sSkill) end
    if bTrainedOnly then
        local bTrained = skill and ((bPC and skill.node and DB.getValue(skill.node, "ranks", 0) > 0) or
            (not bPC and skill.listed and not skill.untrained))
        if not bTrained then return end
    end
    local nBonus = skill and finite(skill.mod)
    if nBonus then return nBonus end
    return nil, sError or ("Could not calculate " .. sSkill .. ".")
end

function getTrainedSenseMotive(rActor)
    return (getSkillBonus(rActor, "Sense Motive", true))
end

local aSpellSets = { "spellset", "weaponspellset", "itemspellset", "otherspellset" }

function getActionCasterLevel(nodeAction)
    -- A Cast Action sits six levels below its spell class. Read CL here so
    -- spell penetration and the Cast Action's SR check modifier stay separate.
    local nodeClass = DB.getChild(nodeAction, ".......")
    if nodeClass then return finite(DB.getValue(nodeClass, "cl", 0)) or 0 end
end

local function getListedCasterLevel(nodeActor, sClass)
    if not nodeActor then return end
    local nBest
    for _, sList in ipairs(aSpellSets) do
        -- Extra item and weapon spell sets are available by explicit name.
        if sList == "spellset" or sClass ~= "" then
            for _, nodeClass in ipairs(DB.getChildList(nodeActor, sList) or {}) do
                if sClass == "" or key(DB.getValue(nodeClass, "label", "")) == sClass
                    or key(DB.getValue(nodeClass, "name", "")) == sClass then
                    local nCL = finite(DB.getValue(nodeClass, "cl", 0))
                    if nCL and nCL > (nBest or 0) then nBest = nCL end
                end
            end
        end
    end
    return nBest
end

-- Use the captured spell class while a Cast Action is being built. An explicit
-- class name uses that group instead. Otherwise read the highest CL from the
-- actor's regular spell groups, with a fallback to the tracker record if needed.
function getCasterLevel(rActor, sClass, nActionLevel)
    local sName = key(sClass)
    if sName == "" and nActionLevel ~= nil then
        if nActionLevel > 0 then return nActionLevel end
        return nil, "Set the caster level on this action's spell class."
    end
    local creature = rActor and ActorManager.getCreatureNode(rActor)
    local tracker = rActor and ActorManager.getCTNode(rActor)
    local nCL = getListedCasterLevel(creature, sName)
    if not nCL and tracker ~= creature then nCL = getListedCasterLevel(tracker, sName) end
    if nCL then return nCL end
    if sName ~= "" then return nil, "No caster level is set for the spell class " .. sClass .. "." end
    return nil, "This creature has no caster level set in its spell classes."
end

-- Ask the native PC or NPC builder first. The fallback produces the same skill
-- roll type and includes the ability and untrained markers the ruleset expects.
function make(rActor, sSkill)
    local details, sError
    sSkill = trim(sSkill)
    if not rActor or sSkill == "" then return nil, "Choose a skill." end
    if ActorManager.isPC(rActor) then
        details, sError = getPCSkill(rActor, sSkill)
    else
        details, sError = getNPCSkill(rActor, sSkill)
    end
    if not details or not finite(details.mod) then
        return nil, sError or ("Could not find " .. sSkill .. " on this creature.")
    end

    local rRoll
    if ActionSkill then
        if details.node and ActionSkill.getPCRoll then
            rRoll = ActionSkill.getPCRoll(rActor, details.node)
        elseif not ActorManager.isPC(rActor) and ActionSkill.getNPCRoll then
            rRoll = ActionSkill.getNPCRoll(rActor, details.label, details.mod)
        elseif ActionSkill.getRoll then
            rRoll = ActionSkill.getRoll(rActor, details.label, details.mod, details.ability)
        end
    end
    if type(rRoll) == "table" and rRoll.sType == "skill" and rRoll.sDesc then return rRoll, details.label end

    local sStat = (DataCommon.ability_ltos or {})[tostring(details.ability or ""):lower()]
    local sDesc
    if ActionCore and ActionCore.encodeActionText then
        sDesc = ActionCore.encodeActionText({ label = details.label }, "action_skill_tag")
    end
    if not sDesc or sDesc == "" then
        local sTag = Interface.getString("action_skill_tag")
        if not sTag or sTag == "" then sTag = "SKILL" end
        sDesc = string.format("[%s] %s", sTag, details.label)
    end
    if sStat then sDesc = sDesc .. " [MOD:" .. sStat .. "]" end
    if details.untrained then sDesc = sDesc .. " [UNTRAINED]" end
    return { sType = "skill", aDice = { "d20" }, nMod = details.mod, sDesc = sDesc }, details.label
end

-- Return the target's defense and the source total to compare. Newer rulesets
-- provide a final defense through checkAttackDefense. On older helpers, combine
-- the returned base and effects. Keep the attack-side effect bonus only for a
-- native attack or maneuver where those modifiers belong.
local function getFixedDefense(rSource, rTarget, nRollTotal, tags, bAttackEffects, data)
    data.nTotal = nRollTotal
    data.tags, data.aMessages = tags, {}

    -- This stage exposes the same defense hooks as a normal maneuver on newer rulesets.
    if ActionAttack and ActionAttack.checkAttackDefense then
        ActionAttack.checkAttackDefense(data, rSource, rTarget)
        local nDefense = finite(data.nDefenseVal)
        if nDefense then
            local nCompared = finite(data.nTotal) or nRollTotal
            if not bAttackEffects then nCompared = nCompared - (finite(data.nAtkEffectsBonus) or 0) end
            return nDefense, nCompared
        end
        return
    end

    local defenseManager = PF1FG.getDefenseManager()
    if not defenseManager then return end
    local nBase, nAttackEffects, nDefenseEffects = defenseManager.getDefenseValue(rSource, rTarget, data)
    local nDefense = finite(data.nDefenseVal) or finite(nBase)
    if nDefense then
        local nCompared = finite(data.nTotal) or nRollTotal
        if bAttackEffects then nCompared = nCompared + (finite(data.nAtkEffectsBonus) or finite(nAttackEffects) or 0) end
        return nDefense + (finite(data.nDefEffectsBonus) or finite(nDefenseEffects) or 0), nCompared
    end
end

-- Construct a maneuver roll for the defense helper so it selects CMD and the
-- associated modifier paths, even when the rolling skill is something else.
function getCMD(rSource, rTarget, nRollTotal, tags, bCMB)
    if not PF1FG.supportsCheckStat("cmd") then return end
    local data = ActionAttack and ActionAttack.getRoll and ActionAttack.getRoll(rSource, { cm = true, label = "" })
    if not data or data.sType ~= "grapple" then data = { sType = "grapple", sDesc = "[CMB]", aDice = {}, nMod = 0 } end
    return getFixedDefense(rSource, rTarget, nRollTotal, tags, bCMB, data)
end

function getAC(rSource, rTarget, nRollTotal, tags, bAttack, sRange, bTouch)
    if not ActionAttack or not ActionAttack.getRoll then return end
    local data = ActionAttack.getRoll(rSource, { label = "", range = sRange == "R" and "R" or "M", touch = bTouch })
    if not data then return end
    return getFixedDefense(rSource, rTarget, nRollTotal, tags, bAttack, data)
end

-- Use an already resolved total if the native action manager supplied one.
-- Otherwise ask its total function so custom dice implementations are respected.
function getTotal(rRoll)
    local nTotal = finite(rRoll.nTotal)
    if nTotal then return nTotal end
    return finite(ActionsManager.total(rRoll))
end

local aAbilities = { "Strength", "Dexterity", "Constitution", "Intelligence", "Wisdom", "Charisma" }

function getAbilityNames()
    return aAbilities
end

-- Combine the system's standard skill catalog, PC-specific entries, and common
-- Knowledge specialties for the editor. Callers may still accept custom labels.
function getSkillNames(rActor)
    local names, seen = {}, {}
    local function add(label)
        if label ~= "" and not seen[key(label)] then
            names[#names + 1], seen[key(label)] = label, true
        end
    end
    for label, skill in pairs(DataCommon.skilldata or {}) do
        if not skill.sublabeling then add(label) end
    end
    if rActor and ActorManager.isPC(rActor) then
        local node = ActorManager.getCreatureNode(rActor)
        for _, entry in ipairs(DB.getChildList(node, "skilllist") or {}) do
            local label, sub = splitSkill(DB.getValue(entry, "label", ""))
            sub = trim(DB.getValue(entry, "sublabel", sub))
            local _, standard = catalogSkill(label)
            if sub ~= "" or not (standard and standard.sublabeling) then add(joinSkill(label, sub)) end
        end
    end
    for _, subtype in ipairs({ "arcana", "dungeoneering", "engineering", "geography", "history", "local", "nature", "nobility", "planes", "religion" }) do
        add("Knowledge (" .. subtype .. ")")
    end
    table.sort(names, function(a, b) return a:lower() < b:lower() end)
    return names
end

-- Prefer the ruleset's ability roll. Rebuild its label and modifier marker if the
-- native builder is missing or its return format is unsupported.
local function makeAbility(rActor, sChoice)
    local sKey = trim(sChoice):lower()
    local sLabel
    for _, sAbility in ipairs(aAbilities) do
        if sKey == sAbility:lower() then sLabel = sAbility; break end
    end
    if not sLabel then return nil, "Select an ability." end
    if ActionAbility and ActionAbility.getRoll then
        local ok, rRoll = pcall(ActionAbility.getRoll, rActor, sKey)
        if ok and type(rRoll) == "table" and rRoll.sType == "ability" and type(rRoll.sDesc) == "string" then return rRoll, sLabel end
    end
    local manager = ActorManager35E or ActorManager2
    if not manager or not manager.getAbilityBonus then return nil, "The ability calculator is unavailable." end
    local sDesc = ActionCore and ActionCore.encodeActionText and ActionCore.encodeActionText({ label = sLabel }, "action_ability_tag")
    local sStat = (DataCommon.ability_ltos or {})[sKey]
    sDesc = (sDesc or ("[ABILITY] " .. sLabel)) .. (sStat and (" [MOD:" .. sStat .. "]") or "")
    return { sType = "ability", sDesc = sDesc, sAbility = sKey, nMod = manager.getAbilityBonus(rActor, sKey), aDice = { "d20" } }, sLabel
end

-- Keep native combat maneuver dice and tags. PCs can supply a stored grapple
-- total or its sheet components. NPCs use their recorded grapple bonus or the
-- ruleset's CMB lookup. The caller chooses which defense to compare.
local function makeCMB(rActor)
    if not PF1FG.supportsCheckStat("cmb") then return nil, "CMB is unavailable in 3.5E." end
    local node = ActorManager.getCreatureNode(rActor)
    local manager = ActorManager35E or ActorManager2
    if not node or not manager then return nil, "The combat maneuver bonus is unavailable." end
    local nMod, sStat
    if ActorManager.isPC(rActor) then
        sStat = DB.getValue(node, "attackbonus.grapple.ability", "")
        if sStat == "" then sStat = "strength" end
        nMod = finite(DB.getValue(node, "attackbonus.grapple.total", nil))
        if not nMod then
            nMod = DB.getValue(node, "attackbonus.base", 0) + manager.getAbilityBonus(rActor, sStat) +
                DB.getValue(node, "attackbonus.grapple.size", 0) + DB.getValue(node, "attackbonus.grapple.misc", 0)
        end
    else
        nMod = finite(DB.getValue(node, "grapple", nil))
        if not nMod then nMod = finite(manager.getAbilityScore(rActor, "cmb")) end
    end
    if not nMod then return nil, "The combat maneuver bonus is unavailable." end
    local action = { cm = true, range = "M", label = "", modifier = nMod, stat = sStat }
    local rRoll = ActionAttack.getGrappleRoll and ActionAttack.getGrappleRoll(rActor, action) or ActionAttack.getRoll(rActor, action)
    if not rRoll or rRoll.sType ~= "grapple" then return nil, "The CMB roll is unavailable." end
    return rRoll, "CMB"
end

-- Apply the configured flat bonus to a native skill, ability, or maneuver roll.
-- Formula and caster level rolls use the separate pf1formula type.
function makeCheck(rActor, sType, sChoice, nModifier)
    local rRoll, sLabel
    if sType == "skill" then
        rRoll, sLabel = make(rActor, sChoice)
    elseif sType == "ability" then
        rRoll, sLabel = makeAbility(rActor, sChoice)
    elseif sType == "cmb" then
        rRoll, sLabel = makeCMB(rActor)
    end
    if not rRoll then return nil, sLabel or "Choose a check." end
    local nExtra = finite(nModifier) or 0
    rRoll.nMod = (rRoll.nMod or 0) + nExtra
    if nExtra ~= 0 then rRoll.sDesc = rRoll.sDesc .. string.format(" [CHECK %+g]", nExtra) end
    return rRoll, sLabel
end
