-- HOTFIX 1.6.2: resolve the fallback only when iteration is requested.
local ipairs = ipairs or function(list)
    return PF1AutoDamageRecords.ordered(list)
end
-- Session-local action data. Native rolls carry only opaque identifiers.
local tContexts, tThrows, tWaiting, tSamples, tListeners = {}, {}, {}, {}, {}
local rBatch, rResult, sActive, sDispatch, sLocalPrefix
local bDebug
local sReceipt = "pf1ad_action_data_complete"
local sTag = "%s*%[PF1AD%-X ([%w%-]+/[%w%-]+)%]"

local function log(...)
    if bDebug and Debug and Debug.console then Debug.console("Auto Damage action data", ...) end
end

function clean(desc)
    return ((desc or ""):gsub("%s*%[PF1AD[%s%-][^%]]*%]", ""))
end

function actorId(actor)
    if type(actor) == "string" then return actor ~= "" and actor or nil end
    if type(actor) ~= "table" then return end
    local id = PF1AutoDamageRecords.sourceKey(actor)
    return id ~= "" and id or nil
end

local function keyContext(key)
    if type(key) == "string" and #key <= 128 then return key:match("^([%w%-]+)/[%w%-]+$") end
end

function contextOf(key)
    return keyContext(key)
end

function expiredLocal(key)
    local id = keyContext(key)
    return id and sLocalPrefix and id:match("^(.*)%-") == sLocalPrefix and not tContexts[id]
end

function makeKey(id)
    return id .. "/" .. PF1AutoDamage.nextId()
end

function read(desc)
    if type(desc) == "string" then
        local key = desc:match(sTag)
        if keyContext(key) then return key end
    end
end

function tag(desc, key)
    if not key then return desc end
    return (desc or ""):gsub(sTag, "") .. " [PF1AD-X " .. key .. "]"
end

function rollKey(roll)
    if type(roll) ~= "table" then return end
    return keyContext(roll.sPF1ADData) and roll.sPF1ADData or read(roll.sDesc)
end

local function open(id)
    if id then
        local context = tContexts[id]
        if context then return context end
        if #id > 64 or not id:match("^[%w%-]+$") or id:match("^(.*)%-") == sLocalPrefix then return end
    else
        id = PF1AutoDamage.nextId()
        sLocalPrefix = id:match("^(.*)%-")
    end
    local context = { id = id, actors = {}, leases = {}, count = 0 }
    tContexts[id] = context
    log("create", id)
    return context
end

local function hold(context, reason)
    context.serial=(context.serial or 0)+1
    local lease = { id = context.id, order=context.serial }
    context.leases[lease] = reason
    context.count = context.count + 1
    log("retain", context.id, reason, context.count)
    return lease
end

-- While one native roll still has callbacks outstanding, merge its per-target
-- results even if another roll on the same actor has become LAST in between.
local function keepSample(key)
    local sample = tSamples[key] or { count = 0, records = {} }
    sample.count = sample.count + 1
    tSamples[key] = sample
end

local function dropSample(key)
    local sample = tSamples[key]
    if not sample then return end
    sample.count = sample.count - 1
    if sample.count == 0 then tSamples[key] = nil end
end

function retain(id)
    local context = tContexts[id]
    if context then return hold(context, "extension") end
end

-- A waiting ancestor retains its lease but does not block a descendant.
-- Resume the most recently acquired waiting owner only when every other
-- lease (native roll, receipt, reaction, cast or application) is waiting.
local function checkChildren(c)
    if c.draining or c.scheduled or not c.waiters or c.count~=c.waiting or c.count==0 then return end
    c.scheduled=true
    PF1AutoDamage.defer(function()
        c.scheduled=nil
        c.draining=true
        while tContexts[c.id]==c and c.count==c.waiting and c.count>0 do
            local latest
            for lease in pairs(c.waiters) do
                if not latest or lease.order>latest.order then latest=lease end
            end
            if not latest then break end
            local fn=c.waiters[latest]
            c.waiters[latest]=nil
            c.waiting=c.waiting-1
            local ok,why=pcall(fn)
            if not ok then
                PF1AutoDamage.tell("Action chain stopped: "..tostring(why))
                cancel(c.id)
            end
        end
        c.draining=nil
    end)
end

function afterChildren(lease,done)
    local c=tContexts[lease.id]
    if not c or not c.leases[lease] then return end
    c.waiters=c.waiters or {}
    if c.waiters[lease] then return end
    c.waiters[lease]=done
    c.waiting=(c.waiting or 0)+1
    checkChildren(c)
end

function hasPendingLinks()
    for _,c in pairs(tContexts) do
        if c.links or c.waiters then return true end
        for _,reason in pairs(c.leases) do
            if reason=="cast phases" or reason=="damage application" then return true end
        end
    end
    return false
end

function linkBudget(id)
    local c=tContexts[id]
    if not c then return false end
    c.links=(c.links or 0)+1
    return c.links<=512
end

-- A native verdict can be visible long before the final child receipt.
-- Observers do not hold a lease on the context they are waiting for.
function onContextClosed(id,callback)
    local context=tContexts[id]
    if not context or type(callback)~="function" then return nil end
    local observers=context.observers or {}
    context.observers=observers
    local token={}
    observers[token]=callback
    return function() observers[token]=nil end
end

function getRollContext(roll)
    local id=type(roll)=="table" and roll.sPF1ADContext
    return id and tContexts[id] and id or nil
end

local function notifyClosed(context,problem)
    for _,callback in pairs(context.observers or {}) do
        local ok,err=pcall(callback,context.id,problem)
        if not ok then log("close observer failed",err) end
    end
end

function release(lease)
    local context = type(lease) == "table" and tContexts[lease.id]
    local reason = context and context.leases[lease]
    if not reason then return false end
    context.leases[lease] = nil
    context.count = context.count - 1
    log("release", context.id, reason, context.count)
    if context.waiters and context.waiters[lease] then
        context.waiters[lease]=nil
        context.waiting=context.waiting-1
    end
    if context.count > 0 then checkChildren(context)
    elseif context.count == 0 then
        tContexts[context.id] = nil
        log("cleanup", context.id)
        if context.complete then
            local ok, err = pcall(context.complete, context.verdict, context.id, context.problem)
            if not ok then log("completion failed", err) end
        end
        notifyClosed(context,context.problem)
        for _, receipt in pairs(context.receipts or {}) do Comm.deliverOOBMessage(receipt.message, receipt.owner) end
    end
    return true
end

function getActiveContext()
    return tContexts[sActive] and sActive or nil
end

function isActive(id)
    return tContexts[id] ~= nil
end

-- Internal ownership for tickets, gates and native health callbacks.
function acquire(id, reason)
    local context = open(id) or open()
    return context.id, hold(context, reason)
end

local function restore(active, ok, ...)
    sActive = active
    if not ok then error((...), 0) end
    return ...
end

function scope(id, callback, ...)
    local active = sActive
    sActive = id
    return restore(active, pcall(callback, ...))
end

local function restoreDispatch(previous, ok, ...)
    sDispatch = previous
    if not ok then error((...), 0) end
    return ...
end

function dispatch(id, callback, ...)
    local previous = sDispatch
    sDispatch = id
    return restoreDispatch(previous, pcall(callback, ...))
end

local function participant(context, actor)
    local id = actorId(actor)
    if id then
        if not context.actors[id] then context.actors[id] = {} end
        return id, context.actors[id]
    end
end

local function eachTarget(targets, fn)
    if type(targets) == "table" and #targets > 0 then
        for _, child in ipairs(targets) do eachTarget(child, fn) end
    elseif targets then
        fn(targets)
    end
end

local function bind(context, source, roll, targets)
    roll.sPF1ADContext = context.id
    participant(context, source)
    eachTarget(targets, function(target) participant(context, target) end)
end

function associate(lease, source, rolls, targets)
    local context = type(lease) == "table" and tContexts[lease.id]
    if not context or not context.leases[lease] then return false end
    participant(context, source)
    eachTarget(targets, function(target) participant(context, target) end)
    if type(rolls) == "table" then
        if rolls.sType then bind(context, source, rolls)
        else
            for _, roll in ipairs(rolls) do bind(context, source, roll) end
        end
    end
    return true
end

function diceResults(dice)
    if type(dice) ~= "table" or #dice == 0 then return end
    local resolved = {}
    for _, die in ipairs(dice) do
        local result = type(die) == "table" and tonumber(die.result)
        if result then
            local value = tonumber(die.value)
            resolved[#resolved + 1] = { type = die.type, result = result,
                value = value ~= result and value or nil, dropped = die.dropped or nil }
        end
    end
    if #resolved > 0 then return resolved end
end

-- Seed a private context without emitting a synthetic resolved roll.
function initializeLink(id, options, callback)
    local context = tContexts[id]
    context.complete, context.producer = callback, options.producer
    context.replay = options.replay
    context.parent, context.opportunity = options.parent, options.opportunity
    if options.seed then
        local seed = options.seed
        local source, actor = participant(context, seed.actor)
        if actor then
            actor.LAST = { SOURCE = source, TYPE = seed.kind, TOTAL = seed.total, DICE = diceResults(seed.dice) }
        end
    end
end

function isReplay(id, key)
    local replay = tContexts[id] and tContexts[id].replay
    return replay and replay.key == key
end

-- A parsed NPC component never leaves the originating host context.
function rememberAttack(id, actor, key, weapon, component, range)
    local context = tContexts[id]
    if not context or not key or not (weapon or component) then return end
    context.attacks = context.attacks or {}
    context.attacks[key] = { actor = actorId(actor), weapon = weapon, range = range, component = PF1AutoDamageRecords.copy(component) }
    return true
end

function attackFor(id, actor, key)
    local context = tContexts[id]
    local ref = context and context.attacks and context.attacks[key]
    if ref and ref.actor == actorId(actor) then return ref.weapon, ref.component, ref.range end
end

-- Only the host executor can bind a reaction to an isolated link context.
function reaction(id)
    local context = tContexts[id]
    if context then return context.parent, context.opportunity end
end

function isProducer(id, path)
    return path and tContexts[id] and tContexts[id].producer == path
end

function designate(id, path, verdict)
    local context = tContexts[id]
    if not context or not path or context.producer ~= path then return end
    if context.verdict or context.problem then
        context.verdict, context.problem = nil, "Ambiguous result producer"
    else
        context.verdict = verdict
    end
end

local function natural(dice)
    if not dice then return end
    local sum = 0
    for _, die in ipairs(dice) do
        if not die.dropped then
            local negative = type(die.type) == "string" and die.type:sub(1, 1) == "-"
            sum = sum + (negative and -math.abs(die.result) or die.result)
        end
    end
    return sum
end

local function rollTotal(roll)
    local total = tonumber(roll.nTotal)
    if total then return total end
    if not ActionsManager.total then return end
    local ok, value = pcall(ActionsManager.total, roll)
    if ok then return tonumber(value) end
end

local function normalized(result)
    if result == "crit" then return "critical hit" end
    if type(result) == "string" and result ~= "" then return result end
end

local tResultTags = {
    { "[CRITICAL HIT]", "critical hit" }, { "[CRITICAL THREAT]", "critical threat" },
    { "[AUTOMATIC MISS]", "miss" }, { "[MISS]", "miss" },
    { "[AUTOMATIC HIT]", "hit" }, { "[HIT]", "hit" },
    { "[CRIT CONFIRMED]", "critical hit" }, { "[CRIT NOT CONFIRMED]", "miss" },
    { "[SUCCESS]", "success" }, { "[SR OVERCOME]", "success" }, { "[FAILURE]", "failure" },
    { "[AUTOMATIC SUCCESS]", "critsuccess" }, { "[AUTOMATIC FAILURE]", "critfailure" }, { "[IMMUNE]", "immune" },
}

local function rollResult(roll, text, result)
    local outcome = normalized(result) or normalized(roll.sResult) or normalized(roll.sOutcome)
    if outcome then return outcome end
    if type(roll.bHit) == "boolean" then return roll.bHit and "hit" or "miss" end
    if type(roll.bSuccess) == "boolean" then return roll.bSuccess and "success" or "failure" end
    local summary = (type(roll.sResults) == "string" and roll.sResults or "") .. " " .. (text or "") .. " " .. (roll.sDesc or "")
    for _, line in ipairs(type(roll.aMessages) == "table" and roll.aMessages or {}) do
        if type(line) == "string" then summary = summary .. " " .. line end
    end
    for _, entry in ipairs(tResultTags) do
        if summary:find(entry[1], 1, true) then return entry[2] end
    end
end

local function describeTarget(record, id)
    if not id then return end
    local targets = record.TARGET
    if not targets then targets = {}; record.TARGET = targets end
    for _, old in ipairs(targets) do if old == id then return end end
    targets[#targets + 1] = id
end

local function outcome(record, targetId)
    if not record.OUTCOMES then record.OUTCOMES = {} end
    if not record.OUTCOMES[targetId] then record.OUTCOMES[targetId] = {} end
    return record.OUTCOMES[targetId]
end

local function commonResult(record)
    local first, result = true, nil
    for _, id in ipairs(record.TARGET) do
        local value = record.OUTCOMES[id] and record.OUTCOMES[id].RESULT
        if first then result, first = value, false
        elseif result ~= value then return nil end
    end
    return result
end

local function snapshot(record)
    local result = PF1AutoDamageRecords.copy(record)
    if result and result.TARGET and result.OUTCOMES then result.RESULT = commonResult(result) end
    return result
end

local function emit(context, sourceId, targetId, record, hidden)
    if hidden then log("store (private)", context.id, record.TYPE)
    elseif bDebug then log("store", context.id, sourceId, targetId, snapshot(record)) end
    for callback in pairs(tListeners) do
        local ok = pcall(scope, context.id, callback, context.id, sourceId, targetId)
        if not ok then log("resolved callback failed", context.id) end
    end
end

-- Adapters publish here after native resolution and before their follow-up.
-- damage is the authoritative per-target result, when the host provides it.
function publish(source, target, roll, result, damage, id, key)
    local frame = rResult
    key = key or rollKey(roll) or (frame and frame.roll == roll and frame.key)
    id = id or keyContext(key) or getActiveContext()
    local current = frame and (frame.key == key or frame.roll == roll)
    local native = current and actorId(source) == actorId(frame.source) and frame.roll
    local hidden = roll.bSecret or roll.bTower or (native and (native.bSecret or native.bTower or frame.hidden))
    if hidden and not Session.IsHost then
        if current then frame.published = true end
        log("store suppressed (private)", id, roll.sType)
        return
    end
    -- A native Cast announcement is not itself a roll. Its empty dice list
    -- and synthetic total of zero must not replace the preceding real roll.
    -- Keep genuine numeric Cast results and explicit outcomes (e.g. immune).
    -- This affects only action data publication, not native Cast resolution.
    if roll.sType == "cast" and not damage then
        local dice = diceResults(roll.aDice) or (native and native ~= roll and diceResults(native.aDice))
        local total = rollTotal(roll) or (native and native ~= roll and rollTotal(native))
        local state = rollResult(roll, current and frame.text, result)
        if not dice and (not total or total == 0) and not state then
            if current then frame.published = true end
            log("skip empty cast", id)
            return
        end
    end
    local context = tContexts[id] or open(id) or open()
    local sourceId, actor = participant(context, source or (damage and target))
    if not actor then
        if context.count == 0 then tContexts[context.id] = nil end
        return
    end
    local lease = hold(context, "publish")
    if current and frame.lease.id == context.id then
        frame.published = true
    end
    key = key or makeKey(context.id)
    local sample = tSamples[key]
    local record = (sample and sample.records[sourceId]) or (actor.key == key and actor.LAST)
        or { SOURCE = source and sourceId or nil, TYPE = roll.sType }
    if sample then sample.records[sourceId] = record end
    record.ROLLID = key
    actor.key, actor.LAST = key, record
    local targetId = participant(context, target)
    eachTarget(target, function(value) describeTarget(record, participant(context, value)) end)
    local desc = type(roll.sDesc) == "string" and clean(roll.sDesc)
    if desc and desc ~= "" and not record.DESCRIPTION then record.DESCRIPTION = desc end
    record.DICE = diceResults(roll.aDice) or (native and native ~= roll and diceResults(native.aDice)) or record.DICE
    local total = rollTotal(roll) or (native and native ~= roll and rollTotal(native))
    if total then record.TOTAL = total end
    local state = rollResult(roll, current and frame.text, result)
    if targetId and (damage or state) then
        local entry = outcome(record, targetId)
        if damage then for name, value in pairs(damage) do entry[name] = value end end
        if state then entry.RESULT = state end
    elseif state then
        record.RESULT = state
    end
    emit(context, sourceId, targetId, record, hidden)
    release(lease)
    return record, context.id, key
end

function onResolved(callback)
    if type(callback) ~= "function" then return false end
    tListeners[callback] = true
    return true
end

function offResolved(callback)
    tListeners[callback] = nil
end

local function last(id, actor)
    local context = tContexts[id]
    local entry = context and context.actors[actorId(actor)]
    return entry and entry.LAST
end

function getLast(id, actor)
    return snapshot(last(id, actor))
end

function getDataset(id)
    local context = tContexts[id]
    if not context then return end
    local dataset = {}
    for actor, entry in pairs(context.actors) do dataset[actor] = { LAST = snapshot(entry.LAST) } end
    return dataset
end

-- Shared field lookup also lets a link use the exact application it received.
function value(record, name, target)
    if not record then return end
    local targetId = actorId(target)
    if name == "NATURAL" then return natural(record.DICE) end
    if name == "MODIFIER" then
        local sum = natural(record.DICE)
        if sum and record.TOTAL then return record.TOTAL - sum end
        return
    end
    if not targetId and record.TARGET and #record.TARGET == 1 then targetId = record.TARGET[1] end
    local targetOutcome = record.OUTCOMES and record.OUTCOMES[targetId]
    if name == "RESULT" then
        if target then return targetOutcome and targetOutcome.RESULT end
        if record.TARGET and record.OUTCOMES then return commonResult(record) end
    end
    if record[name] ~= nil then return record[name] end
    return targetOutcome and targetOutcome[name]
end

function getValue(id, actor, name, target)
    return PF1AutoDamageRecords.copy(value(last(id, actor), name, target))
end

local function receiptId(kind, key, source, target)
    if not keyContext(key) or not source or not target then return end
    return kind .. " " .. key .. " " .. source .. " " .. target
end

function wait(kind, key, source, target)
    local id = receiptId(kind, key, actorId(source), actorId(target))
    local context = id and tContexts[keyContext(key)]
    if not context or tWaiting[id] then return end
    keepSample(key)
    tWaiting[id] = { lease = hold(context, kind), key = key }
end

local function endWait(id)
    local pending = tWaiting[id]
    if not pending then return false end
    tWaiting[id] = nil
    dropSample(pending.key)
    return release(pending.lease)
end

function unwait(kind, key, source, target)
    return endWait(receiptId(kind, key, actorId(source), actorId(target)))
end

function acknowledge(kind, key, source, target, sourceId, targetId)
    sourceId, targetId = sourceId or actorId(source), targetId or actorId(target)
    local id = receiptId(kind, key, sourceId, targetId)
    if not id or endWait(id) or not Session.IsHost or not OOBManager or not Comm.deliverOOBMessage then return end
    local context = tContexts[keyContext(key)]
    local node = ActorManager.isPC(source) and ActorManager.getCreatureNode(source) or ActorManager.getCTNode(source)
    local owner = node and DB.getOwner(node)
    if not owner or owner == "" then
        local ct = ActorManager.getCTNode(source)
        if ct and ct ~= node then owner = DB.getOwner(ct) end
    end
    if not context or not owner or owner == "" then return end
    if not context.receipts then context.receipts = {} end
    context.receipts[id] = { owner = owner, message = { type = sReceipt, stage = kind, key = key,
        source = sourceId, target = targetId } }
end

-- Keep leases opaque to gate providers. A nil event clears the binding.
function bindReaction(lease, event)
    local context = type(lease) == "table" and tContexts[lease.id]
    if not context or not context.leases[lease] then return false end
    lease.event = event
    return true
end

function blocked(id)
    local context = tContexts[id]
    if not context then return false end
    for lease,reason in pairs(context.leases) do
        if lease.event or lease.exposure or reason=="cast phases" or reason=="save" then return true end
    end
    return false
end

function cancel(id)
    local context = tContexts[id]
    if not context then return false end
    for key, job in pairs(tThrows) do
        if job.lease.id == id then
            tThrows[key] = nil
            dropSample(key)
        end
    end
    for key, pending in pairs(tWaiting) do
        if pending.lease.id == id then
            tWaiting[key] = nil
            dropSample(pending.key)
        end
    end
    tContexts[id] = nil
    -- Invalidate the producer first. Releasing a prompt can synchronously
    -- call a continuation, which must see that its action was abandoned.
    local api = Session.IsHost and PF1TR and PF1TR.version == 1 and PF1TR.api
    if api and api.resume then
        for lease in pairs(context.leases) do
            if lease.event then pcall(api.resume, lease.event) end
        end
    end
    PF1AutoDamage.abandon(id)
    if context.complete then pcall(context.complete, nil, id, "Context cancelled") end
    notifyClosed(context,"Context cancelled")
    log("cleanup (canceled)", id)
    return true
end

local function incomingContext(roll)
    if roll.sType == "save" then return keyContext(read(roll.sSaveDesc)) end
    if roll.sType == "fortification" then return keyContext(read(roll.aMessagetext)) end
end

local function isContinuation(frame, source, targets, roll)
    if not frame or actorId(source) ~= actorId(frame.source) then return false end
    local targetId = actorId(frame.target)
    local matched, other
    eachTarget(targets, function(target)
        if actorId(target) == targetId then matched = true else other = true end
    end)
    if not matched or other then return false end
    local parent, kind = frame.roll.sType, roll.sType
    if parent == "castclc" and kind == "clc" then return true end
    return (parent == "attack" or parent == "grapple" or parent == "critconfirm")
        and (kind == "critconfirm" or kind == "misschance" or kind:find("mirror", 1, true) ~= nil)
end

local function prepare(source, targets, rolls)
    if not rBatch or type(rolls) ~= "table" or not rolls[1] then return end
    local first = rolls[1]
    rBatch.originalTargets=targets
    local incoming = incomingContext(first)
    local joined = first.sPF1ADContext or sDispatch or incoming
        or (isContinuation(rResult, source, targets, first) and rResult.lease.id)
    local context = tContexts[joined] or (incoming and open(joined)) or (rBatch.lease and tContexts[rBatch.lease.id])
    if not context then context = open() end
    if not rBatch.lease then rBatch.lease = hold(context, "dispatch") end
    for _, roll in ipairs(rolls) do
        bind(context, source, roll, targets)
        PF1AutoDamageCasts.bindContext(roll, context.id)
        rBatch.bound[roll] = context.id
    end
end

local function finishBatch(previous, current, ok, ...)
    rBatch = previous
    for roll, id in pairs(current.bound) do
        if roll.sPF1ADContext == id then roll.sPF1ADContext = nil end
    end
    release(current.lease)
    if not ok then error((...), 0) end
    return ...
end

local function batch(previous, ...)
    if rBatch then return previous(...) end
    local current = { bound = {} }
    rBatch = current
    return finishBatch(nil, current, pcall(previous, ...))
end

local function finishThrow(key, job)
    if tThrows[key] ~= job then return end
    tThrows[key] = nil
    dropSample(key)
    release(job.lease)
end

local function launched(key, job, ok, ...)
    if not ok or (...) == false then finishThrow(key, job)
    elseif job.replay then job.replay.launched = true end
    if not ok then error((...), 0) end
    return ...
end

local function launch(previous, source, targets, roll, ...)
    if not actorId(source) or type(roll) ~= "table" or not roll.sType then return previous(source, targets, roll, ...) end
    local incoming = incomingContext(roll)
    local associated = roll.sPF1ADContext or sDispatch or incoming
        or (isContinuation(rResult, source, targets, roll) and rResult.lease.id)
    local context = tContexts[associated] or (incoming and open(associated))
        or (rBatch and rBatch.lease and tContexts[rBatch.lease.id]) or open()
    if rBatch and not rBatch.lease then rBatch.lease = hold(context, "dispatch") end
    roll.sPF1ADContext = nil
    local key = makeKey(context.id)
    roll.sPF1ADData = key
    participant(context, source)
    local job = { lease = hold(context, "native roll"), targets = {} }
    eachTarget(targets, function(target)
        local id = participant(context, target)
        if id and not job.targets[id] then job.targets[id], job.remaining = true, (job.remaining or 0) + 1 end
    end)
    -- CoreRPG actionDirect returns nil even if an inner roll is refused.
    -- Check the final target group and acknowledge the initiating throw.
    local replay = context.replay
    if replay and not replay.key and roll.sType == "attack" then
        if actorId(source) ~= replay.source or job.remaining ~= 1 or not job.targets[replay.target] then
            release(job.lease)
            return false
        end
        replay.key, job.replay = key, replay
    end
    keepSample(key)
    if Session.IsHost and (roll.sPF1ADDamageRecord or roll.sPF1ADDamageProfile) then
        local sample = tSamples[key]
        sample.source, sample.damagePath = actorId(source), roll.sPF1ADDamageRecord
        sample.range = roll.sRange or roll.sPF1ADDamageRange
        if roll.sPF1ADDamageProfile then
            sample.component = PF1AutoDamage.damageComponent(source, roll.sPF1ADDamageProfile)
        end
    end
    tThrows[key] = job
    if Session.IsHost and PF1AutoDamageConditional then
        local ok,gate=pcall(PF1AutoDamageConditional.launch,source,targets,roll,key,context.id,rBatch and rBatch.originalTargets)
        if not ok then
            PF1AutoDamage.tell("Conditional links unavailable: "..tostring(gate))
            gate=nil
        end
        if gate then
            -- The native throw lease already owns the roll. Preserve the exact
            -- multi-target flag and never re-run modifiers on continuation.
            local multi=...
            local sent,result
            gate(function()
                if sent or tThrows[key]~=job then return end
                sent=true
                result=launched(key,job,pcall(previous,source,targets,roll,multi))
            end)
            return result
        end
    end
    return launched(key, job, pcall(previous, source, targets, roll, ...))
end

function damageOrigin(key, sourceId)
    local sample = tSamples[key]
    if sample and sample.source == sourceId then return sample.damagePath, sample.component, sample.range end
end

local function beginResult(source, target, roll)
    local key = rollKey(roll)
    local incoming = incomingContext(roll)
    local id = keyContext(key) or incoming
    local context = tContexts[id] or (incoming and open(id)) or open()
    if not key or keyContext(key) ~= context.id then
        key = makeKey(context.id)
        roll.sPF1ADData = key
    end
    keepSample(key)
    local frame = { lease = hold(context, "native result"), key = key, source = source, target = target,
        roll = roll, previous = rResult, batch = rBatch, dispatch = sDispatch, active = sActive }
    rResult, rBatch, sDispatch, sActive = frame, nil, nil, context.id
    participant(context, source)
    eachTarget(target, function(actor) participant(context, actor) end)
    return frame
end

local function castSaveSource(roll)
    if roll.sType == "save" and type(roll.sSource) == "string" and roll.sSource ~= "" then
        local node = DB.findNode(roll.sSource)
        if node then return ActorManager.resolveActor(node) end
    end
end

local function finishTarget(key, targetId, failed)
    local job = tThrows[key]
    if not job then return end
    if targetId and job.targets[targetId] then
        job.targets[targetId] = nil
        job.remaining = job.remaining - 1
    end
    if failed or not targetId or not job.remaining or job.remaining <= 0 then finishThrow(key, job) end
end

-- An outer native gate may discard a result before resolve() runs.
function discarded(roll, targetId)
    finishTarget(rollKey(roll), targetId)
end

local function closeResult(frame, desc, ok, ...)
    local roll, source, target = frame.roll, frame.source, frame.target
    if ok and not frame.published then publish(source, target, frame.resolved or roll, nil, nil, frame.lease.id, frame.key) end
    if frame.saveRequest and (not ok or (...) == false) then unwait("save", frame.key, source, target) end
    if desc then roll.sDesc = desc end
    rResult, rBatch, sDispatch, sActive = frame.previous, frame.batch, frame.dispatch, frame.active
    finishTarget(frame.key, actorId(target), not ok)
    dropSample(frame.key)
    release(frame.lease)
    if not ok then error((...), 0) end
    return ...
end

function resolve(previous, source, target, roll, ...)
    if not actorId(source) or type(roll) ~= "table" or not roll.sType then return previous(source, target, roll, ...) end
    local frame = beginResult(source, target or castSaveSource(roll), roll)
    local desc
    if target and (roll.sType == "castsave" or roll.sType == "spellsave")
        and type(roll.sDesc) == "string" and roll.sDesc:match("%[%w+ DC %d+%]") then
        frame.saveRequest = true
        desc = roll.sDesc
        wait("save", frame.key, source, target)
        roll.sDesc = tag(desc, frame.key)
    elseif roll.sType == "save" and (roll.nTarget ~= nil or read(roll.sSaveDesc)) then
        desc = roll.sDesc or ""
        roll.sDesc = tag(desc, frame.key)
    elseif target and PF1AutoDamage.skillCheckPath(roll) then
        desc = roll.sDesc or ""
        roll.sDesc = tag(desc, frame.key)
    end
    return closeResult(frame, desc, pcall(previous, source, target, roll, ...))
end

function withResult(previous, source, target, roll, ...)
    if rResult and (rResult.roll == roll or rResult.key == rollKey(roll)) then return previous(source, target, roll, ...) end
    return resolve(previous, source, target, roll, ...)
end

function rememberResult(source, target, roll)
    if rResult and roll.sType == rResult.roll.sType and actorId(source) == actorId(rResult.source)
        and actorId(target) == actorId(rResult.target) then
        rResult.resolved = roll
    end
end

function capture(source, text, hidden)
    if rResult and (not source or actorId(source) == actorId(rResult.source)) and type(text) == "string" then
        rResult.text = text
        rResult.hidden = rResult.hidden or hidden
    end
end

local function wrap(name, observer)
    local previous = ActionsManager[name]
    if type(previous) ~= "function" then return false end
    ActionsManager[name] = function(...) return observer(previous, ...) end
    return true
end

function install()
    for _, name in ipairs({ "actionDirect", "actionDrop", "actionRoll" }) do wrap(name, batch) end
    for _, name in ipairs({ "performAction", "performMultiAction" }) do
        wrap(name, function(previous, drag, ...)
            if drag then return previous(drag, ...) end
            return batch(previous, drag, ...)
        end)
    end
    wrap("roll", launch)
    wrap("resolveAction", resolve)
    wrap("handleResolution", function(previous, roll, ...)
        local key = rollKey(roll)
        local job = tThrows[key]
        if not job then return previous(roll, ...) end
        local function finish(ok, ...)
            finishThrow(key, job)
            if not ok then error((...), 0) end
            return ...
        end
        return finish(pcall(previous, roll, ...))
    end)
    if GameManager and GameManager.addEventFunction then GameManager.addEventFunction("onActionPostTargeting", prepare) end
    if OOBManager and OOBManager.registerOOBMsgHandler then
        OOBManager.registerOOBMsgHandler(sReceipt, function(msg)
            if not Session.IsHost and (msg.stage == "damage" or msg.stage == "save" or msg.stage == "cast") then
                endWait(receiptId(msg.stage, msg.key, msg.source, msg.target))
            end
        end)
    end
    Comm.registerSlashHandler("pf1adcontextdebug", function(_, arg)
        if arg == "on" then bDebug = true
        elseif arg == "off" then bDebug = false
        else bDebug = not bDebug end
        PF1AutoDamage.tell("Action data debug is " .. (bDebug and "on." or "off."))
    end, "Toggle local Auto Damage action data diagnostics")
    Comm.registerSlashHandler("pf1adcontextcancel", function(_, id)
        local cleaned = type(id) == "string" and id:match("^%s*([%w%-]+)%s*$")
        if cleaned and cancel(cleaned) then PF1AutoDamage.tell("Cleared action context " .. cleaned .. ".")
        else PF1AutoDamage.tell("No active context with that ID.") end
    end, "Clear the data for an abandoned action context")
end
