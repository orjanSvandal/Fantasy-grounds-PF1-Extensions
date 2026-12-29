-- Controllers for the standalone /skillcheck window. Each local roll has a
-- pending result callback. When a player rolls, the GM resolves CMD or rolls the
-- opposing skill and returns a summary to that player.
local sWindow = "pf1_skill_checks"
local sHostRequest = "PF1SkillChecks_Resolve"
local sPlayerResult = "PF1SkillChecks_Result"
local sMarker = " %[PF1CHECK (%d+)%]"
local tPending = {}
local tPlayerChecks = {}
local nSerial = 0

local function say(sText)
    Comm.addChatMessage({ text = sText, font = "systemfont" })
end

local function actorPath(rActor)
    local nodeCT = rActor and ActorManager.getCTNode(rActor)
    return nodeCT and DB.getPath(nodeCT)
end

-- Out-of-band messages carry tracker paths. Resolve the live entry at use time
-- so actors that have left the tracker produce a normal error path.
local function resolveCombatant(sPath)
    if type(sPath) ~= "string" or not sPath:match("^combattracker%.list%.[^.@]+$") then return end
    local node = DB.findNode(sPath)
    return node and ActorManager.resolveActor(node)
end

local function owner(rActor)
    local node = rActor and ActorManager.isPC(rActor) and ActorManager.getCreatureNode(rActor)
    return node and DB.getOwner(node) or ""
end

local function name(rActor)
    return ActorManager.getDisplayName(rActor)
end

local function isTargeted(rSource, sTarget)
    for _, rTarget in ipairs(TargetingManager.getFullTargets(rSource) or {}) do
        if actorPath(rTarget) == sTarget then return true end
    end
    return false
end

local function validVisibleTarget(rTarget)
    if ActorManager.isPC(rTarget) then return true end
    local node = ActorManager.getCTNode(rTarget)
    return node and DB.getValue(node, "tokenvis", 0) ~= 0
end

-- Default to the GM's active combatant. For a player, prefer the current identity
-- or an active owned character, then use any owned character in the tracker.
function mainActor()
    local nodeActive
    if CombatManager.getActiveCT then nodeActive = CombatManager.getActiveCT() end
    if Session.IsHost then return nodeActive and ActorManager.resolveActor(nodeActive) end
    local sUser = User.getUsername()
    local sIdentity = User.getCurrentIdentity and User.getCurrentIdentity()
    local rFallback
    for _, node in pairs(CombatManager.getCombatantNodes()) do
        local actor = ActorManager.resolveActor(node)
        if actor and owner(actor) == sUser then
            local nodePC = ActorManager.getCreatureNode(actor)
            if sIdentity and (DB.getName(nodePC) == sIdentity or DB.getPath(nodePC) == sIdentity) then return actor end
            if node == nodeActive then return actor end
            rFallback = rFallback or actor
        end
    end
    return rFallback
end

function dropActor(draginfo)
    if not draginfo or not draginfo.isType("shortcut") then return end
    local _, sPath = draginfo.getShortcutData()
    local node = draginfo.getDatabaseNode and draginfo.getDatabaseNode() or (sPath and DB.findNode(sPath))
    local rActor = node and ActorManager.resolveActor(node)
    if actorPath(rActor) then return rActor end
end

function rollerLabel(rActor)
    if actorPath(rActor) then return name(rActor) end
    return "Drop a Combat Tracker link here"
end

-- A standalone check compares one pair. Ask the ruleset for the current target
-- when the check starts so the window can follow changes in targeting.
function currentTarget(rActor)
    if not actorPath(rActor) then return nil, "Choose a roller from the Combat Tracker." end
    local aTargets = TargetingManager.getFullTargets(rActor) or {}
    if #aTargets ~= 1 then return nil, "Select one target on the map or in the Combat Tracker." end
    return aTargets[1]
end

-- The GM's summary includes the target's defense total. Send the requesting
-- player the comparison outcome without the hidden CMD or opposing result.
local function deliverResult(tCheck, tSource, sPublicResult, sDetail)
    local sText = string.format("%s — %s %g vs %s — %s", tSource.roller, tSource.skill, tSource.total, sDetail, sPublicResult)
    say(sText)
    if tCheck.user then
        Comm.deliverOOBMessage({ type = sPlayerResult,
            text = string.format("%s %g vs %s — %s", tSource.skill, tSource.total,
                tCheck.mode == "cmd" and "CMD" or tCheck.counter, sPublicResult) }, tCheck.user)
    end
end

local function reportError(tCheck, sError)
    say("Skill Checks — " .. sError)
    if tCheck.user then
        Comm.deliverOOBMessage({ type = sPlayerResult, text = "Skill Checks — " .. sError }, tCheck.user)
    end
end

-- Match the tagged native roll to its pending check and consume that callback
-- once. Forward a clean copy to the previous handler for normal roll display.
-- An unmarked skill roll stays in the regular ruleset pipeline.
local function onResult(previous, rSource, rTarget, rRoll, ...)
    local sDesc = rRoll.sDesc or ""
    local id = tostring(rRoll.sPF1SkillCheck or sDesc:match(sMarker) or "")
    if id == "" then return false end
    local request = tPending[id]
    if not request or actorPath(rSource) ~= request.roller then return true end
    tPending[id] = nil
    local shown = PF1FG.shallowCopy(rRoll)
    shown.sPF1SkillCheck = nil
    shown.sDesc = sDesc:gsub(sMarker, "")
    previous(rSource, rTarget, shown, ...)
    local total = PF1SkillRolls.getTotal(shown)
    if total then request.complete(total, id) else say("Skill Checks — No roll total was received.") end
    return true
end

-- Install the observer before submitting the native skill roll. Keep the
-- completion callback on the originating session and attach a numeric handle
-- to the outgoing roll so manual-dice and copied rolls can reach it.
local function launch(rActor, rOther, rRoll, complete)
    if not PF1FG.ensureResultObserver("skill") then return false, "The Fantasy Grounds skill result handler is unavailable." end
    if not ActionsManager.actionDirect then return false, "The Fantasy Grounds action manager is unavailable." end
    nSerial = nSerial + 1
    local id = tostring(nSerial)
    tPending[id] = { roller = actorPath(rActor), complete = complete }
    rRoll.sPF1SkillCheck = id
    -- The label also survives drag and manual-roll paths that copy only stock fields.
    rRoll.sDesc = rRoll.sDesc .. " [PF1CHECK " .. id .. "]"
    local ok, err = pcall(ActionsManager.actionDirect, rActor, "skill", { rRoll }, { { rOther } })
    if not ok then
        tPending[id] = nil
        PF1FG.logIssue("Skill check launch", err)
        return false, "Could not launch the skill roll."
    end
    return true
end

-- The GM calculates the defense using current tracker state. CMD is a fixed DC
-- with the configured offset. An opposed skill starts a second native roll and
-- requires the original roller to beat its result.
local function finishHost(tCheck, tSource)
    local rSource, rTarget = resolveCombatant(tCheck.source), resolveCombatant(tCheck.target)
    if not rSource or not rTarget then reportError(tCheck, "A combatant has left the Combat Tracker."); return end
    if tCheck.mode == "cmd" then
        local ok, nCMD, nTotal = pcall(PF1SkillRolls.getCMD, rSource, rTarget, tSource.total)
        if not ok or not nCMD then
            if not ok then PF1FG.logIssue("CMD calculation", nCMD) end
            reportError(tCheck, "Could not calculate the target's CMD.")
            return
        end
        local dc = nCMD + tCheck.offset
        deliverResult(tCheck, tSource, nTotal >= dc and "SUCCESS" or "FAILURE", string.format("%s CMD DC %g", name(rTarget), dc))
        return
    end

    local rCounter, counterLabel = PF1SkillRolls.make(rTarget, tCheck.counter)
    if not rCounter then reportError(tCheck, counterLabel); return end
    if tCheck.user then rCounter.bSecret = true end
    local ok, err = launch(rTarget, rSource, rCounter, function(nCounter)
        local sResult = tSource.total > nCounter and "SUCCESS" or "FAILURE"
        if tSource.total == nCounter then sResult = "FAILURE (tie)" end
        deliverResult(tCheck, tSource, sResult, string.format("%s %s %g", name(rTarget), counterLabel, nCounter))
    end)
    if not ok then reportError(tCheck, err) end
end

-- Validate the selected actors and skill locally for immediate feedback. Players
-- must use an owned roller and its visible selected target. Capture their choices
-- when launching so a later target change does not redirect the completed roll.
function begin(rSource, rTarget, sSkill, sMode, sCounter, nOffset)
    local sSource, sTarget = actorPath(rSource), actorPath(rTarget)
    if not sSource or not sTarget then return false, "Put both combatants in the Combat Tracker." end
    if sSource == sTarget then return false, "Select a different combatant as the target." end
    if sMode ~= "cmd" and sMode ~= "opposed" then return false, "Choose a check type." end
    if not PF1FG.supportsCheckStat(sMode) then return false, "CMD is unavailable in 3.5E." end
    local sUser = not Session.IsHost and User.getUsername() or nil
    if sUser and (owner(rSource) ~= sUser or not isTargeted(rSource, sTarget)) then
        return false, "Roll with your own character against its selected target."
    end
    if sUser and not validVisibleTarget(rTarget) then return false, "Choose a visible target." end
    sCounter = (tostring(sCounter or ""):gsub("^%s+", ""):gsub("%s+$", ""))
    if sMode == "opposed" and sCounter == "" then return false, "Choose the target's opposing skill." end
    local offset = PF1SkillRolls.finite(nOffset) or 0
    if offset % 1 ~= 0 then return false, "Use a whole number for the CMD adjustment." end
    local rRoll, sLabel = PF1SkillRolls.make(rSource, sSkill)
    if not rRoll then return false, sLabel end
    if sMode == "opposed" and Session.IsHost then
        local preview, err = PF1SkillRolls.make(rTarget, sCounter)
        if not preview then return false, err end
    end
    local check = { source = sSource, target = sTarget, mode = sMode, counter = sCounter,
        offset = offset, user = sUser }
    return launch(rSource, rTarget, rRoll, function(nTotal, id)
        if Session.IsHost then
            finishHost(check, { roller = name(rSource), skill = sLabel, total = nTotal })
        else
            Comm.deliverOOBMessage({ type = sHostRequest, source = sSource, target = sTarget,
                mode = sMode, counter = sCounter, offset = tostring(offset), user = sUser,
                skill = sLabel, total = tostring(nTotal), request = tostring(os.time()) .. "." .. id }, "")
        end
    end)
end

-- Resolve player requests on the GM. Check the owner's name against the current
-- record, validate the visible target and the numeric input, and deduplicate by
-- user and request ID. Build the defense locally from those records.
local function receiveCheck(msg)
    if not Session.IsHost or not msg or (msg.mode ~= "cmd" and msg.mode ~= "opposed") then return end
    if not PF1FG.supportsCheckStat(msg.mode) then return end
    if type(msg.user) ~= "string" or msg.user == "" or msg.source == msg.target or
        type(msg.request) ~= "string" or not msg.request:match("^%d+%.%d+$") then return end
    local sRequest = msg.user .. ":" .. msg.request
    if tPlayerChecks[sRequest] then return end
    local rSource, rTarget = resolveCombatant(msg.source), resolveCombatant(msg.target)
    if not rSource or owner(rSource) ~= msg.user then return end
    local check = { source = msg.source, target = msg.target, mode = msg.mode, counter = msg.counter, user = msg.user,
        offset = PF1SkillRolls.finite(msg.offset) }
    if not rTarget or not validVisibleTarget(rTarget) then
        reportError(check, "The selected target is no longer available.")
        return
    end
    local nTotal = PF1SkillRolls.finite(msg.total)
    if not nTotal or not check.offset or check.offset % 1 ~= 0 or type(msg.skill) ~= "string" or type(msg.counter) ~= "string" then return end
    local sourceRoll, sSourceSkill = PF1SkillRolls.make(rSource, msg.skill)
    if not sourceRoll then reportError(check, sSourceSkill); return end
    tPlayerChecks[sRequest] = true
    finishHost(check, { roller = name(rSource), skill = sSourceSkill, total = nTotal })
end

function open()
    Interface.openWindow(sWindow, "")
end

local closing = false
local executions = {}
local function onCombatantDeleted(node)
    if not next(executions) then return end
    local path = DB.getPath(node)
    for check in pairs(executions) do
        if path == check.sourcePath or path == check.targetPath then check.cancel() end
    end
end

function onTabletopInit()
    closing = false
    if Session.IsHost and CombatManager and CombatManager.setCustomDeleteCombatantHandler then
        CombatManager.setCustomDeleteCombatantHandler(onCombatantDeleted)
    end
    PF1FG.registerResultObserver("skill", "quick", onResult)
    Comm.registerSlashHandler("skillcheck", open, "Open Skill Checks")
    if OptionsManager and OptionsManager.registerButton then
        OptionsManager.registerButton("pf1_skill_checks", "pf1_skill_checks_title", sWindow)
    end
    OOBManager.registerOOBMsgHandler(sHostRequest, receiveCheck)
    OOBManager.registerOOBMsgHandler(sPlayerResult, function(msg)
        if not Session.IsHost and msg and type(msg.text) == "string" then say(msg.text) end
    end)
end

-- Public host checks are session-local. Remove the request before invoking
-- external code so re-entry, late dice and repeated cancellations are harmless.
apiVersion = 1
rollScopeVersion = 1
local reactionProvider

local function reactions()
    local api = PF1TR and PF1TR.version == 1 and PF1TR.api
    if not api or not api.has or not api.publish or not api.registerEvent or not api.subscribe then return end
    if reactionProvider ~= api then
        api.registerEvent("pf1skillcheck", { preliminary = { success = true, failure = true, cancel = true } })
        reactionProvider = api
    end
    return api
end

local function startExecution(request, check, finish)
    if closing or not Session.IsHost then return check.fail("Checks require an active host session.") end
    if type(request) ~= "table" then return check.fail("Expected a check request.") end
    if request.rollScope ~= nil then
        local scope = request.rollScope
        if type(scope) ~= "string" or #scope > 64 or not scope:match("^[%w_.%-]+$") then
            return check.fail("Invalid rollScope")
        end
        check.rollScope = scope
    end
    check.source, check.target = request.source, request.target
    local source, target = actorPath(check.source), actorPath(check.target)
    if not source or (request.target ~= nil and not target) then
        return check.fail("The source and any supplied target must be in the Combat Tracker.")
    end
    check.sourcePath, check.targetPath = source, target
    for _, key in ipairs({ "opposed", "strict", "static", "reverseActors" }) do
        if request[key] ~= nil and type(request[key]) ~= "boolean" then return check.fail("Invalid " .. key) end
    end
    for _, key in ipairs({ "modifier", "defenseModifier", "rollValue", "dc", "defenseValue" }) do
        if request[key] ~= nil and (type(request[key]) ~= "number" or not PF1SkillRolls.finite(request[key])) then
            return check.fail("Invalid " .. key)
        end
    end
    for _, key in ipairs({ "skill", "ability", "defenseSkill", "defenseAbility", "formula", "defense" }) do
        local value = request[key]
        if value ~= nil and (type(value) ~= "string" or not value:find("%S")) then
            return check.fail("Invalid " .. key)
        end
    end
    local function countFields(keys)
        local count = 0
        for _, key in ipairs(keys) do
            if request[key] ~= nil then count = count + 1 end
        end
        return count
    end
    if countFields({ "skill", "ability", "node", "rollValue" }) ~= 1 then
        return check.fail("Choose one roll input.")
    end
    local defenses = countFields({ "defense", "formula", "dc", "defenseValue", "defenseSkill", "defenseAbility" })
    if defenses > 1 then return check.fail("Choose only one defense.") end
    if not target and (request.reverseActors or request.node or request.defense or request.formula
        or request.defenseSkill or request.defenseAbility) then
        return check.fail("This check requires a target.")
    end
    if defenses == 0 and not request.node and (request.strict or request.opposed or request.defenseModifier) then
        return check.fail("Comparison options require a defense.")
    end
    local tr = reactions()
    local function guard(fn, ...)
        if not executions[check] then return end
        local ok, err = pcall(fn, ...)
        if not ok then check.fail(err) end
    end

    -- Native rolled reactions hold the result handler. Final notifications
    -- start after that handler returns, so wait for the matching finished event.
    local waiting, nextStep, expectFinal = {}, nil, false
    local function resume()
        if nextStep and not expectFinal and not next(waiting) then
            local step = nextStep
            nextStep = nil
            guard(step)
        end
    end
    if tr then
        local key = "PF1SkillChecks." .. check.id
        check.unsubscribe = function() tr.subscribe(key, nil) end
        tr.subscribe(key, function(stage, event)
            local roll = event.metadata
            if type(roll) ~= "table" then return end
            local id = roll.sPF1ACDef or (roll.sDesc or ""):match("%[PF1ACDEF (%d+)%]")
            if not id or tostring(id) ~= check.rollId then return end
            if stage == "published" then waiting[event.id] = true end
            if stage == "finished" then
                waiting[event.id] = nil
                if event.cancelled then return check.cancel() end
                if event.phase == "final" then expectFinal = false end
                resume()
            end
        end)
    end
    check.track = function(id, discard)
        check.rollId, check.discard = id, discard
    end
    check.afterRoll = function(roll, step)
        local kind = roll.sType
        expectFinal = tr and (kind == "skill" or kind == "ability") and tr.has(kind, "final")
        nextStep = step
        resume()
    end

    check.rollOnly = function(total, shown)
        -- Native handlers already displayed rolled dice. Static values have no handler.
        if not shown then
            local actor = check.config.reverseactors == 1 and check.target or check.source
            say(string.format("%s — %s %g", name(actor), check.label, total))
        end
        finish({ status = "resolved", total = total })
    end
    check.verdict = function(success, total, dc, label)
        local reverse = check.config.reverseactors == 1
        local actor, other = reverse and check.target or check.source, reverse and check.source or check.target
        local function deliver(event)
            if event.cancelled or event.finalResult == "cancel" then return check.cancel() end
            if event.finalResult ~= "success" and event.finalResult ~= "failure" then
                return check.fail("Missing final reaction verdict.")
            end
            local passed = event.finalResult == "success"
            local margin = total - dc
            if check.config.sRollType == "skill" then
                PF1AttackChecks.outputSkillResult(check, total, label, dc, passed)
            else
                deliverResult(check, { roller = name(actor), skill = check.label, total = total },
                    passed and "SUCCESS" or "FAILURE", string.format("%s%s %g", other and (name(other) .. " ") or "", label, dc))
            end
            if passed and #check.config.effects > 0 then PF1CheckEffects.apply(check, margin) end
            finish({ status = "resolved", success = passed, total = total, dc = dc, margin = margin })
        end
        local result = success and "success" or "failure"
        if not tr or not tr.has("pf1skillcheck", "preliminary") then return deliver({ finalResult = result }) end
        local event = { event = "pf1skillcheck", phase = "preliminary", source = actorPath(actor),
            target = actorPath(other), result = result, total = total, defense = dc,
            skill = check.config.sRollType == "skill" and check.config.sRollChoice or nil,
            validate = function(_, op) return op == "success" or op == "failure" or op == "cancel" end }
        local id, err = tr.publish(event, function(final) guard(deliver, final) end)
        if not id then check.fail(err or "Reaction processing failed.") end
    end
    PF1AttackChecks.runPublicCheck(check, request)
end

function execute(request, callback)
    if type(callback) ~= "function" then return nil, "A completion callback is required." end
    nSerial = nSerial + 1
    local check = { id = nSerial }
    local function finish(result)
        if not executions[check] then return end
        executions[check] = nil
        if check.discard then pcall(check.discard) end
        if check.unsubscribe then pcall(check.unsubscribe) end
        local ok, err = pcall(callback, result)
        if not ok then PF1FG.logIssue("Skill check callback", err) end
    end
    check.cancel = function() finish({ status = "cancelled" }) end
    check.fail = function(reason) finish({ status = "error", message = tostring(reason) }) end
    executions[check] = true
    local ok, err = pcall(startExecution, request, check, finish)
    if not ok then check.fail(err) end
    return check.cancel
end

-- Pending roll callbacks and accepted request IDs belong to this tabletop.
function onTabletopClose()
    closing = true
    for check in pairs(executions) do check.cancel() end
    if Session.IsHost and CombatManager and CombatManager.removeCustomDeleteCombatantHandler then
        CombatManager.removeCustomDeleteCombatantHandler(onCombatantDeleted)
    end
    reactionProvider = nil
    tPending, tPlayerChecks = {}, {}
end
