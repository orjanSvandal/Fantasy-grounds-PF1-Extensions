-- Attack Check links a weapon or spell Cast Action to a custom comparison.
-- The normal action button still builds and targets the roll. On completion the
-- GM evaluates the configured defense, publishes the outcome, and applies any
-- success effects. See PF1CheckEffects for the action's saved effect rows.
local sConfig = "pf1attackcheck."
local sCastCheck = "pf1attackcheck"
local sCastCheckLabel = "Attack Check"
-- The editor uses zero-based indices for its controls. Persist the mode keys so
-- window label or ordering changes leave existing campaign records readable.
local aRollModes = {
    { key = "attack", label = "Attack" }, { key = "skill", label = "Skill" },
    { key = "ability", label = "Ability" }, { key = "cmb", label = "CMB" }, { key = "d20", label = "Formula" },
    { key = "cl", label = "Caster Level" },
    { key = "stored", label = "Stored Roll" },
}
local aTargetModes = {
    { key = "cmd", label = "CMD" }, { key = "cmb", label = "CMB" },
    { key = "skill", label = "Skill" }, { key = "ability", label = "Ability" },
    { key = "ac", label = "AC" }, { key = "formula", label = "Formula" },
    { key = "cl", label = "Caster Level" },
    { key = "stored", label = "Stored Roll" },
}
local aStoredChoices = { "SELF.DICE", "SELF.TOTAL", "TARGET.DICE", "TARGET.TOTAL" }
local aStrings = { "rollskill", "rollability", "targetskill", "targetability", "rollterms", "targetterms", "rollstored", "targetstored" }
local aNumbers = { "rollmod", "rollstatic", "targetmod", "targetopposed", "reverseactors" }
-- Keep native weapon references through the client message and the final attack
-- result. Other extensions use them for item effects and ammunition bookkeeping.
-- The description markers also survive drag paths that omit extension fields.
local aItemFields = { "itemPath", "weaponPath", "ammoPath" }
local sAttackTag = " %[PF1AC ([^%]]+)%]"
local sDefenceTag = " %[PF1ACDEF (%d+)%]"
local sRequest = "PF1AttackChecks_Resolve"
local sStaticRoll = "pf1staticcheck"
local sReverseRoll = "pf1reversecheck"
local tDefences, tReceived = {}, {}
local tPrepared, tSnapshots = {}, {}
local aPrepared, aSnapshots = {}, {}
local nDefence, nRequest = 0, 0
local bInstalled = false
local nodeCasting

local function say(sText)
    Comm.addChatMessage({ text = sText, font = "systemfont" })
end

local function messageError(sText)
    say("Attack Check — " .. sText)
end

local function modeIndex(modes, sValue)
    for i, mode in ipairs(modes) do if mode.key == sValue then return i - 1 end end
    return 0
end

-- Check the optional integration at runtime, not at script load time.
local function storedAPI()
    local data = PF1AutoDamageData
    if data and type(data.getActiveContext) == "function" and type(data.getValue) == "function" then return data end
end

function getStoredChoices()
    return { "SELF.DICE", "SELF.TOTAL", "TARGET.DICE", "TARGET.TOTAL" }
end

local function validStored(value)
    for _, choice in ipairs(aStoredChoices) do if value == choice then return true end end
    return false
end

local function supportedModes(modes)
    local choices = {}
    for _, mode in ipairs(modes) do
        if PF1FG.supportsCheckStat(mode.key) and (mode.key ~= "stored" or storedAPI()) then
            choices[#choices + 1] = mode
        end
    end
    return choices
end

-- Resolve both choices before the check publishes its own LAST record. The
-- Auto Damage API exposes NATURAL as the numeric sum of kept dice; DICE is a list.
local function storedValue(choice, source, target, context)
    local data = storedAPI()
    if not data or not context or not validStored(choice) then return nil end
    local actor = target
    if choice:sub(1, 4) == "SELF" then actor = source end
    if not actor then return nil end
    local field = choice:sub(-4) == "DICE" and "NATURAL" or "TOTAL"
    local ok, value = pcall(data.getValue, context, actor, field)
    if ok then return PF1SkillRolls.finite(value) end
    PF1FG.logIssue("Stored Roll", value)
end

function getEditorModes()
    return supportedModes(aRollModes), supportedModes(aTargetModes)
end

-- Feint uses a native defender skill roll in 3.5E so Sense Motive effects and
-- the target's BAB both contribute to the opposed result.
function getFeintDefense()
    if PF1FG.is35E() then return "skill", "Sense Motive", "BAB", 1 end
    return "formula", "", PF1CheckFormula.getFeintFormula(), 0
end

function isOpposedByDefault(sType)
    return sType == "cmb" or sType == "skill" or sType == "ability"
end

function addCastAttackOption(control)
    control.addItem({ sValue = sCastCheck, sText = sCastCheckLabel })
end

local function hasConfig(node)
    return node and DB.getValue(node, sConfig .. "rollmode", "standard") ~= "standard"
end

local function selectCastCheck(node, sAttackType)
    -- Preserve the attack type used as the check's base, even when the player
    -- later cycles through other options to get back to Attack Check.
    if sAttackType ~= "" and sAttackType ~= "none" and sAttackType ~= sCastCheck then
        DB.setValue(node, sConfig .. "castattacktype", "string", sAttackType)
    end
    DB.setValue(node, "atktype", "string", sCastCheck)
    DB.setValue(node, sConfig .. "castmode", "string", "selector")
end

local function trim(value)
    return (tostring(value or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

-- Project saved settings into the editor's current format. Migrate old Standard,
-- Feint, and Dirty Trick records in memory so a campaign can open or roll them
-- before anyone edits and saves those actions in the new format.
function read(node)
    local rollModes, targetModes = getEditorModes()
    local sRollType = DB.getValue(node, sConfig .. "rollmode", "standard")
    local bLegacyStandard = sRollType == "standard"
    local b35E = PF1FG.is35E()
    local sDefaultTarget = b35E and "ac" or "cmd"
    local sOldTarget = bLegacyStandard and "ac" or DB.getValue(node, sConfig .. "targetmode", sDefaultTarget)
    local sTargetType = sOldTarget
    local sTargetSkill = DB.getValue(node, sConfig .. "targetskill", "")
    local sTerms = trim(DB.getValue(node, sConfig .. "targetterms", ""))
    local nDefaultOpposed, sProblem
    if sOldTarget == "feint" then
        local sSkill, sFormula
        sTargetType, sSkill, sFormula, nDefaultOpposed = getFeintDefense()
        sRollType = "skill"
        if b35E then sTargetSkill = sSkill end
        if b35E or sTerms == "" then sTerms = sFormula end
    elseif sOldTarget == "dirtytrick" then
        sTargetType = "cmd"
    end
    if not PF1FG.supportsCheckStat(sRollType) or not PF1FG.supportsCheckStat(sTargetType) then
        sProblem = "CMD and CMB are Pathfinder stats. Choose compatible options in Attack Check."
    end
    if (sRollType == "stored" or sTargetType == "stored") and not storedAPI() then
        sProblem = "Stored Roll requires Auto Damage with its action data API. Enable it or choose another check type."
    end
    nDefaultOpposed = nDefaultOpposed or (isOpposedByDefault(sTargetType) and 1 or 0)
    local nTargetOpposed = DB.getValue(node, sConfig .. "targetopposed", nDefaultOpposed)
    if sOldTarget == "dirtytrick" then nTargetOpposed = 0 end
    if b35E and sOldTarget == "feint" then nTargetOpposed = nDefaultOpposed end
    local config = {
        rollmode = modeIndex(rollModes, sRollType),
        targetmode = modeIndex(targetModes, PF1FG.supportsCheckStat(sTargetType) and sTargetType or "ac"),
        problem = sProblem,
        rollskill = sOldTarget == "feint" and "Bluff" or DB.getValue(node, sConfig .. "rollskill", ""),
        rollability = DB.getValue(node, sConfig .. "rollability", "Strength"),
        rollstored = DB.getValue(node, sConfig .. "rollstored", "SELF.DICE"),
        targetstored = DB.getValue(node, sConfig .. "targetstored", "TARGET.TOTAL"),
        rollmod = bLegacyStandard and 0 or DB.getValue(node, sConfig .. "rollmod", 0),
        rollstatic = bLegacyStandard and 0 or DB.getValue(node, sConfig .. "rollstatic", 0),
        targetskill = sTargetSkill,
        targetability = DB.getValue(node, sConfig .. "targetability", "Strength"),
        targetmod = bLegacyStandard and 0 or DB.getValue(node, sConfig .. "targetmod", 0),
        rollterms = trim(DB.getValue(node, sConfig .. "rollterms", "")),
        targetterms = sTerms,
        targetopposed = nTargetOpposed,
        reverseactors = DB.getValue(node, sConfig .. "reverseactors", 0) == 1 and 1 or 0,
        effects = PF1CheckEffects.read(node, sOldTarget),
    }
    return config
end

-- Validate the choices, both formulas, and effect steps before writing settings.
-- Persist the effect rows first so a failed row copy leaves the previous roll
-- configuration in place.
function save(node, config)
    if not node or (DB.isReadOnly and DB.isReadOnly(node)) then return false, "This record is read-only." end
    local rollModes, targetModes = getEditorModes()
    local roll, target = rollModes[config.rollmode + 1], targetModes[config.targetmode + 1]
    if not roll or not target then return false, "Choose the check types." end
    local sRollType, sTargetType = roll.key, target.key
    if sRollType == "skill" and config.rollskill == "" then return false, "Choose the skill to roll." end
    if sTargetType == "skill" and config.targetskill == "" then return false, "Choose the opposing skill." end
    config.rollstored = config.rollstored or "SELF.DICE"
    config.targetstored = config.targetstored or "TARGET.TOTAL"
    if sRollType == "stored" and not validStored(config.rollstored) then return false, "Choose the stored roll value." end
    if sTargetType == "stored" and not validStored(config.targetstored) then return false, "Choose the stored opposing value." end
    config.effects = config.effects or {}
    local valid, reason = PF1CheckEffects.validate(config.effects)
    if not valid then return false, reason end
    config.reverseactors = config.reverseactors == 1 and 1 or 0
    if config.reverseactors == 1 and sRollType == "attack" then
        return false, "Reverse Actors cannot choose a weapon for the target. Use Stored Roll, Formula or another check type."
    end
    config.rollstatic = config.rollstatic == 1 and 1 or 0
    if config.targetopposed == nil then config.targetopposed = isOpposedByDefault(sTargetType) and 1 or 0 end
    for _, sField in ipairs({ "rollterms", "targetterms" }) do
        config[sField] = trim(config[sField])
        local parsed, err = PF1CheckFormula.parse(config[sField])
        if not parsed then return false, err end
    end
    if sTargetType == "formula" and config.targetterms == "" then return false, "Enter the defense formula." end
    local saved, saveError = PF1CheckEffects.save(node, config.effects)
    if not saved then return false, saveError end
    for _, sField in ipairs(aStrings) do
        DB.setValue(node, sConfig .. sField, "string", config[sField])
    end
    DB.setValue(node, sConfig .. "targetmode", "string", sTargetType)
    for _, sField in ipairs(aNumbers) do
        DB.setValue(node, sConfig .. sField, "number", config[sField])
    end
    DB.setValue(node, sConfig .. "rollmode", "string", sRollType)
    if DB.getValue(node, "type", "") == "cast" then
        selectCastCheck(node, DB.getValue(node, "atktype", ""))
    end
    return true
end

-- Treat an unconfigured action or an unmodified standard attack versus AC as a
-- normal native roll. A custom check opts in through its own saved action.
local function activeConfig(node, explicit)
    if not hasConfig(node) then return end
    local bCastCheckSelected = false
    if not explicit and DB.getValue(node, "type", "") == "cast" then
        local attackType = DB.getValue(node, "atktype", "")
        if attackType == "" or attackType == "none" then return end
        bCastCheckSelected = attackType == sCastCheck
        if not bCastCheckSelected and DB.getValue(node, sConfig .. "castmode", "") == "selector" then return end
    end
    local config = read(node)
    if config.problem then return config end
    local rollModes, targetModes = getEditorModes()
    config.sRollType, config.sTargetType = rollModes[config.rollmode + 1].key, targetModes[config.targetmode + 1].key
    if not explicit and not bCastCheckSelected and config.sRollType == "attack" and config.sTargetType == "ac" and
        config.rollmod == 0 and config.targetmod == 0 and #config.effects == 0 and config.targetopposed == 0 and
        config.rollstatic == 0 and config.rollterms == "" and config.targetterms == "" and config.reverseactors == 0 then return end
    if config.reverseactors == 1 and config.sRollType == "attack" then
        config.problem = "Reverse Actors cannot choose a weapon for the target. Use Stored Roll, Formula or another check type."
        return config
    end
    config.sRollChoice = config.sRollType == "skill" and config.rollskill or config.rollability
    if config.sRollType == "cmb" then config.sRollChoice = "CMB" end
    if config.sRollType == "attack" then config.sRollChoice = "Attack" end
    if config.sRollType == "d20" then config.sRollChoice = "d20" end
    if config.sRollType == "cl" then config.sRollChoice = "CL" end
    config.sTargetChoice = config.sTargetType == "skill" and config.targetskill or config.targetability
    if config.sRollType == "stored" then config.sRollChoice = config.rollstored end
    if config.sTargetType == "stored" then config.sTargetChoice = config.targetstored end
    return config
end

-- Older saves used the native attack type to schedule the check. Keep those
-- rolls working until the owner opens the Cast editor or resaves the check.
function migrateCastSelector(node)
    if not hasConfig(node) or (DB.isReadOnly and DB.isReadOnly(node)) or
        DB.getValue(node, sConfig .. "castmode", "") == "selector" then return end
    if activeConfig(node) then
        selectCastCheck(node, DB.getValue(node, "atktype", ""))
    else
        DB.setValue(node, sConfig .. "castmode", "string", "selector")
    end
end

-- The native cast builder interprets the new value as melee. Restore the
-- saved base's range, flags and bonus on the action table before it rolls.
local function applyCastAttackBase(node, rActor, action)
    local sBase = DB.getValue(node, sConfig .. "castattacktype", "melee")
    local bRanged = sBase == "ranged" or sBase == "rtouch"
    action.atktype = sBase
    action.range = bRanged and "R" or "M"
    action.touch = sBase == "mtouch" or sBase == "rtouch"
    action.cm = sBase == "cm"
    if not bRanged and not action.cm then return end

    local bPC = ActorManager.isPC(rActor)
    local sAbility = bRanged and "dexterity" or "strength"
    local nDifference = 0
    if bPC then
        local nodeActor = ActorManager.getCreatureNode(rActor)
        local sAttack = bRanged and "attackbonus.ranged." or "attackbonus.grapple."
        local sOverride = DB.getValue(nodeActor, sAttack .. "ability", "")
        if sOverride ~= "" then sAbility = sOverride end
        nDifference = DB.getValue(nodeActor, sAttack .. "size", 0) + DB.getValue(nodeActor, sAttack .. "misc", 0)
            - DB.getValue(nodeActor, "attackbonus.melee.size", 0) - DB.getValue(nodeActor, "attackbonus.melee.misc", 0)
    end
    if action.cm and not bPC then
        nDifference = ActorManager35E.getAbilityScore(rActor, "cmb") - ActorManager35E.getAbilityScore(rActor, "bab")
    else
        nDifference = nDifference + ActorManager35E.getAbilityBonus(rActor, sAbility)
    end
    action.modifier = action.modifier + nDifference - ActorManager35E.getAbilityBonus(rActor, action.stat)
    action.stat = sAbility
end

-- A full Cast can resolve its cast/SR phase before its custom attack check.
-- Capture the selected operands after Auto Damage associates the targeted
-- batch, before any phase can replace LAST. Keep the snapshots local: no
-- numeric values are placed on a native roll, hotkey or drag payload.
local function cacheSnapshot(cache, order, key, value)
    if not key then return end
    if cache[key] == nil then order[#order + 1] = key end
    cache[key] = value
    if #order > 256 then cache[table.remove(order, 1)] = nil end
end

local function dropSnapshot(cache, order, key)
    if not key or not cache[key] then return end
    cache[key] = nil
    for i, old in ipairs(order) do
        if old == key then table.remove(order, i); break end
    end
end

local function storedConfig(roll)
    local path = roll and (roll.sPF1ACPath or (roll.sDesc or ""):match(sAttackTag))
    local config = path and activeConfig(DB.findNode(path))
    if config and not config.problem and (config.sRollType == "stored" or config.sTargetType == "stored") then return config end
end

local function captureOperands(data, context, source, targets, roll)
    if not context or not source or not data.actorId then return end
    local config = storedConfig(roll)
    if not config then return end
    local snap = { context = context, source = data.actorId(source), self = {}, targets = {} }
    local choices = {}
    if config.sRollType == "stored" then choices[#choices + 1] = config.rollstored end
    if config.sTargetType == "stored" then choices[#choices + 1] = config.targetstored end
    for _, choice in ipairs(choices) do
        if choice:sub(1, 4) == "SELF" then
            snap.self[choice] = storedValue(choice, source, nil, context)
        end
    end
    local function targetValues(target)
        if type(target) == "table" and #target > 0 then
            for _, child in ipairs(target) do targetValues(child) end
        elseif target then
            local id = data.actorId(target)
            if id then
                local values = {}
                for _, choice in ipairs(choices) do
                    if choice:sub(1, 6) == "TARGET" then values[choice] = storedValue(choice, source, target, context) end
                end
                snap.targets[id] = values
            end
        end
    end
    targetValues(targets)
    return snap
end

local function prepareStored(source, targets, rolls)
    local data = storedAPI()
    if not data or type(rolls) ~= "table" then return end
    for _, roll in ipairs(rolls) do
        -- Auto Damage 1.4.0 binds this opaque context ID during targeting.
        -- All actual values are retrieved through its public getValue API.
        local context = roll.sPF1ADContext or data.getActiveContext()
        local snap = captureOperands(data, context, source, targets, roll)
        if snap then cacheSnapshot(tPrepared, aPrepared, roll, snap) end
    end
end

local function snapshotAtLaunch(previous, source, targets, roll, ...)
    local data = storedAPI()
    if data and type(roll) == "table" then
        local key = data.rollKey and data.rollKey(roll)
        local context = key and data.contextOf and data.contextOf(key) or data.getActiveContext()
        local snap = tPrepared[roll]
        dropSnapshot(tPrepared, aPrepared, roll)
        if key and context then
            if not snap or snap.context ~= context then snap = captureOperands(data, context, source, targets, roll) end
            if snap then cacheSnapshot(tSnapshots, aSnapshots, key, snap) end
        end
    end
    return previous(source, targets, roll, ...)
end

local function getLabel(node)
    if DB.getValue(node, "type", "") == "cast" then
        return DB.getValue(node, "...name", "Spell attack")
    end
    return DB.getValue(node, "name", "Weapon attack")
end

-- Use a draft node for edit sessions because native effect controls write
-- through immediately. Focus an already open editor for the same record.
function edit(node)
    if not node then return end
    if DB.isReadOnly and DB.isReadOnly(node) then messageError("This record is read-only."); return end
    for _, old in ipairs(Interface.getWindows("pf1_attackcheck_editor")) do
        if old.isEditing(node) then
            Interface.openWindow("pf1_attackcheck_editor", DB.getPath(old.getDatabaseNode()))
            return
        end
        old.close()
    end
    local draft = PF1CheckEffects.initDraft(node, read(node).effects)
    if not draft then messageError("Could not start editing this record."); return end
    local window = Interface.openWindow("pf1_attackcheck_editor", DB.getPath(draft))
    if window then window.bindAttackCheck(node, draft) else PF1CheckEffects.closeDraft(draft) end
end

function getEditorLabel(node)
    return getLabel(node)
end

-- A weapon or Cast Action sits below its owning PC, NPC, or tracker entry. Walk
-- up to that owner so skill suggestions reflect the source's character sheet.
function getEditorActor(node)
    local parent = node
    while parent do
        local path = DB.getPath(parent)
        if path:match("^charsheet%.[^.]+$") or path:match("^combattracker%.list%.[^.]+$") or path:match("^npc%.[^.]+$") then
            return ActorManager.resolveActor(parent)
        end
        parent = DB.getParent(parent)
    end
end

local function getActorPath(rActor)
    local node = rActor and ActorManager.getCTNode(rActor)
    return node and DB.getPath(node)
end

local function findCombatant(path)
    if type(path) ~= "string" or not path:match("^combattracker%.list%.[^.@]+$") then return end
    local node = DB.findNode(path)
    return node and ActorManager.resolveActor(node)
end

-- When resolving a player request, check that an action or equipment reference
-- belongs to the declared source's creature record.
local function isSourceRecord(node, rActor)
    local creature = ActorManager.getCreatureNode(rActor)
    if not (node and creature) then return false end
    local prefix = DB.getPath(creature) .. "."
    return DB.getPath(node):sub(1, #prefix) == prefix
end

local function isTrue(value)
    return value == true or value == 1 or value == "1" or value == "true"
end

-- Remove the private routing fields from the copy sent to chat. Keep the source
-- roll intact so multiple target callbacks can still resolve it.
local function displayRoll(roll, sTag)
    local shown = PF1FG.shallowCopy(roll)
    shown.sDesc = (roll.sDesc or ""):gsub(sTag, "")
    shown.sDesc = shown.sDesc:gsub(" %[PF1ACR [MR]%]", ""):gsub(" %[ATTACK CHECK #(%d+)%]", function(n)
        return tonumber(n) > 1 and (" [#" .. n .. "]") or ""
    end)
    shown.sPF1ACPath, shown.sPF1ACDef, shown.sPF1ACRange, shown.nPF1ACOrder = nil, nil, nil, nil
    return shown
end

-- Native actions can supply a string or a list of tags. Normalize the list to
-- what the comparison and out-of-band message paths share.
local function displayTags(tags)
    if type(tags) == "string" then return tags end
    if type(tags) ~= "table" then return end
    local aTags = {}
    for _, tag in ipairs(tags) do if type(tag) == "string" then aTags[#aTags + 1] = tag end end
    return table.concat(aTags, ";")
end

local function roller(check)
    return check.config.reverseactors == 1 and check.target or check.source
end

local function defender(check)
    return check.config.reverseactors == 1 and check.source or check.target
end

local function finishCheck(check, bHit, nMargin)
    if bHit then PF1CheckEffects.apply(check, nMargin) end
    -- The final comparison is authoritative for Feint, opposed and fixed-
    -- defense checks. Other extensions can use this once the success effects
    -- have been applied, including when the player rolled on another client.
    if GameManager and GameManager.callEventFunctions then
        GameManager.callEventFunctions("onPF1AttackCheckResolved", check.source, check.target, {
            sRecordPath = DB.getPath(check.node), sDesc = check.actionDesc,
            sResult = bHit and "hit" or "miss", bSecret = check.secret,
            roll = check.storedResultRoll,
            bReverseActors = check.config.reverseactors == 1,
            rRollActor = roller(check), rAgainstActor = defender(check),
        })
    end
end

-- Rebuild the native attack-result shape for rolled checks so overlays, miss
-- targeting, and weapon integrations receive the usual callbacks.
-- Use the resolved rolls, never the reversed action's zero-dice placeholder.
function outputSkillResult(check, total, label, dc, passed)
    local function operand(actor, choice, mod, value)
        local bonus = mod and string.format(" (%+g)", mod) or ""
        return string.format("%s — %s%s = %g", actor and ActorManager.getDisplayName(actor) or "", choice, bonus, value)
    end
    local actor, other = roller(check), defender(check)
    local skill = check.config.sRollChoice
    local result = passed and "SUCCESS" or "FAILURE"
    local long = { font = "msgfont", text = operand(actor, skill, check.rollBonus, total)
        .. " vs " .. operand(other, label, check.defenseBonus, dc) .. " — " .. result }
    local short = { font = "msgfont", text = ActorManager.getDisplayName(actor) .. " — " .. skill .. " — " .. result }
    PF1FG.outputResult(check.secret, actor, other, long, short)
end

local function outputAttack(check, sDefence, nDC, bHit, bTie, nCompared)
    local sTarget = ActorManager.getDisplayName(defender(check))
    local sResult = bHit and "[HIT]" or "[MISS]"
    local sIcon = bHit and "roll_attack_hit" or "roll_attack_miss"
    local nTotal = nCompared or check.total
    if check.context and check.config.sRollType == "skill" then
        outputSkillResult(check, nTotal, sDefence, nDC, bHit)
        if check.config.reverseactors == 1 then return end
    end
    -- Reversed comparisons are not new attacks by the configured action owner.
    -- Publish the verdict without clearing critical state or native targeting.
    if check.config.reverseactors == 1 then
        local name = ActorManager.getDisplayName(roller(check))
        local short = { font = "msgfont", icon = sIcon,
            text = string.format("Reverse check: %s -> [at %s] %s", name, sTarget, sResult) }
        local long = { font = "msgfont", icon = sIcon,
            text = string.format("%s: %s [%g] -> [at %s] %s [%s %g]%s", check.label, name, nTotal, sTarget,
                sResult, sDefence, nDC, bTie and " [TIE]" or "") }
        PF1FG.outputResult(check.secret, roller(check), defender(check), long, short)
        return
    end
    -- Static totals can reuse an earlier attack. Publish their comparison and
    -- success effects without firing another native attack or clearing its state.
    local bRemove = not check.static and not check.full
        and (check.removeOnMiss or (OptionsManager and OptionsManager.isOption("RMMT", "on")))
    if not check.static and ActionAttack and ActionAttack.clearCritState then
        local ok, err = pcall(ActionAttack.clearCritState, check.source, check.target)
        if not ok then PF1FG.logIssue("Clear critical attack state", err) end
    end

    if not check.static and ActionAttack and ActionAttack.onAttackResolve and ActionsManager.createActionMessage then
        local aMessages = { sResult, string.format("[%s %g]", sDefence, nDC) }
        if bTie then aMessages[#aMessages + 1] = "[TIE]" end
        local nOrder = check.order or 1
        local sRange = check.range == "R" and "R" or "M"
        local sOrder = nOrder > 1 and (" #" .. nOrder) or ""
        local roll = {
            sType = "attack", sDesc = string.format("[ATTACK%s (%s)] %s", sOrder, sRange, check.label),
            sLabel = check.label, nOrder = nOrder, sRange = sRange, range = sRange, sResult = bHit and "hit" or "miss",
            nTotal = nTotal, nDefenseVal = nDC, nAtkEffectsBonus = 0, nDefEffectsBonus = 0,
            nMissChance = 0, nAdditionalDefenseForCC = 0, nFirstDie = check.firstDie or 0, bCritThreat = false,
            aDice = {}, nMod = 0, aMessages = aMessages, tags = check.tags,
            bSpell = check.spell, bRemoveOnMiss = bRemove, bSecret = check.secret, bTower = check.secret,
            sPF1ACPath = DB.getPath(check.node),
        }
        for _, field in ipairs(aItemFields) do roll[field] = check[field] end
        if check.full then roll.sDesc = roll.sDesc .. " [FULL]" end
        if check.spell then roll.sDesc = roll.sDesc .. " [ACTION]" end
        local result = ActionsManager.createActionMessage(check.source, roll)
        result.text = string.format("%s [%g] -> [at %s]", check.label, nTotal, sTarget)
        result.icon = sIcon
        if PF1FG.publishAttack(check.source, check.target, roll, result) then return end
    end

    local short = { font = "msgfont", icon = sIcon,
        text = string.format("%s -> [at %s] %s", check.static and "Check" or "Attack", sTarget, sResult) }
    local long = { font = "msgfont", icon = sIcon, text = string.format("%s [%g] -> [at %s] %s [%s %g]%s",
        check.label, nTotal, sTarget, sResult, sDefence, nDC, bTie and " [TIE]" or "") }
    PF1FG.outputResult(check.secret, check.source, check.target, long, short)
    if not bHit and bRemove then
        local sSource, sTargetCT = getActorPath(check.source), getActorPath(check.target)
        if sSource and sTargetCT then TargetingManager.removeTarget(sSource, sTargetCT) end
    end
end

-- Apply Feint's creature penalty before deciding success and the hit margin.
-- Publish the Feint result as a skill outcome and let the configured success
-- rows add the marker for the next eligible melee attack.
local function resolveFeint(check, nDC, nTotal, bOpposed)
    local nPenalty, sError = PF1CombatManeuvers.getFeintPenalty(defender(check))
    local bHit = false
    local sDetail = sError and (" [" .. sError .. "]") or " [Target cannot be feinted]"
    if nPenalty then
        nTotal = nTotal - nPenalty
        bHit = nTotal > nDC or (not bOpposed and nTotal == nDC)
        sDetail = string.format(" [%s %g]", bOpposed and "Opposed Feint" or "Feint DC", nDC)
        if nPenalty > 0 then sDetail = sDetail .. string.format(" [Feint penalty -%g]", nPenalty) end
    end
    if check.verdict then return check.verdict(bHit, nTotal, nDC, "Feint") end
    local sTarget = ActorManager.getDisplayName(defender(check))
    local sResult, sIcon = "[MISS]", "roll_attack_miss"
    if bHit then sResult, sIcon = "[HIT]", "roll_attack_hit" end
    local short = { font = "msgfont", icon = sIcon, text = string.format("Feint -> [at %s] %s", sTarget, sResult) }
    local long = { font = "msgfont", icon = sIcon, text = string.format("Feint [%g] -> [at %s] %s%s",
        nTotal, sTarget, sResult, sDetail) }
    PF1FG.outputResult(check.secret, roller(check), defender(check), long, short)
    finishCheck(check, bHit, nTotal - nDC)
end

local resolveHost, resolveReverse, resolveSource

local function checkError(check, reason)
    if check.fail then return check.fail(reason) end
    messageError(reason)
end

-- A native attack or grapple result handler would compare defense itself. Display
-- that roll's dice directly here and reserve the outcome for this controller.
local function showCheck(previous, rSource, rTarget, shown, ...)
    if shown.sType == "grapple" or shown.sType == "attack" then
        Comm.deliverChatMessage(ActionsManager.createActionMessage(rSource, shown))
    else
        previous(rSource, rTarget, shown, ...)
    end
end

-- First handle a pending defender roll by its unique ID. Otherwise look for an
-- Attack Check source action. An untagged roll belongs to the normal result
-- pipeline. Player sessions send their completed source roll to the GM.
local function onResult(previous, rSource, rTarget, rRoll, ...)
    local sDesc = rRoll.sDesc or ""
    local id = rRoll.sPF1ACDef or sDesc:match(sDefenceTag)
    if id then
        local pending = tDefences[tostring(id)]
        if not pending or getActorPath(rSource) ~= pending.roller then return true end
        tDefences[tostring(id)] = nil
        local function resolvePending(...)
            local shown = displayRoll(rRoll, sDefenceTag)
            showCheck(previous, rSource, rTarget, shown, ...)
            local total = PF1SkillRolls.getTotal(shown)
            if not total then return checkError(pending.check, "No roll total was received.") end
            if pending.check.afterRoll then
                return pending.check.afterRoll(rRoll, function() pending.finish(total, shown, rRoll) end)
            end
            pending.finish(total, shown, rRoll)
        end
        local ok, err = pcall(resolvePending, ...)
        pending.release()
        if not ok then
            if pending.check.fail then pending.check.fail(err) else error(err, 0) end
        end
        return true
    end

    local sPath = rRoll.sPF1ACPath or sDesc:match(sAttackTag)
    if not sPath then return false end
    local shown = displayRoll(rRoll, sAttackTag)
    local bStatic = rRoll.sType == sStaticRoll or rRoll.sType == sReverseRoll
    local node = DB.findNode(sPath)
    local config = activeConfig(node)
    local bStored = config and (config.sRollType == "stored" or config.sTargetType == "stored")
    if not bStored and not bStatic then showCheck(previous, rSource, rTarget, shown, ...) end
    if not config then messageError("The attack check settings are unavailable."); return true end
    if config.problem then messageError(config.problem); return true end
    if not rSource or not rTarget then messageError("Select a target or drop the attack on a target."); return true end
    local nStoredRoll, nStoredDefense, sContext
    local data = storedAPI()
    if data then sContext = data.getActiveContext() end
    if bStored then
        local data = storedAPI()
        sContext = data and data.getActiveContext()
        local key = data and data.rollKey and data.rollKey(rRoll)
        local snap = key and tSnapshots[key]
        if snap and (snap.context ~= sContext or snap.source ~= data.actorId(rSource)) then snap = nil end
        -- A native result callback runs inside the linked action context. If a
        -- roll did not pass the targeting/launch adapters, read the API here.
        local function fetch(choice)
            if not sContext then return nil end
            if snap then
                if choice:sub(1, 4) == "SELF" then return snap.self[choice] end
                local values = snap.targets[data.actorId(rTarget)]
                return values and values[choice]
            end
            if choice:sub(1, 4) == "SELF" then
                local cache = rRoll.tPF1ACStoredSelf
                if not cache or cache.context ~= sContext then
                    cache = { context = sContext, values = {} }
                    rRoll.tPF1ACStoredSelf = cache
                end
                if cache.values[choice] == nil then
                    local value = storedValue(choice, rSource, rTarget, sContext)
                    if value == nil then cache.values[choice] = false else cache.values[choice] = value end
                end
                return cache.values[choice] ~= false and cache.values[choice] or nil
            end
            return storedValue(choice, rSource, rTarget, sContext)
        end
        if config.sRollType == "stored" then nStoredRoll = fetch(config.rollstored) end
        if config.sTargetType == "stored" then nStoredDefense = fetch(config.targetstored) end
        -- Each target consumes its part of the snapshot. No stored values are
        -- needed after the last comparison has captured its inputs.
        if snap then
            local targetId = data.actorId(rTarget)
            if targetId then snap.targets[targetId] = nil end
            if not next(snap.targets) then dropSnapshot(tSnapshots, aSnapshots, key) end
        end
        if config.sRollType == "stored" and nStoredRoll == nil then
            messageError("Stored Roll unavailable: " .. config.rollstored); return true
        end
        if config.sTargetType == "stored" and nStoredDefense == nil then
            messageError("Stored Roll unavailable: " .. config.targetstored); return true
        end
    end
    if bStored and not bStatic then showCheck(previous, rSource, rTarget, shown, ...) end
    local nTotal
    -- CoreRPG has already merged the roller's tabletop modifiers into nMod.
    if bStatic then nTotal = PF1SkillRolls.finite(shown.nMod) else nTotal = PF1SkillRolls.getTotal(shown) end
    if not nTotal then messageError("No attack check total was received."); return true end
    if nStoredRoll ~= nil then
        nTotal = nTotal + nStoredRoll
        -- A delayed opposing check can leave this native callback before the
        -- final verdict. Auto Damage must still see the real base total.
        rRoll.nTotal = nTotal
    end
    local die = shown.aDice and shown.aDice[1]
    local check = {
        source = rSource, target = rTarget, node = node, label = getLabel(node), total = nTotal, config = config,
        rollBonus = PF1SkillRolls.finite(shown.nMod), static = bStatic, actionDesc = sDesc, storedRoll = nStoredRoll,
        firstDie = type(die) == "table" and PF1SkillRolls.finite(die.result or die.value) or nil,
        secret = isTrue(rRoll.bSecret) or isTrue(rRoll.bTower), removeOnMiss = isTrue(rRoll.bRemoveOnMiss),
        full = isTrue(rRoll.bFullAttack) or sDesc:find("[FULL]", 1, true) ~= nil,
        order = tonumber(rRoll.nPF1ACOrder) or tonumber(sDesc:match(" %[ATTACK CHECK #(%d+)%]")),
        spell = DB.getValue(node, "type", "") == "cast",
        range = rRoll.sPF1ACRange or sDesc:match(" %[PF1ACR ([MR])%]"),
        touch = sDesc:find("[TOUCH]", 1, true) ~= nil,
        tags = displayTags(shown.tags), storedDefense = nStoredDefense, context = sContext,
    }
    if bStored or config.reverseactors == 1 then
        -- The final check event is consumed by Auto Damage before it starts a
        -- further link. Report the actual comparison input, not the zero-dice
        -- placeholder's modifier. A reused value does not invent new dice.
        check.storedResultRoll = PF1FG.shallowCopy(rRoll)
        check.storedResultRoll.nTotal = nTotal
        check.storedResultRoll.tPF1ACStoredSelf = nil
    end
    -- Some weapon builders attach equipment metadata to the source actor instead of
    -- the roll. Preserve it before the final result is synthesized.
    for _, field in ipairs(aItemFields) do check[field] = shown[field] or rSource[field] end
    if Session.IsHost then
        if config.reverseactors == 1 then resolveReverse(check) else resolveSource(check) end
    else
        nRequest = nRequest + 1
        local msg = { type = sRequest, source = getActorPath(rSource), target = getActorPath(rTarget),
            path = sPath, total = tostring(nTotal), user = User.getUsername(), tags = check.tags,
            actionDesc = check.actionDesc,
            firstDie = check.firstDie and tostring(check.firstDie) or nil,
            static = bStatic and "1" or "0",
            full = check.full and "1" or "0", secret = check.secret and "1" or "0",
            remove = check.removeOnMiss and "1" or "0", order = tostring(check.order or 1), range = check.range or "M",
            touch = check.touch and "1" or "0",
            storedDefense = nStoredDefense ~= nil and tostring(nStoredDefense) or nil,
            storedRoll = nStoredRoll ~= nil and tostring(nStoredRoll) or nil,
            id = tostring(os.time()) .. "." .. nRequest }
        for _, field in ipairs(aItemFields) do msg[field] = check[field] end
        Comm.deliverOOBMessage(msg, "")
    end
    return true
end

-- Build the defense from the target's live stats, its formula terms, and the flat
-- adjustment. AC and CMD delegate to the native defense helpers. Return either a
-- fixed value or a native/formula roll for an opposed comparison.
local function getDefense(check, nTerms)
    local config = check.config
    local kind = config.sTargetType
    local rRoller, rDefender = roller(check), defender(check)
    local err

    local defense = { opposed = config.sTargetType ~= "stored" and config.targetopposed == 1 }
    local nBase, nCompared, rRoll, sLabel
    if kind == "value" then
        nBase, sLabel = check.defenseValue, "DC"
    elseif kind == "stored" then
        nBase, sLabel = check.storedDefense, config.targetstored
        if nBase == nil then return nil, "Stored Roll unavailable: " .. config.targetstored end
    elseif kind == "cmd" then
        nBase, nCompared = PF1SkillRolls.getCMD(rRoller, rDefender, check.total, check.tags, config.sRollType == "cmb")
        sLabel = "CMD"
    elseif kind == "ac" then
        nBase, nCompared = PF1SkillRolls.getAC(rRoller, rDefender, check.total, check.tags,
            config.sRollType == "attack", check.range, check.touch)
        sLabel = "AC"
    elseif kind == "formula" then
        nBase, sLabel = 0, "Defense"
    elseif kind == "cl" then
        nBase, err = PF1SkillRolls.getCasterLevel(rDefender, nil, check.casterLevel)
        if not nBase then return nil, err end
        sLabel = "Caster Level"
    else
        rRoll, sLabel = PF1SkillRolls.makeCheck(rDefender, kind, config.sTargetChoice, 0)
        if not rRoll then return nil, sLabel end
        nBase = PF1SkillRolls.finite(rRoll.nMod)
    end
    if not nBase then return nil, "Could not calculate " .. sLabel .. "." end
    defense.value = nBase + nTerms + config.targetmod
    -- The defense hooks may also adjust the attacker. A static total is final at
    -- launch, including when it already contains the original attack's effects.
    defense.compared, defense.label = check.static and check.total or nCompared or check.total, sLabel
    if defense.opposed and kind ~= "value" and not (kind == "formula" and PF1CheckFormula.hasDice(config.targetterms)) then
        defense.roll = rRoll or PF1CheckFormula.makeRoll(rDefender, sLabel .. " check", defense.value)
        defense.roll.nMod = defense.value
    end
    return defense
end

-- A fixed DC can be met exactly. An opposed roll must be beaten. Natural 1 and
-- 20 override the comparison only for static-defense Attack and CMB rolls.
-- Publish before applying effects to preserve native attack event order.
local function compare(check, defense, nDC)
    local config, nTotal = check.config, defense.compared
    local strict = defense.opposed or check.strict
    if PF1CheckEffects.hasFeint(config.effects) then return resolveFeint(check, nDC, nTotal, strict) end
    local bTie = strict and nTotal == nDC
    local bHit = nTotal > nDC or (not strict and nTotal == nDC)
    if not check.static and not defense.opposed and (config.sRollType == "attack" or config.sRollType == "cmb") then
        if check.firstDie == 1 then bHit = false end
        if check.firstDie == 20 then bHit = true end
    end
    if check.verdict then return check.verdict(bHit, nTotal, nDC, defense.label) end
    outputAttack(check, defense.label, nDC, bHit, bTie, nTotal)
    finishCheck(check, bHit, nTotal - nDC)
end

-- CoreRPG discards cancelled manual dice without invoking a result handler.
function cancelManualCheck(description)
    local id = (description or ""):match(sDefenceTag)
    local pending = id and tDefences[id]
    if pending and pending.check.cancel then pending.check.cancel() end
end

-- Both the reversed primary roll and an opposed defense use the same pending
-- callback mechanism. Retain Auto Damage's context across asynchronous dice.
local function launchCheckRoll(check, rActor, rOther, rRoll, finish)
    if not PF1FG.ensureResultObserver(rRoll.sType) then
        checkError(check, "The check result handler is unavailable."); return false
    end
    nDefence = nDefence + 1
    local id = tostring(nDefence)
    local data = check.context and storedAPI()
    local lease = data and data.retain and data.release and data.associate and data.retain(check.context)
    local function release()
        if lease then data.release(lease); lease = nil end
    end
    tDefences[id] = { check = check, roller = getActorPath(rActor), finish = finish, release = release }
    if check.track then
        check.track(id, function()
            if tDefences[id] then
                tDefences[id] = nil
                release()
            end
        end)
    end
    if check.rollScope then rRoll.sPF1SkillScope = check.rollScope end
    rRoll.sPF1ACDef = id
    rRoll.sDesc = rRoll.sDesc .. " [PF1ACDEF " .. id .. "]"
    rRoll.bSecret = check.secret or check.fromClient or nil
    local function rollPending()
        local pending = tDefences[id]
        if not pending or pending.started then return end
        pending.started = true
        if lease and not data.associate(lease, rActor, rRoll, { rOther }) then
            tDefences[id] = nil
            release()
            checkError(check, "The stored roll context is no longer available.")
            return
        end
        local ok, err = pcall(ActionsManager.actionDirect, rActor, rRoll.sType, { rRoll }, { { rOther } })
        if not ok or err == false then
            tDefences[id] = nil
            release()
            PF1FG.logIssue("Check roll launch", err)
            checkError(check, "Could not launch the check roll.")
        end
    end
    if Timer and Timer.start then
        local ok, scheduled = pcall(Timer.start, 0.01, rollPending)
        if not ok or scheduled == false then rollPending() end
    else
        rollPending()
    end
    return true
end

local function finishDefense(check, nTerms)
    local ok, defense, err = pcall(getDefense, check, nTerms)
    if not ok then PF1FG.logIssue("Attack Check defense calculation", defense) end
    if not ok or not defense then checkError(check, err or "Could not calculate the target's defense."); return end
    if not defense.roll then return compare(check, defense, defense.value) end
    launchCheckRoll(check, defender(check), roller(check), defense.roll, function(nDC, shown)
        check.defenseBonus = shown and PF1SkillRolls.finite(shown.nMod)
        compare(check, defense, nDC)
    end)
end

local function resolveTerms(check, formula, actor, other, finish)
    local function launch(roll, callback)
        return launchCheckRoll(check, actor, other, roll, callback)
    end
    local function complete(total, err)
        if not total then checkError(check, err or "Could not calculate the formula."); return end
        finish(check, total)
    end
    local ok, err = pcall(PF1CheckFormula.resolve, formula, actor, other, check, launch, complete)
    if not ok then
        PF1FG.logIssue("Attack Check formula", err)
        checkError(check, "Could not resolve the check formula.")
    end
end

resolveHost = function(check)
    if check.config.reverseactors == 1 and check.spell then
        check.casterLevel = PF1SkillRolls.getActionCasterLevel(check.node)
    end
    resolveTerms(check, check.config.targetterms, defender(check), roller(check), finishDefense)
end

-- The original attack carries the base modifier and the tabletop modifier.
-- Resolve explicit dice once the host has both actors, including client casts.
resolveSource = function(check)
    if not PF1CheckFormula.hasDice(check.config.rollterms) then return resolveHost(check) end
    if check.spell then check.casterLevel = PF1SkillRolls.getActionCasterLevel(check.node) end
    resolveTerms(check, check.config.rollterms, check.source, check.target, function(current, terms)
        current.total = current.total + terms
        if current.storedResultRoll then current.storedResultRoll.nTotal = current.total end
        current.casterLevel = nil
        resolveHost(current)
    end)
end

-- Public and reversed checks share the primary roll builder. Stored operands
-- have already been captured using the original SELF/TARGET roles.
local function finishPrimary(check, nTerms)
    local config = check.config
    local rActor, rOther = roller(check), defender(check)
    local nModifier = config.rollmod + nTerms
    local function resolveValue(nTotal, shown)
        if not config.sTargetType and check.rollOnly then return check.rollOnly(nTotal, shown) end
        check.total = nTotal
        check.rollBonus = shown and PF1SkillRolls.finite(shown.nMod)
        local die = shown and shown.aDice and shown.aDice[1]
        check.firstDie = type(die) == "table" and PF1SkillRolls.finite(die.result or die.value) or nil
        if check.storedResultRoll then
            check.storedResultRoll.nTotal = nTotal
            check.storedResultRoll.aDice = shown and shown.aDice or {}
        end
        check.casterLevel = nil
        resolveHost(check)
    end
    if config.sRollType == "value" then
        check.static = true
        return resolveValue(check.rollValue + nModifier)
    end
    if config.sRollType == "stored" then
        if check.storedRoll == nil then checkError(check, "Stored Roll unavailable: " .. config.rollstored); return end
        check.static = true
        return resolveValue(check.storedRoll + nModifier)
    end
    if config.sRollType == "d20" and PF1CheckFormula.hasDice(config.rollterms) then
        check.static = true
        return resolveValue(nModifier)
    end
    local rRoll, sError
    if config.sRollType == "attack" and check.nativeAttack then
        rRoll = check.nativeAttack
        rRoll.nMod = (rRoll.nMod or 0) + nModifier
    elseif config.sRollType == "d20" then
        rRoll = PF1CheckFormula.makeRoll(rActor, "Formula check", nModifier)
    elseif config.sRollType == "cl" then
        local nCL
        nCL, sError = PF1SkillRolls.getCasterLevel(rActor, nil, check.casterLevel)
        if nCL then rRoll = PF1CheckFormula.makeRoll(rActor, "Caster Level check", nCL + nModifier) end
    else
        rRoll, sError = PF1SkillRolls.makeCheck(rActor, config.sRollType, config.sRollChoice, nModifier)
    end
    if not rRoll then checkError(check, sError or "Could not build the check."); return end
    check.static = config.rollstatic == 1
    if check.static then
        local nBase = PF1SkillRolls.finite(rRoll.nMod)
        if nBase == nil then checkError(check, "No check total was received."); return end
        return resolveValue(nBase)
    end
    rRoll.tags = check.tags
    launchCheckRoll(check, rActor, rOther, rRoll, resolveValue)
end

resolveReverse = function(check)
    resolveTerms(check, check.config.rollterms, roller(check), defender(check), finishPrimary)
end

-- Host API adapter. Use the same primary builder as reversed checks so
-- callers need no temporary database record or sheet control.
function runPublicCheck(check, request)
    local config
    if request.node then
        if not isSourceRecord(request.node, check.source) then
            return check.fail("The saved check must belong to the source.")
        end
        config = activeConfig(request.node, true)
        if not config or config.problem then return check.fail(config and config.problem or "No saved check.") end
        check.node = request.node
        check.spell = DB.getValue(check.node, "type", "") == "cast"
        check.label = getLabel(check.node)
        if check.spell then check.casterLevel = PF1SkillRolls.getActionCasterLevel(check.node) end
    else
        local kind = "value"
        if request.skill then
            kind = "skill"
        elseif request.ability then
            kind = "ability"
        end
        check.rollValue = request.rollValue
        check.label = request.skill or request.ability or "Roll"
        config = { sRollType = kind, sRollChoice = check.label,
            rollterms = "", targetterms = "", rollmod = 0, targetmod = 0, rollstatic = 0,
            reverseactors = 0, targetopposed = 0, effects = {} }
    end
    check.config = config
    check.strict = request.strict
    if request.reverseActors ~= nil then config.reverseactors = request.reverseActors and 1 or 0 end
    if config.reverseactors == 1 and config.sRollType == "attack" then
        return check.fail("A saved weapon attack cannot be reversed.")
    end
    if request.static ~= nil then config.rollstatic = request.static and 1 or 0 end

    -- Supplied totals are complete. Even an opposed comparison must never
    -- add a fresh d20 to a value that was already rolled by the caller.
    local kind
    if request.defense then
        kind = request.defense:lower()
        if kind ~= "ac" and kind ~= "cmd" then return check.fail("Expected AC or CMD.") end
    elseif request.dc or request.defenseValue then
        kind = "value"
        check.defenseValue = request.dc or request.defenseValue
    elseif request.defenseSkill then
        kind = "skill"
    elseif request.defenseAbility then
        kind = "ability"
    elseif request.formula then
        kind = "formula"
    end
    if kind then
        config.sTargetType = kind
        config.sTargetChoice = request.defenseSkill or request.defenseAbility
        config.targetterms, config.targetopposed = request.formula or "", 0
    end
    if config.sTargetType and not PF1FG.supportsCheckStat(config.sTargetType) then
        return check.fail("Unsupported defense.")
    end
    if request.opposed ~= nil then config.targetopposed = request.opposed and 1 or 0 end
    config.rollmod = config.rollmod + (request.modifier or 0)
    config.targetmod = config.targetmod + (request.defenseModifier or 0)
    for _, formula in ipairs({ config.rollterms, config.targetterms }) do
        local parsed, err = PF1CheckFormula.parse(formula)
        if not parsed then return check.fail(err) end
    end
    if config.sRollType == "stored" or config.sTargetType == "stored" then
        local data = storedAPI()
        check.context = data and data.getActiveContext()
        check.storedRoll = storedValue(config.rollstored, check.source, check.target, check.context)
        check.storedDefense = storedValue(config.targetstored, check.source, check.target, check.context)
    end
    if config.sRollType == "attack" then
        local action
        if check.spell then
            action = SpellManager.getSpellAction(check.source, check.node, "atk")
        else
            local _, weapon = CharManager.getWeaponAttackRollStructures(check.node, 1)
            action = weapon
        end
        if not action then return check.fail("The saved attack is unavailable.") end
        action.nodePF1AttackCheck = nil
        check.nativeAttack = ActionAttack.getRoll(check.source, action)
        if not check.nativeAttack then return check.fail("Could not build the saved attack.") end
        check.range, check.touch = action.range, action.touch
    end
    resolveTerms(check, config.rollterms, roller(check), defender(check), finishPrimary)
end

-- Resolve the live combatants and saved configuration on the GM. Check that the
-- claimed owner controls the source, reject duplicate request IDs, and keep only
-- item references under that actor's record.
local function receive(msg)
    if not Session.IsHost or not msg or type(msg.id) ~= "string" or not msg.id:match("^%d+%.%d+$") or
        type(msg.user) ~= "string" or msg.user == "" or type(msg.path) ~= "string" then return end
    local sRequestKey = msg.user .. ":" .. msg.id
    if tReceived[sRequestKey] then return end
    local rSource, rTarget = findCombatant(msg.source), findCombatant(msg.target)
    if not rSource or not rTarget then return end
    local nodeCreature = ActorManager.getCreatureNode(rSource)
    if not nodeCreature or (DB.getOwner(nodeCreature) ~= msg.user and DB.getOwner(ActorManager.getCTNode(rSource)) ~= msg.user) then return end
    local node = DB.findNode(msg.path)
    if not isSourceRecord(node, rSource) then return end
    local config, nTotal = activeConfig(node), PF1SkillRolls.finite(msg.total)
    if not config or not nTotal then return end
    if config.problem then messageError(config.problem); return end
    -- The client resolves only values visible in its own action-data API. Like
    -- the existing source total, this numeric snapshot travels to the GM for
    -- the final comparison; never send hidden records or a whole dataset.
    local storedDefense
    if config.sTargetType == "stored" then
        storedDefense = PF1SkillRolls.finite(msg.storedDefense)
        if storedDefense == nil then messageError("Stored Roll unavailable: " .. config.targetstored); return end
    end
    local storedRoll
    if config.reverseactors == 1 and config.sRollType == "stored" then
        storedRoll = PF1SkillRolls.finite(msg.storedRoll)
        if storedRoll == nil then messageError("Stored Roll unavailable: " .. config.rollstored); return end
    end
    tReceived[sRequestKey] = true
    local check = { source = rSource, target = rTarget, node = node, config = config, label = getLabel(node), total = nTotal,
        static = isTrue(msg.static), actionDesc = type(msg.actionDesc) == "string" and msg.actionDesc or nil,
        firstDie = PF1SkillRolls.finite(msg.firstDie), tags = displayTags(msg.tags),
        secret = isTrue(msg.secret), full = isTrue(msg.full), removeOnMiss = isTrue(msg.remove), fromClient = true,
        order = PF1SkillRolls.finite(msg.order), range = msg.range, touch = isTrue(msg.touch),
        spell = DB.getValue(node, "type", "") == "cast", storedDefense = storedDefense, storedRoll = storedRoll }
    if config.sRollType == "stored" or config.sTargetType == "stored" or config.reverseactors == 1 then
        check.storedResultRoll = { sType = check.static and sStaticRoll or "attack",
            sDesc = check.actionDesc or "", nTotal = nTotal, aDice = {}, bSecret = check.secret }
    end
    local source
    for _, field in ipairs(aItemFields) do
        local path = msg[field]
        if type(path) == "string" and isSourceRecord(DB.findNode(path), rSource) then
            source = source or PF1FG.shallowCopy(rSource)
            check[field], source[field] = path, path
        end
    end
    check.source = source or rSource
    if config.reverseactors == 1 then
        local data = storedAPI()
        local key = data and data.rollKey and data.rollKey({ sDesc = check.actionDesc })
        local context = key and data.contextOf and data.contextOf(key)
        -- A host may not yet have a local context for a client-originating roll.
        -- If it does, retain that context while the host resolves the checks.
        if context and data.isActive and data.isActive(context) then check.context = context end
        resolveReverse(check)
    else
        resolveSource(check)
    end
end

local function errorRoll(sMessage)
    return { sType = "pf1attackcheckerror", aDice = {}, nMod = 0, sDesc = sMessage }
end

-- Start from the native attack data. Preserve action tags, range, iteration,
-- weapon references, and secrecy when using a different die or modifier. Write
-- both a roll field and a description marker to carry the configured action.
local function getAttackRoll(rActor, rAction, node, config, native, ...)
    if config.problem then return errorRoll(config.problem) end
    native = native or {}
    local sTags = displayTags(native.tags) or displayTags(select(1, ...)) or displayTags(rAction.tags)
    local ok, nTerms, sTermsError = true, 0, nil
    local explicitDice = PF1CheckFormula.hasDice(config.rollterms)
    if config.reverseactors ~= 1 and not explicitDice then
        ok, nTerms, sTermsError = pcall(PF1CheckFormula.evaluate, config.rollterms, rActor, nil,
            { tags = sTags, range = native.sRange or rAction.range, casterLevel = rAction.nPF1CasterLevel })
    end
    if not ok then PF1FG.logIssue("Attack Check formula", nTerms) end
    if not ok or not nTerms then
        return errorRoll(sTermsError or "Could not calculate the roll formula.")
    end
    local nModifier = config.rollmod + nTerms
    local rRoll, sError
    if config.reverseactors == 1 then
        rRoll = { sType = sReverseRoll, sDesc = "Reverse check", aDice = {}, nMod = 0 }
    elseif config.sRollType == "attack" then
        if native.sType then
            rRoll = native
            rRoll.nMod = (rRoll.nMod or 0) + nModifier
        end
        sError = "The weapon or spell attack roll is unavailable."
    elseif config.sRollType == "stored" then
        -- The target and the active data context are only reliable at native
        -- resolution. Queue a zero-dice static check carrying ordinary terms;
        -- onResult reads the stored base before publishing this check.
        rRoll = { sType = sStaticRoll, sDesc = "Stored Roll " .. config.rollstored, aDice = {}, nMod = nModifier }
    elseif config.sRollType == "d20" then
        -- The persisted d20 key is also the zero-base Formula option.
        rRoll = PF1CheckFormula.makeRoll(rActor, "Formula check", nModifier)
    elseif config.sRollType == "cl" then
        local nCL
        nCL, sError = PF1SkillRolls.getCasterLevel(rActor, nil, rAction.nPF1CasterLevel)
        if nCL then rRoll = PF1CheckFormula.makeRoll(rActor, "Caster Level check", nCL + nModifier) end
    else
        rRoll, sError = PF1SkillRolls.makeCheck(rActor, config.sRollType, config.sRollChoice, nModifier)
    end
    if not rRoll then return errorRoll(sError or "Could not build the check.") end
    if config.reverseactors ~= 1 and (config.rollstatic == 1 or config.sRollType == "stored" or
        (config.sRollType == "d20" and explicitDice)) then
        -- Keep the base and explicitly configured terms. CoreRPG applies the
        -- tabletop modifier at launch even though this action has no dice.
        rRoll.sType, rRoll.aDice, rRoll.nTotal = sStaticRoll, {}, nil
    end
    if not PF1FG.ensureResultObserver(rRoll.sType) then
        return errorRoll("The check result handler is unavailable.")
    end
    local label = (rAction.label or getLabel(node)):gsub("[%[%]]", "")
    local nOrder = tonumber(native.nOrder or rAction.order) or 1
    local sRange = native.sRange or native.range or rAction.range
    rRoll.sPF1ACPath = DB.getPath(node)
    rRoll.nPF1ACOrder, rRoll.sPF1ACRange = nOrder, sRange == "R" and "R" or "M"
    rRoll.sDesc = rRoll.sDesc .. " [Attack check: " .. label .. "]" ..
        string.format(" [ATTACK CHECK #%d] [PF1ACR %s] [PF1AC %s]", nOrder, rRoll.sPF1ACRange, rRoll.sPF1ACPath)
    if rRoll ~= native then
        if isTrue(native.bFullAttack) or (native.sDesc or ""):find("[FULL]", 1, true) then rRoll.sDesc = rRoll.sDesc .. " [FULL]" end
        if (native.sDesc or ""):find("[TOUCH]", 1, true) then rRoll.sDesc = rRoll.sDesc .. " [TOUCH]" end
    end
    rRoll.bSecret, rRoll.bTower, rRoll.bRemoveOnMiss = native.bSecret, native.bTower, native.bRemoveOnMiss
    rRoll.tags = sTags
    for _, field in ipairs(aItemFields) do rRoll[field] = native[field] or (rActor and rActor[field]) end
    if rRoll.sType == "grapple" then
        rRoll.sRange, rRoll.range = "M", "M"
    end
    return rRoll
end

-- Install the adapters once per script context. The formula, static and error
-- rolls have their own handlers. Wrappers delegate all stock entry points that
-- do not belong to an active Attack Check.
local function install()
    if bInstalled then return end
    bInstalled = true
    if GameSystem and GameSystem.actions then
        GameSystem.actions.pf1attackcheckerror = { bUseModStack = false }
        GameSystem.actions.pf1formula = { bUseModStack = true, sIcon = "action_attack", sTargeting = "each" }
        GameSystem.actions[sStaticRoll] = { bUseModStack = true, sIcon = "action_attack", sTargeting = "each" }
        GameSystem.actions[sReverseRoll] = { bUseModStack = false, sIcon = "action_attack", sTargeting = "each" }
    end
    if ActionsManager and ActionsManager.registerResultHandler then
        ActionsManager.registerResultHandler("pf1attackcheckerror", function(_, _, rRoll) messageError(rRoll.sDesc) end)
        local function displayFormula(rSource, _, rRoll)
            Comm.deliverChatMessage(ActionsManager.createActionMessage(rSource, rRoll))
        end
        ActionsManager.registerResultHandler("pf1formula", displayFormula)
        ActionsManager.registerResultHandler(sStaticRoll, displayFormula)
        ActionsManager.registerResultHandler(sReverseRoll, displayFormula)
    end

    if not PF1FG.wrap(ActionAttack, "getRoll", function(previous, rActor, rAction, ...)
        local node = rAction and (rAction.nodePF1AttackCheck or ((rAction.type == "cast" or rAction.spell) and nodeCasting))
        local config = activeConfig(node)
        if not config then return previous(rActor, rAction, ...) end
        if nodeCasting and node == nodeCasting then
            rAction.nPF1CasterLevel = rAction.nPF1CasterLevel or PF1SkillRolls.getActionCasterLevel(node)
        end
        if rAction.atktype == sCastCheck then applyCastAttackBase(node, rActor, rAction) end
        local native = previous(rActor, rAction, ...)
        return getAttackRoll(rActor, rAction, node, config, native, ...)
    end) then
        PF1FG.logIssue("Attack Check", "The ruleset attack builder is unavailable.")
        return
    end

    PF1FG.wrap(SpellManager, "getCastActionData", function(previous, node, data, ...)
        local action = previous(node, data, ...)
        if action and action.atktype == sCastCheck then
            if hasConfig(node) then
                applyCastAttackBase(node, data and data.rActor, action)
            else
                action.atktype = ""
            end
        end
        return action
    end)

    PF1FG.wrap(SpellManager, "getSpellAction", function(previous, rActor, node, sSubRoll, ...)
        local action = previous(rActor, node, sSubRoll, ...)
        if action and action.type == "cast" and (not sSubRoll or sSubRoll == "" or sSubRoll == "atk") and activeConfig(node) then
            action.nodePF1AttackCheck = node
            -- Capture the spell class CL while the native action is built.
            -- Some extensions temporarily adjust the class for this cast.
            action.nPF1CasterLevel = PF1SkillRolls.getActionCasterLevel(node)
        end
        return action
    end)

    -- Native Cast/Attack and drag execution can use a local spell builder,
    -- bypassing getSpellAction. Scope the exact action node to that dispatch.
    PF1FG.wrap(SpellManager, "onSpellAction", function(previous, drag, node, subRoll, ...)
        local old = nodeCasting
        nodeCasting = nil
        if node and DB.getValue(node, "type", "") == "cast" and
            (not subRoll or subRoll == "" or subRoll == "atk") and activeConfig(node) then
            nodeCasting = node
        end
        local ok, result = pcall(previous, drag, node, subRoll, ...)
        nodeCasting = old
        if not ok then error(result, 0) end
        return result
    end)

    -- Show the configured roll mode in the native Cast Action attack control so
    -- users can still start or drag the custom roll from the regular sheet.
    PF1FG.wrap(SpellManager, "getActionAttackText", function(previous, node, ...)
        local config = activeConfig(node)
        if config and config.problem then return "Check settings" end
        if config and config.reverseactors == 1 then return "Reverse " .. config.sRollChoice end
        if config and config.sRollType == "stored" then return config.sRollChoice end
        if config and config.rollstatic == 1 then
            if config.sRollType == "d20" then
                return config.rollterms == "" and string.format("%g", config.rollmod) or "Static formula"
            end
            return "Static " .. config.sRollChoice
        end
        if config and config.sRollType ~= "attack" then
            return config.sRollChoice .. (config.rollmod == 0 and "" or string.format(" %+g", config.rollmod))
        end
        if config and DB.getValue(node, "atktype", "") == sCastCheck then return sCastCheckLabel end
        return previous(node, ...)
    end)

    PF1FG.wrap(CharManager, "getWeaponAttackRollStructures", function(previous, node, ...)
        local rActor, action = previous(node, ...)
        if action and activeConfig(node) then action.nodePF1AttackCheck = node end
        return rActor, action
    end)

    -- Capture stored operands after the targeting event has bound all rolls
    -- to Auto Damage's context. This must precede the first Cast phase.
    -- The roll adapter is a second entry point for native drags/single rolls.
    local ok, installed = pcall(PF1FG.wrap, GameManager, "callEventFunctions", function(previous, event, ...)
        if event ~= "onActionPostTargeting" or not storedAPI() then return previous(event, ...) end
        local source, targets, rolls = ...
        local function after(...)
            prepareStored(source, targets, rolls)
            return ...
        end
        return after(previous(event, ...))
    end)
    if not ok or not installed then PF1FG.logIssue("Stored Roll targeting", "Pre-phase snapshot hook unavailable.") end
    PF1FG.wrap(ActionsManager, "roll", snapshotAtLaunch)

    -- Fully marked batches use attack targeting even if their dice are skills or
    -- formulas. Leave a mixed or ordinary batch to the former targeting handler.
    -- Recheck the observer here for rolls saved before this session.
    PF1FG.wrap(ActionsManager, "getTargeting", function(previous, rSource, rTarget, sDragType, rolls, ...)
        if (sDragType == "skill" or sDragType == "ability" or sDragType == "grapple" or sDragType == "attack" or
            sDragType == "pf1formula" or sDragType == sStaticRoll or sDragType == sReverseRoll) and
            rolls and #rolls > 0 then
            for _, rRoll in ipairs(rolls) do
                if not rRoll.sPF1ACPath and not (rRoll.sDesc or ""):match(sAttackTag) then
                    return previous(rSource, rTarget, sDragType, rolls, ...)
                end
            end
            -- Stored drags also enter here, including when another extension has updated a handler.
            PF1FG.ensureResultObserver(sDragType, true)
            sDragType = "attack"
        end
        return previous(rSource, rTarget, sDragType, rolls, ...)
    end)
end

function onTabletopInit()
    install()
    for _, sType in ipairs({ "skill", "ability", "grapple", "attack", "pf1formula", sStaticRoll, sReverseRoll }) do
        PF1FG.registerResultObserver(sType, "attack", onResult)
    end
    OOBManager.registerOOBMsgHandler(sRequest, receive)
end

function onTabletopClose()
    for _, pending in pairs(tDefences) do if pending.release then pending.release() end end
    tDefences, tReceived = {}, {}
    tPrepared, tSnapshots, aPrepared, aSnapshots = {}, {}, {}, {}
end
