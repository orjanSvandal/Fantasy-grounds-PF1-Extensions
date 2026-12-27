-- Associate native Cast, attack, resistance, and save results with the
-- exact Cast row and target. The host reads the configured Effect rows.
-- HOTFIX 2.2.1: resolve the fallback only when iteration is requested.
local ipairs = ipairs or function(list)
    return PF1StatCompat.ordered(list)
end
local sMarker = "%s*%[PF1SE%s+([%w%-]+)%s+([%w_.%-]+)%s*([ars]*)%s*%]"
local sMessage = "pf1_stat_effect_cast"
local tCasts, tOrder, tPreviewWaiters = {}, {}, {}
-- Retain only a completion marker for late previews and duplicate callbacks.
local finished = {}
local tHooks = {}
local sSession, rFrame, sActiveCast, sLastCast, sAvailability, rPreviewCast
local nSerial = 0

local function sameActor(a, b)
    local key = PF1StatEffects.sourcePath(a)
    return key ~= "" and key == PF1StatEffects.sourcePath(b)
end

local function clean(desc)
    return ((desc or ""):gsub(sMarker, ""))
end

local function read(desc)
    if type(desc) ~= "string" then return end
    local id, path, steps = desc:match(sMarker)
    if id then return { id = id, path = path, steps = steps } end
end

local function mark(roll, cast)
    roll.sDesc = clean(roll.sDesc) .. string.format(" [PF1SE %s %s %s]", cast.id, cast.path, cast.steps)
end

function observePreview(path, dispatch)
    local previous = rPreviewCast
    local preview = { path = path }
    rPreviewCast = preview
    local ok, result = pcall(dispatch)
    rPreviewCast = previous
    if not ok then error(result, 0) end
    return result, preview.id
end

function afterPreviewCast(id, source, targets, placeMarker)
    local prefix = id .. " " .. source
    local pending = {}
    for _, target in ipairs(targets) do
        local result = tCasts[prefix .. " " .. target]
        if result ~= finished then pending[target] = true end
    end
    if not next(pending) then return placeMarker() end
    tPreviewWaiters[prefix] = { pending = pending, placeMarker = placeMarker }
end

local function complete(msg, key)
    tCasts[key] = finished
    local prefix = msg.id .. " " .. msg.source
    local waiter = tPreviewWaiters[prefix]
    if not waiter then return end
    waiter.pending[msg.target] = nil
    if next(waiter.pending) then return end
    tPreviewWaiters[prefix] = nil
    waiter.placeMarker()
end

local function saveProvider()
    local api = PF1SpellSaves
    if type(api) == "table" and api.API_VERSION == 1 and type(api.requiresSave) == "function" then return api.requiresSave end
end

-- Keep the original phase list on every roll, including follow-ups. Only the
-- host decides which of those phases must actually resolve for this target.
local function openTarget(key, cast, source, target, node)
    local save = DB.getValue(node, "savetype", "")
    local attack = DB.getValue(node, "atktype", "")
    if attack ~= "" and attack ~= "none" and not cast.steps:find("a", 1, true) then return end
    local required = cast.steps
    if save ~= "" and save ~= "none" then
        local predicate = saveProvider()
        local ok, allowed
        if predicate then ok, allowed = pcall(predicate, cast.path, source, target) end
        if ok and allowed == false then
            required = required:gsub("s$", "")
        elseif not required:find("s", 1, true) then
            return
        end
    end
    local info = { path = cast.path, steps = cast.steps, required = required, results = {},
        requireSR = DB.getValue(node, "srnotallowed", 0) ~= 1 }
    tCasts[key] = info
    tOrder[#tOrder + 1] = key
    if #tOrder > 512 then tCasts[table.remove(tOrder, 1)] = nil end
    return info
end

local function receive(msg)
    if not Session.IsHost or type(msg.id) ~= "string" or #msg.id > 64 or not msg.id:match("^[%w%-]+$")
        or type(msg.path) ~= "string" or #msg.path > 240 or not msg.path:match("^[%w_.%-]+$")
        or type(msg.steps) ~= "string" or not msg.steps:match("^a?r?s?$") then return end
    local source, target = PF1StatEffects.sourceActor(msg.source), PF1StatEffects.ctActor(msg.target)
    if not source or not target then return end
    local key = msg.id .. " " .. msg.source .. " " .. msg.target
    local info = tCasts[key]
    if not info then
        if not PF1StatEffects.hasCastRows(source, msg.path) then return end
        -- Player dispatch reaches the host through the first phase report.
        -- Never accept sPF1ATSave or an omitted save as proof of exemption.
        info = openTarget(key, msg, source, target, DB.findNode(msg.path))
    end
    if not info or info == finished or info.done or info.path ~= msg.path or info.steps ~= msg.steps then return end
    if msg.phase ~= "cast" and (type(msg.phase) ~= "string" or #msg.phase ~= 1
        or not info.required:find(msg.phase, 1, true)) then return end
    if info.results[msg.phase] then return end
    if msg.result == "blocked" then
        info.done = true
        sLastCast = "A failed attack or blocked spell stopped the triggered effects."
        complete(msg, key)
        return
    end
    if msg.phase == "s" then
        if msg.result ~= "fail" and msg.result ~= "pass" then return end
    elseif msg.result ~= "ok" and (msg.phase ~= "r" or msg.result ~= "none") then
        return
    end
    info.results[msg.phase] = msg.result
    info.hidden = info.hidden or msg.hidden == "1"
    if not info.results.cast then return end
    for step in info.required:gmatch("%a") do
        if not info.results[step] then
            sLastCast = "Cast matched. Waiting for " ..
                (({ a = "the attack", r = "spell resistance", s = "the saving throw" })[step]) .. "."
            return
        end
    end
    info.done = true
    if info.requireSR and info.results.r ~= "ok" and msg.source ~= msg.target and ActorManager35E
        and ActorManager35E.getSpellDefense and (tonumber(ActorManager35E.getSpellDefense(target)) or 0) > 0 then
        PF1StatEffects.report("Resolve spell resistance on the host for the triggered effects.")
    else
        sLastCast = "Cast and its checks resolved. Evaluating the triggered effects."
        PF1StatEffects.resolveCast(source, target, info.path, info.results.s, info.hidden)
    end
    complete(msg, key)
end

local function report(cast, source, target, phase, result, hidden)
    local caster, recipient = PF1StatEffects.sourcePath(source), PF1StatEffects.actorPath(target)
    if not result or caster == "" or recipient == "" then return end
    local msg = { type = sMessage, id = cast.id, path = cast.path, steps = cast.steps, source = caster,
        target = recipient, phase = phase, result = result, hidden = hidden and "1" or "0" }
    if Session.IsHost then receive(msg) else Comm.deliverOOBMessage(msg, "") end
end

local function checkPath(roll)
    return roll.sPF1ACPath or (type(roll.sDesc) == "string" and roll.sDesc:match("%[PF1AC ([^%]]+)%]"))
end

local function buildGroup(source, rolls, newDispatch)
    if not source or type(rolls) ~= "table" then return end
    local path, castRoll, previous, attack, resistance, save
    for _, roll in ipairs(rolls) do
        if type(roll) ~= "table" or (roll.sDesc ~= nil and type(roll.sDesc) ~= "string") then return end
        local check = checkPath(roll)
        if roll.sType == "cast" then
            if castRoll then return end
            castRoll, previous = roll, read(roll.sDesc)
            path = (previous and previous.path) or roll.sPF1ADCastPath
                or (roll.sActionPath ~= "" and roll.sActionPath) or path
        elseif check or roll.sType == "attack" or roll.sType == "grapple" then
            path = path or check
            attack = true
        elseif roll.sType == "castclc" or roll.sType == "clc" then
            if not (roll.sDesc or ""):find("[SR NOT ALLOWED]", 1, true) then resistance = true end
        elseif roll.sType == "castsave" or roll.sType == "spellsave" then
            save = true
        end
    end
    if not castRoll then return end
    if previous and not newDispatch then
        if rPreviewCast and previous.path == rPreviewCast.path then rPreviewCast.id = previous.id end
        return
    end
    -- Dispatch sees the full group whether or not the ruleset calls its
    -- public builder. A named fallback is safe only with a unique match.
    path = path or sActiveCast or PF1StatEffects.findCastRecord(source, castRoll)
    if not path or not PF1StatEffects.hasCastRows(source, path) then return end
    local steps = (attack and "a" or "") .. (resistance and "r" or "") .. (save and "s" or "")
    if previous and previous.steps ~= steps then return end
    nSerial = nSerial + 1
    local cast = { id = sSession .. "-" .. nSerial, path = path, steps = steps }
    if rPreviewCast and path == rPreviewCast.path then
        cast.id = rPreviewCast.id or cast.id
        rPreviewCast.id = cast.id
    end
    for _, roll in ipairs(rolls) do mark(roll, cast) end
    sLastCast = "Found triggered effects for the Cast action."
    return cast
end

local function postTargeting(source, groups, rolls)
    local cast = buildGroup(source, rolls, true)
    if not cast or not Session.IsHost or not groups or not cast.steps:find("s", 1, true)
        or not saveProvider() then return end
    -- Snapshot all GM targets before the first result can change a faction.
    local node = DB.findNode(cast.path)
    local prefix = cast.id .. " " .. PF1StatEffects.sourcePath(source) .. " "
    for _, group in ipairs(groups) do
        for _, target in ipairs(group) do
            local path = PF1StatEffects.actorPath(target)
            local key = prefix .. path
            if path ~= "" and not tCasts[key] then openTarget(key, cast, source, target, node) end
        end
    end
end

local function addToCast(previous, drag, source, kind, rolls, ...)
    buildGroup(source, rolls)
    return previous(drag, source, kind, rolls, ...)
end

local function nativeSpellAction(previous, drag, node, sub, ...)
    local old = sActiveCast
    sActiveCast = nil
    if node and (not sub or sub == "") and DB.getValue(node, "type", "") == "cast" then
        local path = DB.getPath(node)
        if path and path:match("^[%w_.%-]+$") then sActiveCast = path end
    end
    return PF1StatCompat.callAndRestore(previous, function() sActiveCast = old end, drag, node, sub, ...)
end

local function isTarget(targets, actor)
    if type(targets) ~= "table" then return false end
    if #targets == 1 then return isTarget(targets[1], actor) end
    return #targets == 0 and sameActor(targets, actor)
end

local function followUp(source, targets, roll)
    local frame = rFrame
    if not frame or type(roll) ~= "table" or not sameActor(frame.source, source) or not isTarget(targets, frame.target) then return end
    local kind = roll.sType
    if (frame.kind == "castclc" and kind == "clc")
        or ((frame.kind == "attack" or frame.kind == "critconfirm" or frame.kind == "grapple")
            and (kind == "critconfirm" or kind == "misschance")) then
        frame.nextRoll = true
        if tHooks[kind] then
            roll.bSecret = roll.bSecret or frame.roll.bSecret
            roll.bTower = roll.bTower or frame.roll.bTower
            mark(roll, frame.cast)
        end
    elseif type(kind) == "string" and kind:lower():find("mirror", 1, true) then
        frame.otherDefense = true
    end
end

local function launchRoll(previous, source, targets, roll, ...)
    followUp(source, targets, roll)
    return previous(source, targets, roll, ...)
end

local function launchDirect(previous, source, kind, rolls, targets, ...)
    buildGroup(source, rolls)
    if type(rolls) == "table" and #rolls == 1 then followUp(source, targets, rolls[1]) end
    return previous(source, kind, rolls, targets, ...)
end

local function visibleMessage(message)
    if type(message) ~= "table" or type(message.text) ~= "string" or not message.text:find(sMarker) then return message end
    local copy = PF1StatCompat.copy(message)
    copy.text = clean(copy.text)
    return copy
end

local function captureMessage(previous, source, roll, ...)
    local function capture(message, ...)
        message = visibleMessage(message)
        if rFrame and rFrame.roll == roll then rFrame.message = message end
        return message, ...
    end
    return capture(previous(source, roll, ...))
end

local function outputResult(previous, secret, source, target, long, short, ...)
    return previous(secret, source, target, visibleMessage(long), visibleMessage(short), ...)
end

local function captureAttack(source, target, roll)
    if type(roll) ~= "table" then return end
    if rFrame and sameActor(source, rFrame.source) and sameActor(target, rFrame.target)
        and roll.sType == rFrame.kind then
        rFrame.result = roll
        return
    end
    -- Some extensions publish the native attack event through their own
    -- result handler. Use a settled tagged verdict even outside our wrapper.
    if rFrame or (roll.sType ~= "attack" and roll.sType ~= "grapple") or checkPath(roll)
        or roll.bCritThreat or (tonumber(roll.nMissChance) or 0) > 0 then return end
    local cast = read(roll.sDesc)
    if not cast then return end
    local result = roll.sResult
    if result == "hit" or result == "crit" then
        report(cast, source, target, "a", "ok", roll.bSecret or roll.bTower)
    elseif result == "miss" or result == "fumble" then
        report(cast, source, target, "a", "blocked", roll.bSecret or roll.bTower)
    end
end

local function hasMessage(frame, key)
    local message = frame.message and frame.message.text
    return type(message) == "string" and message:upper():find(key, 1, true)
end

local function finish(frame)
    local roll, kind, result = frame.result or frame.roll, frame.kind
    local phase
    if kind == "cast" then
        phase = "cast"
        result = (roll.sResult == "immune" or hasMessage(frame, "[IMMUNE]")) and "blocked" or "ok"
    elseif kind == "castclc" then
        if frame.nextRoll then return end
        phase = "r"
        if frame.desc:find("[SR NOT ALLOWED]", 1, true) then result = "ok"
        elseif roll.sResult == "success" or hasMessage(frame, "[SR OVERCOME]") then result = "ok"
        else result = "none" end
    elseif kind == "clc" then
        phase = "r"
        if roll.sResult == "success" or hasMessage(frame, "[SUCCESS]") or hasMessage(frame, "[SR OVERCOME]") then result = "ok"
        elseif hasMessage(frame, "[TARGET HAS NO SR]") then result = "none"
        else result = "blocked" end
    else
        if frame.nextRoll then return end
        phase = "a"
        if frame.otherDefense then result = "blocked"
        elseif kind == "misschance" then
            local chance = tonumber(frame.desc:match("%[MISS CHANCE (%d+)%%%]"))
            if chance and ActionsManager.total then
                result = ActionsManager.total(roll) > chance and "ok" or "blocked"
            else
                result = roll.sResult == "hit" and "ok" or "blocked"
            end
        elseif roll.bCritThreat or (tonumber(roll.nMissChance) or 0) > 0 then result = "blocked"
        elseif kind == "critconfirm" then result = roll.sResult and roll.sResult ~= "" and "ok" or "blocked"
        else result = (roll.sResult == "hit" or roll.sResult == "crit") and "ok" or "blocked" end
    end
    report(frame.cast, frame.source, frame.target, phase, result, roll.bSecret or roll.bTower or (frame.message and frame.message.secret))
end

local function observe(previous, kind, source, target, roll, ...)
    if type(roll) ~= "table" or checkPath(roll) then return previous(source, target, roll, ...) end
    local desc = roll.sDesc
    local cast = read(desc)
    if not cast then return previous(source, target, roll, ...) end
    local old = rFrame
    local frame = { cast = cast, kind = kind, source = source, target = target, roll = roll, desc = desc }
    local visible = clean(desc)
    rFrame = frame
    roll.sDesc = visible
    local function restore(ok)
        rFrame = old
        if not ok or roll.sDesc == visible then
            roll.sDesc = desc
        elseif type(roll.sDesc) == "string" then
            -- Keep changes a later handler made to the native roll text.
            mark(roll, cast)
        end
    end
    local function resolved(...)
        finish(frame)
        return ...
    end
    return resolved(PF1StatCompat.callAndRestore(previous, restore, source, target, roll, ...))
end

local function saveResolved(target, source, action)
    if not Session.IsHost or not action then return end
    local cast = read(action.sSaveDesc) or read(action.sDesc)
    if not cast then return end
    local result = action.sResult
    if result == "failure" or result == "critfailure" or result == "half_failure" then result = "fail"
    elseif result == "success" or result == "critsuccess" or result == "half_success" or result == "none" then result = "pass"
    else return end
    report(cast, source, target, "s", result, action.bSecret or action.bTower)
end

local function skillCheckResolved(source, target, check)
    local cast = type(check) == "table" and read(check.sDesc)
    if cast and cast.path == check.sRecordPath then
        report(cast, source, target, "a", check.sResult == "hit" and "ok" or "blocked", check.bSecret)
    end
end

function status()
    return sLastCast or sAvailability
end

function onTabletopInit()
    if sSession then return end
    if not OOBManager or type(OOBManager.registerOOBMsgHandler) ~= "function"
        or not ActionsManager or type(ActionsManager.getResultHandler) ~= "function"
        or type(ActionsManager.registerResultHandler) ~= "function"
        or not GameManager or type(GameManager.addEventFunction) ~= "function" then
        sAvailability = "Native Cast integration is unavailable for this ruleset API."
        return
    end
    sSession = string.format("%06x%06x", math.random(0, 0xffffff), math.random(0, 0xffffff))
    OOBManager.registerOOBMsgHandler(sMessage, receive)
    for _, kind in ipairs({ "cast", "castclc", "clc", "attack", "critconfirm", "misschance", "grapple" }) do
        local previous = ActionsManager.getResultHandler(kind)
        if type(previous) == "function" then
            ActionsManager.registerResultHandler(kind, function(...) return observe(previous, kind, ...) end)
            tHooks[kind] = true
        end
    end
    PF1StatCompat.wrap(SpellManager, "onSpellAction", nativeSpellAction)
    PF1StatCompat.wrap(ActionsManager, "performMultiAction", addToCast)
    PF1StatCompat.wrap(ActionsManager, "createActionMessage", captureMessage)
    PF1StatCompat.wrap(ActionsManager, "outputResult", outputResult)
    PF1StatCompat.wrap(ActionsManager, "actionDirect", launchDirect)
    PF1StatCompat.wrap(ActionsManager, "roll", launchRoll)
    PF1StatCompat.listen("onActionPostTargeting", postTargeting)
    PF1StatCompat.listen("onSavePostResolve", saveResolved)
    PF1StatCompat.listen("onAttackPostResolve", captureAttack)
    PF1StatCompat.listen("onPF1AttackCheckResolved", skillCheckResolved)
    sAvailability = tHooks.cast and "Native Cast result hook loaded." or "This ruleset has no supported Cast result handler."
end
