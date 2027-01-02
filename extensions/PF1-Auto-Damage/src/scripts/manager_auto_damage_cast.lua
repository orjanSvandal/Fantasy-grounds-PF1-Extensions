-- HOTFIX 1.6.2: resolve the fallback only when iteration is requested.
local ipairs = ipairs or function(list)
    return PF1AutoDamageRecords.ordered(list)
end
-- Keep native Cast, attack, spell resistance, and save results associated
-- with the same caster, target and action. The host joins these results even
-- when Fantasy Grounds dispatches a player's save on another client.
local sOrigin = "%s*%[PF1AD%-O ([%w%.%-%_]+)%]"
local sGate = "%s*%[PF1AD%-G%s+([%w%-]+)%s+([%w%.%-%_]+)%s*([ars]*)%s*(@?[%w%-]*)%s*%]"
local sMessage = "pf1ad_linked_cast_phase"
local tGates, tOrder = {}, {}
local tSaveResults = {
    failure = "passed", critfailure = "passed", half_failure = "passed",
    success = "save-success", critsuccess = "save-success", half_success = "save-success", none = "save-success",
}
local rFrame
local bReady
local Data

function read(desc)
    if type(desc) ~= "string" then return end
    local id, path, steps, context = desc:match(sGate)
    if id then return { id = id, path = path, steps = steps, chain = PF1AutoDamageAfter.chain(desc),
        context = context ~= "" and context:sub(2) or nil } end
end

function clean(desc)
    return ((desc or ""):gsub(sOrigin, ""):gsub(sGate, ""))
end

function origin(roll)
    return roll.sPF1ADCastPath or (type(roll.sDesc) == "string" and roll.sDesc:match(sOrigin))
end

function stampOrigin(roll, path)
    if not origin(roll) then roll.sDesc = (roll.sDesc or "") .. " [PF1AD-O " .. path .. "]" end
    roll.sPF1ADCastPath = path
end

local function stamp(roll, gate)
    roll.sDesc = PF1AutoDamageAfter.withChain(clean(roll.sDesc), gate.chain)
        .. string.format(" [PF1AD-G %s %s %s%s]", gate.id, gate.path, gate.steps,
            gate.context and (" @" .. gate.context) or "")
end

function bindContext(roll, context)
    local gate = read(roll.sDesc)
    if gate then
        gate.context = context
        stamp(roll, gate)
    end
end

local function wrapHandler(kind, observer)
    local previous = ActionsManager.getResultHandler(kind)
    if type(previous) ~= "function" then return end
    ActionsManager.registerResultHandler(kind, function(...) return observer(previous, ...) end)
end

local function ctActor(path)
    if type(path) == "string" and path:match("^combattracker%.list%.[%w_%-]+$") then
        local node = DB.findNode(path)
        if node then return ActorManager.resolveActor(node) end
    end
end

-- A caller owns only the outer lease. Gate receipts and native child
-- damage retain their original leases through asynchronous resolution.
local tracked={}
function executeTracked(path,targets,dispatch,done)
    if not bReady or not Session.IsHost or not PF1AutoDamage.enabled() or not targets[1] then return nil,"Cast unavailable" end
    local id,lease=Data.acquire(nil,"Tracked cast")
    local remaining={}
    for _,ct in ipairs(targets) do remaining[ct]=true end
    tracked[id]={path=path,remaining=remaining}
    Data.onContextClosed(id,function(_,problem)
        tracked[id]=nil
        done(id,problem or (next(remaining) and "Missing native cast receipt" or nil))
    end)
    local ok,result=pcall(Data.dispatch,id,dispatch,id)
    if not ok or not result then
        tracked[id]=nil
        Data.cancel(id)
        return nil,ok and "Cast rejected" or tostring(result)
    end
    Data.release(lease)
    return id
end

local function finishGate(gate, source, target, key)
    local watch=tracked[gate.context]
    if watch and watch.path==gate.path then watch.remaining[PF1AutoDamageRecords.actorKey(target)]=nil end
    gate.done = true
    tOrder[#tOrder + 1] = gate.key
    if #tOrder > 512 then tGates[table.remove(tOrder, 1)] = nil end
    Data.acknowledge("cast", key, source, target)
    Data.release(gate.lease)
    gate.lease, gate.cause = nil, nil
end

local function receive(msg, cause, remote)
    if not Session.IsHost or not PF1AutoDamage.enabled() then return end
    if type(msg.id) ~= "string" or #msg.id > 64 or not msg.id:match("^[%w%-]+$")
        or type(msg.steps) ~= "string" or not msg.steps:match("^a?r?s?$")
        or type(msg.path) ~= "string" or not msg.path:match("^[%w%.%-%_]+$") then return end
    local source, target = ctActor(msg.source), ctActor(msg.target)
    -- Never accept a peer's replacement verdict for a host-owned cast.
    if remote and PF1AutoDamageConditional and PF1AutoDamageConditional.snapshot("cast",msg.id,target) then return end
    if not source or not target then return end
    local route = PF1AutoDamageRecords.characterRoute(source, msg.path)
    if not route then return end
    local phase = msg.phase
    if phase ~= "cast" and (type(phase) ~= "string" or #phase ~= 1 or not msg.steps:find(phase, 1, true)) then return end
    local keyData = type(msg.context) == "string" and (msg.context .. "/" .. msg.id)
    local context = Data.contextOf(keyData)
    local key = msg.id .. " " .. msg.source .. " " .. msg.target
    local gate = tGates[key]
    if not gate then
        gate = { path = msg.path, steps = msg.steps, phases = {}, key = key }
        gate.context, gate.lease = Data.acquire(context, "cast phases")
        tGates[key] = gate
        -- Keep the same bounded tombstone as a completed cast on cancellation.
        Data.onContextClosed(gate.context,function(_,problem)
            if problem and not gate.done then finishGate(gate,source,target,keyData) end
        end)
    elseif gate.path ~= msg.path or gate.steps ~= msg.steps then
        return
    end
    if gate.waiting and not gate.done then return end
    local external=PF1AutoDamageConditional and PF1AutoDamageConditional.snapshot("cast",msg.id,target)
    if external and external.context==gate.context and external.sourceId==msg.source and external.path==gate.path then
        route=PF1AutoDamageRecords.copy(external.route)
    else external=nil end
    if gate.done then
        -- An attack or resistance result can reject the gate before the
        -- caster's notification arrives. Acknowledge the actual request too.
        if phase == "cast" and keyData then
            local _, lease = Data.acquire(context, "closed cast")
            Data.acknowledge("cast", keyData, source, target)
            Data.release(lease)
        end
        return
    end
    -- This opt-in applies only to the defender's saving throw. A failed
    -- attack or resistance check still closes the gate regardless of order.
    local successfulSave = phase == "s" and msg.result == "save-success"
    if msg.result == "failed" or (successfulSave and not route.onSaveSuccess) then
        return finishGate(gate, source, target, keyData)
    end
    if not successfulSave and msg.result ~= "passed" and msg.result ~= "critical" and msg.result ~= "no-sr" then return end
    if msg.result == "no-sr" and ActorManager35E and ActorManager35E.getSpellDefense and msg.source ~= msg.target
        and (tonumber(ActorManager35E.getSpellDefense(target)) or 0) > 0 then
        -- A client's skipped check must not override a defense visible to the host.
        PF1AutoDamage.tell("The linked spell needs a spell resistance check on the host.")
        return finishGate(gate, source, target, keyData)
    end
    if phase == "a" then gate.cause = cause end
    gate.phases[phase] = msg.result
    gate.hidden = gate.hidden or msg.hidden == "1"
    gate.tower = gate.tower or msg.tower == "1"
    if not gate.phases.cast then return end
    for step in gate.steps:gmatch("%a") do if not gate.phases[step] then return end end
    gate.waiting = true
    local chain = type(msg.chain) == "string" and msg.chain or ""
    local reason
    chain, reason = PF1AutoDamageRecords.addToChain(chain, "cast", gate.path, true)
    if chain then
        route.saved=gate.phases.s=="save-success"
        route.receipt={hit=gate.phases.a~=nil}
        local function continueCast()
            if gate.done or (external and not Data.isActive(gate.context)) then return end
            PF1AutoDamage.linkedHit(source, target, route, chain, gate.hidden, gate.tower, gate.phases.a == "critical", gate.context,
                gate.cause or { action = gate.context, spellPath = gate.path })
            finishGate(gate,source,target,keyData)
        end
        if external then return PF1AutoDamageConditional.cast(external,gate,target,chain,continueCast) end
        return continueCast()
    else
        PF1AutoDamage.warnChain(reason)
    end
    finishGate(gate, source, target, keyData)
end

function report(gate, source, target, phase, result, secret, tower, context, cause)
    if not gate or not result or not PF1AutoDamage.enabled() then return end
    local sourceKey, targetKey = PF1AutoDamageRecords.actorKey(source), PF1AutoDamageRecords.actorKey(target)
    if sourceKey == "" or targetKey == "" then return end
    context = context or gate.context or Data.getActiveContext()
    local msg = { type = sMessage, id = gate.id, path = gate.path, steps = gate.steps, chain = gate.chain, context = context,
        source = sourceKey, target = targetKey, phase = phase, result = result,
        hidden = secret and "1" or "0", tower = tower and "1" or "0" }
    if Session.IsHost then receive(msg, cause)
    else
        if phase == "cast" and context then Data.wait("cast", context .. "/" .. gate.id, source, target) end
        Comm.deliverOOBMessage(msg, "")
    end
end

local function saveResolved(target, source, action)
    if not Session.IsHost or not action then return end
    local gate = read(action.sSaveDesc) or read(action.sDesc)
    local request = Data.read(action.sSaveDesc)
    local key = Data.rollKey(action) or request
    local context, lease = Data.acquire(Data.contextOf(key) or (gate and gate.context) or Data.getActiveContext(), "save result")
    local roll = { sType = action.sType or "save", sDesc = action.sDesc or action.sSaveDesc,
        aDice = action.aDice, nTotal = action.nTotal, bSecret = action.bSecret, bTower = action.bTower }
    Data.publish(target, source, roll, action.sResult, nil, context, key)
    -- Native save resolution has already set the damage state (including
    -- half damage and evasion). Let the linked native Damage action use it.
    if gate then report(gate, source, target, "s", tSaveResults[action.sResult], action.bSecret, action.bTower, context) end
    Data.acknowledge("save", request, source, target)
    Data.release(lease)
end

function prepare(source, rolls, castPath, chain)
    if not bReady or not PF1AutoDamage.enabled() or type(rolls) ~= "table" then return end
    local path, cast, attack, resistance, save = castPath
    for _, roll in ipairs(rolls) do
        local checkPath = PF1AutoDamage.skillCheckPath(roll)
        if roll.sType == "cast" then cast = roll end
        path = path or origin(roll) or checkPath
        if roll.sType == "attack" or checkPath then attack = true end
        if (roll.sType == "castclc" or roll.sType == "clc")
            and not (roll.sDesc or ""):find("[SR NOT ALLOWED]", 1, true) then resistance = true end
        if roll.sType == "castsave" or roll.sType == "spellsave" then save = true end
        if roll.sType == "grapple" and not checkPath then return end
    end
    if not cast or not path or not PF1AutoDamageRecords.characterRoute(source, path) then return end
    if not chain and read(cast.sDesc) then return end
    local gate = { id = PF1AutoDamage.nextId(), path = path, chain = chain,
        steps = (attack and "a" or "") .. (resistance and "r" or "") .. (save and "s" or "") }
    for _, roll in ipairs(rolls) do stamp(roll, gate) end
end

local function renewCast(source, _, rolls)
    -- A hotkey or drag can replay a previously built Cast group. Generate a
    -- fresh ID on dispatch, preserving all of that group's phase markers.
    if type(rolls) ~= "table" then return end
    for _, roll in ipairs(rolls) do
        if roll.sType == "cast" then
            local gate = read(roll.sDesc)
            if gate then
                local old = gate.id
                gate.id = PF1AutoDamage.nextId()
                for _, other in ipairs(rolls) do
                    local part = read(other.sDesc)
                    if part and part.id == old then stamp(other, gate) end
                end
            else
                prepare(source, rolls)
            end
            return
        end
    end
end

local function contains(text, tag)
    return type(text) == "string" and text:upper():find(tag, 1, true)
end

local function native(previous, source, target, roll, gate, stage, ...)
    local oldFrame, desc = rFrame, roll.sDesc
    local frame = { gate = gate, stage = stage, roll = roll, source = source, target = target }
    rFrame = frame
    roll.sDesc = PF1AutoDamageAfter.clean(clean(desc))
    local ok, result = pcall(previous, source, target, roll, ...)
    roll.sDesc = desc
    rFrame = oldFrame
    if not ok then error(result) end
    return result, frame
end

local function observeCast(previous, source, target, roll, ...)
    local gate = read(roll.sDesc)
    if not gate then
        if type(roll.sDesc) == "string" and roll.sDesc:match(sOrigin) then
            local result = native(previous, source, target, roll, nil, "cast", ...)
            return result
        end
        return previous(source, target, roll, ...)
    end
    local result, frame = native(previous, source, target, roll, gate, "cast", ...)
    local immune = roll.sResult == "immune" or contains(frame.message and frame.message.text, "[IMMUNE]")
    Data.publish(source, target, roll, immune and "immune" or nil)
    report(gate, source, target, "cast", immune and "failed" or "passed", roll.bSecret or (frame.message and frame.message.secret), roll.bTower)
    return result
end

local function observeSR(previous, source, target, roll, ...)
    local gate = read(roll.sDesc)
    if not gate then return previous(source, target, roll, ...) end
    local result, frame = native(previous, source, target, roll, gate, "castclc", ...)
    if not frame.launched then
        if contains(roll.sDesc, "[SR NOT ALLOWED]") then
            Data.publish(source, target, roll, "SR not allowed")
            report(gate, source, target, "r", "passed", roll.bSecret, roll.bTower)
        elseif result then
            Data.publish(source, target, roll, "failure")
            report(gate, source, target, "r", "failed", roll.bSecret, roll.bTower)
        else
            Data.publish(source, target, roll, "no-sr")
            report(gate, source, target, "r", "no-sr", roll.bSecret, roll.bTower)
        end
    end
    return result
end

local function observeCLC(previous, source, target, roll, ...)
    local gate = read(roll.sDesc)
    if not gate then return previous(source, target, roll, ...) end
    local result, frame = native(previous, source, target, roll, gate, "clc", ...)
    local text = frame.message and frame.message.text
    local state = "failed"
    if roll.sResult == "success" or contains(text, "[SUCCESS]") or contains(text, "[SR OVERCOME]") then state = "passed"
    elseif contains(text, "[TARGET HAS NO SR]") then state = "no-sr" end
    Data.publish(source, target, roll, state == "passed" and "success" or (state == "failed" and "failure" or state))
    report(gate, source, target, "r", state, roll.bSecret, roll.bTower)
    return result
end

local function targetKey(value)
    if type(value) ~= "table" then return "" end
    if #value == 1 then return targetKey(value[1]) end
    if #value == 0 then return PF1AutoDamageRecords.actorKey(value) end
    return ""
end

function noteFollowUp(source, targets, roll)
    if rFrame and rFrame.stage == "castclc" and type(roll) == "table" and roll.sType == "clc"
        and PF1AutoDamageRecords.actorKey(rFrame.source) == PF1AutoDamageRecords.actorKey(source)
        and PF1AutoDamageRecords.actorKey(rFrame.target) == targetKey(targets) then
        rFrame.launched = true
        roll.bSecret = roll.bSecret or rFrame.roll.bSecret
        roll.bTower = roll.bTower or rFrame.roll.bTower
        stamp(roll, rFrame.gate)
    end
end

function capture(roll, message)
    if rFrame and rFrame.roll == roll then rFrame.message = message end
end

function onTabletopInit()
    Data = PF1AutoDamageData
    if GameManager and GameManager.addEventFunction then GameManager.addEventFunction("onSavePostResolve", saveResolved) end
    if not ActionsManager or not ActionsManager.getResultHandler or not ActionsManager.getResultHandler("cast")
        or not OOBManager or not GameManager or not GameManager.addEventFunction then return end
    local previous = ActionSpell and ActionSpell.getSpellCastRoll
    if type(previous) == "function" then
        ActionSpell.getSpellCastRoll = function(actor, action, ...)
            local roll = previous(actor, action, ...)
            local path = action and (action.pf1adRecord or PF1AutoDamage.spellActionPath("cast"))
            if roll and path and not action.cm and PF1AutoDamage.enabled()
                and PF1AutoDamageRecords.characterRoute(actor, path) then
                stampOrigin(roll, path)
            end
            return roll
        end
    end
    wrapHandler("cast", observeCast)
    wrapHandler("castclc", observeSR)
    wrapHandler("clc", observeCLC)
    GameManager.addEventFunction("onActionPostTargeting", renewCast)
    OOBManager.registerOOBMsgHandler(sMessage, function(msg) receive(msg,nil,true) end)
    bReady = true
end
