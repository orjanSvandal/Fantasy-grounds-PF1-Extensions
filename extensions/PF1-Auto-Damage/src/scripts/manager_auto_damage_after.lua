-- Runs on the host around the actual damage application, after resistance,
-- damage reduction, and other ruleset adjustments have been resolved.
local sPost = "%s*%[PF1AD%-P ([%w%.%-%_]+) ([%w%-]+)%]"
local sChain = "%s*%[PF1AD%-C ([%w%.%-%_:,]+)%]"
local rApplication
local tApplied, tAppliedOrder = {}, {}
local tNotices = {}
local nNoticeSlot = 0
local sLastDamage
local Data
local takeNotice

function read(desc)
    if type(desc) == "string" then return desc:match(sPost) end
end

function chain(desc)
    return type(desc) == "string" and desc:match(sChain) or ""
end

function withChain(desc, path)
    desc = (desc or ""):gsub(sChain, "")
    return path and path ~= "" and (desc .. " [PF1AD-C " .. path .. "]") or desc
end

function stamp(roll, path, id, chain)
    roll.sDesc = withChain((roll.sDesc or ""):gsub(sPost, ""), chain)
    if path then roll.sDesc = roll.sDesc .. " [PF1AD-P " .. path .. " " .. (id or "0") .. "]" end
    roll.sPF1ADDamagePath, roll.sPF1ADDamageId, roll.sPF1ADChain = path, id, chain
end

function origin(roll)
    local path, id = read(roll.sDesc)
    if not path then path, id = read(roll.sDamage) end
    local trail = chain(roll.sDesc)
    if trail == "" then trail = chain(roll.sDamage) end
    return path or roll.sPF1ADDamagePath, id or roll.sPF1ADDamageId,
        trail ~= "" and trail or (roll.sPF1ADChain or "")
end

function carryToDamageText(text, roll)
    local path, id, trail = origin(roll)
    if not path then return text end
    return withChain(text:gsub(sPost, "") .. " [PF1AD-P " .. path .. " " .. (id or "0") .. "]", trail)
end

function clean(desc)
    return ((desc or ""):gsub(sPost, ""):gsub(sChain, ""))
end

function health(actor)
    local ct = actor and ActorManager.getCTNode(actor)
    if not ct then return end
    local maxHP = DB.getValue(ct, "hp", 0)
    local wounds, temp, nonlethal = DB.getValue(ct, "wounds", 0), DB.getValue(ct, "hptemp", 0), DB.getValue(ct, "nonlethal", 0)
    if ActorManager.isPC(actor) then
        local node = ActorManager.getCreatureNode(actor)
        if not node then return end
        local sheetHP = DB.getValue(node, "hp.total", 0)
        if sheetHP > 0 then
            -- Read the sheet the damage manager has just updated, even if
            -- its Combat Tracker cross-link still holds the previous value.
            maxHP, wounds = sheetHP, DB.getValue(node, "hp.wounds", 0)
            temp, nonlethal = DB.getValue(node, "hp.temporary", 0), DB.getValue(node, "hp.nonlethal", 0)
        end
    end
    if maxHP <= 0 then return end
    return { max = maxHP, wounds = wounds, temp = temp, nonlethal = nonlethal }
end

local function hp(snapshot)
    if snapshot then return snapshot.max - math.max(snapshot.wounds, 0) + math.max(snapshot.temp, 0) end
end

local function resolvedRoute(source, desc, roll, notice)
    if not PF1AutoDamage.enabled() then return end
    local path, id, trail
    if roll then
        if roll.sType and roll.sType ~= "damage" and roll.sType ~= "spdamage" then return end
        path, id, trail = origin(roll)
        if not path and notice then path, id, trail = notice.path, notice.id, notice.trail end
        path = path or PF1AutoDamageRecords.damageRecordForRoll(source, roll)
    else
        path, id = read(desc)
        trail = chain(desc)
    end
    local route = path and PF1AutoDamageRecords.afterDamageRoute(source, path)
    trail = route and PF1AutoDamageRecords.addToChain(trail, "damage", path, true)
    if trail then return route, path, id, trail end
end

stateRoutes = true
function begin(source, target, desc, secret, roll, kind, total)
    if not Session.IsHost then return end
    Data = PF1AutoDamageData
    local route, path, id, trail = resolvedRoute(source, desc, roll)
    local parent = rApplication
    local key = Data.rollKey(roll) or Data.read(desc)
    local context, lease = Data.acquire(Data.contextOf(key), "damage application")
    local before = health(target)
    local frame = { source = source, target = target, before = before, route = route, path = path, chain = trail,
        parent = parent, nestedWounds = 0, nestedTemp = 0, nestedNL = 0, secret = secret, id = id,
        context = context, lease = lease, key = key,
        roll = roll or { sDesc = desc, sType = kind == "spdamage" and kind or "damage", nTotal = total, bSecret = secret } }
    local api = PF1TR and PF1TR.api
    if route and (not route.conditional or route.percent>0) and roll and (roll.sSubtargetPath or "") == "" and PF1AutoDamage.supportsState()
        and api and api.afterDamageRule and before and PF1AutoDamageRecords.actorKey(source) ~= "" then
        local ok, rule = pcall(api.afterDamageRule, path, route.percent)
        if ok then frame.rule = rule else PF1AutoDamage.tell("After Damage migration: " .. tostring(rule)) end
    end
    return frame
end

function enter(frame)
    if frame then
        frame.parent = rApplication
        rApplication = frame
    end
end

local function claimOnce(key)
    if tApplied[key] then return false end
    tApplied[key] = true
    tAppliedOrder[#tAppliedOrder + 1] = key
    if #tAppliedOrder > 2048 then tApplied[table.remove(tAppliedOrder, 1)] = nil end
    return true
end

-- Distinct linked applications have distinct tickets. Do not collapse
-- manual rolls, separate targets or consecutive attacks with equal totals.
function claim(source, target, roll, kind, id)
    local key = PF1AutoDamageData.rollKey(roll)
    if kind ~= "D" and kind ~= "S" then
        local external=PF1AutoDamageConditional and PF1AutoDamageConditional.snapshot("damage",key,target)
        if not external then return true end
        if external.sourceId~=PF1AutoDamageRecords.actorKey(source) then return false end
        return claimOnce("conditional "..key.." "..PF1AutoDamageRecords.actorKey(target))
    end
    if not key or not id then return true end
    if PF1AutoDamageData.expiredLocal(key) then return false end
    return claimOnce("apply " .. id .. " " .. key .. " " .. PF1AutoDamageRecords.sourceKey(source)
        .. " " .. PF1AutoDamageRecords.actorKey(target))
end

local function queueFollowUp(frame, record)
    local receipt=frame.receipt or {}
    receipt.damage=true
    local ticket=frame.ticket
    if frame.evidence and not receipt.injury and (not ticket or not ticket.row or ticket.row.weapon and not ticket.row.extra) then
        receipt.injury=frame.evidence
    end
    if not frame.route or (frame.route.kind=="links" and not frame.route.active) then return end
    local actual = Data.value(record, "DAMAGEAPPLIED", frame.target)
    if frame.route.kind~="links" and (not actual or actual <= 0) then
        sLastDamage = "No damage was applied for this After Damage link."
        return
    end
    local route = frame.route
    if route.kind=="links" then
        -- A rider never borrows an earlier application's wound proof.
        receipt.seen=receipt.seen or {}
        route.receipt={hit=receipt.hit,damage=true,injury=frame.evidence,seen=receipt.seen}
        route.actual=actual
        route.hp=Data.value(record,"HPBEFORE",frame.target)
        route.rule=frame.rule
        route.approved=frame.commit and frame.commit.approvedRoute==frame.rule
    elseif frame.rule then
        if not frame.commit or frame.commit.approvedRoute ~= frame.rule then return end
    elseif route.percent > 0 then
        -- Unconverted standalone and private native routes have no State event.
        local preHit = Data.value(record, "HPBEFORE", frame.target)
        if not preHit then
            sLastDamage = "The After Damage threshold needs a pre-hit HP reading for this roll."
            return
        end
        if preHit <= 0 or actual * 100 < preHit * route.percent then
            sLastDamage = "The applied damage did not meet the configured threshold."
            return
        end
    end
    if frame.id and frame.id ~= "0" then
        local key = frame.id .. " " .. PF1AutoDamageRecords.actorKey(frame.target)
        if not claimOnce(key) then return end
    end
    local lease = Data.retain(frame.context)
    PF1AutoDamage.defer(function()
        if Data.isActive(frame.context) then
            sLastDamage = "After Damage ran " .. route.label .. "."
            local ok, err = pcall(PF1AutoDamage.launchLinked, frame.source, frame.target, route, frame.chain,
                frame.secret, nil, nil, frame.context)
            Data.release(lease)
            if not ok then error(err, 0) end
        end
    end)
end

local function healthChange(before, after)
    if not before or not after then return end
    return after.wounds - before.wounds, before.temp - after.temp, after.nonlethal - before.nonlethal
end

-- State v1 is optional. Only open a proposal at the public apply boundary.
-- Nothing from the native modifier, effect or HP pipeline has run here.
local function endpoint(actor, values)
    if not values then return end
    values.hp = values.max - values.wounds
    if ActorHealthManager and ActorHealthManager.getHealthStatus then
        values.status = ActorHealthManager.getHealthStatus(actor)
    end
    return values
end

local function proposal(frame)
    local roll, before = frame.roll, endpoint(frame.target, frame.before)
    local amount = frame.total
    if not before or not amount then return end
    local kind = roll.sType
    local native = ActionHealthD20
    if native and native.applyGetType then
        local copy, data = { sDesc = roll.sDesc, nTotal = amount }, {}
        native.applyGetType(copy, data)
        kind, amount = data.sType, copy.nTotal
    end
    local temp, wounds, nl = before.temp, before.wounds, before.nonlethal
    if kind == "damage" or kind == "spdamage" then
        -- The incoming components precede targeted bonuses, resistance, DR
        -- and nonlethal overflow. Never run the native resolver as a preview.
        local nonlethal = 0
        if native and native.applyDecodeDamage and (roll.sDesc or ""):lower():find("nonlethal", 1, true) then
            local decoded = { nValue = amount }
            native.applyDecodeDamage({ sDesc = roll.sDesc }, decoded)
            for name, value in pairs(decoded.tDamageTypes) do
                if name:lower():find("%f[%a]nonlethal%f[%A]") then nonlethal = nonlethal + value end
            end
        end
        local lethal = amount - nonlethal
        wounds = wounds + math.max(0, lethal - temp)
        temp = math.max(0, temp - lethal)
        nl = nl + nonlethal
    elseif kind == "temphp" then
        temp = math.max(temp, amount)
    elseif kind == "heal" or kind == "fheal" then
        wounds, nl = math.max(0, wounds - amount), math.max(0, nl - amount)
    else
        return
    end
    return { category = "health", phase = "before", target = frame.targetId, before = before,
        mechanism = kind, proposed = { max = before.max, hp = before.max - wounds,
            temp = temp, nonlethal = nl, wounds = wounds } }
end

local function describe(frame, change)
    local roll = frame.roll
    local cause = frame.cause
    local context = change.context or {}
    change.context = context
    context.autoDamage = frame.context
    context.damageRoll = frame.key
    context.damagePath = frame.damagePath
    context.reportedSource = frame.sourceId
    if cause then
        for k, v in pairs(cause) do context[k] = v end
        change.attack, change.parentAction = cause.attackType, cause.sequence
        if cause.attackType then
            context.MELEE, context.RANGED = cause.attackType == "melee", cause.attackType == "ranged"
        end
    end
    if frame.sourceId ~= frame.targetId or frame.verified or (cause and cause.weaponKey) then change.source = frame.sourceId end
    change.producer = "pf1ad"
    change.key = change.category == "health" and frame.application or change.key
    change.action = (cause and cause.action) or roll.sTRAction or frame.key or frame.context
    change.total, change.modifier = frame.total, frame.modifier
    change.dice = frame.dice or change.dice
    change.secret = true
    local parent, opportunity = Data.reaction(frame.context)
    if opportunity and cause and cause.attackRoll then context.opportunity = true end
    if parent and frame.api.context and frame.api.context(parent) then change.parent = parent end
    if frame.parent and frame.parent.commit then
        change.parentAction = change.parentAction or frame.parent.commit.action
        change.parent = change.parent or frame.parent.commit.parent
    end
    return change
end

-- Called synchronously by TRM's existing setter/CT observer. Taking the
-- envelope transfers publication, never a second snapshot of the same write.
function applying(roll)
    return rApplication and rApplication.state and rApplication.roll == roll
end

function captureState(change, roll, data)
    local frame = rApplication
    if not frame or not frame.state or change.target ~= frame.targetId then return false end
    if roll then
        if roll ~= frame.roll or frame.commit then return false end
        frame.commit = change
        if frame.rule then
            change.context.afterRule, change.context.afterPath = frame.rule, frame.path
        end
        local context = change.context
        if data.sType == "damage" then
            -- Native adjusted is already net of temporary HP at this point.
            -- Components retain their independent post-mitigation amounts.
            local total, parts = nil, {}
            for name, entry in pairs(roll.tResults or {}) do
                if type(entry) == "table" and type(entry.nTotal) == "number" then
                    parts[name] = { total = entry.nTotal, base = entry.nBase,
                        resisted = entry.nResist, vulnerable = entry.nVulnerable }
                    total = (total or 0) + entry.nTotal
                end
            end
            context.components, context.RESOLVED = parts, total
            context.ROLLED = frame.total
        end
    elseif Data.getActiveContext() ~= frame.context or (change.category ~= "effect" and change.category ~= "condition") then
        return false
    end
    frame.changes[#frame.changes + 1] = describe(frame, change)
    return true
end

local function publish(frame, change, nextStep)
    local called = false
    local function done(status, _, approved)
        if called then return end
        if approved then change.approvedRoute = approved end
        called = true
        Data.bindReaction(frame.lease, nil)
        nextStep(status)
    end
    local ok, id, why = pcall(frame.state.publish, change, done)
    if ok and id and not called then Data.bindReaction(frame.lease, id) end
    if not ok or not id then
        PF1AutoDamage.tell("State publication failed: " .. tostring(why or id))
        done("cancel")
    end
end

function interested()
    local api = PF1TR and PF1TR.version == 1 and PF1TR.api
    local state = api and api.state
    if not state or state.version ~= 1 or type(state.interested) ~= "function"
        or type(state.publish) ~= "function" or type(state.suppressed) ~= "function" then return end
    local before = state.interested("health", "before")
    if not before and not state.interested("health", "after") and not state.interested("effect", "after")
        and not state.interested("condition", "after") then return end
    return api, before
end

local function prepare(frame, ticket, api, before)
    local state, roll = api.state, frame.roll
    local id = PF1AutoDamageRecords.actorKey(frame.target)
    if id == "" or state.suppressed(id, "health") then return end
    frame.api, frame.state, frame.changes = api, state, {}
    frame.application = PF1AutoDamage.nextId()
    frame.sourceId, frame.targetId = Data.actorId(frame.source), id
    frame.total, frame.modifier, frame.dice = tonumber(roll.nTotal), tonumber(roll.nMod), Data.diceResults(roll.aDice)
    if ticket and frame.key and ticket.context == frame.context and ticket.damageKey == frame.key then
        frame.cause, frame.verified = ticket.cause, true
        frame.damagePath = ticket.route.path
    end
    local path, component, range = Data.damageOrigin(frame.key, frame.sourceId)
    frame.damagePath = frame.damagePath or path
    if not ticket and (path or component) and Data.contextOf(frame.key) == frame.context then
        local cause, mode = PF1AutoDamageRecords.directWeapon(frame.source, roll, path, component, range)
        if cause then
            frame.cause = cause
            if mode and Data.rememberAttack(frame.context, frame.source, frame.key, path, component, mode) then
                cause.weaponKey = frame.key
            end
        end
    end
    if before then return proposal(frame) end
end

-- No mutable native frame spans a prompt. Re-enter with the original roll
-- and fresh health, including any temporary HP or healing from a reaction.
function perform(frame, ticket, apply, complete, api, before)
    local ok, proposed = pcall(prepare, frame, ticket, api, before)
    if not ok then
        PF1AutoDamage.tell("State preparation failed: " .. tostring(proposed))
        return PF1AutoDamageAfter.finish(frame, false, complete)
    end
    -- A native post-apply conversion may call apply recursively. Keep the
    -- outer swing alive even if the child itself pauses before its setter.
    local outer = frame.parent and Data.retain(frame.parent.context)
    local started, finished, result, notify
    local function finish(applied, cancelled)
        if finished then return end
        finished = true
        if applied and notify then pcall(notify) end
        Data.release(outer)
        complete(applied, cancelled)
    end
    local function run(status)
        if started then return end
        started = true
        local active = Data.isActive(frame.context)
        local valid = active and (not proposed or (DB.findNode(frame.targetId)
            and (not frame.sourceId or DB.findNode(frame.sourceId))))
        if status == "cancel" or not valid then
            return PF1AutoDamageAfter.finish(frame, false, function() finish(false, active) end)
        end
        if proposed then frame.before = health(frame.target) end
        enter(frame)
        local success, value = pcall(apply)
        rApplication = frame.parent
        result = value
        PF1AutoDamageAfter.finish(frame, success, finish)
        if not success then error(value, 0) end
    end
    if proposed then
        publish(frame, describe(frame, proposed), function(status)
            local success, why = pcall(run, status)
            if not success then
                PF1AutoDamage.tell("Health application failed: " .. tostring(why))
                if not finished and not frame.applied and not frame.commit then
                    PF1AutoDamageAfter.finish(frame, false, finish)
                end
            end
        end)
        return { pf1adOnApplied = function(fn)
            if finished then
                if frame.applied then fn() end
            else notify = fn end
        end }
    end
    run("continue")
    return result
end

function conditionalApply(frame,ticket,apply,done)
    local applied,notify
    local function finish(ok,cancelled)
        applied=ok
        if ok and notify then pcall(notify) end
        done(ok,cancelled)
    end
    PF1AutoDamageConditional.damage(frame,"apply",function()
        if not DB.findNode(frame.external.sourceId) or not DB.findNode(PF1AutoDamageRecords.actorKey(frame.target)) then
            return PF1AutoDamageAfter.finish(frame,false,finish)
        end
        frame.before=health(frame.target)
        local api,before=interested()
        if api then return perform(frame,ticket,apply,finish,api,before) end
        enter(frame)
        local ok,why=pcall(apply)
        PF1AutoDamageAfter.finish(frame,ok,finish)
        if not ok then error(why,0) end
    end)
    return {pf1adOnApplied=function(fn)
        if applied then fn() else notify=fn end
    end}
end

local function committed(frame, actual, after)
    local c = frame.commit
    local values = c and c.context or {}
    if c then
        local before = c.before
        after = c.after
        local dw, dt, dn = healthChange(before, after)
        if c.mechanism == "damage" then
            values.HPREDUCTION = math.max(0, dw)
            values.TEMPABSORBED = math.max(0, dt)
            values.NONLETHALAPPLIED = math.max(0, dn)
            actual = values.HPREDUCTION + values.TEMPABSORBED + values.NONLETHALAPPLIED
        else
            actual = 0
            values.HEALING = math.max(0, -dw)
        end
        values.HPBEFORE = hp(before)
    else
        values.HPBEFORE = hp(frame.before)
    end
    values.HPAFTER, values.DAMAGEAPPLIED = hp(after), actual
    return values
end

local function publishApplication(frame, actual, after)
    local roll = frame.roll
    if not roll.sType then roll.sType = "damage" end
    if frame.secret then roll.bSecret = true end
    frame.values,frame.settled=committed(frame,actual,after),after
    return Data.publish(frame.source, frame.target, roll, nil, frame.values, frame.context, frame.key)
end

function finish(frame, applied, complete)
    if not frame then return end
    if rApplication == frame then rApplication = frame.parent end
    frame.applied = applied
    local record, closed
    local function close(success)
        if closed then return end
        if success and frame.external and not frame.sent and frame.chain and Data.isActive(frame.context) then
            frame.sent=true
            return PF1AutoDamageConditional.damage(frame,"final",function() close(success) end)
        end
        closed = true
        for i = 1, #(frame.children or {}) do frame.children[i](success) end
        if success and record and Data.isActive(frame.context) then
            local ok, why = pcall(queueFollowUp, frame, record)
            if not ok then success = false; PF1AutoDamage.tell(tostring(why)) end
        end
        if frame.key and not frame.eventObserved then
            pcall(takeNotice, frame.source, frame.targetId or PF1AutoDamageRecords.actorKey(frame.target), frame.roll, frame.path, frame.id, frame.key)
        end
        pcall(Data.acknowledge, "damage", frame.key, frame.source, frame.target, frame.sourceId, frame.targetId)
        Data.release(frame.lease)
        if complete then complete(success) end
    end
    local function advance(index)
        local change = frame.changes and frame.changes[index]
        if not change or not Data.isActive(frame.context) then return close(applied) end
        publish(frame, change, function(status)
            if status == "cancel" then return close(false) end
            advance(index + 1)
        end)
    end
    local ok, why = pcall(function()
        if (applied or frame.commit) and frame.target then
            local after = frame.commit and frame.commit.after or health(frame.target)
            local dw, dt, dn = healthChange(frame.before, after)
            local actual = frame.eventDamage
            if dw and not frame.commit then
                local parent = frame.parent
                while parent and PF1AutoDamageRecords.actorKey(parent.target) ~= PF1AutoDamageRecords.actorKey(frame.target) do
                    parent = parent.parent
                end
                if parent then
                    parent.nestedWounds = parent.nestedWounds + dw
                    parent.nestedTemp = parent.nestedTemp + dt
                    parent.nestedNL = parent.nestedNL + dn
                end
                local measured = math.max(0, dw - frame.nestedWounds) + math.max(0, dt - frame.nestedTemp)
                    + math.max(0, dn - frame.nestedNL)
                if frame.external or measured > 0 or not frame.route or frame.route.percent > 0 then actual = measured end
            end
            record = publishApplication(frame, actual, after)
        end
        -- Keep synchronous child writes in setter order. The outermost
        -- native call drains the existing envelopes after its stack unwinds.
        local parent = frame.parent
        if parent and parent.changes and frame.changes and applied then
            for i = 1, #frame.changes do parent.changes[#parent.changes + 1] = frame.changes[i] end
            parent.children = parent.children or {}
            parent.children[#parent.children + 1] = close
        else
            advance(1)
        end
    end)
    if not ok then close(false); error(why, 0) end
end

-- The shared d20 notifier can dispatch a private host application which
-- never calls the public health wrapper. Retain its source action and pre-hit
-- HP in a bounded ring. Even notifications with no link participate in matching
-- so an unmarked event cannot accidentally borrow a concurrent roll's link.
function rememberNotice(source, target, roll)
    if not Session.IsHost or not source or not target then return end
    local sourceKey, targetKey = PF1AutoDamageRecords.sourceKey(source), PF1AutoDamageRecords.actorKey(target)
    if sourceKey == "" or targetKey == "" then return end
    local path, id, trail = origin(roll)
    nNoticeSlot = nNoticeSlot % 256 + 1
    tNotices[nNoticeSlot] = { source = sourceKey, target = targetKey, path = path, id = id, trail = trail,
        key = PF1AutoDamageData.rollKey(roll),
        label = PF1AutoDamageRecords.damageLabel(roll), rolled = tonumber(roll.nTotal),
        before = health(target), secret = roll.bSecret or roll.bTower }
end

takeNotice = function(source, targetKey, roll, path, id, dataKey)
    local sourceKey = PF1AutoDamageRecords.sourceKey(source)
    local label, rolled = PF1AutoDamageRecords.damageLabel(roll), tonumber(roll.nTotal)
    local key = dataKey or Data.rollKey(roll)
    local exact = id and id ~= "0"
    local matched, ambiguous
    for index, notice in pairs(tNotices) do
        if notice.source == sourceKey and notice.target == targetKey and (not path or path == notice.path) then
            if (key and key == notice.key) or (exact and id == notice.id) then
                tNotices[index] = nil
                return notice
            end
            if not exact and label ~= "" and label == notice.label and (not rolled or not notice.rolled or rolled == notice.rolled) then
                if matched then ambiguous = true end
                matched = index
            end
        end
    end
    if not matched or ambiguous then return end
    local notice = tNotices[matched]
    tNotices[matched] = nil
    return notice
end

local function reportedDamage(roll)
    local total, hasBreakdown = 0, false
    if type(roll.tResults) == "table" then
        for _, entry in pairs(roll.tResults) do
            local amount = type(entry) == "table" and tonumber(entry.nTotal)
            if amount then total, hasBreakdown = total + amount, true end
        end
    end
    if hasBreakdown then return total end
    return tonumber(roll.nTotal)
end

function damageResolved(source, target, roll)
    if not Session.IsHost or not source or not target or type(roll) ~= "table" then return end
    Data = PF1AutoDamageData
    local targetKey = PF1AutoDamageRecords.actorKey(target)
    if targetKey == "" then return end
    local seen = roll.pf1adAfterTargets or {}
    if seen[targetKey] then return end
    seen[targetKey], roll.pf1adAfterTargets = true, seen

    local frame = rApplication
    local path, id = origin(roll)
    local active = frame and (frame.roll == roll or (frame.key and frame.key == Data.rollKey(roll))
        or not frame.key) and PF1AutoDamageRecords.actorKey(frame.target) == targetKey
        and PF1AutoDamageRecords.sourceKey(frame.source) == PF1AutoDamageRecords.sourceKey(source)
        and (frame.roll == roll or ((not id or id == frame.id) and (not path or path == frame.path)))
    local noticePath = path or (active and frame.path) or PF1AutoDamageRecords.damageRecordForRoll(source, roll)
    local notice = takeNotice(source, targetKey, roll, noticePath, id or (active and frame.id))
    if active then
        frame.eventObserved = true
        frame.eventDamage = reportedDamage(roll)
        return
    end

    local route, _, rollId, trail = resolvedRoute(source, nil, roll, notice)
    local actual = reportedDamage(roll)
    local after = health(target)
    local before = notice and notice.before
    if before then
        local dw, dt, dn = healthChange(before, after)
        if not dw or math.max(0, dw) + math.max(0, dt) + math.max(0, dn) ~= actual then before = nil end
    end
    local key = Data.rollKey(roll) or (notice and notice.key)
    local context, lease = Data.acquire(Data.contextOf(key), "damage resolved")
    local eventFrame = { route = route, source = source, target = target, chain = trail, id = rollId,
        context = context, key = key, roll = roll, before = before,
        secret = roll.bSecret or roll.bTower or (notice and notice.secret) }
    queueFollowUp(eventFrame, publishApplication(eventFrame, actual, after))
    Data.acknowledge("damage", key, source, target)
    Data.release(lease)
end

function status()
    return sLastDamage
end

-- Read back the actual wound delta of the current application. A nested
-- application, missing health or changed target makes the evidence ambiguous.
function confirmsInjury(roll,target,amount)
    local frame=rApplication
    if not frame or frame.roll~=roll or frame.target~=target or not frame.before
        or frame.nestedWounds~=0 or frame.nestedNL~=0 then return false end
    local after=health(target)
    return after and after.wounds-frame.before.wounds==amount
        and after.nonlethal==frame.before.nonlethal
end
