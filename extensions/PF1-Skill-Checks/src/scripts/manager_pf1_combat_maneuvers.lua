-- Feint success creates a target-specific marker on the feinter. The normal
-- Pathfinder defense calculation consumes it on the next eligible melee attack,
-- or the GM expires it at the end of the feinter's next turn.
local sConsume = "PF1CombatManeuvers_ConsumeFeint"
local sFeintPrefix = "Feint; PF1FEINT: "
local bInstalled = false
local bTrackFeint = false
local nFeintID = 0
local tConsumed = {}
local nRecentRollLimit = 32
local tApplied, aRecentRolls = {}, {}
local nNextRollSlot = 1
local tResolving = {}

-- Return a penalty as a positive number for the comparison to subtract. An
-- Intelligence of 1 or 2 takes precedence over the ordinary non-humanoid penalty.
-- A mindless target has no valid feint result.
function getFeintPenalty(rTarget)
    local manager = ActorManager35E or ActorManager2
    if not manager or not manager.getAbilityScore or not manager.getAbilityBonus then
        PF1FG.logIssue("Feint DC", "The ruleset ability score API is unavailable.")
        return nil, "Feint DC unavailable"
    end
    local nInt = PF1SkillRolls.finite(manager.getAbilityScore(rTarget, "intelligence"))
    if not nInt or nInt <= 0 then return end
    if nInt <= 2 then return 8 end

    local node = ActorManager.getCreatureNode(rTarget)
    local sField = ActorManager.isPC(rTarget) and "race" or "type"
    local sType = DB.getValue(node, sField, ""):lower()
    local bMonstrousHumanoid = sType:match("%f[%a]monstrous%s+humanoid%f[%A]") ~= nil
    local bHumanoid = not manager.isCreatureType or manager.isCreatureType(rTarget, "humanoid")
    return (bHumanoid and not bMonstrousHumanoid) and 0 or 4
end

-- Keep the computed DC and roll penalty separate so the caller can report the
-- actual DC and show any creature-based penalty beside it.
function getFeintDC(rTarget)
    if PF1FG.is35E() then return nil, nil, "3.5E Feint uses an opposed Sense Motive check." end
    local nPenalty, sError = getFeintPenalty(rTarget)
    if not nPenalty then return nil, nil, sError end
    local nDC, sFormulaError = PF1CheckFormula.evaluate(PF1CheckFormula.getFeintFormula(), rTarget)
    if not nDC then return nil, nil, sFormulaError end
    return nDC, nPenalty
end

local function findEffect(nodeCT, sLabel, sSource)
    for _, nodeEffect in ipairs(DB.getChildList(nodeCT, "effects") or {}) do
        if DB.getValue(nodeEffect, "label", "") == sLabel then
            if not sSource then return nodeEffect end
            local effect = EffectManager.getEffect(nodeEffect)
            if effect and effect.sSource == sSource then return nodeEffect end
        end
    end
end

-- Bind the marker to the target's Combat Tracker ID. A different creature with
-- the same name never matches this label.
local function feintLabel(sTarget)
    local sId = sTarget and sTarget:match("^combattracker%.list%.([^.@]+)$")
    return sId and (sFeintPrefix .. sId)
end

-- Arm expiration when the feinter next becomes active. Once that marked turn
-- ends, expire the effect through the native effect manager. A fresh marker
-- during the current turn starts unarmed.
local function expiringAfterTurn(nodeActive)
    if not Session.IsHost then return end
    local bActive = DB.getValue(nodeActive) == 1
    local nodeCT = DB.getParent(nodeActive)
    for _, nodeEffect in ipairs(DB.getChildList(nodeCT, "effects") or {}) do
        if DB.getValue(nodeEffect, "pf1feintid", "") ~= "" then
            if bActive then
                DB.setValue(nodeEffect, "pf1feintnextturn", "number", 1)
            elseif DB.getValue(nodeEffect, "pf1feintnextturn", 0) == 1 then
                PF1FG.expireEffect(nodeCT, nodeEffect)
            end
        end
    end
end

-- Store the marker on the attacking entry. A fresh ID distinguishes a new or
-- refreshed feint from a delayed request to consume an earlier one. Add the
-- visible target link only when the check allows that detail.
function addFeint(rSource, rTarget, bSecret)
    if not bTrackFeint or not EffectManager or not EffectManager.addEffectByTable then
        PF1FG.logIssue("Feint", "The ruleset does not provide the required effect or defense callbacks.")
        return false
    end
    local nodeSource, nodeTarget = ActorManager.getCTNode(rSource), ActorManager.getCTNode(rTarget)
    if not nodeSource or not nodeTarget then return false end
    local sTarget = DB.getPath(nodeTarget)
    local sLabel = feintLabel(sTarget)
    if not sLabel then return false end
    local nodeEffect = findEffect(nodeSource, sLabel)
    if not nodeEffect then
        EffectManager.addEffectByTable(rSource, {
            sName = sLabel, nDuration = 0, nGMOnly = ActorManager.isPC(rSource) and 0 or 1,
            sTargets = not bSecret and sTarget or nil, bSkipAnnounce = true,
        })
        nodeEffect = findEffect(nodeSource, sLabel)
        if not nodeEffect then return false end
    end
    nFeintID = nFeintID + 1
    DB.setValue(nodeEffect, "pf1feintnextturn", "number", 0)
    DB.setValue(nodeEffect, "pf1feintid", "string", tostring(os.time()) .. "." .. nFeintID)
    DB.setValue(nodeEffect, "isactive", "number", 1)
    return true
end

-- The GM deletes the effect after a player attack. Check the current owner and
-- the effect's generation ID before applying a possibly delayed notification.
local function receiveConsume(msg)
    if not Session.IsHost or not msg or type(msg.source) ~= "string" or not feintLabel(msg.source) or
        type(msg.target) ~= "string" or type(msg.id) ~= "string" or msg.id == "" or
        type(msg.user) ~= "string" or msg.user == "" then return end
    local node = DB.findNode(msg.source)
    local rSource = node and ActorManager.resolveActor(node)
    if not rSource then return end
    local nodeCreature = ActorManager.getCreatureNode(rSource)
    if DB.getOwner(node) ~= msg.user and (not nodeCreature or DB.getOwner(nodeCreature) ~= msg.user) then return end
    local sLabel = feintLabel(msg.target)
    local nodeEffect = sLabel and findEffect(node, sLabel)
    if nodeEffect and DB.getValue(nodeEffect, "pf1feintid", "") == msg.id then PF1FG.expireEffect(node, nodeEffect) end
end

-- Preserve the native defense function's multiple returns, including nil slots,
-- across protected calls and the Lua versions supported by the extension.
local function pack(...)
    return { n = select("#", ...), ... }
end

-- One attack can pass through defense more than once. Repeated evaluations need
-- the same defense flag even after the marker has been consumed. Match the roll,
-- its resolved die, and its target to distinguish a later roll or another target.
local function rememberFeint(rRoll, die, sTarget)
    local applied = tApplied[rRoll]
    if not applied then
        -- Fantasy Grounds omits metatables. Retain only recent resolved rolls.
        local oldRoll = aRecentRolls[nNextRollSlot]
        if oldRoll then tApplied[oldRoll] = nil end
        aRecentRolls[nNextRollSlot] = rRoll
        nNextRollSlot = nNextRollSlot % nRecentRollLimit + 1
    end
    if not applied or applied.die ~= die then
        applied = { die = die, targets = {} }
        tApplied[rRoll] = applied
    end
    applied.targets[sTarget] = true
end

-- A resolved melee attack qualifies. Require a real die result so UI previews
-- leave the marker in place. The reentrancy table covers rulesets that reach
-- both installed defense hooks during one native call.
local function useFeint(previous, rSource, rTarget, rRoll, ...)
    if not rSource or not rTarget or not rRoll or rRoll.sType ~= "attack" or tResolving[rRoll] then
        return previous(rSource, rTarget, rRoll, ...)
    end
    local die = rRoll.aDice and rRoll.aDice[1]
    local sDesc = rRoll.sDesc or ""
    local sRange = rRoll.sRange
    if not sRange or sRange == "" then sRange = sDesc:match("%[ATTACK[^%]]*%(([MR])%)%]") or "M" end
    if sRange ~= "M" or type(die) ~= "table" or not PF1SkillRolls.finite(die.result or die.value) then
        return previous(rSource, rTarget, rRoll, ...)
    end

    local nodeSource, nodeTarget = ActorManager.getCTNode(rSource), ActorManager.getCTNode(rTarget)
    local sTarget = nodeTarget and DB.getPath(nodeTarget)
    local sLabel = feintLabel(sTarget)
    if not nodeSource or not sLabel then return previous(rSource, rTarget, rRoll, ...) end
    local nodeEffect = findEffect(nodeSource, sLabel)
    local sId = nodeEffect and DB.getValue(nodeEffect, "pf1feintid", "")
    local used = tApplied[rRoll]
    local bRepeated = used and used.die == die and used.targets[sTarget]
    if not bRepeated and (not sId or sId == "" or tConsumed[sId] or DB.getValue(nodeEffect, "isactive", 1) == 0) then
        return previous(rSource, rTarget, rRoll, ...)
    end

    -- Request the ruleset's Dexterity-denied defense for this roll only.
    local bAddFF = not sDesc:find("[FF]", 1, true)
    if bAddFF then rRoll.sDesc = sDesc .. " [FF]" end
    tResolving[rRoll] = true
    local result = pack(pcall(previous, rSource, rTarget, rRoll, ...))
    tResolving[rRoll] = nil
    if bAddFF and rRoll.sDesc then rRoll.sDesc = rRoll.sDesc:gsub(" %[FF%]", "", 1) end
    -- Clear our temporary roll marker before forwarding a ruleset error. Consume the
    -- feint only when defense returned a value or populated the resolved roll.
    if not result[1] then error(result[2], 0) end
    if not bRepeated and (rRoll.nDefenseVal or result[2]) then
        rememberFeint(rRoll, die, sTarget)
        if Session.IsHost then
            PF1FG.expireEffect(nodeSource, nodeEffect)
        else
            tConsumed[sId] = true
            Comm.deliverOOBMessage({ type = sConsume, source = DB.getPath(nodeSource), target = sTarget,
                id = sId, user = User.getUsername() }, "")
        end
    end
    return (table.unpack or unpack)(result, 2, result.n)
end

-- Register a field observer so feint expiry does not replace another extension's
-- turn callback. Support both defense entry points with the same wrapper logic.
function onTabletopInit()
    OOBManager.registerOOBMsgHandler(sConsume, receiveConsume)
    if bInstalled then return end
    bInstalled = true
    local bTurns = false
    if Session.IsHost and CombatManager and CombatManager.addCombatantFieldChangeHandler then
        CombatManager.addCombatantFieldChangeHandler("active", "onUpdate", expiringAfterTurn)
        bTurns = true
    elseif Session.IsHost and DB.addHandler then
        DB.addHandler("combattracker.list.*.active", "onUpdate", expiringAfterTurn)
        bTurns = true
    end
    local bActorDefense = PF1FG.wrap(PF1FG.getDefenseManager(), "getDefenseValue", useFeint)
    local bAttackDefense = PF1FG.wrap(ActionAttack, "checkAttackDefense", function(previous, rRoll, rSource, rTarget, ...)
        return useFeint(function(source, target, roll, ...)
            return previous(roll, source, target, ...)
        end, rSource, rTarget, rRoll, ...)
    end)
    bTrackFeint = bTurns and (bActorDefense or bAttackDefense)
end

function onTabletopClose()
    tConsumed, tApplied, aRecentRolls = {}, {}, {}
    nNextRollSlot = 1
end
