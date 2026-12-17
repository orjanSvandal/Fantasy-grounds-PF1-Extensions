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

local function health(actor)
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
    rApplication = frame
    return frame
end

local function queueFollowUp(frame, record)
    if not frame.route then return end
    local actual = Data.value(record, "DAMAGEAPPLIED", frame.target)
    if not actual or actual <= 0 then
        sLastDamage = "No damage was applied for this After Damage link."
        return
    end
    local route = frame.route
    if route.percent > 0 then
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
        if tApplied[key] then return end
        tApplied[key] = true
        tAppliedOrder[#tAppliedOrder + 1] = key
        if #tAppliedOrder > 512 then tApplied[table.remove(tAppliedOrder, 1)] = nil end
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

local function publishApplication(frame, actual, after)
    local roll = frame.roll
    if not roll.sType then roll.sType = "damage" end
    if frame.secret then roll.bSecret = true end
    local record = Data.publish(frame.source, frame.target, roll, nil, {
        DAMAGEAPPLIED = actual, HPBEFORE = hp(frame.before), HPAFTER = hp(after),
    }, frame.context, frame.key)
    queueFollowUp(frame, record)
end

function finish(frame, applied)
    if not frame then return end
    rApplication = frame.parent
    local after = applied and health(frame.target)
    local dw, dt, dn = healthChange(frame.before, after)
    local actual = frame.eventDamage
    if dw then
        -- Exclude synchronous secondary damage or healing on the same target.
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
        if measured > 0 or not frame.route or frame.route.percent > 0 then actual = measured end
    end
    if applied and frame.target then publishApplication(frame, actual, after) end
    if frame.key and not frame.eventObserved then
        takeNotice(frame.source, PF1AutoDamageRecords.actorKey(frame.target), frame.roll, frame.path, frame.id, frame.key)
    end
    Data.acknowledge("damage", frame.key, frame.source, frame.target)
    Data.release(frame.lease)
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
    local active = frame and PF1AutoDamageRecords.actorKey(frame.target) == targetKey
        and PF1AutoDamageRecords.sourceKey(frame.source) == PF1AutoDamageRecords.sourceKey(source)
        and (not id or id == frame.id) and (not path or path == frame.path)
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
    publishApplication({ route = route, source = source, target = target, chain = trail, id = rollId,
        context = context, key = key, roll = roll, before = before,
        secret = roll.bSecret or roll.bTower or (notice and notice.secret) }, actual, after)
    Data.acknowledge("damage", key, source, target)
    Data.release(lease)
end

function status()
    return sLastDamage
end
