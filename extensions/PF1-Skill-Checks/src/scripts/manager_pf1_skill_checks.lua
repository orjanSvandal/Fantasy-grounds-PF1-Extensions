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

function onTabletopInit()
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

-- Pending roll callbacks and accepted request IDs belong to this tabletop.
function onTabletopClose()
    tPending, tPlayerChecks = {}, {}
end
