-- HOTFIX 1.6.2: resolve the fallback only when iteration is requested.
local ipairs = ipairs or function(list)
    return PF1AutoDamageRecords.ordered(list)
end
-- Roll & Link is a private roll type. It uses the normal dice tray and chat
-- transport but does not consume the user's modifier stack or targets.
local sRollType = "pf1adrolllink"
local sRollMarker = "%s*%[PF1AD%-R ([%w%-]+)%]"
local nRowLimit, nExtraLimit, nAttemptLimit = 100, 20, 40
local tSides = { [4] = true, [6] = true, [8] = true, [10] = true, [12] = true, [20] = true, [100] = true }
local tPending = {}
local nPending = 0
local bReady

local function parseDice(value)
    if type(value) ~= "string" or #value > 30 then return end
    local count, sides, modifier = value:lower():gsub("%s+", ""):match("^(%d*)d(%d+)(.*)$")
    if not count or (modifier ~= "" and not modifier:match("^[+-]%d+$")) then return end
    count, sides, modifier = tonumber(count) or 1, tonumber(sides), tonumber(modifier) or 0
    if count < 1 or count > 10 or not tSides[sides] or math.abs(modifier) > 1000 then return end
    local text = count .. "d" .. sides .. (modifier ~= 0 and string.format("%+d", modifier) or "")
    return { text = text, count = count, sides = sides, modifier = modifier,
        first = count + modifier, last = count * sides + modifier }
end

local function validate(value, rows)
    local dice = parseDice(value)
    if not dice then return nil, "Enter a dice expression such as 1d8 or 2d6+1." end
    if #rows == 0 or #rows > nRowLimit then return nil, "Enter between 1 and 100 result rows." end
    local sorted, hasAction = {}, false
    for index, row in ipairs(rows) do
        local first, last, link = tonumber(row.first), tonumber(row.last), row.link
        if not first or not last or first ~= math.floor(first) or last ~= math.floor(last)
            or first > last or first < dice.first or last > dice.last then
            return nil, "Row " .. index .. " needs a range within " .. dice.first .. " to " .. dice.last .. "."
        end
        if type(link) ~= "string" or link:find("[,;]") then return nil, "Choose a follow-up for row " .. index .. "." end
        local extra = 0
        if link == "draw" then
            extra = tonumber(row.extra) or 0
            if extra ~= math.floor(extra) or extra < 1 or extra > nExtraLimit then
                return nil, "Row " .. index .. " needs 1 to 20 extra rolls."
            end
        elseif link ~= "off" then
            hasAction = true
        end
        sorted[#sorted + 1] = { first = first, last = last, link = link, extra = extra }
    end
    table.sort(sorted, function(a, b) return a.first < b.first end)
    for i = 2, #sorted do
        if sorted[i].first <= sorted[i - 1].last then return nil, "Result ranges cannot overlap." end
    end
    if not hasAction then return nil, "Choose at least one linked action." end
    return { dice = dice, rows = sorted }
end

-- Encode the entire table in one field so saving it cannot leave behind
-- overwritten rows. Relative link paths are the same as ordinary links.
function encode(value, rows)
    local config, reason = validate(value, rows)
    if not config then return nil, reason end
    local parts = { config.dice.text }
    for _, row in ipairs(config.rows) do
        parts[#parts + 1] = string.format("%d,%d,%s,%d", row.first, row.last, row.link, row.extra)
    end
    local encoded = table.concat(parts, ";")
    if #encoded > 32768 then return nil, "The result table is too large." end
    return encoded
end

function decode(text)
    if type(text) ~= "string" or #text > 32768 then return end
    local value, rest = text:match("^([^;]+);(.+)$")
    if not value then return end
    local rows = {}
    for token in rest:gmatch("[^;]+") do
        if #rows >= nRowLimit then return end
        local first, last, link, extra = token:match("^(-?%d+),(-?%d+),([^,]*),(%d+)$")
        if not first then return end
        rows[#rows + 1] = { first = first, last = last, link = link, extra = extra }
    end
    return validate(value, rows)
end

local function rollNext(context)
    if context.remaining == 0 or not PF1AutoDamage.enabled() then return context.finish() end
    local targetNode = DB.findNode(context.targetKey)
    local target = targetNode and ActorManager.resolveActor(targetNode)
    if not target then return context.finish() end
    if context.attempts >= nAttemptLimit or nPending >= 512 then
        PF1AutoDamage.tell("Roll & Link reached its roll limit.")
        return context.finish()
    end

    local dice, id = context.dice, PF1AutoDamage.nextId()
    local roll = { sType = sRollType, sDesc = "[ROLL & LINK] " .. context.route.label .. " [PF1AD-R " .. id .. "]",
        aDice = {}, nMod = dice.modifier, bSecret = context.secret, bTower = context.tower }
    for i = 1, dice.count do roll.aDice[i] = "d" .. dice.sides end
    context.attempts = context.attempts + 1
    tPending[id], nPending = context, nPending + 1
    if context.lease then
        context.unsubscribe=PF1AutoDamageData.onContextClosed(context.data,function()
            if tPending[id] then tPending[id],nPending=nil,nPending-1 end
        end)
    end
    local ok, err = pcall(PF1AutoDamageData.dispatch, context.data, ActionsManager.actionDirect,
        context.source, sRollType, { roll }, { { target } })
    if not ok or err==false then
        if tPending[id] then tPending[id], nPending = nil, nPending - 1 end
        PF1AutoDamage.tell("The Roll & Link dice could not be started.")
        if Debug and Debug.console then Debug.console("Auto Damage", err) end
        context.finish()
    end
end

local function onResult(source, target, roll)
    local id = type(roll.sDesc) == "string" and roll.sDesc:match(sRollMarker)
    local context = id and tPending[id]
    if not context then return end
    local records = PF1AutoDamageRecords
    if records.sourceKey(source) ~= context.sourceKey
        or (target and records.actorKey(target) ~= context.targetKey) then return end
    tPending[id], nPending = nil, nPending - 1
    if context.unsubscribe then context.unsubscribe() end
    if not PF1AutoDamage.enabled() then return context.finish() end
    local targetNode = DB.findNode(context.targetKey)
    target = targetNode and ActorManager.resolveActor(targetNode)
    if not target then return context.finish() end

    local total = ActionsManager.total(roll)
    if type(total) ~= "number" then return context.finish() end
    local outcome, selected = "No action", nil
    local row
    for _, entry in ipairs(context.rows) do
        if total >= entry.first and total <= entry.last then row = entry; break end
    end
    if row and row.link == "draw" then
        -- Extra draws are independent. An expansion result during an extra
        -- draw retries just that draw and does not start a second expansion.
        if context.expanded then
            outcome = "Reroll"
        else
            context.expanded, context.remaining = true, row.extra
            outcome = "Roll " .. row.extra .. " more"
        end
    else
        context.remaining = context.remaining - 1
        if row and row.link ~= "off" then
            selected = records.rollResult(context.route, row.link)
            outcome = selected and selected.label or "Linked action unavailable"
        end
    end

    local message = ActionsManager.createActionMessage(source, roll)
    message.text = "[ROLL & LINK] " .. context.route.label .. " → " .. ActorManager.getDisplayName(target)
        .. " [" .. total .. ": " .. outcome .. "]"
    ActionsManager.outputResult(context.secret or context.tower or message.secret, source, target, message,
        { font = "systemfont", text = "[ROLL & LINK] Follow-up roll" })
    PF1AutoDamageData.publish(source, target, roll, outcome, nil, context.data)
    PF1AutoDamage.defer(function()
        if context.lease and not PF1AutoDamageData.isActive(context.data) then return end
        if selected then
            context.dispatch(target, selected)
            if context.lease then
                return PF1AutoDamageData.afterChildren(context.lease,function() rollNext(context) end)
            end
        end
        rollNext(context)
    end)
end

function start(source, target, route, secret, tower, dispatch, finish, data, lease)
    if not bReady then
        PF1AutoDamage.tell("Roll & Link is unavailable in this ruleset.")
        return finish()
    end
    local records = PF1AutoDamageRecords
    rollNext({ source = source, targetKey = records.actorKey(target), sourceKey = records.sourceKey(source),
        route = route, dice = route.config.dice, rows = route.config.rows, secret = secret, tower = tower,
        dispatch = dispatch, finish = finish, lease=lease, data = data, remaining = 1, attempts = 0 })
end

function onTabletopInit()
    if bReady or not ActionsManager or type(ActionsManager.registerResultHandler) ~= "function" then return end
    if GameManager and type(GameManager.addAction) == "function" then
        GameManager.addAction(sRollType, { bUseModStack = false })
    elseif GameSystem and type(GameSystem.actions) == "table" then
        GameSystem.actions[sRollType] = { bUseModStack = false }
    else
        return
    end
    ActionsManager.registerResultHandler(sRollType, onResult)
    bReady = true
end
