-- The host owns all snapshots and decides what a request is allowed to
-- restore. The only data sent to a player is the menu and its result.
local sRequest = "pf1rw_request"
local sOption = "PF1RW_APPROVAL"
local sOpen, sMenu, sNotice = "pf1rw_open", "pf1rw_menu", "pf1rw_notice"
local tHistory, tOffers, tPending = {}, {}, {}
local rHostOffer, rIncoming
local nRound, nRoundStart, nSerial, nRevision = 0, nil, 0, 0
local sSession
local bRestoring, bReady, bCaptureFailed

-- Host observers can distinguish synchronous restoration from gameplay.
function isRestoring()
    return bRestoring==true
end

local function tell(message)
    Comm.addChatMessage({ font = "systemfont", text = "Combat Rewind — " .. message })
end

local function notify(user, message)
    if user then Comm.deliverOOBMessage({ type = sNotice, text = message }, user)
    else tell(message) end
end

local function closeWindow(class)
    local window = Interface.findWindow(class, "")
    if window then window.close() end
end

local function nextID()
    nSerial = nSerial + 1
    return sSession .. "-" .. nSerial
end

local function activePath()
    local node = CombatManager.getActiveCT()
    return node and DB.getPath(node)
end

local function roundNumber()
    return DB.getValue("combattracker.round", 0)
end

-- CoreRPG's callback registry deduplicates functions. Its bulk dispatcher
-- doesn't isolate exceptions, so dispatch a stable copy under individual pcalls.
lifecycleVersion = 1
local listeners = {}
function subscribeLifecycle(fn)
    if not Session.IsHost or type(fn) ~= "function" then return false end
    UtilityManager.registerCallback(listeners, fn)
    return true
end

function unsubscribeLifecycle(fn)
    if Session.IsHost then UtilityManager.unregisterCallback(listeners, fn) end
end

local function emit(offer, stage, reason, point)
    if offer.finished then return end
    if stage == "opened" then
        if offer.opened then return end
        offer.opened = true
    elseif stage ~= "committing" then
        offer.finished = true
    end
    local callbacks = {}
    for i = 1, #listeners do callbacks[i] = listeners[i] end
    local safe = true
    for i = 1, #callbacks do
        local info = { id = offer.id, reason = reason }
        if point then
            info.checkpoint, info.round, info.active = point.id, point.round, point.active
            info.turnStart = point.turnStart == true
        end
        local ok, err = pcall(callbacks[i], stage, info)
        if not ok then
            safe = false
            if Debug and Debug.console then Debug.console("Combat Rewind listener", stage, err) end
        end
    end
    return safe
end

local function cancel(offer)
    if offer and offer.opened then emit(offer, "cancelled") end
end

function menuClosed(id)
    if Session.IsHost and rHostOffer and rHostOffer.id == id then
        local offer = rHostOffer
        rHostOffer = nil
        cancel(offer)
    end
end

local function invalidateOffers(reason)
    nRevision = nRevision + 1
    cancel(rHostOffer)
    tOffers, rHostOffer = {}, nil
    for _, request in PF1RewindState.ordered(tPending) do
        cancel(request.offer)
        notify(request.user, reason)
    end
    tPending = {}
    closeWindow("pf1rw_approval")
end

local function prune(round, active)
    while tHistory[1] and tHistory[1].round < round - 1 do table.remove(tHistory, 1) end
    if not active then return end
    -- Keep the earliest previous-round checkpoint any combatant can still
    -- request. After a combatant finishes its turn, its old starting point
    -- can be dropped as soon as the other reachable starts are past it.
    local previous, acted = {}, {}
    local firstNeeded
    for i, point in PF1RewindState.ordered(tHistory) do
        if point.round == round - 1 then
            previous[point.active] = i
        else
            firstNeeded = firstNeeded or i
            if point.active ~= active then acted[point.active] = true end
        end
    end
    for path, i in pairs(previous) do
        if not acted[path] then firstNeeded = math.min(firstNeeded, i) end
    end
    for _ = 2, firstNeeded do table.remove(tHistory, 1) end
end

local function captureCheckpoint(round, path)
    local ok, state = pcall(PF1RewindState.capture, round, path)
    if not ok then
        tell("Could not record this turn. " .. tostring(state))
    elseif state.actors[path] then
        return state
    end
end

local function isTurn(point, round, path)
    return point and point.round == round and point.active == path
end

local function recordCheckpoint(state, replacement)
    bCaptureFailed = not state
    if not state then
        invalidateOffers("The current turn could not be recorded.")
        return
    end
    state.id = nextID()
    if replacement then
        state.first = replacement.first
        tHistory[#tHistory] = state
    else
        state.first = nRoundStart == state.round
        tHistory[#tHistory + 1] = state
    end
    nRoundStart = nil
    invalidateOffers("The turn advanced. Open Combat Rewind to make a new request.")
    prune(state.round, state.active)
    return state
end

local function beforeInitiativeChange(oldCT, newCT)
    rIncoming = nil
    if not newCT then return end
    -- CoreRPG processes durations and actor-start effects in the initiative
    -- transition, before activating the incoming combatant. Save the exact
    -- transition so a retry can run the same handlers with restored effects.
    local path, round = DB.getPath(newCT), roundNumber()
    local state = captureCheckpoint(round, path)
    if state then
        state.initiative = { from = oldCT and DB.getPath(oldCT), activeBefore = activePath() }
    end
    rIncoming = { active = path, round = round, state = state }
end

local function activeChanged(node)
    if bRestoring or DB.getValue(node) ~= 1 then return end
    local path, round = DB.getPath(DB.getParent(node)), roundNumber()
    local incoming = rIncoming
    rIncoming = nil
    if isTurn(incoming, round, path) then
        recordCheckpoint(incoming.state)
    else
        -- Direct activation can happen without an initiative transition.
        recordCheckpoint(captureCheckpoint(round, path))
    end
end

local function roundChanged()
    if bRestoring then return end
    local round = roundNumber()
    if round ~= nRound then rIncoming, bCaptureFailed = nil, false end
    if round < nRound then
        tHistory, nRoundStart = {}, nil
        invalidateOffers("The round counter was reset.")
    elseif round > nRound then
        nRoundStart = round
        prune(round)
        invalidateOffers("The round advanced. Open Combat Rewind to make a new request.")
    end
    nRound = round
end

local function beforeTurnStart(node)
    if not node or DB.getPath(node) ~= activePath() then return end
    local path, round = DB.getPath(node), roundNumber()
    local last = tHistory[#tHistory]
    if isTurn(rIncoming, round, path) then
        -- Some turn controls activate the entry before invoking initiative.
        local incoming = rIncoming
        rIncoming = nil
        local replacement = not bCaptureFailed and isTurn(last, round, path) and not last.turnStart and last
        last = recordCheckpoint(incoming.state, replacement)
    elseif bCaptureFailed then
        return
    elseif not isTurn(last, round, path) then
        last = recordCheckpoint(captureCheckpoint(round, path))
    end
    if last then last.turnStart = true end
end

local function currentPoint()
    local point = tHistory[#tHistory]
    if not bRestoring and not bCaptureFailed and isTurn(point, roundNumber(), activePath()) then return point end
end

local function label(point, visible)
    local actor = point.actors[point.active]
    local name = visible and actor.name or "Current combatant"
    return "Round " .. point.round .. (point.first and " start — " or " — ") .. name
end

local function requiresApproval()
    return OptionsManager.getOption(sOption) ~= "auto" or PF1RewindSafety.needsReview()
end

local function makeOffer(payer, user, target, preset)
    local point = currentPoint()
    if not point then return nil, "No start-of-turn checkpoint yet. Try after the tracker advances to a turn." end
    local priorIndex
    for i = #tHistory - 1, 1, -1 do
        local old = tHistory[i]
        if old.round == point.round - 1 and old.active == point.active then priorIndex = i; break end
    end
    local offer = { id = nextID(), revision = nRevision, point = point.id, payer = payer, user = user,
        current = point.id, previous = priorIndex and tHistory[priorIndex].id or "",
        approvals = user ~= nil and requiresApproval(), choices = {}, order = {}, costs = point.costs[payer] or {} }
    if preset then
        offer.mode, offer.lockedCost = preset.mode, 0
        local resource
        if payer and preset.resource ~= "" then
            local path = payer .. "." .. preset.resource
            for _, cost in PF1RewindState.ordered(offer.costs) do
                if cost.path == path then resource = cost; break end
            end
        end
        if preset.resource ~= "" and not resource then return nil, "The saved rewind resource is unavailable at this turn." end
        offer.costs = {}
        if resource then
            local count = preset.amount
            if type(count) ~= "number" or count < 1 or count == math.huge or math.floor(count) ~= count then
                return nil, "Set a positive whole-number cost in Rewind Setup."
            end
            -- Use a separate record so a preset cannot change the general
            -- menu's cost or mutate any other checkpoint's resource list.
            offer.costs[1] = { path = resource.path, action = resource.action, total = resource.total,
                count = count, label = PF1RewindState.costLabel(resource, count) }
            offer.lockedCost = 1
        end
    end
    for i = #tHistory, priorIndex or 1, -1 do
        local old = tHistory[i]
        if priorIndex or old.round == point.round then
            local actor, liveActor = old.actors[old.active], point.actors[old.active]
            local visible = not user or (not actor.hidden and liveActor and not liveActor.hidden)
            local modeAllows = visible or old.id == offer.current or old.id == offer.previous
            if modeAllows then
                local choice = { id = old.id, name = label(old, visible), point = old, visible = visible }
                offer.choices[old.id] = choice
                if visible then
                    offer.order[#offer.order + 1] = choice
                    if not offer.focus and old.active == target then offer.focus = old.id end
                end
            end
        end
    end
    offer.currentLabel = offer.choices[offer.current].name
    offer.previousLabel = offer.choices[offer.previous] and offer.choices[offer.previous].name or ""
    return offer
end

local function clientSheet(identity)
    if type(identity) ~= "string" then return end
    local id = identity:match("^charsheet%.([%w_%-]+)$") or identity:match("^([%w_%-]+)$")
    return id and DB.findNode("charsheet." .. id)
end

local function hasActiveIdentity(sheet, user)
    if not sheet then return false end
    local path = DB.getPath(sheet)
    for _, identity in PF1RewindState.ordered(User.getActiveIdentities(user) or {}) do
        local active = clientSheet(identity)
        if active and DB.getPath(active) == path then return true end
    end
    return false
end

local function userOwnsActiveSheet(sheet, user)
    return sheet and user and user ~= "" and DB.getOwner(sheet) == user and hasActiveIdentity(sheet, user)
end

local function localOwnsActiveSheet(sheet)
    return sheet and DB.isOwner(sheet) and hasActiveIdentity(sheet)
end

local function showMenu(view)
    closeWindow("pf1rw_window")
    closeWindow("pf1rw_confirm")
    local window = Interface.openWindow(view.fixedDestination and "pf1rw_confirm" or "pf1rw_window", "")
    if window then
        if Session.IsHost then emit(view, "opened") end
        window.loadMenu(view)
    end
end

local function pack(offer)
    local msg = { type = sMenu, id = offer.id, current = offer.current, previous = offer.previous,
        currentLabel = offer.currentLabel, previousLabel = offer.previousLabel,
        approvals = offer.approvals and "1" or "0", payer = offer.payer, focus = offer.focus,
        mode = offer.mode, lockedCost = offer.lockedCost and tostring(offer.lockedCost),
        fixedDestination = offer.fixedDestination, fixedLabel = offer.fixedLabel,
        total = tostring(#offer.order), costCount = tostring(#offer.costs) }
    for i, choice in PF1RewindState.ordered(offer.order) do
        msg["choice" .. i], msg["label" .. i] = choice.id, choice.name
    end
    for i, cost in PF1RewindState.ordered(offer.costs) do msg["cost" .. i] = cost.label end
    return msg
end

local function presentOffer(offer)
    if offer.user then
        tOffers[offer.payer] = offer
        Comm.deliverOOBMessage(pack(offer), offer.user)
    else
        cancel(rHostOffer)
        rHostOffer = offer
        showMenu(offer)
    end
end

local function sendOffer(sheet, user, target, fromTracker)
    local offer, reason = makeOffer(sheet and DB.getPath(sheet), user, target)
    if not offer then return notify(user, reason) end
    offer.fromTracker = not user and fromTracker
    presentOffer(offer)
end

local function requestOffer(sheet, target)
    if not localOwnsActiveSheet(sheet) then return tell("Select the character that is using Combat Rewind.") end
    Comm.deliverOOBMessage({ type = sOpen, identity = DB.getPath(sheet), user = User.getUsername(), target = target }, "")
end

local function receiveOpen(msg)
    if not Session.IsHost or not bReady then return end
    local sheet, user = clientSheet(msg.identity), msg.user
    if type(user) ~= "string" or not userOwnsActiveSheet(sheet, user) then return end
    sendOffer(sheet, user, type(msg.target) == "string" and msg.target or nil)
end

local function receiveMenu(msg)
    if Session.IsHost then return end
    if not localOwnsActiveSheet(clientSheet(msg.payer)) or type(msg.id) ~= "string" then return end
    local view = { id = msg.id, current = msg.current, previous = msg.previous,
        currentLabel = msg.currentLabel, previousLabel = msg.previousLabel,
        approvals = msg.approvals == "1", payer = msg.payer, focus = msg.focus,
        mode = msg.mode, lockedCost = tonumber(msg.lockedCost), order = {}, costs = {} }
    if msg.fixedDestination and msg.fixedDestination ~= "" then
        view.fixedDestination, view.fixedLabel = msg.fixedDestination, msg.fixedLabel
    end
    for i = 1, math.min(tonumber(msg.total) or 0, 300) do
        view.order[i] = { id = msg["choice" .. i], name = msg["label" .. i] }
    end
    for i = 1, math.min(tonumber(msg.costCount) or 0, 500) do
        view.costs[i] = { label = msg["cost" .. i] }
    end
    showMenu(view)
end

local function fresh(offer)
    local current = currentPoint()
    return offer and current and offer.revision == nRevision and offer.point == current.id
end

local function replayTurnStart(point)
    local node = DB.findNode(point.active)
    if point.initiative then
        local from = point.initiative.from
        -- The outgoing turn already ended in this checkpoint. Replay the
        -- original initiative transition without advancing the tracker again.
        local ok, reason = pcall(CombatManager.onInitChangeEvent, from and DB.findNode(from), node)
        PF1RewindState.setActive(point.active)
        if not ok then error(reason, 0) end
    end
    if point.turnStart then CombatManager.onTurnStartEvent(node) end
end

local function applyRequest(request)
    if not fresh(request.offer) then return nil, "That request belongs to an earlier turn. Open Combat Rewind again." end
    if request.user and not userOwnsActiveSheet(DB.findNode(request.offer.payer), request.user) then
        return nil, "The requesting character is no longer active for that player."
    end
    -- Approval can come long after the menu opened. Check before charging
    -- or writing anything, including for automatic player submissions.
    local checked, idle, problem = pcall(PF1RewindSafety.check)
    if not checked then return nil, "Could not verify outstanding combat actions." end
    if not idle then return nil, problem end
    local wanted = request.choice.point
    local ok, before = pcall(PF1RewindState.capture, roundNumber(), activePath(), true)
    if not ok then return nil, "Could not verify the current combat state." end
    local canRestore, reason = PF1RewindState.canRestore(wanted, before)
    if not canRestore then return nil, reason end
    local undoCost = PF1RewindState.charge(wanted, request.cost)
    if not undoCost then return nil, "That resource did not exist at the selected checkpoint." end

    if not emit(request.offer, "committing", nil, wanted) then
        undoCost()
        return nil, "A rewind subscriber failed before restoration. Check automation before continuing."
    end
    bRestoring = true
    local applied, result = pcall(PF1RewindState.apply, wanted, before)
    if not applied then
        undoCost()
        local recovered = pcall(PF1RewindState.apply, before)
        bRestoring = false
        if Debug and Debug.console then Debug.console("Combat Rewind", result) end
        if recovered then return nil, "The rewind failed. The pre-rewind state was restored." end
        return nil, "The rewind failed and recovery was incomplete. Verify the Combat Tracker before continuing."
    end
    bRestoring = false
    nRound, nRoundStart, rIncoming = wanted.round, nil, nil
    for i = #tHistory, 1, -1 do
        if tHistory[i] == wanted then break end
        tHistory[i] = nil
    end
    -- Rewind costs belong to the action that switched timelines. Carry
    -- them into older retained checkpoints so rewinding twice cannot refund them.
    if request.cost then
        for _, old in PF1RewindState.ordered(tHistory) do if old ~= wanted then PF1RewindState.charge(old, request.cost) end end
    end
    invalidateOffers("Another rewind changed the timeline. Open Combat Rewind to make a new request.")
    closeWindow("pf1rw_window")
    Comm.deliverChatMessage({ font = "narratorfont", text = "[Combat rewound to round " .. wanted.round
        .. ". Rolls and actions since the selected turn are void.]" })
    if request.offer.fromTracker then
        Comm.deliverChatMessage({ font = "narratorfont", text = "The mightiest creature has turned back time to round "
            .. wanted.round .. ". No one remembers what happened." })
    end
    bRestoring = true
    local restarted, restartError = pcall(replayTurnStart, wanted)
    bRestoring = false
    if not restarted then
        -- A handler may already have queued fresh dice. Keep the restored
        -- timeline and report the error instead of replaying a second time.
        if Debug and Debug.console then Debug.console("Combat Rewind", restartError) end
        local message = "The rewind was applied, but turn-start automation stopped early. Check the console and the Combat Tracker."
        tell(message)
        if request.user then notify(request.user, message) end
    end
    if result > 0 then tell(result .. " displaced or missing token(s) need manual placement.") end
    if not restarted then return true, "Turn-start replay failed." end
    if result > 0 then return true, "Token placement incomplete." end
    if roundNumber() ~= wanted.round or activePath() ~= wanted.active then
        return true, "The active turn changed during replay."
    end
    return true
end

local function rewind(request)
    local ok, done, reason = pcall(applyRequest, request)
    if not ok then
        bRestoring = false
        if Debug and Debug.console then Debug.console("Combat Rewind", done) end
        done, reason = nil, "Unexpected rewind failure. Verify the tracker before continuing."
    end
    if done and not reason then
        emit(request.offer, "completed", nil, request.choice.point)
    else
        emit(request.offer, "failed", reason)
    end
    return done, reason
end

local function reviewNext()
    local request = tPending[1]
    if not request then return end
    local window = Interface.findWindow("pf1rw_approval", "") or Interface.openWindow("pf1rw_approval", "")
    if window then
        emit(request.offer, "opened")
        window.loadRequest(request)
    end
end

function decide(id, approved, closing)
    if not Session.IsHost then return end
    local request = tPending[1]
    if not request or request.id ~= id then return end
    table.remove(tPending, 1)
    if not closing then closeWindow("pf1rw_approval") end
    if approved then
        local done, reason = rewind(request)
        if not done then
            tell(reason)
            if request.user then notify(request.user, reason) end
        end
    else
        cancel(request.offer)
        if request.user then notify(request.user, "The GM declined the rewind request.") end
    end
    if not closing then reviewNext() end
end

local function submit(offer, pointID, costIndex)
    if not fresh(offer) then return nil, "The turn changed. Open Combat Rewind again." end
    if offer.fixedDestination and pointID ~= offer.fixedDestination then return nil, "Confirm the destination saved for this cast." end
    local choice = offer.choices[pointID]
    if not choice or (offer.mode == "choose" and not choice.visible) then return nil, "Choose an available turn." end
    costIndex = offer.lockedCost or costIndex
    local cost = offer.costs[costIndex]
    if costIndex ~= 0 and not cost then return nil, "Choose an available resource cost." end
    local request = { id = nextID(), offer = offer, user = offer.user, choice = choice, cost = cost }
    -- The campaign option controls player requests. The GM always reviews
    -- their own rewind in the approval window before restoring a checkpoint.
    if not request.user or requiresApproval() then
        for _, pending in PF1RewindState.ordered(tPending) do
            if pending.user == request.user then
                if request.user then return nil, "The GM is already reviewing your rewind request." end
                reviewNext()
                return nil, "A GM rewind is already awaiting approval."
            end
        end
        if request.user then
            tPending[#tPending + 1] = request
            if #tPending == 1 or not Interface.findWindow("pf1rw_approval", "") then reviewNext() end
            notify(request.user, "Rewind request sent to the GM.")
        else
            -- The GM is already here to review their own cast. Keep any
            -- player request waiting behind it until the GM decides.
            table.insert(tPending, 1, request)
            reviewNext()
        end
        return true
    end
    return rewind(request)
end

local function castRewind(sheet, user, target, action)
    local preset = PF1RewindCast.readPreset(action)
    if not preset then return sendOffer(sheet, user, target) end
    local path = sheet and DB.getPath(sheet)
    local offer, reason = makeOffer(path, user, target, preset)
    if not offer then return notify(user, reason) end
    if offer.mode == "choose" then return presentOffer(offer) end
    local destination = offer.mode == "previous" and offer.previous or offer.current
    if destination == "" then return notify(user, "The active creature has no recorded turn in the previous round.") end
    if user then
        -- A fixed preset supplies the destination and cost. Keep the offer on
        -- the host until the player confirms it, as with the checkpoint menu.
        offer.fixedDestination, offer.fixedLabel = destination, offer.choices[destination].name
        return presentOffer(offer)
    end
    local done, message = submit(offer, destination, offer.lockedCost)
    if not done then notify(user, message) end
end

local function receiveRequest(field)
    if not Session.IsHost then return end
    local value = DB.getValue(field) or ""
    if value == "" then return end
    local sheet = DB.getParent(field)
    local path = DB.getPath(sheet)
    -- The FG database only lets this sheet's owner or the host write the
    -- request. Do not accept a mutating request from a plain OOB message.
    DB.setValue(DB.getPath(field), "string", "")
    local user = DB.getOwner(sheet)
    if type(value) ~= "string" or #value > 512 or not userOwnsActiveSheet(sheet, user) then return end
    local castPath, focus = value:match("^cast:([%w_%.%-]+):([%w_%.%-]*)$")
    if castPath then
        -- Resolve the saved action on the host from the player's own sheet.
        -- An OOB menu-open message has no authority to cast a fixed rewind.
        if castPath:find("..", 1, true) then return end
        local fullPath = path .. "." .. castPath
        local action = DB.findNode(fullPath)
        if not PF1RewindCast.isRewindCast(action) or DB.getPath(action) ~= fullPath then
            return notify(user, "Open Combat Rewind from your configured Cast action.")
        end
        return castRewind(sheet, user, focus, action)
    end
    local offerID, pointID, cost = value:match("^([%w%-]+):([%w%-]+):(%d+)$")
    local offer = tOffers[path]
    if not offerID or not offer or offer.id ~= offerID or offer.user ~= user then
        return notify(user, "This request is no longer available. Open Combat Rewind again.")
    end
    tOffers[path] = nil
    local done, reason = submit(offer, pointID, tonumber(cost))
    if not done then notify(user, reason) end
end

function confirm(view, pointID, costIndex)
    if not view.id or not pointID or not costIndex then return nil, "Choose an available turn." end
    if Session.IsHost then
        if not rHostOffer or rHostOffer.id ~= view.id then return nil, "Open Combat Rewind again for the current turn." end
        local done, reason = submit(rHostOffer, pointID, costIndex)
        if done then rHostOffer = nil end
        return done, reason
    end
    local sheet = clientSheet(view.payer)
    if not localOwnsActiveSheet(sheet) then
        return nil, "Select the character that opened Combat Rewind and try again."
    end
    DB.setValue(sheet, sRequest, "string", string.format("%s:%s:%d", view.id, pointID, costIndex))
    return true
end

local function openMenu(fromTracker)
    if not bReady then return tell("The tabletop is still loading.") end
    if Session.IsHost then
        if tPending[1] then return reviewNext() end
        local point = currentPoint()
        local path = point and point.actors[point.active].sheet
        sendOffer(path and DB.findNode(path), nil, nil, fromTracker)
    else
        requestOffer(clientSheet(User.getCurrentIdentity()))
    end
end

function open()
    openMenu()
end

function openFromTracker()
    if Session.IsHost then openMenu(true) end
end

function openFromCast(caster, target, action, origin)
    if not bReady then return tell("The tabletop is still loading.") end
    local sheet = ActorManager.isPC(caster) and ActorManager.getCreatureNode(caster)
    local sourceCT = ActorManager.getCTNode(caster)
    local targetCT = target and ActorManager.getCTNode(target)
    local focus = targetCT and DB.getPath(targetCT)
    if sourceCT and focus == DB.getPath(sourceCT) then focus = nil end
    if Session.IsHost then
        -- Host-side follow-ups supply an explicit target without a drop.
        -- They can still confirm with the active owner, as can a roll sent
        -- from the player client. A direct GM click or drop belongs to the GM.
        local mayUseOwner = origin == "player" or (origin == "gm" and focus ~= nil)
        local owner = mayUseOwner and sheet and DB.getOwner(sheet)
        if not userOwnsActiveSheet(sheet, owner) then owner = nil end
        castRewind(sheet, owner, focus, action)
    else
        if not localOwnsActiveSheet(sheet) then return tell("Select the character that is using Combat Rewind.") end
        local prefix, path = DB.getPath(sheet) .. ".", DB.getPath(action)
        if path:sub(1, #prefix) ~= prefix then return tell("Use a Cast action on the active character's sheet.") end
        DB.setValue(sheet, sRequest, "string", "cast:" .. path:sub(#prefix + 1) .. ":" .. (focus or ""))
    end
end

function onTabletopInit()
    if bReady then return end
    sSession = string.format("%06x%06x", math.random(0, 0xffffff), math.random(0, 0xffffff))
    Comm.registerSlashHandler("rewind", open, "Open the combat rewind menu")
    OOBManager.registerOOBMsgHandler(sOpen, receiveOpen)
    OOBManager.registerOOBMsgHandler(sMenu, receiveMenu)
    OOBManager.registerOOBMsgHandler(sNotice, function(msg)
        if not Session.IsHost and type(msg.text) == "string" then tell(msg.text) end
    end)
    OptionsManager.registerOption2(sOption, false, "option_header_game", "option_label_pf1rw_approval", "option_entry_cycler",
        { labels = "option_val_pf1rw_auto", values = "auto", baselabel = "option_val_pf1rw_ask", baseval = "ask", default = "ask" })
    if Session.IsHost then
        nRound = roundNumber()
        DB.addHandler("combattracker.list.*.active", "onUpdate", activeChanged)
        DB.addHandler("combattracker.round", "onUpdate", roundChanged)
        DB.addHandler("charsheet.*." .. sRequest, "onUpdate", receiveRequest)
        DB.addHandler("charsheet.*." .. sRequest, "onAdd", receiveRequest)
        local previousInitChange = CombatManager.onInitChangeEvent
        if type(previousInitChange) == "function" then
            CombatManager.onInitChangeEvent = function(oldCT, newCT, ...)
                if not bRestoring then beforeInitiativeChange(oldCT, newCT) end
                return previousInitChange(oldCT, newCT, ...)
            end
        end
        local previousTurnStart = CombatManager.onTurnStartEvent
        if type(previousTurnStart) == "function" then
            CombatManager.onTurnStartEvent = function(node, ...)
                if not bRestoring then beforeTurnStart(node) end
                return previousTurnStart(node, ...)
            end
        end
    end
    bReady = true
end

function participantVersion() return 1 end
function registerParticipant(key,provider)
    if isRestoring() then return false end
    return PF1RewindState.registerParticipant(key,provider)
end
function unregisterParticipant(key)
    if isRestoring() then return false end
    return PF1RewindState.unregisterParticipant(key)
end
