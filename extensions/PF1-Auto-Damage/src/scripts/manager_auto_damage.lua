-- HOTFIX 1.6.2: resolve the fallback only when iteration is requested.
local ipairs = ipairs or function(list)
    return PF1AutoDamageRecords.ordered(list)
end
-- Pathfinder 1E and 3.5E share these native attack and damage managers.
-- This controller observes their results and queues normal ruleset rolls.
-- It never calculates, applies, or changes a creature's damage itself.

local tResultHooks = {}
local tProfiles, tProfileSlots, tAttempts, tDamage = {}, {}, {}, {}
local tPrompts, rPrompt, wPrompt = {}, nil, nil
local rSequence, rResultFrame, rDamageFrame, rLinkedCast, bForceCritical, bReady, bTagDamageNotice
local bTracksDamage, bSequenceReplies
local rDamageApplication, rFortification, rHealthFrame
local sDamageManager, sStartupError
local bStatusRegistered
local rSpellAction
local Data
local nSerial, nProfileSlot = 0, 0
local sSessionKey, sLastAttack
local sMarker = "%s*%[PF1AD ([WNQFDS]) ([%w%.%-_]+)%]"
local sSequenceReply = "pf1ad_sequence_damage_applied"
local sRoutineDrag = "pf1adroutine"
local sRetargetDrag = "pf1adretarget"
local tPauseOutcomes = { dying = true, dead = true, gone = true }

function nextId()
    nSerial = nSerial + 1
    return sSessionKey .. "-" .. nSerial
end

local function mode()
    local value = OptionsManager.getOption("PF1AD_MODE")
    if value == "always" or value == "off" then return value end
    return "ask"
end

function supportsState()
    return bReady and bTracksDamage and ActionHealthD20 and type(ActionHealthD20.applySetHealth) == "function"
end
function enabled()
    return bReady and mode() ~= "off"
end

function tell(message)
    Comm.addChatMessage({ font = "systemfont", text = "Auto Damage — " .. message })
end

function defer(fn)
    -- Finish the native result callback and its modifier stack before starting
    -- another roll. Older runtimes can continue after the chained handler ends.
    if not Timer or not Timer.start or not pcall(Timer.start, 0.01, fn) then fn() end
end

local function marker(desc)
    if type(desc) == "string" then return desc:match(sMarker) end
end

local function setMarker(roll, kind, id)
    local desc = (roll.sDesc or ""):gsub(sMarker, "")
    roll.sDesc = string.format("%s [PF1AD %s %s]", desc, kind, id)
end

local function visibleDesc(desc)
    return PF1AutoDamageData.clean(desc)
end

local function sameActor(first, second)
    if not first or not second then return false end
    if first == second then return true end
    local key = PF1AutoDamageRecords.sourceKey(first)
    return key ~= "" and key == PF1AutoDamageRecords.sourceKey(second)
end

local function sameTarget(targets, actor)
    if type(targets) ~= "table" then return false end
    if targets[1] then
        if #targets ~= 1 then return false end
        if type(targets[1]) == "table" and targets[1][1] then return sameTarget(targets[1], actor) end
        return sameActor(targets[1], actor)
    end
    return sameActor(targets, actor)
end

local function wrap(manager, name, callback)
    local previous = manager and manager[name]
    if type(previous) ~= "function" then return false end
    manager[name] = function(...) return callback(previous, ...) end
    return true
end

local function linkWeapon(previous, node, ...)
    local actor, action = previous(node, ...)
    if action and node then action.pf1adRecord = DB.getPath(node) end
    return actor, action
end

local function linkCast(previous, actor, node, ...)
    local action = previous(actor, node, ...)
    if action and node then
        if action.type == "cast" then
            action.pf1adRecord = DB.getPath(node)
        elseif action.type == "damage" then
            action.pf1adDamageRecord = DB.getPath(node)
        end
    end
    return action
end

function spellActionPath(kind)
    if rSpellAction and rSpellAction.kind == kind then return rSpellAction.path end
end

local function observeSpellAction(previous, drag, node, subRoll, ...)
    local kind = PF1AutoDamageRecords.recordKind(node)
    local old = rSpellAction
    -- The ruleset can call its internal getSpellAction directly, bypassing
    -- the public builder. Carry the exact sheet path to the roll builders in
    -- that case, scoped to this native entry point and cleared on error.
    rSpellAction = (kind == "cast" or kind == "damage" or kind=="effect")
        and { kind = kind, path = DB.getPath(node), attackOnly = subRoll == "atk" } or nil
    local ok, result = pcall(previous, drag, node, subRoll, ...)
    rSpellAction = old
    if not ok then error(result) end
    return result
end

local function linkWeaponDamage(previous, node, ...)
    local actor, action = previous(node, ...)
    if action and node then action.pf1adDamageRecord = DB.getPath(node) end
    return actor, action
end

local function pairNPCRecords(previous, actor, ...)
    local attacks, damages, combos = previous(actor, ...)
    local owner = Session.IsHost and Data.actorId(actor)
    if type(attacks) == "table" and type(damages) == "table" then
        for index, attack in ipairs(attacks) do
            local damage = damages[index]
            if damage and owner then
                -- Copy before adding the forward link. Never create a cycle.
                damage.pf1adAttack = PF1AutoDamageRecords.copy(attack)
                damage.pf1adOwner = owner
            end
            attack.pf1adDamage = damage
            attack.pf1adFirst = tonumber((tostring(attack.modifier):match("[+-]?%d+")))
        end
    end
    return attacks, damages, combos
end

local function rememberProfile(actor, route, label)
    local id = nextId()
    -- NPC roll descriptions can cross the drag/hotkey boundary. Retain their
    -- pairings for this session, with a bound for long-running campaigns.
    nProfileSlot = nProfileSlot % 2048 + 1
    local expired = tProfileSlots[nProfileSlot]
    if expired then tProfiles[expired] = nil end
    tProfileSlots[nProfileSlot] = id
    -- A deep copy splits the parser's shared damage table into two objects.
    -- Retain the explicit pairing across the drag/hotkey boundary.
    local saved = PF1AutoDamageRecords.copy(route)
    if route.component and route.component.damage == route.damage then saved.component.damage = saved.damage end
    tProfiles[id] = { sourceKey = PF1AutoDamageRecords.sourceKey(actor), route = saved, label = label }
    return id
end

function skillCheckPath(roll)
    return roll.sPF1ACPath or (roll.sDesc or ""):match("%[PF1AC ([^%]]+)%]")
end

local isSkillCheck = skillCheckPath

local function markAttack(previous, actor, action, ...)
    local roll = previous(actor, action, ...)
    if not bReady or not actor or not action or not roll or roll.sType ~= "attack" or action.cm
        or isSkillCheck(roll) then return roll end
    roll.sPF1ADSlot = action.order
    roll.sPF1ADLabel = action.label
    roll.sPF1ADRange = action.range
    local isCast = action.type == "cast"
    local spellPath = spellActionPath("cast") or (isCast and action.pf1adRecord)
    if spellPath then
        if PF1AutoDamageRecords.characterRoute(actor, spellPath) then
            PF1AutoDamageCasts.stampOrigin(roll, spellPath)
            -- Attack performs a standalone attack roll, even if the full
            -- Cast from the same action would also perform SR and a save.
            if action.subtype == "atk" or (rSpellAction and rSpellAction.attackOnly) then
                setMarker(roll, "W", spellPath)
            end
        end
        return roll
    end
    local path = not isCast and action.pf1adRecord
    if path then
        setMarker(roll, "W", path)
    elseif not isCast and not action.spell and not ActorManager.isPC(actor) then
        local ok, route = pcall(PF1AutoDamageRecords.npcRoute, actor, action)
        if ok and route then setMarker(roll, "N", rememberProfile(actor, route, action.label)) end
    end
    return roll
end

local function routeFor(actor, kind, id)
    if kind == "W" then return PF1AutoDamageRecords.characterRoute(actor, id) end
    local profile = kind == "N" and tProfiles[id]
    if profile and profile.sourceKey ~= "" and profile.sourceKey == PF1AutoDamageRecords.sourceKey(actor) then
        local route=profile.route
        if PF1AutoDamageLinks and route.damage and route.component then
            route=PF1AutoDamageLinks.npc(actor,route,route.component) or route
        end
        return route, profile.label
    end
end

-- Resolve the opaque parser pairing at launch, before the profile ring
-- can turn over while the dice or an application are pending.
function damageComponent(actor, id)
    local route = routeFor(actor, "N", id)
    return route and route.component
end

local function markDamage(previous, actor, action, ...)
    local roll = previous(actor, action, ...)
    if roll and action and action.nPF1ADReported then roll.nPF1ADReported=action.nPF1ADReported end
    local path = spellActionPath("damage") or (action and (action.pf1adDamageRecord or action.weaponPath))
    if roll and not Session.IsHost and action and action.pf1adDamageRecord then
        roll.sPF1ADLocalDamage = path
    end
    if roll and Session.IsHost and action then
        roll.sPF1ADDamageRecord = path
        if path then roll.sPF1ADDamageRange = action.range end
        if not path and action.pf1adAttack and actor and action.pf1adOwner == PF1AutoDamageRecords.sourceKey(actor) then
            local component = PF1AutoDamageRecords.npcComponent(action.pf1adAttack, action)
            if component then roll.sPF1ADDamageProfile = rememberProfile(actor, { component = component }, component.label) end
        end
    end
    if roll and path and enabled() and PF1AutoDamageRecords.afterDamageRoute(actor, path) then
        PF1AutoDamageAfter.stamp(roll, path, nil, "")
    end
    return roll
end

local function identifyAttack(source, roll, modified)
    if not source or roll.sType ~= "attack" or isSkillCheck(roll) or PF1AutoDamageCasts.read(roll.sDesc) then return end
    local kind, id = marker(roll.sDesc)
    if kind then return kind, id end
    local spell = PF1AutoDamageCasts.origin(roll)
    if spell then
        if routeFor(source, "W", spell) then return "W", spell end
        return
    end
    local ok, spellPath = pcall(PF1AutoDamageRecords.spellRecordForAttack, source, roll)
    if ok and spellPath and routeFor(source, "W", spellPath) then return "W", spellPath end
    if ActorManager.isPC(source) then
        local ok, path = pcall(PF1AutoDamageRecords.weaponRecordForRoll, source, roll, modified)
        if ok and path then return "W", path end
    else
        local ok, route, label = pcall(PF1AutoDamageRecords.npcRouteForRoll, source, roll, modified)
        if ok and route then return "N", rememberProfile(source, route, label) end
    end
end

-- Read only the exact native pairing or a still-live scheduled ticket.
function conditionalRoute(source,roll)
    local kind,id=marker(roll.sDesc)
    if kind=="Q" then
        local ticket=tAttempts[id]
        if ticket and sameActor(source,ticket.source) and ticket.awaiting=="attack" then
            local step=ticket.step
            local first=step and step.link=="inherit" and step.damageRows and step.damageRows[1]
            if first and first.route.kind=="links" then return first.route,ticket.producer,step end
            return ticket.route,ticket.producer,step
        end
    elseif kind=="W" or kind=="N" then
        return routeFor(source,kind,id),kind=="W" and id or nil
    end
end

function conditionalComponent(source,roll)
    local ticket=tDamage[roll.sPF1ADTicketId]
    if ticket and sameActor(source,ticket.source) then return ticket.component end
end

local function prepareDamageGroup(source, _, rolls)
    if not enabled() or not source or type(rolls) ~= "table" then return end
    for _, roll in ipairs(rolls) do
        if (roll.sType == "damage" or roll.sType == "spdamage") and not PF1AutoDamageAfter.origin(roll) then
            local path = spellActionPath("damage") or PF1AutoDamageRecords.damageRecordForRoll(source, roll)
            if path and PF1AutoDamageRecords.afterDamageRoute(source, path) then
                PF1AutoDamageAfter.stamp(roll, path, nil, PF1AutoDamageAfter.chain(roll.sDesc))
            end
        end
    end
end

local function prepareAttackGroup(source, _, rolls)
    if not enabled() or not source or type(rolls) ~= "table" then return end
    -- The same targeting event runs for a click or a drop on a token. A full
    -- Cast already has its own resolver, including for unarmed spell attacks.
    for _, roll in ipairs(rolls) do
        if roll.sType == "cast" then return end
        if roll.sType == "castclc" or roll.sType == "castsave" or roll.sType == "spellsave" then return end
    end
    for _, roll in ipairs(rolls) do
        local path = roll.sType == "attack" and spellActionPath("cast")
        if path and PF1AutoDamageRecords.characterRoute(source, path) then PF1AutoDamageCasts.stampOrigin(roll, path) end
        if not marker(roll.sDesc) then
            local kind, id = identifyAttack(source, roll, false)
            if kind then setMarker(roll, kind, id) end
        end
    end
end

local function selectedTarget(actor)
    local targets = TargetingManager.getFullTargets(actor) or {}
    if #targets == 1 and ActorManager.getCTNode(targets[1]) then return targets[1] end
end

local function automaticTarget(actor)
    if ModifierStack and ModifierStack.getTargeting and not ModifierStack.getTargeting() then return end
    return selectedTarget(actor)
end

local function downStatus(actor)
    local status
    if ActorHealthManager and ActorHealthManager.getHealthStatus then
        local ok, result = pcall(ActorHealthManager.getHealthStatus, actor)
        if ok then status = result end
    end
    if not status then
        local getWounds = (ActorManager35E and ActorManager35E.getWoundPercent)
            or (ActorManager2 and ActorManager2.getPercentWounded)
        if getWounds then
            local ok, _, result = pcall(getWounds, actor)
            if ok then status = result end
        end
    end
    if type(status) ~= "string" or status == "" then return end
    local key = status:lower()
    if key == "dying" or status == (ActorHealthManager and ActorHealthManager.STATUS_DYING) then return "dying" end
    if key == "dead" or status == (ActorHealthManager and ActorHealthManager.STATUS_DEAD) then return "dead" end
    return false
end

local function newAttempt(source, target, route, label, sequence, context)
    local id = nextId()
    local ticket = { id = id, source = source, target = target, route = route, label = label,
        sequence = sequence, results = {}, depth = 0, awaiting = "attack" }
    ticket.context, ticket.lease = Data.acquire(context or (not sequence and Data.getActiveContext()) or nil, "action link")
    Data.associate(ticket.lease, source, nil, target)
    if sequence then
        ticket.targetKey = PF1AutoDamageRecords.actorKey(target)
        ticket.targetName = ActorManager.getDisplayName(target)
    end
    tAttempts[id] = ticket
    return ticket
end

-- A swing ends only after all native rolls, receipts, linked work and
-- reaction holds for this swing have drained. Recheck the live target here.
local function endSwing(ticket, problem)
    local sequence = ticket.sequence
    if rSequence ~= sequence or sequence.current ~= ticket then return end
    sequence.current = nil
    local outcome = ticket.outcome
    if problem or outcome == "failed" then
        rSequence = nil
        tell(problem or "The ruleset could not apply the damage. Full Attack stopped.")
        return
    end
    if not DB.findNode(ticket.targetKey) then
        outcome = "gone"
    elseif Session.IsHost and ticket.startedDown == false then
        outcome = downStatus(ticket.target) or "applied"
    end
    if tPauseOutcomes[outcome] and sequence.steps[sequence.index] then
        sequence.decision = { id = ticket.id, targetKey = ticket.targetKey, targetName = ticket.targetName,
            outcome = outcome }
        defer(function() PF1AutoDamage.showSequencePause(sequence) end)
    else
        defer(function() PF1AutoDamage.advance(sequence) end)
    end
end

local function complete(ticket, outcome)
    if not ticket or ticket.completed then return end
    ticket.completed = true
    ticket.outcome = outcome
    tAttempts[ticket.id], tDamage[ticket.id] = nil, nil
    Data.release(ticket.lease)
end

-- Cancel queued tickets too, including deferred Ask callbacks for a link
-- that has not launched yet. Context cancellation owns the final callback.
function abandon(context)
    for id, ticket in pairs(tAttempts) do
        if ticket.context == context then
            ticket.completed = true
            tAttempts[id], tDamage[id] = nil, nil
            if ticket == rPrompt then answer(id, false) end
        end
    end
end

function warnChain(reason)
    if reason == "loop" then
        tell("The linked actions would form a loop. The chain stopped.")
    elseif reason == "limit" then
        tell("The linked actions reached the 20-action limit. The chain stopped.")
    else
        tell("The action link has an invalid chain. The chain stopped.")
    end
end

local function playLinkedAction(ticket)
    if ticket.completed then return end
    local targetKey = PF1AutoDamageRecords.actorKey(ticket.target)
    local nodeTarget = targetKey ~= "" and DB.findNode(targetKey)
    if not nodeTarget and not ticket.untargeted then
        if ticket.externalNPC then ticket.problem = "Target removed before damage" end
        tell("The target has left the Combat Tracker.")
        complete(ticket)
        return
    end
    local route, target = ticket.route, nodeTarget and ActorManager.resolveActor(nodeTarget)
    if not target and not ticket.untargeted then complete(ticket); return end
    local kind = route.kind or "damage"
    local trail, reason = PF1AutoDamageRecords.addToChain(ticket.chain, PF1AutoDamageRecords.chainKind(route) or kind, route.path)
    if not trail or PF1AutoDamageRecords.loopAction(route) then
        warnChain(reason or "loop")
        complete(ticket)
        return
    end
    if kind=="energyDrain" then
        return PF1AutoDamageLinks.drain(ticket,function() complete(ticket) end)
    end
    if kind=="instant" then
        return PF1AutoDamageLinks.immediate(ticket,function() complete(ticket) end)
    end
    if kind=="affliction" then
        return PF1AutoDamageLinks.expose(ticket,function() complete(ticket) end)
    end
    if kind=="effect" then
        local action=SpellManager.getSpellAction(ticket.source,DB.findNode(route.path))
        local effect=action and ActionEffect.getRoll(ticket.source,action,{target})
        if effect then
            if ticket.begin and not ticket.begin() then complete(ticket); return end
            effect.sPF1ADEffect=route.path
            effect.sPF1ADTrail=trail
            effect.bSecret,effect.bTower=ticket.bSecret,ticket.bTower
            ActionsManager.actionDirect(ticket.source,effect.sType,{effect},{{effect.bSelfTarget and ticket.source or target}})
        end
        complete(ticket)
        return
    end
    if kind == "roll" then
        if ticket.begin and not ticket.begin() then complete(ticket); return end
        sLastAttack = "Roll & Link started for " .. route.label .. "."
        PF1AutoDamageRoll.start(ticket.source, target, route, ticket.bSecret, ticket.bTower,
            function(resultTarget, resultRoute)
                -- Sibling outcomes share the parent trail. They can both
                -- choose the same action, while a true return to an ancestor
                -- still trips the existing chain guard.
                PF1AutoDamage.launchLinked(ticket.source, resultTarget, resultRoute, trail,
                    ticket.bSecret, ticket.bTower, ticket.critical, ticket.context,
                    sameActor(target, resultTarget) and ticket.cause or nil,
                    sameActor(target, resultTarget) and ticket.offense or nil)
            end, function() complete(ticket) end, ticket.context,ticket.lease)
        return
    end
    if kind == "cast" then
        local node = route.path and DB.findNode(route.path)
        local previous = rLinkedCast
        local context = { source = ticket.source, target = target, chain = trail, secret = ticket.bSecret, tower = ticket.bTower }
        context.begin = ticket.begin
        rLinkedCast = context
        local ok, err
        if node and SpellManager and SpellManager.onSpellAction then ok, err = pcall(SpellManager.onSpellAction, nil, node) end
        rLinkedCast = previous
        if not ok or not context.launched then
            ticket.problem = "The linked Cast action could not be started."
            tell(ticket.problem)
            if err and Debug and Debug.console then Debug.console("Auto Damage", err) end
        end
        complete(ticket)
        return
    end
    if kind == "attack" then
        local node = route.path and DB.findNode(route.path)
        local attack = PF1AutoDamageRecords.weaponAttack(node, 1)
        local manager = PF1AutoDamageRecords.attackManager()
        if attack and manager then
            local roll = manager.getRoll(ticket.source, attack)
            if ticket.replay and ticket.replay.range and attack.range ~= ticket.replay.range then
                ticket.problem = "Weapon attack mode differs from damage mode"
            elseif ticket.replay and (not roll or roll.sType ~= "attack" or isSkillCheck(roll)) then
                ticket.problem = "Weapon no longer produces a native attack"
            elseif roll and (not ticket.begin or (roll.sType ~= "pf1attackcheckerror" and ticket.begin())) then
                roll.bSecret, roll.bTower = ticket.bSecret, ticket.bTower
                roll.sDesc = PF1AutoDamageAfter.withChain(roll.sDesc, trail)
                local accepted = ActionsManager.actionDirect(ticket.source, roll.sType, { roll }, { { target } })
                if accepted == false or (ticket.replay and not ticket.replay.launched) then
                    ticket.problem = "Native weapon dispatch failed"
                end
            end
        else
            tell("The linked weapon attack could not be built.")
        end
        complete(ticket)
        return
    end
    local ok, roll = pcall(PF1AutoDamageRecords.damageRoll, ticket.source, ticket.route, ticket)
    if not ok or not roll then
        ticket.problem = "Damage unavailable"
        tell("The linked damage could not be built. Roll it from the sheet.")
        if not ok and Debug and Debug.console then Debug.console("PF1 Auto Damage", roll) end
        complete(ticket)
        return
    end
    if ticket.begin and not ticket.begin() then complete(ticket); return end
    -- Use a fresh target actor for a separate, single-target damage action.
    -- Native multi-target attack results may give the original target an nOrder.
    roll.bSecret, roll.bTower = ticket.bSecret, ticket.bTower
    roll.bCritical = ticket.critical
    if route.damage then annotateNPC(roll, route.offense, ticket.weaponBases and #ticket.weaponBases) end
    if bTracksDamage then
        -- A player keeps the queue, but only the host knows the result of
        -- applying damage. Ask for a receipt with the usual damage notice.
        ticket.damageMarker = ticket.sequence and not Session.IsHost and "S" or "D"
        if ticket.sequence and Session.IsHost then ticket.downBefore = downStatus(target) end
        setMarker(roll, ticket.damageMarker, ticket.id)
        roll.sPF1ADTicketId = ticket.id
        tDamage[ticket.id] = ticket
    end
    if route.path and PF1AutoDamageRecords.afterDamageRoute(ticket.source, route.path) then
        PF1AutoDamageAfter.stamp(roll, route.path, ticket.id, trail)
    end
    local criticalManager = ActionAttackCore and ActionAttackCore.clearCritState and ActionAttackCore
        or PF1AutoDamageRecords.attackManager()
    if ticket.critical and criticalManager and criticalManager.clearCritState and bTracksDamage then
        criticalManager.clearCritState(ticket.source, target)
    end
    -- Only the opening roll knows Geo's decision for this target. Geo owns
    -- the modifier and applies it before native critical expansion.
    local opening = ticket.openingRoll
    if MGAttack and MGAttack.linkDamage and opening and opening.sType == "attack"
            and opening.sRange ~= "M" and not opening.bSpell then
        local weapon = ticket.row and (ticket.weaponBases or ticket.row.weapon)
            or (route.path and route.path == ticket.producer and PF1AutoDamageRecords.attackPhase(route.path) == "attack")
            or (route.damage and ticket.component and route.damage == ticket.component.damage)
        if weapon then
            local ok, err = pcall(MGAttack.linkDamage, ticket.source, target, opening, roll, ticket.weaponBases)
            if not ok and Debug and Debug.console then Debug.console("Auto Damage: Geo damage link", err) end
        end
    end
    local launched, err = pcall(ActionsManager.actionDirect, ticket.source, roll.sType, { roll }, { { target } })
    if not launched or err == false then
        ticket.problem = "The native damage action failed. Check chat before rerolling."
        tell(ticket.problem)
        if Debug and Debug.console then Debug.console("PF1 Auto Damage", err) end
        complete(ticket)
    else
        sLastAttack = "Linked damage sent to the ruleset."
        if not bTracksDamage then complete(ticket) end
    end
end

local playLink
local function nextDamage(parent,index,ready)
    if parent.completed or (parent.sequence and rSequence~=parent.sequence) then return end
    if not enabled() or PF1AutoDamageLinks and PF1AutoDamageLinks.restoring() then return complete(parent) end
    local list=parent.route.kind=="links"
    local row
    if list then
        local dest=PF1AutoDamageLinks.nextRoute(parent,index)
        while dest==false do
            index=index+1
            dest=PF1AutoDamageLinks.nextRoute(parent,index)
        end
        -- A drain-only touch has no preceding damage child to wait for
        -- attack-result reactions. Drain those leases before submission.
        if dest and dest.kind=="energyDrain" and not ready then
            return Data.afterChildren(parent.lease,function() nextDamage(parent,index,true) end)
        end
        if dest then
            local own=dest==parent.route.base or (dest.kind=="damage" and dest.path==parent.producer)
            row={route=dest,weapon=own,critical=true,settings={},modifier=0}
            if own and parent.row then row.combined=parent.row.combined end
        end
    else
        row=parent.step.damageRows[index]
    end
    if not row then return complete(parent,"applied") end
    if not Data.linkBudget(parent.context) then
        tell("Action Link expansion limit reached")
        return Data.cancel(parent.context)
    end
    local targetKey=parent.targetKey or PF1AutoDamageRecords.actorKey(parent.target)
    if not DB.findNode(targetKey) then
        if parent.externalNPC then parent.problem="Target removed before damage" end
        return complete(parent,"gone")
    end
    local child=newAttempt(parent.source,parent.target,row.route,row.route.label,nil,parent.context)
    child.chain,child.bSecret,child.bTower=parent.chain,parent.bSecret,parent.bTower
    child.critical=parent.critical and row.critical
    child.row,child.offense=row,parent.offense
    child.sequence,child.targetKey=parent.sequence,targetKey
    if row.weapon and not row.extra then child.component=parent.component end
    child.receipt=parent.receipt
    child.verdict=parent.verdict
    child.attackOpening=parent.openingRoll
    child.producer=parent.producer
    if row.weapon or row.route.kind=="links" then
        child.openingRoll=parent.openingRoll
        child.weaponBases=row.weaponBases
    end
    if list and row.route==parent.route.base then child.step=parent.step end
    if list and not row.weapon and row.route.kind=="damage" then child.offense=nil end
    if parent.cause then
        child.cause=PF1AutoDamageRecords.copy(parent.cause)
        child.cause.damageIndex=index
    end
    local ok,why=pcall(playLink,child)
    if not ok then child.problem=tostring(why); complete(child,"failed") end
    Data.afterChildren(parent.lease,function()
        if child.problem or child.outcome=="failed" then
            parent.problem=child.problem
            complete(parent,"failed")
        else
            nextDamage(parent,index+1)
        end
    end)
end

playLink=function(ticket)
    if ticket.route.kind=="links" or (ticket.step and ticket.step.damageRows) then
        ticket.receipt=ticket.receipt or ticket.route.receipt or {}
        return nextDamage(ticket,1)
    end
    return Data.dispatch(ticket.context, playLinkedAction, ticket)
end

function launchLinked(source, target, route, chain, secret, tower, critical, context, cause, offense)
    if not enabled() or not route then return end
    local ticket = newAttempt(source, target, route, route.label, nil, context)
    ticket.cause, ticket.offense = cause, offense
    ticket.chain, ticket.bSecret, ticket.bTower, ticket.critical = chain, secret, tower, critical == true
    playLink(ticket)
end

-- Optional host integration. A separate root lease prevents a synchronous
-- native result from closing the context before dispatch has returned.
function executeLink(source, target, value, options, completeLink)
    if not Session.IsHost or not enabled() then return nil, "Auto Damage unavailable" end
    options = options or {}
    local sheet = ActorManager.getCreatureNode(source)
    if not sheet or type(value) ~= "string" or value == "" then return nil, "Missing action" end
    local route = PF1AutoDamageRecords.rollResult({path=DB.getPath(sheet)..".external"}, value)
    if not route or PF1AutoDamageRecords.loopAction(route) then return nil, "Missing or circular action" end
    if not target and route.kind == "damage" then return nil, "Damage needs a target" end
    local id, lease = Data.acquire(nil, "external dispatch")
    local ticket = newAttempt(source, target, route, route.label, nil, id)
    ticket.bSecret, ticket.untargeted = options.secret, not target
    ticket.replay = options.replay
    local started
    ticket.begin = function()
        if started then return true end
        if options.begin and not options.begin(id) then return false end
        started = true
        return true
    end
    local ok, err = pcall(function()
        Data.initializeLink(id, options, function(result, key, problem)
            if started and completeLink and not (ticket.replay and ticket.problem) then
                completeLink(result, key, problem or ticket.problem)
            end
        end)
        playLink(ticket)
    end)
    if not ok then
        ticket.problem = tostring(err)
        complete(ticket, "failed")
    end
    Data.release(lease)
    if not started or (ticket.replay and ticket.problem) then return nil, ticket.problem or "Action did not start" end
    return id
end

-- Run one validated destination under its own native ancestry. Never offer
-- the parent list or ask for a second consent on this path.
function executeConditional(source,origin,route,spec,batch,begin,done)
    local id,root=Data.acquire(nil,"conditional dispatch")
    local child=newAttempt(source,origin.target,route,route.label,nil,id)
    child.chain,child.receipt,child.cause=origin.chain,origin.receipt,origin.cause
    child.bSecret,child.bTower=batch.secret or origin.secret,origin.tower
    child.critical=origin.critical==true or (batch.stage=="hit" and batch.critical=="critical")
    child.producer=spec.origin
    child.evidenceContext=origin.evidenceContext
    local started
    child.begin=function()
        if started~=nil then return started end
        started=begin(id)==true
        return started
    end
    if route==spec.base or (route.kind=="damage" and route.path==spec.origin) then
        child.component,child.openingRoll=spec.component,origin.opening
        local first=origin.step and origin.step.damageRows and origin.step.damageRows[1]
        child.row={weapon=true,settings={},modifier=0,combined=first and first.combined}
        if origin.opening and ActorManager.isPC(source) then
            -- Entitlement may consume Next Hit. Authorize before claiming it.
            if not child.begin() then complete(child); Data.release(root); return "Action Link declined" end
            child.step=origin.step
            if not origin.offense then
                local ok,input=pcall(PF1AutoDamagePlayer.entitlement,child)
                if ok then origin.offense=input else tell("Combat settings unavailable: "..tostring(input)) end
            end
            child.offense=origin.offense
            child.step=nil
        end
    end
    Data.initializeLink(id,{parent=batch.eventId},function(_,_,problem)
        if started then done(nil,problem or child.problem) end
    end)
    local ok,why=pcall(Data.dispatch,id,playLinkedAction,child)
    if not ok then child.problem=tostring(why); complete(child,"failed") end
    Data.release(root)
    if not started then return child.problem or "Conditional destination unavailable" end
end

function showPrompt()
    if rPrompt then return end
    while #tPrompts > 0 do
        local ticket = table.remove(tPrompts, 1)
        if not ticket.completed then
            local currentMode = mode()
            if currentMode == "always" then
                playLink(ticket)
            elseif currentMode == "off" then
                complete(ticket)
            else
                rPrompt = ticket
                local opened, window = pcall(Interface.openWindow, "pf1ad_damage_prompt", "")
                wPrompt = opened and window or nil
                if wPrompt and wPrompt.loadHit then
                    local source = ActorManager.getDisplayName(ticket.source)
                    local target = ActorManager.getDisplayName(ticket.target)
                    local rendered = pcall(wPrompt.loadHit, ticket.id, source, target, ticket.label or "Attack", ticket.critical,
                        ticket.route.kind, ticket.route.label)
                    if rendered then return end
                end
                rPrompt, window, wPrompt = nil, wPrompt, nil
                if window and window.close then window.close() end
                sLastAttack = "The confirmation window could not open."
                ticket.problem = sLastAttack
                tell(sLastAttack .. " Use Always in Auto Damage on Hit to run links without a prompt.")
                complete(ticket)
            end
        end
    end
end

function answer(id, accepted, alreadyClosing)
    if not rPrompt or rPrompt.id ~= id then return end
    local ticket, window = rPrompt, wPrompt
    rPrompt, wPrompt = nil, nil
    if window and not alreadyClosing then window.close() end
    defer(function()
        if accepted and mode() ~= "off" then playLink(ticket) else complete(ticket) end
        PF1AutoDamage.showPrompt()
    end)
end

local function offerLink(ticket)
    if ticket.route.kind=="links" and not ticket.route.active then return complete(ticket) end
    if mode() == "always" then
        defer(function() if enabled() then playLink(ticket) else complete(ticket) end end)
    else
        tPrompts[#tPrompts + 1] = ticket
        defer(PF1AutoDamage.showPrompt)
    end
end

function linkedHit(source, target, route, chain, hidden, tower, critical, context, cause)
    if not enabled() then return end
    local ticket = newAttempt(source, target, route, route.label, nil, context)
    ticket.cause = cause
    ticket.receipt=route.receipt or {hit=true}
    ticket.producer=route.origin
    ticket.chain, ticket.bSecret, ticket.bTower, ticket.critical = chain, hidden, tower, critical
    offerLink(ticket)
end

local function skillCheckResolved(source, target, check)
    if type(check) ~= "table" or not source then return end
    local roll = check.roll or { sType = "attack", sDesc = check.sDesc, bSecret = check.bSecret }
    local key = Data.rollKey(roll) or Data.read(check.sDesc)
    local gate = PF1AutoDamageCasts.read(check.sDesc)
    local context, lease = Data.acquire(Data.contextOf(key) or (gate and gate.context)
        or Data.getActiveContext(), "opposed result")
    Data.designate(context, check.sRecordPath, check.sResult)
    Data.publish(source, target, roll, check.sResult, nil, context, key)
    if not enabled() or PF1AutoDamageRecords.actorKey(target) == "" then return Data.release(lease) end
    local path = check.sRecordPath
    local phase = PF1AutoDamageRecords.attackPhase(path)
    if not phase then return Data.release(lease) end
    local hit = check.sResult == "hit"
    if gate then
        if gate.path == path then
            PF1AutoDamageCasts.report(gate, source, target, "a", hit and "passed" or "failed", check.bSecret, nil, context)
        end
        return Data.release(lease)
    end
    if hit then
        local route = PF1AutoDamageRecords.characterRoute(source, path)
        if route then
            local trail, reason = PF1AutoDamageRecords.addToChain(PF1AutoDamageAfter.chain(check.sDesc), phase, path, true)
            if trail then linkedHit(source, target, route, trail, check.bSecret, false, false, context)
            else warnChain(reason) end
        end
    end
    Data.release(lease)
end

local function finishAttack(ticket)
    if ticket.completed or ticket.awaiting or ticket.depth > 0 then return end
    local attack, confirm, concealment = ticket.results.attack, ticket.results.critconfirm, ticket.results.misschance
    if not attack then complete(ticket); return end
    local bHit = attack.result == "hit" or attack.result == "crit" or attack.threat
    local bCritical = attack.result == "crit" and not attack.threat
    if confirm then bCritical = confirm.result == "crit" end
    if ticket.step and ticket.step.maneuver then bCritical=false end
    -- Failed confirmation still leaves the original hit intact. Conversely,
    -- a critical threat or concealment check with no known result is unfinished.
    local needsConcealment = attack.missChance > 0 or (confirm and confirm.missChance > 0)
    local uncertain = ticket.manualDefense or (attack.threat and (not confirm or not confirm.result))
        or (needsConcealment and not concealment and bHit)
        or (concealment and concealment.result == nil)
    if concealment and concealment.result == "miss" then bHit = false end
    if ticket.externalNPC and not uncertain and (attack.result or attack.threat) then
        ticket.verdict = { hit = not not bHit, critical = not not (bHit and bCritical) }
    end
    -- Freeze the opening before synchronous resolved listeners can move actors.
    if bHit and not uncertain and mode() ~= "off" and ticket.route and PF1AutoDamagePlayer and ticket.producer and ActorManager.isPC(ticket.source) then
        local occurrence=PF1AutoDamageConditional and PF1AutoDamageConditional.snapshot("hit",Data.rollKey(ticket.openingRoll),ticket.target)
        local opening=occurrence and occurrence.openings[PF1AutoDamageRecords.actorKey(ticket.target)]
        if opening and opening.offense then
            ticket.offense=opening.offense
        else
            local ok, input = pcall(PF1AutoDamagePlayer.entitlement, ticket)
            if ok then ticket.offense = input else tell("Combat settings unavailable: "..tostring(input)) end
        end
    end
    if ticket.openingRoll then
        local result = attack.result
        if concealment and concealment.result == "miss" then result = "miss"
        elseif uncertain and attack.threat then result = "critical threat"
        elseif not uncertain and bHit then result = bCritical and "crit" or "hit" end
        if not uncertain and result then
            Data.designate(ticket.context, ticket.producer, bHit and "hit" or "miss")
        end
        local record, _, key = Data.publish(ticket.source, ticket.target, ticket.openingRoll, result, nil, ticket.context)
        if Session.IsHost and record and not uncertain and bHit and PF1AutoDamageAfter.interested() then
            local roll = ticket.openingRoll
            local range = roll.sRange or roll.sPF1ADRange or roll.range
            local path = ticket.producer or (ticket.castGate and ticket.castGate.path)
            local phase = path and PF1AutoDamageRecords.attackPhase(path)
            local weapon = phase == "attack" and DB.findNode(path)
            ticket.cause = {
                action = roll.sTRAction or key, attackRoll = key, attackTotal = record.TOTAL,
                attackDice = record.DICE, defense = roll.nDefenseVal, attackResult = result,
                critical = bCritical == true, opportunity = roll.bOpportunity,
                attackType = range == "M" and "melee" or range == "R" and "ranged" or nil,
                attackLabel = roll.sLabel or roll.sPF1ADLabel or ticket.label,
                repeatable = roll.sType~="grapple" and Data.rememberAttack(ticket.context, ticket.source, key, weapon and path, ticket.component),
                weaponPath = weapon and path or nil, properties = weapon and DB.getValue(weapon, "properties", "") or nil,
                spellPath = phase == "cast" and path or nil,
                sequence = ticket.sequence and ticket.sequence.id, swing = ticket.swing,
                componentId = ticket.step and ticket.step.componentId,
                routineRecord = ticket.step and ticket.step.routineRecord,
                repetition = ticket.step and ticket.step.repetition,
                grant = ticket.step and ticket.step.grant,
            }
        end
    end
    if ticket.externalNPC and (uncertain or not (attack.result or attack.threat) or mode() == "off") then
        ticket.problem = "Unresolved attack or disabled Auto Damage"
    end
    if uncertain and bHit and ticket.route and mode() ~= "off" then
        tell("A follow-up defense needs manual resolution for this hit. Roll its damage from the sheet if it hits.")
    end
    if ticket.castGate then
        local result = bHit and not uncertain and (bCritical and "critical" or "passed") or "failed"
        PF1AutoDamageCasts.report(ticket.castGate, ticket.source, ticket.target, "a", result, ticket.bSecret, ticket.bTower,
            ticket.context, ticket.cause)
        complete(ticket)
        return
    end
    if not bHit or uncertain or not ticket.route or mode() == "off" then
        sLastAttack = uncertain and "A follow-up defense was unresolved." or "No qualifying hit."
        if not attack.result and not attack.threat then sLastAttack = "The ruleset did not report a hit or miss for the attack." end
        complete(ticket)
        return
    end
    ticket.receipt={hit=true,attackId=ticket.id,critical=bCritical==true}
    ticket.critical = bCritical
    sLastAttack = mode() == "ask" and "Hit confirmed. Waiting for the confirmation window." or "Hit confirmed. Running the action link."
    offerLink(ticket)
end

local function summarizePhase(kind, roll, desc, message)
    local state = roll.sResult
    if type(state) == "string" then state = state:lower() end
    if state == "fumble" then state = "miss" end
    if state ~= "hit" and state ~= "miss" and state ~= "crit" then state = nil end
    local summary = roll.sDesc or ""
    if type(roll.sResults) == "string" then summary = summary .. " " .. roll.sResults end
    for _, line in ipairs(type(roll.aMessages) == "table" and roll.aMessages or {}) do
        if type(line) == "string" then summary = summary .. " " .. line end
    end
    if message and type(message.text) == "string" then summary = summary .. " " .. message.text end
    if not state then
        -- Consume native results including variants that report the outcome
        -- only in the chat result, without calculating defense a second time.
        if summary:find("[CRITICAL HIT]", 1, true) then state = "crit"
        elseif summary:find("[MISS]", 1, true) or summary:find("[AUTOMATIC MISS]", 1, true)
            or summary:find("[CRIT NOT CONFIRMED]", 1, true) then state = "miss"
        elseif summary:find("[HIT]", 1, true) or summary:find("[AUTOMATIC HIT]", 1, true) then state = "hit" end
        if not state and type(roll.bHit) == "boolean" then state = roll.bHit and "hit" or "miss" end
        if not state and kind == "misschance" and ActionsManager.total then
            local chance = tonumber(desc:match("%[MISS CHANCE (%d+)%%%]"))
            if chance then state = ActionsManager.total(roll) > chance and "hit" or "miss" end
        end
    end
    return { result = state, threat = roll.bCritThreat == true or summary:find("[CRITICAL THREAT]", 1, true) ~= nil,
        missChance = tonumber(roll.nMissChance) or 0 }
end

local function noteFollowUp(source, targets, roll)
    local ticket = rResultFrame and rResultFrame.ticket
    if ticket and type(roll) == "table" and sameActor(source, ticket.source) and sameTarget(targets, ticket.target) then
        local kind = roll.sType or ""
        if kind == "critconfirm" or kind == "misschance" then
            if tResultHooks[kind] then
                ticket.awaiting = kind
                setMarker(roll, "F", ticket.id)
            else
                ticket.manualDefense = true
            end
        elseif kind:lower():find("mirror", 1, true) then
            -- Mirror Image extensions may replace the struck target. A damage
            -- roll remains manual until that extension supplies an exact result.
            ticket.manualDefense = true
        end
    end
end

local function launchFollowUp(previous, source, targets, roll, ...)
    noteFollowUp(source, targets, roll)
    PF1AutoDamageCasts.noteFollowUp(source, targets, roll)
    return previous(source, targets, roll, ...)
end

local function observeResult(previous, kind, source, target, roll, ...)
    -- Skill Checks publishes its own final verdict. Keep the original chain
    -- and Cast markers available to that extension until its result arrives.
    if type(roll) ~= "table" or (kind == "attack" and isSkillCheck(roll)) then
        return previous(source, target, roll, ...)
    end
    local tag, id = marker(roll.sDesc)
    local castGate = PF1AutoDamageCasts.read(roll.sDesc)
    if not tag and not castGate then
        if kind == "attack" and enabled() then
            if PF1AutoDamageRecords.actorKey(target) ~= "" then tag, id = identifyAttack(source, roll, true) end
            if not tag and source and not isSkillCheck(roll) then
                sLastAttack = target and "No unique action link for the attack." or "The attack had no target."
            end
        end
        if not tag then return previous(source, target, roll, ...) end
    end
    local ticket
    if tag == "Q" or tag == "F" then
        ticket = tAttempts[id]
        if ticket and (ticket.awaiting ~= kind or not sameActor(source, ticket.source)
                or not sameActor(target, ticket.target)) then ticket = nil end
    elseif kind == "attack" and mode() ~= "off" and PF1AutoDamageRecords.actorKey(target) ~= "" then
        local route, label = routeFor(source, tag, id)
        local receipt=PF1AutoDamageConditional and PF1AutoDamageConditional.snapshot("hit",Data.rollKey(roll),target)
        if receipt then route=receipt.route end
        if (route or castGate or Data.isProducer(Data.getActiveContext(), id)) and not isSkillCheck(roll) then
            ticket = newAttempt(source, target, route, label)
            ticket.producer = tag == "W" and id or nil
            ticket.component = route and route.component
            ticket.replay = Data.isReplay(ticket.context, Data.rollKey(roll))
            ticket.castGate = castGate
            local trail = PF1AutoDamageAfter.chain(roll.sDesc)
            local phase = tag == "W" and PF1AutoDamageRecords.attackPhase(id) or "attack"
            local reason
            ticket.chain, reason = PF1AutoDamageRecords.addToChain(trail, phase, tag == "W" and id or nil, true)
            if not ticket.chain then
                warnChain(reason)
                complete(ticket)
                ticket = nil
            end
        else
            sLastAttack = "No enabled action link or damage profile for the attack."
        end
    elseif kind == "attack" and tag and mode() ~= "off" then
        sLastAttack = "The attack had no Combat Tracker target."
    end

    local originalDesc = roll.sDesc
    local desc = visibleDesc(originalDesc)
    roll.sDesc = desc
    local previousFrame = rResultFrame
    local frame
    -- Scope continuation capture to this exact native callback. If the engine
    -- resolves a secondary roll synchronously, depth postpones finalization
    -- until both it and the opening result have returned.
    if ticket then
        ticket.depth = ticket.depth + 1
        ticket.awaiting = nil
        ticket.bSecret = ticket.bSecret or roll.bSecret
        ticket.bTower = ticket.bTower or roll.bTower
        ticket.label = ticket.label or roll.sLabel or desc:gsub("^%s*%b[]%s*", ""):gsub("%s*%b[]", "")
        frame = { ticket = ticket, kind = kind, roll = roll }
    end
    rResultFrame = frame
    local ok, result = pcall(previous, source, target, roll, ...)
    rResultFrame = previousFrame
    roll.sDesc = originalDesc
    if ticket then
        if kind == "attack" and ok then
            -- The underlying resolver and the published event may both see
            -- the same roll. Mark the exact target, since one roll can hit many.
            local targetKey = PF1AutoDamageRecords.actorKey(target)
            local handled = roll.pf1adResolved or {}
            handled[targetKey] = true
            roll.pf1adResolved = handled
            if frame.nativeResult then frame.nativeResult.pf1adResolved = handled end
        end
        ticket.depth = ticket.depth - 1
        if ok then
            ticket.results[kind] = summarizePhase(kind, frame.nativeResult or roll, desc, frame.message)
            local phase = ticket.results[kind]
            if kind == "attack" then
                ticket.openingRoll = roll
                if ticket.awaiting then
                    Data.publish(source, target, roll, phase.threat and "critical threat" or phase.result, nil, ticket.context)
                end
            else
                Data.publish(source, target, roll, phase.result, nil, ticket.context)
            end
            finishAttack(ticket)
        else
            if ticket.externalNPC then ticket.problem = "Native result handling failed" end
            complete(ticket)
        end
    end
    if not ok then error(result) end
    return result
end

local function rememberNativeResult(source, target, roll)
    if type(roll) ~= "table" then return end
    Data.rememberResult(source, target, roll)
    local frame = rResultFrame
    if frame then
        if sameActor(source, frame.ticket.source) and sameActor(target, frame.ticket.target)
            and roll.sType == frame.roll.sType then frame.nativeResult = roll end
        return
    end
    -- Some native or extension-owned actions call the resolver directly.
    -- Observe the published result when it did not pass a wrapped handler.
    local targetKey = PF1AutoDamageRecords.actorKey(target)
    if enabled() and roll.sType == "attack" and not (roll.pf1adResolved and roll.pf1adResolved[targetKey]) then
        Data.withResult(function(...) return observeResult(function() end, "attack", ...) end, source, target, roll)
    end
end

local function observeNativeResolve(previous, source, target, roll, ...)
    -- Native RMMT checks [FULL] at miss resolution. Protect the ordinary
    -- target list only here, after attack modifiers and comparison.
    if rResultFrame and rResultFrame.roll == roll and rResultFrame.ticket.replay
        and (roll.sResult == "miss" or roll.sResult == "fumble") then
        local desc = roll.sDesc
        roll.sDesc = desc .. " [FULL]"
        local ok, result = pcall(previous, source, target, roll, ...)
        roll.sDesc = desc
        if not ok then error(result) end
        return result
    end
    -- Another extension can call the ruleset resolver without the registered
    -- result handler. An observed attack finishes through the outer handler.
    if not rResultFrame and enabled() and type(roll) == "table" and roll.sType == "attack" then
        if isSkillCheck(roll) then
            local desc = roll.sDesc
            roll.sDesc = visibleDesc(desc)
            local ok, result = pcall(previous, source, target, roll, ...)
            roll.sDesc = desc
            if not ok then error(result) end
            return result
        end
        return Data.withResult(function(...) return observeResult(previous, "attack", ...) end, source, target, roll, ...)
    end
    return previous(source, target, roll, ...)
end

local function damageTicket(kind, id, source, target)
    local ticket = id and tDamage[id]
    if ticket and kind == ticket.damageMarker and sameActor(source, ticket.source) and sameActor(target, ticket.target) then
        return ticket
    end
end

local function setupAutoCritical(previous, roll, source, target, ...)
    local kind, id = marker(roll.sDesc)
    local ticket = damageTicket(kind, id, source, target)
    if not ticket then return previous(roll, source, target, ...) end
    -- Native critical state is shared by source/target. Pin these damage dice
    -- to this exact attack, leaving the native state available for other rolls.
    local old = bForceCritical
    bForceCritical = ticket.critical
    roll.bCritical = ticket.critical
    local ok, result = pcall(previous, roll, source, target, ...)
    bForceCritical = old
    roll.bCritical = ticket.critical
    if not ok then error(result) end
    return result
end

local function readCritical(previous, ...)
    if bForceCritical ~= nil then return false end
    return previous(...)
end

-- 3.5E modAttack and CoreRPG finalizeModRoll both format the generic
-- dice/modifier summary after applying the numbers. Keep their input intact.
local reportingRoll
local function effectOutput(previous,dice,mod)
    local roll=reportingRoll
    if not roll or type(mod)~="number" then return previous(dice,mod) end
    local share=tonumber(roll.nPF1ADReported)
    if roll.sType=="damage" then
        if dice~=roll.tEffectDice then return previous(dice,mod) end
        -- Native flat DMG effects use the first clause's critical multiplier
        -- once per application, including a combined weapon roll.
        local first=roll.clauses and roll.clauses[1]
        if first and roll.bCritical and GameManager.hasOption("critmult") then
            share=share*(first.mult or 2)
        end
    end
    reportingRoll=nil
    if mod==share and #(dice or {})==0 then return nil end
    return previous(dice,mod-share)
end

local function nativeModifiers(previous, source, target, roll, ...)
    if type(roll) == "table" and roll.sType == "damage" then
        return setupAutoCritical(function(r, s, t, ...) return previous(s, t, r, ...) end, roll, source, target, ...)
    end
    return previous(source, target, roll, ...)
end

local function applyModernModifiers(previous, source, target, roll, ...)
    if enabled() and PF1AutoDamagePlayer and source and ActorManager.isPC(source) and type(roll)=="table" then
        local kind,id=marker(roll.sDesc)
        if (roll.sType=="attack" or roll.sType=="grapple") and not isSkillCheck(roll) then
            local ok,why=pcall(PF1AutoDamageOffense.opening,source,roll)
            if not ok then tell("Cannot track opening attack: "..tostring(why)) end
        end
        local ticket=kind=="Q" and tAttempts[id]
        local path
        if roll.sType=="attack" then
            path=ticket and ticket.producer or kind=="W" and id
        elseif roll.sType=="grapple" and ticket then path=ticket.producer
        elseif roll.sType=="damage" and not kind then
            path=roll.sPF1ADDamageRecord or (not Session.IsHost and roll.sPF1ADLocalDamage)
        end
        if path or roll.sType=="grapple" then
            local ok,problem=pcall(PF1AutoDamagePlayer.modify,source,target,roll,path,ticket and ticket.step)
            if not ok then tell("Combat settings unavailable: "..tostring(problem)) end
        end
    end
    local outer=reportingRoll
    local share=type(roll)=="table" and tonumber(roll.nPF1ADReported)
    if not outer and not share then return nativeModifiers(previous,source,target,roll,...) end
    reportingRoll=share and roll or nil
    local ok,result=pcall(nativeModifiers,previous,source,target,roll,...)
    reportingRoll=outer
    if not ok then error(result,0) end
    return result
end

local function cleanChatRecord(message)
    if type(message) ~= "table" or type(message.text) ~= "string"
        or not message.text:find("[PF1AD", 1, true) then return message end
    local copy = {}
    for key, value in pairs(message) do copy[key] = value end
    copy.text = visibleDesc(message.text)
    return copy
end

local function cleanActionMessage(previous, source, roll, ...)
    local message = previous(source, roll, ...)
    -- Damage messages can double as payloads in the legacy ruleset. The
    -- notify wrapper restores the private markers for host application.
    if bTagDamageNotice or not rDamageFrame then message = cleanChatRecord(message) end
    PF1AutoDamageCasts.capture(roll, message)
    if message then Data.capture(source, message.text, message.secret) end
    if rResultFrame and roll == rResultFrame.roll then rResultFrame.message = message end
    return message
end

local function cleanResultOutput(previous, secret, source, target, long, short, ...)
    if long then Data.capture(source, long.text, secret or long.secret) end
    return previous(secret, source, target, cleanChatRecord(long), cleanChatRecord(short), ...)
end

local function cleanChatDelivery(previous, message, ...)
    if type(message) == "table" then Data.capture(nil, message.text, message.secret) end
    return previous(cleanChatRecord(message), ...)
end

local function tagDamageNotice(previous, source, target, a, b, c, ...)
    local frame = rDamageFrame
    if frame and (not sameActor(source, frame.source) or not sameTarget(target, frame.target)) then frame = nil end
    local dataKey = Data.rollKey(type(a) == "table" and a) or (frame and Data.rollKey(frame.roll)) or Data.read(c)
    local lease
    if not dataKey and Data.actorId(source) and Data.actorId(target) then
        local id
        id, lease = Data.acquire(nil, "damage notice")
        dataKey = Data.makeKey(id)
    end
    -- Only the native health notification needs the correlation ID. Its
    -- normal chat output and spell/weapon matching keep the same description.
    local function notice(text)
        if frame then
            text = visibleDesc(text)
            if frame.ticket then
                text = string.format("%s [PF1AD %s %s]", text, frame.ticket.damageMarker, frame.ticket.id)
            end
            text = PF1AutoDamageAfter.carryToDamageText(text, frame.roll)
        end
        return Data.tag(text, dataKey)
    end
    if type(c) == "string" then
        c = notice(c)
        if frame and tonumber((...)) then frame.roll.nTotal = tonumber((...)) end
    elseif type(a) == "table" then
        local payload = {}
        for key, value in pairs(a) do payload[key] = value end
        a = payload
        if type(a.sDesc) == "string" then a.sDesc = notice(a.sDesc) end
        if type(a.sDamage) == "string" then a.sDamage = notice(a.sDamage) end
        if dataKey then a.sPF1ADData = dataKey end
        local path, id, trail = PF1AutoDamageAfter.origin(a)
        if enabled() then
            path = path or PF1AutoDamageRecords.damageRecordForRoll(source, a)
            if not id or id == "0" then
                if path and PF1AutoDamageRecords.afterDamageRoute(source, path) then
                    PF1AutoDamageAfter.stamp(a, path, nextId(), trail)
                end
            end
        end
        PF1AutoDamageAfter.rememberNotice(source, target, a)
    end
    if dataKey and bTracksDamage then Data.wait("damage", dataKey, source, target) end
    local ok, result = pcall(previous, source, target, a, b, c, ...)
    if not ok or result == false then Data.unwait("damage", dataKey, source, target) end
    Data.release(lease)
    if not ok then error(result, 0) end
    return result
end

local function sequenceOwnerNode(source)
    if ActorManager.isPC(source) then return ActorManager.getCreatureNode(source) end
    return ActorManager.getCTNode(source)
end

local function damageApplication(source, target, kind, id, targetId)
    if not Session.IsHost or not id then return end
    if kind == "S" and bSequenceReplies then
        local node = sequenceOwnerNode(source)
        local owner = node and DB.getOwner(node)
        local targetKey = targetId or PF1AutoDamageRecords.actorKey(target)
        if owner and owner ~= "" and targetKey ~= "" then
            return { source = source, target = target, targetKey = targetKey, owner = owner, id = id,
                sourceKey = PF1AutoDamageRecords.sourceKey(source) }
        end
    elseif kind == "D" then
        local ticket = damageTicket(kind, id, source, target)
        if ticket then
            return { source = source, target = target, targetKey = ticket.targetKey, ticket = ticket }
        end
    end
end

-- An application acknowledgement can also mean zero damage. Only the
-- original single physical component after native mitigation proves injury.
function classifyInjury(data)
    if not data or data.sType~="damage" or type(data.nAdjustedDamage)~="number" then return "unknown" end
    if data.nAdjustedDamage<=0 then return "blocked" end
    if data.bIgnoreEffects or (data.nTargetedEffectTotal or 0)~=0 then return "ambiguous" end
    local count,physical,other=0,false,false
    for kind,amount in pairs(data.tDamageTypes or {}) do
        count=count+1
        if amount<=0 or kind=="" then return "ambiguous" end
        for word in kind:lower():gmatch("[^, ]+") do
            if word=="piercing" or word=="slashing" or word=="bludgeoning" then physical=true
            elseif word~="magic" and word~="silver" and word~="adamantine" and word~="cold" and word~="iron" then other=true end
        end
        if kind:lower():match("cold") and not kind:lower():match("cold iron") then other=true end
    end
    if count~=1 then return "ambiguous" end
    if not physical then return "unrelated" end
    if other then return "ambiguous" end
    return "injury",data.nAdjustedDamage
end

local verified={}
local function observeHealth(previous,source,target,roll,data,...)
    local frame=rHealthFrame
    local app=rDamageApplication
    if frame and frame.roll==roll and sameActor(source,frame.source) and sameActor(target,frame.target) then
        local status,amount=classifyInjury(data)
        if status=="injury" and not PF1AutoDamageAfter.confirmsInjury(roll,target,amount) then
            status,amount="ambiguous",nil
        end
        local ticket=app and app.ticket
        local row=ticket and ticket.row
        if frame.evidence or (roll.sSubtargetPath or "")~="" or (row and (not row.weapon or row.extra or row.combined))
            or (ticket and ticket.weaponBases and #ticket.weaponBases>1) then
            status,amount="ambiguous",nil
        end
        frame.evidence={status=status,amount=amount}
        if status=="injury" then
            local evidence=frame.evidence
            verified[evidence]={source=ActorManager.getCTNodeName(source),target=ActorManager.getCTNodeName(target),context=frame.context}
            Data.onContextClosed(frame.context,function() verified[evidence]=nil end)
        end
        if app then app.evidence=frame.evidence end
    end
    return previous(source,target,roll,data,...)
end

-- Receipt handles are valid only during the authoritative completion callback.
local injuryReceipts={}
-- Only a live link ticket with a proof from the native host frame can request a handle.
function withInjury(ticket,evidence,fn)
    if not Session.IsHost or tAttempts[ticket.id]~=ticket or ticket.completed or not ticket.receipt
        or evidence~=ticket.receipt.injury or evidence.status~="injury" then return end
    local check=verified[evidence]
    if not check or check.context~=(ticket.evidenceContext or ticket.context) or check.source~=ActorManager.getCTNodeName(ticket.source)
        or check.target~=ActorManager.getCTNodeName(ticket.target) then return end
    local proof={status="injury",amount=evidence.amount,id=nextId(),
        source=ActorManager.getCTNodeName(ticket.source),target=ActorManager.getCTNodeName(ticket.target)}
    injuryReceipts[proof]=PF1AutoDamageRecords.copy(proof)
    local ok,result=pcall(fn,proof)
    injuryReceipts[proof]=nil
    if not ok then error(result,0) end
    return result
end
function verifyInjury(handle)
    local proof=injuryReceipts[handle]
    if Session.IsHost and proof then return PF1AutoDamageRecords.copy(proof) end
end
local function deliverVerdict(callback,key,problem,ticket)
    local verdict=ticket.verdict
    local proof=verdict and verdict.injury
    if not proof or problem or not verdict.hit or proof.status~="injury" then return callback(key,problem,verdict) end
    proof.source=ActorManager.getCTNodeName(ticket.source)
    proof.target=ActorManager.getCTNodeName(ticket.target)
    proof.id=nextId()
    injuryReceipts[proof]=PF1AutoDamageRecords.copy(proof)
    local ok,msg=pcall(callback,key,problem,verdict)
    injuryReceipts[proof]=nil
    if not ok then error(msg,0) end
end

local function finishDamageApplication(application, applied)
    if not application then return end
    local outcome = applied and "applied" or "failed"
    if applied and application.targetKey then
        if not DB.findNode(application.targetKey) then
            outcome = "gone"
        elseif application.downBefore == false then
            outcome = downStatus(application.target) or outcome
        end
    end
    if application.ticket then
        local verdict=application.ticket.verdict
        if verdict then
            verdict.damageApplied=not not applied
            if not application.ticket.row or application.ticket.row.weapon then
                if verdict.injury then verdict.injury={status="ambiguous"}
                else verdict.injury=applied and application.evidence or {status="unknown"} end
            end
        end
        complete(application.ticket, outcome)
    else
        Comm.deliverOOBMessage({ type = sSequenceReply, id = application.id,
            source = application.sourceKey, target = application.targetKey,
            outcome = outcome }, application.owner)
    end
end

local function receiveSequenceReply(msg)
    if Session.IsHost then return end
    local ticket = tDamage[msg.id or ""]
    if not ticket or ticket.damageMarker ~= "S"
        or msg.source ~= ticket.sequence.sourceKey or msg.target ~= ticket.targetKey then return end
    if msg.outcome == "applied" or msg.outcome == "failed" or tPauseOutcomes[msg.outcome] then
        complete(ticket, msg.outcome)
    end
end

-- Called by a host result gate only when the underlying handler was skipped.
function discardRoll(source, target, roll, targetId)
    local tag, id = marker(roll.sDesc or roll.sDamage)
    local ticket = id and tAttempts[id]
    Data.discarded(roll, targetId)
    if tag == "D" or tag == "S" then
        local key = Data.rollKey(roll)
        local _, receipt = Data.acquire(Data.contextOf(key), "discarded application")
        Data.acknowledge("damage", key, source, target, nil, targetId)
        Data.release(receipt)
        if tag == "S" then
            local application = damageApplication(source, target, tag, id, targetId)
            if application then finishDamageApplication(application, true) end
        end
    end
    if ticket and ticket.context == Data.contextOf(Data.rollKey(roll)) then
        ticket.problem = "Native roll discarded"
        complete(ticket, targetId and not DB.findNode(targetId) and "gone" or "failed")
    end
end

local function applyDamage(previous, source, target, a, b, c, ...)
    -- The legacy damage manager passes its text separately. Versions using the
    -- roll object carry the same encoded marker in its description instead.
    local field = type(a) == "table" and (type(a.sDesc) == "string" and "sDesc" or "sDamage")
    local desc = field and a[field] or c
    if rFortification and sameActor(source, rFortification.source) and sameActor(target, rFortification.target)
        and desc == rFortification.desc then
        return previous(source, target, a, b, c, ...)
    end
    local kind, id = marker(desc)
    if not kind and field and a.sPF1ADMarker then kind, id = a.sPF1ADMarker, a.sPF1ADTicketId end
    if Session.IsHost and field then
        if not PF1AutoDamageAfter.claim(source, target, a, kind, id) then return end
        local ticket = damageTicket(kind, id, source, target)
        if ticket and ticket.damageKey and ticket.damageKey ~= Data.rollKey(a) then return end
    end
    local application = damageApplication(source, target, kind, id)
    if application then application.roll=a end
    local ticket = application and application.ticket
    if application and application.targetKey then application.downBefore = downStatus(target) end
    local hidden = type(a) == "table" and (a.bSecret or a.bTower) or a == true
    local frame = PF1AutoDamageAfter.begin(source, target, desc, hidden or (ticket and ticket.bSecret),
        type(a) == "table" and a or nil, b, tonumber((...)))
    if type(desc) == "string" and desc:find("[PF1AD", 1, true) then
        if field then
            a[field] = visibleDesc(desc)
            if type(a.sDamage) == "string" then a.sDamage = visibleDesc(a.sDamage) end
        else c = visibleDesc(desc) end
    end
    if not frame then return previous(source, target, a, b, c, ...) end
    frame.receipt=ticket and ticket.receipt or {}
    local conditional=PF1AutoDamageConditional
    local external=conditional and conditional.snapshot("damage",frame.key,target)
    if external and external.sourceId==PF1AutoDamageRecords.actorKey(source) and external.context==frame.context then
        frame.external=external
        frame.route,frame.path={},external.route.origin
        for k,v in pairs(external.route) do frame.route[k]=v end
        frame.chain=frame.chain or PF1AutoDamageRecords.addToChain(ticket and ticket.chain,"damage",frame.path,true)
    end
    frame.ticket=ticket
    if enabled() and not frame.route and source and PF1AutoDamageLinks and not ActorManager.isPC(source) then
        local component=ticket and ticket.component
        if not ticket and field then
            local _,origin=Data.damageOrigin(frame.key,Data.actorId(source))
            component=origin or (a.sPF1ADDamageProfile and damageComponent(source,a.sPF1ADDamageProfile))
        end
        local route=component and PF1AutoDamageLinks.npc(source,nil,component,nil,"after")
        if route then
            local trail=PF1AutoDamageRecords.addToChain(ticket and ticket.chain,"damage",route.origin)
            if trail then frame.chain,frame.path,frame.route=trail,route.origin,route end
        end
    end
    local function apply(...)
        local old,prior = rDamageApplication,rHealthFrame
        rDamageApplication,rHealthFrame = application,frame
        local ok, result = pcall(Data.scope, frame.context, previous, source, target, a, b, c, ...)
        rDamageApplication,rHealthFrame = old,prior
        if not ok then error(result, 0) end
        return result
    end
    local function done(ok, cancelled)
        finishDamageApplication(application, ok or cancelled)
    end
    if field and (a.sSubtargetPath or "") == "" then
        local api, before = PF1AutoDamageAfter.interested()
        if frame.external and frame.chain then
            return PF1AutoDamageAfter.conditionalApply(frame,ticket,apply,done)
        end
        if api then return PF1AutoDamageAfter.perform(frame, ticket, apply, done, api, before) end
    end
    -- Preserve the native tail for legacy, subtarget and unobserved applications.
    PF1AutoDamageAfter.enter(frame)
    local ok, result = pcall(apply, ...)
    PF1AutoDamageAfter.finish(frame, ok, done)
    if not ok then error(result, 0) end
    return result
end

local function nativeDamageResolved(source, target, roll)
    if type(roll) ~= "table" then return end
    PF1AutoDamageAfter.damageResolved(source, target, roll)
    -- A wrapped application reports after it returns, including when the
    -- ruleset also publishes this event inside the health callback.
    if rDamageApplication and sameActor(source, rDamageApplication.source)
        and sameActor(target, rDamageApplication.target) then return end
    local kind, id = marker(roll.sDesc or roll.sDamage)
    local application = damageApplication(source, target, kind or "D", id or roll.sPF1ADTicketId)
    if application and application.ticket then application.downBefore = application.ticket.downBefore end
    finishDamageApplication(application, true)
end

local function observeDamage(previous, source, target, roll, ...)
    if type(roll) ~= "table" then return previous(source, target, roll, ...) end
    local kind, id = marker(roll.sDesc)
    local ticket = damageTicket(kind, id, source, target)
    if ticket then
        ticket.damageKey = Data.rollKey(roll)
        -- Fortification can rebuild the damage payload from JSON later.
        roll.sPF1ADMarker = kind
    end
    local path, id, trail = PF1AutoDamageAfter.origin(roll)
    local oldDesc, oldId = roll.sDesc, roll.sPF1ADDamageId
    if path and (not id or id == "0") then PF1AutoDamageAfter.stamp(roll, path, nextId(), trail) end
    local old = rDamageFrame
    rDamageFrame = { ticket = ticket, roll = roll, source = source, target = target }
    local ok, result = pcall(previous, source, target, roll, ...)
    rDamageFrame = old
    roll.sDesc, roll.sPF1ADDamageId = oldDesc, oldId
    if ticket and not ok then
        complete(ticket, "failed")
    elseif ticket and not Session.IsHost and not ticket.sequence then
        complete(ticket)
    end
    if not ok then error(result) end
    return result
end

local function observeFortification(previous, defender, attacker, roll, ...)
    -- Some defenses roll with attacker and defender reversed, then apply
    -- damage directly in a local callback. Match the original application text.
    local kind, id = marker(type(roll) == "table" and roll.aType and tonumber(roll.aTotal) and roll.aMessagetext)
    local application = damageApplication(attacker, defender, kind, id)
    local desc = type(roll) == "table" and roll.aMessagetext
    if not application and not PF1AutoDamageAfter.read(desc) and not Data.read(desc) then return previous(defender, attacker, roll, ...) end
    if application and application.targetKey then application.downBefore = downStatus(defender) end
    local frame = PF1AutoDamageAfter.begin(attacker, defender, desc, roll.bTower, nil, roll.aType, tonumber(roll.aTotal))
    roll.aMessagetext = visibleDesc(desc)
    PF1AutoDamageAfter.enter(frame)
    local old, oldFortification = rDamageApplication, rFortification
    rDamageApplication = application or old
    rFortification = { source = attacker, target = defender, desc = roll.aMessagetext }
    local ok, result = pcall(Data.scope, frame and frame.context, previous, defender, attacker, roll, ...)
    rDamageApplication, rFortification = old, oldFortification
    PF1AutoDamageAfter.finish(frame, ok)
    finishDamageApplication(application, ok)
    if not ok then error(result) end
    return result
end

local function addFullTag(roll)
    if not (roll.sDesc or ""):find("[FULL]", 1, true) then roll.sDesc = (roll.sDesc or "") .. " [FULL]" end
end

-- Run one parsed CT component through the same Q ticket as Full Attack.
-- Hold the root through dispatch, including synchronous result callbacks.
function npcReady()
    return Session.IsHost and enabled() and bTracksDamage and not rSequence
end

function awaitingChoice()
    return Session.IsHost and (rPrompt ~= nil or #tPrompts > 0 or (rSequence and rSequence.decision ~= nil)) or false
end

-- Presentation only. The caller already applied the unrepresented delta.
-- The active item's aggregate includes any contribution on the CT effect.
function annotateNPC(roll, offense, weapons)
    if not roll or not offense then return end
    local damage = roll.sType == "damage"
    if not damage and roll.sType ~= "attack" and roll.sType ~= "grapple" then return end
    local item, label = offense.powerAttack, "PA"
    if not (item and item.active) then
        if roll.sType == "grapple" then return end
        item, label = offense.deadlyAim, "DA"
    end
    if not (item and item.active) then return end
    local value = item[damage and "damage" or "attack"]
    if damage and weapons and weapons>1 and type(value)=="number" then value=value*weapons end
    local desc = roll.sDesc or ""
    if type(value) == "number" and not desc:find("["..label..":", 1, true) then
        roll.sDesc = desc .. PF1AutoDamagePlayer.note(label, value)
        local share=item[damage and "representedDamage" or "representedAttack"]
        if type(share)=="number" and share~=0 then roll.nPF1ADReported=share end
    end
end

local function dispatchNPC(source, target, step, full, callback, options)
    if not (options or npcReady()) or not ActorManager.getCTNode(source) or ActorManager.isPC(source)
        or not ActorManager.getCTNode(target) or type(callback) ~= "function" then
        return nil, "NPC dispatch unavailable"
    end
    local manager = PF1AutoDamageRecords.attackManager()
    local attack = PF1AutoDamageRecords.copy(step.attack)
    attack.pf1adDamage = step.damage
    local roll = manager and manager.getRoll(source, attack)
    if not roll or roll.sType ~= "attack" then return nil, "Unsupported native attack" end
    annotateNPC(roll, step.offense)
    if full then addFullTag(roll) end
    if CombatManager.isCTHidden(ActorManager.getCTNode(source)) then roll.bSecret = true end
    local route
    if step.damage and step.damage.clauses and #step.damage.clauses > 0 then route = { damage = step.damage, offense = step.offense } end
    local rows
    if step.extraDamage then
        local apps,why=PF1AutoDamageMechanics.damageApplications(step)
        if not apps then return nil,why end
        rows={}
        for i,app in ipairs(apps) do
            rows[i]={route=app,weapon=#app.weaponBases>0,weaponBases=app.weaponBases,critical=app.critical}
        end
    end
    if step.links then
        if type(step.links)~="table" then return nil,"Invalid NPC links" end
        for _,row in ipairs(step.links) do
            if type(row)~="table" or type(row.value)~="string" then return nil,"Invalid NPC link" end
        end
    end
    if PF1AutoDamageLinks then
        route=PF1AutoDamageLinks.npc(source,route,step,step.links,"hit",options and options.replay) or route
    end
    local id, root = Data.acquire(nil, "NPC dispatch")
    local ticket = newAttempt(source, target, route, step.label, nil, id)
    ticket.externalNPC, ticket.component = true, step
    if rows then
        ticket.targetKey=PF1AutoDamageRecords.actorKey(target)
        ticket.step={damageRows=rows}
        -- Replaying the weapon does not authorize another extra attack benefit.
        ticket.component={attack=step.attack,damage=step.damage,offense=step.offense,label=step.label,
            energyDrain=step.energyDrain,riders=step.riders,noWeaponDamage=step.noWeaponDamage}
    end
    ticket.replay = options and options.replay
    if options and options.secret then roll.bSecret = true end
    if options and options.begin then
        local ok, accepted = pcall(options.begin, id)
        if not ok or not accepted then
            complete(ticket)
            Data.release(root)
            return nil, "Reaction could not begin"
        end
    end
    Data.initializeLink(id, options or {}, function(_, key, problem)
        if problem then tAttempts[ticket.id], tDamage[ticket.id] = nil, nil end
        if ticket.dispatchFailed then return end
        deliverVerdict(callback,key,problem or ticket.problem or (ticket.outcome == "failed" and "Damage application failed" or nil),ticket)
    end)
    setMarker(roll, "Q", ticket.id)
    Data.associate(root, source, roll, target)
    local ok, result = pcall(Data.dispatch, id, ActionsManager.actionDirect, source, "attack", { roll }, { { target } })
    if not ok or result == false or (ticket.replay and not ticket.replay.launched) then
        ticket.problem = "Native NPC dispatch failed"
        ticket.dispatchFailed = ticket.replay ~= nil
        complete(ticket)
    end
    Data.release(root)
    if ticket.dispatchFailed then return nil, ticket.problem end
    return id
end

function linksBusy()
    if PF1AutoDamageConditional and PF1AutoDamageConditional.busy() then return true end
    for _ in pairs(tAttempts) do return true end
    return rSequence~=nil or (Data and Data.hasPendingLinks()) or false
end

function npcVerdictVersion() return 1 end

function executeNPCStep(source, target, step, full, callback)
    return dispatchNPC(source, target, step, full, callback)
end

-- Replay a verified attack or an exact weapon reference held by the original
-- context. A separate child ticket leaves the paused sequence untouched.
function repeatAttack(source, target, context, key, options, callback)
    if not Session.IsHost or not enabled() or not target then return nil, "Attack unavailable" end
    local weapon, component, range = Data.attackFor(context, source, key)
    local request = {}
    for name, value in pairs(options or {}) do request[name] = value end
    request.replay = { range = range, source = Data.actorId(source), target = Data.actorId(target) }
    if not request.replay.target or not ActorManager.getCTNode(target) then return nil, "Missing attack target" end
    if weapon then
        local sheet = ActorManager.getCreatureNode(source)
        if not sheet then return nil, "Weapon owner missing" end
        local root = DB.getPath(sheet) .. "."
        if weapon:sub(1,#root) ~= root then return nil, "Weapon owner changed" end
        return executeLink(source, target, "attack:" .. weapon:sub(#root+1), request, callback)
    end
    if component and bTracksDamage then
        local single = PF1AutoDamageRecords.copy(component)
        single.offense = nil -- A fresh replay has no new component evaluation.
        single.attack.modifier = single.attack.pf1adFirst or single.attack.modifier
        single.attack.order, single.attack.count = 1, 1
        return dispatchNPC(source, target, single, false, function(id, why)
            if callback then callback(nil, id, why) end
        end, request)
    end
    return nil, "No verified attack component"
end

function showSequencePause(sequence)
    local decision = sequence.decision
    if rSequence ~= sequence or not decision or decision.window then return end
    local ok, window = pcall(Interface.openWindow, "pf1ad_full_attack_pause", "")
    if ok and window and window.loadPause then
        decision.window = window
        local loaded = pcall(window.loadPause, decision.id, decision.targetName, #sequence.steps - sequence.index + 1,
            decision.outcome)
        if loaded then return end
        decision.window = nil
    end
    tell("Full Attack paused. Use /autofullattack next to reopen the choice or /autofullattack stop to cancel.")
end

function dragSequenceTarget(id, drag)
    local sequence = rSequence
    local decision = sequence and sequence.decision
    if not decision or decision.id ~= id then return false end
    local roll = { sType = sRetargetDrag, sDesc = "Choose New Target", aDice = {}, nMod = 0 }
    ActionsManager.performMultiAction(drag, sequence.source, sRetargetDrag, { roll })
    drag.setSlot(1)
    drag.setMetaData(sRetargetDrag, id)
    return true
end

function answerSequence(id, action, target, alreadyClosing)
    local sequence = rSequence
    local decision = sequence and sequence.decision
    if not decision or id ~= decision.id then return end
    if action == "cancel" then
        rSequence = nil
        tell("The remaining attacks were canceled.")
    elseif action == "continue" or action == "retarget" then
        local hint
        if action == "continue" then
            local node = DB.findNode(decision.targetKey)
            target = node and ActorManager.resolveActor(node)
            hint = "The original target has left the Combat Tracker. Choose a new target or cancel."
        else
            if not target or not ActorManager.getCTNode(target)
                or PF1AutoDamageRecords.actorKey(target) == decision.targetKey then
                target = nil
            end
            hint = "Drag and drop onto a different token or Combat Tracker entry."
        end
        if not target then
            if decision.window then decision.window.setHint(hint) end
            return
        end
        sequence.fixedTarget = target
    else
        return
    end
    sequence.decision = nil
    if decision.window and not alreadyClosing then decision.window.close() end
    if rSequence == sequence then defer(function() PF1AutoDamage.advance(sequence) end) end
end

function advance(sequence)
    if rSequence ~= sequence or sequence.current or sequence.decision then return end
    local step = sequence.steps[sequence.index]
    if not step then rSequence = nil; return end
    if not DB.findNode(sequence.sourceKey) then
        rSequence = nil
        tell("The attacker has left the Combat Tracker. Full Attack stopped.")
        return
    end
    if step.componentId and EffectManager and EffectManager.isDelayedUpdate and EffectManager.isDelayedUpdate()
        and GameManager and GameManager.addEventFunction then
        sequence.waitingEffects=true
        return
    end
    sequence.waitingEffects=nil
    if step.grant then
        local ok,active=pcall(PF1AutoDamageBuilder.hasted,sequence.source)
        if not ok then tell("Unable to verify Haste. Skipping bonus attack.") end
        if not ok or not active then
            sequence.index=sequence.index+1
            return PF1AutoDamage.advance(sequence)
        end
    end
    -- A native drop names its target for the whole batch. The target list can
    -- be empty or point somewhere else, and active initiative is unrelated.
    local target = sequence.fixedTarget or sequence.firstTarget or selectedTarget(sequence.source)
    sequence.firstTarget = nil
    if sequence.fixedTarget and not ActorManager.getCTNode(target) then
        rSequence = nil
        tell("The target has left the Combat Tracker. Full Attack ended.")
        return
    end
    if not target then
        if not sequence.paused then tell("Select one target for the attacker, then use /autofullattack next.") end
        sequence.paused = true
        return
    end
    sequence.paused = false
    local route = step.route
    if step.damage and step.damage.clauses and #step.damage.clauses > 0 then route = { damage = step.damage, offense = step.offense } end
    local roll = step.roll
    if step.componentId then
        local ok, built = pcall(function()
            local action = PF1AutoDamageBuilder.attack(sequence.source,step)
            local manager = PF1AutoDamageRecords.attackManager()
            -- Dispatch the current native action, not a type predicted at compile time.
            local native
            if action.cm and manager.getGrappleRoll then
                native = manager.getGrappleRoll(sequence.source,action)
                if native then
                    native.tActionTags = native.tActionTags or action.tActionTags
                    native.bWeapon = action.bWeapon
                end
            else
                native = manager.getRoll(sequence.source,action)
            end
            if not native then error("Could not build native roll for "..step.label) end
            if isSkillCheck(native) then error("Attack Check replacement unavailable in routines: "..step.label) end
            step.maneuver = native.sType=="grapple"
            if not step.maneuver and (action.cm or native.sType~="attack") then
                error("Unexpected native roll for "..step.label..": "..tostring(native.sType))
            end
            if step.maneuver and not tResultHooks.grapple then error("Native maneuver handler unavailable") end
            if step.link=="inherit" and not step.damageRows then route=PF1AutoDamageBuilder.inherited(sequence.source,step) end
            if step.damageRows and #step.damageRows>0 then
                route={kind="damage",label=tostring(#step.damageRows).." damage actions"}
            end
            if sequence.steps.full then addFullTag(native) end
            return native
        end)
        if not ok then rSequence=nil; tell(tostring(built)); return end
        roll=built
    end
    if not roll then
        local attack = PF1AutoDamageRecords.copy(step.attack)
        attack.pf1adDamage = step.damage
        local manager = PF1AutoDamageRecords.attackManager()
        if manager then roll = manager.getRoll(sequence.source, attack) end
        local ct = ActorManager.getCTNode(sequence.source)
        if roll and CombatManager.isCTHidden and CombatManager.isCTHidden(ct) then roll.bSecret = true end
    end
    if not roll then
        rSequence = nil
        tell("The native attack could not be built. Full Attack stopped.")
        return
    end
    if step.attack then
        annotateNPC(roll, step.offense)
        if PF1AutoDamageLinks then route=PF1AutoDamageLinks.npc(sequence.source,route,step,step.links) or route end
    end
    local ticket = newAttempt(sequence.source, target, route, step.label, sequence)
    ticket.startedDown = downStatus(target)
    ticket.step = step.componentId and step or nil
    ticket.producer = step.weaponPath
    ticket.component = step.attack and step.damage and step or (route and route.component)
    ticket.swing = sequence.index
    Data.initializeLink(ticket.context, {}, function(_, _, problem) endSwing(ticket, problem) end)
    if step.weaponPath then
        local trail = PF1AutoDamageAfter.chain(roll.sDesc)
        local reason
        ticket.chain, reason = PF1AutoDamageRecords.addToChain(trail, "attack", step.weaponPath, true)
        if not ticket.chain then
            warnChain(reason)
            ticket.route = nil
        end
    end
    sequence.index = sequence.index + 1
    sequence.current = ticket
    if not ActorManager.isPC(sequence.source) then addFullTag(roll) end
    setMarker(roll, "Q", ticket.id)
    Data.associate(ticket.lease, sequence.source, roll, target)
    local ok, err = pcall(ActionsManager.actionDirect, sequence.source, roll.sType, { roll }, { { target } })
    if not ok or err == false then
        rSequence = nil
        complete(ticket)
        tell("The native attack roll failed. Full Attack stopped.")
        if Debug and Debug.console then Debug.console("PF1 Auto Damage", err) end
    end
end

local function startSequence(source, steps, firstTarget, fixedTarget)
    if rSequence then tell("Finish the current Full Attack or use /autofullattack stop."); return end
    rSequence = { id = nextId(), source = source, sourceKey = PF1AutoDamageRecords.sourceKey(source), steps = steps,
        index = 1, firstTarget = firstTarget, fixedTarget = fixedTarget }
    PF1AutoDamage.advance(rSequence)
end

function runBuilder(source,record,dropped,selection)
    if not Session.IsHost or not npcReady() then return nil,"Enable Auto Damage and finish any active Full Attack." end
    if PF1CombatRewind and PF1CombatRewind.isRestoring and PF1CombatRewind.isRestoring() then return nil,"Restoring combat" end
    if not source or not ActorManager.isPC(source) or not ActorManager.getCTNode(source) then return nil,"Add the PC to the tracker." end
    local target=dropped or selectedTarget(source)
    if not target or not ActorManager.getCTNode(target) then return nil,"Select exactly one tracker target." end
    local steps,why=PF1AutoDamageBuilder.compile(source,record,selection)
    if not steps then return nil,why end
    if not selection then PF1AutoDamageBuilder.grant(source,steps) end
    startSequence(source,steps,nil,target)
    return true,"Started routine"
end

local function canAutomateNPC(source)
    return source and not ActorManager.isPC(source) and PF1AutoDamageRecords.sourceKey(source) ~= ""
end

local function nativeAttackRoute(source, roll)
    local tag, id = marker(roll.sDesc)
    local route, label = routeFor(source, tag, id)
    if route or (tag and tag ~= "N") then return route, label end
    local ok, parsed, parsedLabel = pcall(PF1AutoDamageRecords.npcRouteForRoll, source, roll)
    if ok then return parsed, parsedLabel end
end

local function sequenceNative(source, rolls, target)
    if not enabled() or not bTracksDamage or not source or PF1AutoDamageRecords.sourceKey(source) == ""
        or type(rolls) ~= "table" or #rolls < 2 or not target then return false end
    if not Session.IsHost then
        local node = sequenceOwnerNode(source)
        if not bSequenceReplies or not node or not DB.isOwner(node) then return false end
    end
    local steps = {}
    local hasDamage = false
    for _, roll in ipairs(rolls) do
        if roll.sType ~= "attack" or isSkillCheck(roll) or roll.bSpell == true
            or PF1AutoDamageCasts.read(roll.sDesc) or PF1AutoDamageCasts.origin(roll) then return false end
        local tag, id = marker(roll.sDesc)
        if not tag and ActorManager.isPC(source) then tag, id = identifyAttack(source, roll, false) end
        local weaponPath = tag == "W" and id
        if tag and tag ~= "W" and tag ~= "N" then return false end
        if weaponPath and PF1AutoDamageRecords.attackPhase(weaponPath) ~= "attack" then return false end
        local route, label
        if weaponPath then
            route, label = routeFor(source, tag, id)
        elseif not ActorManager.isPC(source) then
            route, label = nativeAttackRoute(source, roll)
        end
        if route then hasDamage = true end
        steps[#steps + 1] = { roll = PF1AutoDamageRecords.copy(roll), route = route, label = label, weaponPath = weaponPath }
    end
    if not hasDamage then return false end
    startSequence(source, steps, nil, target)
    return true
end

local function droppedNPC(source, rolls)
    -- The encoded source normally survives CoreRPG's drag decoding. When all
    -- roll markers agree, they also identify the original CT entry in case a
    -- targeting extension replaced the decoded source during transport.
    local sourceKey
    for _, roll in ipairs(rolls) do
        local tag, id = marker(roll.sDesc)
        local profile = tag == "N" and tProfiles[id]
        if not profile or profile.sourceKey == "" then return source end
        if sourceKey and sourceKey ~= profile.sourceKey then return nil end
        sourceKey = profile.sourceKey
    end
    if sourceKey and PF1AutoDamageRecords.sourceKey(source) ~= sourceKey then
        local node = DB.findNode(sourceKey)
        return node and ActorManager.resolveActor(node)
    end
    return source
end

function dragRoutine(record,drag,selection)
    local sheet=DB.getChild(record,"...")
    if not sheet or not (Session.IsHost or DB.isOwner(sheet)) then return false end
    local roll={sType=sRoutineDrag,sDesc=DB.getValue(record,"name","Full Attack"),aDice={},nMod=0}
    ActionsManager.performMultiAction(drag,ActorManager.resolveActor(sheet),sRoutineDrag,{roll})
    drag.setSlot(1)
    drag.setMetaData(sRoutineDrag,DB.getPath(record)..(selection and " "..selection or ""))
    return true
end

local function nativeDrop(previous, drag, target, ...)
    local kind = drag and drag.getType()
    if kind==sRoutineDrag then
        local slot=drag.getSlot()
        drag.setSlot(1)
        local path=drag.getMetaData(sRoutineDrag)
        drag.setSlot(slot)
        local base,selection=(path or ""):match("^(.-) (id%-%d+:%d+)$")
        path=base or path
        local record=path and path:match("^charsheet%.[%w_%-]+%.pf1ad_routines%.id%-%d+$") and DB.findNode(path)
        if record and target and ActorManager.getCTNode(target) then
            PF1AutoDamageUI.run(record,target,selection)
        end
        return true
    end
    if kind == sRetargetDrag then
        -- The native combat drop supplies the token's or row's actor. The
        -- drag only changes the queued target. It carries no attack dice.
        local slot = drag.getSlot()
        drag.setSlot(1)
        local id = drag.getMetaData(sRetargetDrag)
        drag.setSlot(slot)
        PF1AutoDamage.answerSequence(id, "retarget", target)
        return true
    end
    -- CoreRPG's drop handler can dispatch directly through actionRoll, so the
    -- actionDirect wrapper on its own does not see every targeted drag.
    if enabled() and (kind == "attack" or (not Session.IsHost and kind=="effect"))
        and target and ActorManager.getCTNode(target) and ActionsManager.decodeActionFromDrag then
        local slot = drag.getSlot and drag.getSlot()
        local ok, encoded, rolls = pcall(ActionsManager.decodeActionFromDrag, drag, false)
        if slot and drag.setSlot then drag.setSlot(slot) end
        if ok and type(rolls) == "table" and #rolls > 0 then
            local source = droppedNPC(encoded, rolls)
            if not Session.IsHost and PF1AutoDamageLinks and PF1AutoDamageLinks.request(source,rolls,{target}) then return true end
            if sequenceNative(source, rolls, target) then return true end
            if Session.IsHost and canAutomateNPC(source) then
                local roll = #rolls == 1 and rolls[1]
                if roll and roll.sType == "attack" and not isSkillCheck(roll) then
                    local tag, id = marker(roll.sDesc)
                    local route, label = nativeAttackRoute(source, roll)
                    -- An ordinary, marked single attack uses the stock drop.
                    -- Re-enter through native actionDirect only if a drop
                    -- needs its original source or an unambiguous profile recovered.
                    if route and (source ~= encoded or not routeFor(source, tag, id)) then
                        setMarker(roll, "N", rememberProfile(source, route, label))
                        ActionsManager.actionDirect(source, "attack", { roll }, { { target } })
                        return true
                    end
                end
            end
        end
    end
    return previous(drag, target, ...)
end

local function nativeMultiAction(previous, drag, source, kind, rolls, ...)
    if not drag and kind == "cast" and rLinkedCast then
        local context = rLinkedCast
        if not sameActor(source, context.source) then return false end
        PF1AutoDamageCasts.prepare(source, rolls, spellActionPath("cast"), context.chain)
        for _, roll in ipairs(rolls) do
            roll.bSecret = roll.bSecret or context.secret
            roll.bTower = roll.bTower or context.tower
        end
        if context.begin and not context.begin() then return false end
        context.launched = true
        return ActionsManager.actionDirect(source, kind, rolls, { { context.target } })
    end
    PF1AutoDamageCasts.prepare(source, rolls, spellActionPath("cast"))
    if kind == "attack" then prepareAttackGroup(source, nil, rolls) end
    prepareDamageGroup(source, nil, rolls)
    if not drag and not Session.IsHost and (kind=="attack" or kind=="effect") and PF1AutoDamageLinks
        and PF1AutoDamageLinks.request(source,rolls) then return end
    if not drag and kind == "attack" and source and (...) == nil
        and sequenceNative(source, rolls, automaticTarget(source)) then return end
    return previous(drag, source, kind, rolls, ...)
end

local function explicitTarget(targets)
    if type(targets) ~= "table" then return end
    if #targets == 0 then
        if ActorManager.getCTNode(targets) then return targets end
    elseif #targets == 1 then
        return explicitTarget(targets[1])
    end
end

local function nativeDirect(previous, source, kind, rolls, targets, ...)
    -- Preserve exact explicit targets when a stock control launches the batch
    -- directly. Mixed action types, multiple targets, and other callers pass through.
    if kind == "cast" and rLinkedCast and not rLinkedCast.launched and type(rolls) == "table" then
        if not sameActor(source, rLinkedCast.source) then return false end
        PF1AutoDamageCasts.prepare(source, rolls, spellActionPath("cast"), rLinkedCast.chain)
        for _, roll in ipairs(rolls) do
            roll.bSecret = roll.bSecret or rLinkedCast.secret
            roll.bTower = roll.bTower or rLinkedCast.tower
        end
        targets = { { rLinkedCast.target } }
        if rLinkedCast.begin and not rLinkedCast.begin() then return false end
        rLinkedCast.launched = true
    else
        PF1AutoDamageCasts.prepare(source, rolls, spellActionPath("cast"))
    end
    if type(rolls) == "table" and #rolls == 1 then
        if rResultFrame then noteFollowUp(source, targets, rolls[1]) end
        PF1AutoDamageCasts.noteFollowUp(source, targets, rolls[1])
    end
    if not Session.IsHost and (kind=="attack" or kind=="effect") and PF1AutoDamageLinks
        and PF1AutoDamageLinks.request(source,rolls,targets) then return end
    if kind == "attack" and source and type(rolls) == "table" and #rolls > 1 and (...) == nil then
        local target = targets and explicitTarget(targets)
        if not targets then target = automaticTarget(source) end
        if sequenceNative(source, rolls, target) then return end
    end
    if kind == "attack" then prepareAttackGroup(source, targets, rolls) end
    prepareDamageGroup(source, targets, rolls)
    return previous(source, kind, rolls, targets, ...)
end

local function choose(heading, detail, help, options, selected, button, callback)
    local existing = Interface.findWindow("pf1ad_choose_damage", "")
    if existing then existing.close() end
    local window = Interface.openWindow("pf1ad_choose_damage", "")
    if window then window.loadChoices(heading, detail, help, options, selected, button, callback) end
end

function chooseLink(options, callback)
    local existing = Interface.findWindow("pf1ad_pick_link", "")
    if existing then existing.close() end
    local window = Interface.openWindow("pf1ad_pick_link", "")
    if window then window.loadLinks(options, callback) end
end

function editLink(node)
    if not node or DB.isReadOnly(node) then return end
    if not PF1AutoDamageRecords.recordKind(node) then return end
    local existing = Interface.findWindow("pf1ad_action_links", "")
    if existing then existing.close() end
    local window = Interface.openWindow("pf1ad_action_links", "")
    if window then window.loadLinks(node) end
end

local function chooseRoutine(choices, source)
    choose("NPC Full Attack", ActorManager.getDisplayName(source), "Choose one attack routine from the stat block.",
        choices, nil, "Roll Attacks", function(choice) PF1AutoDamage.runRoutine(source, choice) end)
end

function runRoutine(source, choice)
    if not choice then return end
    local target = selectedTarget(source)
    if not target then tell("Target exactly one creature with the NPC before rolling."); return end
    startSequence(source, choice.steps, target)
end

local function fullAttack(_, parameter)
    if not bReady then tell("Native attack or damage hooks are unavailable. Check the console."); return end
    local command = (parameter or ""):match("^%s*(.-)%s*$"):lower()
    if command == "stop" then
        local sequence = rSequence
        if not sequence then return end
        if sequence.decision then
            PF1AutoDamage.answerSequence(sequence.decision.id, "cancel")
            return
        end
        rSequence = nil
        if rPrompt and sequence.current == rPrompt then PF1AutoDamage.answer(rPrompt.id, false) end
        if sequence.current then Data.cancel(sequence.current.context) end
        complete(sequence.current)
        tell("Full Attack stopped.")
        return
    end
    if command == "next" then
        if not rSequence then return end
        if rSequence.decision then PF1AutoDamage.showSequencePause(rSequence); return end
        if rPrompt and rSequence.current == rPrompt then
            tell("Choose Roll Damage or Skip in the confirmation first.")
            return
        end
        -- Recovery for canceled dice or another extension handling the rest of
        -- a roll without the native callback. The in-flight hit will not reroll.
        if rSequence.current then
            local ticket = rSequence.current
            if Data.blocked(ticket.context) then
                tell("Resolve the pending reaction or save before advancing the Full Attack.")
                return
            end
            rSequence.current = nil
            Data.cancel(ticket.context)
            complete(ticket)
            defer(function() PF1AutoDamage.advance(ticket.sequence) end)
        else
            PF1AutoDamage.advance(rSequence)
        end
        return
    end
    if not Session.IsHost then tell("The GM starts NPC Full Attacks."); return end
    if rSequence then tell("Finish the current Full Attack or use /autofullattack stop."); return end
    local node = CombatManager.getActiveCT and CombatManager.getActiveCT()
    if not node and CombatManager.getCombatantNodes then
        for _, entry in pairs(CombatManager.getCombatantNodes()) do
            if DB.getValue(entry, "active", 0) == 1 then node = entry; break end
        end
    end
    local source = node and ActorManager.resolveActor(node)
    if not source or ActorManager.isPC(source) then tell("Activate the NPC in the Combat Tracker first."); return end
    if not selectedTarget(source) then tell("Target exactly one creature with the NPC before rolling."); return end
    local choices = PF1AutoDamageRecords.fullAttackChoices(source)
    if #choices == 0 then
        tell("The ruleset could not read a Full Attack routine from this NPC.")
    elseif #choices == 1 then
        PF1AutoDamage.runRoutine(source, choices[1])
    else
        chooseRoutine(choices, source)
    end
end

local function hookResult(kind, callback)
    if type(ActionsManager.registerResultHandler) ~= "function" then return false end
    local previous = ActionsManager.getResultHandler and ActionsManager.getResultHandler(kind)
    if type(previous) ~= "function" then return false end
    if tResultHooks[kind] then return true end
    local function handler(...) return callback(previous, ...) end
    ActionsManager.registerResultHandler(kind, handler)
    tResultHooks[kind] = handler
    return true
end

local function showStatus()
    local state = bReady and "Ready" or "The native attack result or damage builder is unavailable"
    if sStartupError then state = "Initialization stopped: " .. sStartupError
    elseif not sSessionKey then state = "Loaded, waiting for tabletop initialization" end
    tell(state .. ". Auto Damage on Hit is " .. mode() .. ".")
    if sDamageManager then tell("Native damage builder " .. sDamageManager .. ".") end
    local current = ActionsManager and ActionsManager.getResultHandler and ActionsManager.getResultHandler("attack")
    if bReady and tResultHooks.attack and current ~= tResultHooks.attack then
        tell("The attack handler changed after Auto Damage started.")
    end
    if bReady and not bTracksDamage then tell("Pre-hit HP will be captured from the damage notification when available.") end
    if PF1AutoDamageAfter.status() then tell(PF1AutoDamageAfter.status()) end
    if sLastAttack then tell(sLastAttack) end
end

function onInit()
    if bStatusRegistered then return end
    Comm.registerSlashHandler("pf1adstatus", showStatus, "Show Auto Damage status and the latest hit decision")
    bStatusRegistered = true
end

local function install()
    -- A hotkey might preserve a native NPC die roll across sessions. Distinct
    -- IDs prevent its old profile slot from naming a new attack's damage.
    sSessionKey = string.format("%06x%06x", math.random(0, 0xffffff), math.random(0, 0xffffff))
    Data = PF1AutoDamageData
    local label = "option_label_PF1AD_MODE"
    if OptionsManager.registerOptionData then
        OptionsManager.registerOptionData({ sKey = "PF1AD_MODE", sGroupRes = "option_header_game",
            sLabelRes = label, sType = "option_entry_cycler",
            tCustom = { labelsres = "option_val_PF1AD_ask|option_val_PF1AD_always|option_val_PF1AD_off",
                values = "ask|always|off", default = "ask" } })
    elseif OptionsManager.registerOption2 then
        OptionsManager.registerOption2("PF1AD_MODE", false, "option_header_game", label,
            "option_entry_cycler", { labels = "option_val_PF1AD_always|option_val_PF1AD_off", values = "always|off",
                baselabel = "option_val_PF1AD_ask", baseval = "ask", default = "ask" })
    end
    Comm.registerSlashHandler("autofullattack", fullAttack, "Roll the active NPC's Full Attack with linked damage")
    if not ActionsManager or not ActionsManager.actionDirect then return end
    local damage = PF1AutoDamageRecords.damageManager()
    local attack = PF1AutoDamageRecords.attackManager()
    local nativeEvents = GameManager and GameManager.addEventFunction
    -- Share the ticket result phase without changing the native roll type.
    hookResult("grapple",function(previous,source,target,roll,...)
        if roll and marker(roll.sDesc)=="Q" then
            return observeResult(previous,"attack",source,target,roll,...)
        end
        return previous(source,target,roll,...)
    end)
    local pendingEffects={}
    if nativeEvents then
        GameManager.addEventFunction("onEffectDelayedUpdateComplete",function()
            if EffectManager.isDelayedUpdate and EffectManager.isDelayedUpdate() then return end
            local pending=pendingEffects
            pendingEffects={}
            for _,resume in ipairs(pending) do resume() end
        end)
    end
    hookResult("effect",function(previous,source,target,roll,...)
        local value=previous(source,target,roll,...)
        local path=roll and roll.sPF1ADEffect
        local context=Data.getActiveContext()
        local function follow()
            if path and source and target and enabled() and Session.IsHost then
                local route=PF1AutoDamageRecords.characterRoute(source,path)
                local trail=PF1AutoDamageRecords.addToChain(roll.sPF1ADTrail,"effect",path,true)
                if route and trail then
                    PF1AutoDamage.launchLinked(source,target,route,trail,roll.bSecret,roll.bTower,nil,context)
                end
            end
        end
        if context and path and nativeEvents and EffectManager.isDelayedUpdate and EffectManager.isDelayedUpdate() then
            local lease=Data.retain(context)
            table.insert(pendingEffects,function()
                if Data.isActive(context) then
                    local ok,why=pcall(follow)
                    Data.release(lease)
                    if not ok then tell(tostring(why)) end
                end
            end)
        else follow() end
        return value
    end)
    wrap(ActionEffect,"getRoll",function(previous,source,action,...)
        local roll=previous(source,action,...)
        local path=spellActionPath("effect")
        if roll and path and PF1AutoDamageRecords.characterRoute(source,path) then roll.sPF1ADEffect=path end
        return roll
    end)
    local attackReady = hookResult("attack", function(previous, ...) return observeResult(previous, "attack", ...) end)
    bReady = damage and (attackReady or nativeEvents) and true or false
    if not bReady then
        if Debug and Debug.console then Debug.console("PF1 Auto Damage: Native attack/damage adapter is unavailable.") end
        Data.install()
        return
    end
    if OOBManager and OOBManager.registerOOBMsgHandler and Comm.deliverOOBMessage then
        OOBManager.registerOOBMsgHandler(sSequenceReply, receiveSequenceReply)
        bSequenceReplies = true
    end
    local retargetAction = { sIcon = "action_attack", sTargeting = "each", bUseModStack = false }
    if GameManager and GameManager.addAction then
        GameManager.addAction(sRoutineDrag, PF1AutoDamageRecords.copy(retargetAction))
        GameManager.addAction(sRetargetDrag, retargetAction)
    elseif GameSystem and GameSystem.actions then
        GameSystem.actions[sRoutineDrag] = PF1AutoDamageRecords.copy(retargetAction)
        GameSystem.actions[sRetargetDrag] = retargetAction
    end
    if ActionsManager.registerResultHandler then
        ActionsManager.registerResultHandler(sRoutineDrag, function() end)
        ActionsManager.registerResultHandler(sRetargetDrag, function() end)
    end
    sDamageManager = damage == ActionDamageD20 and "ActionDamageD20" or "ActionDamage"
    -- Supplemental defenses and HP callbacks vary by ruleset and extension.
    -- Register each available stage without disabling ordinary hits when a
    -- helper is absent. A required but unobserved defense stays unresolved.
    for _, kind in ipairs({ "critconfirm", "misschance" }) do
        hookResult(kind, function(previous, ...) return observeResult(previous, kind, ...) end)
    end
    for _, kind in ipairs({ "damage", "spdamage" }) do hookResult(kind, observeDamage) end
    hookResult("fortification", observeFortification)
    wrap(ActionsManager, "roll", launchFollowUp)
    if damage == ActionDamageD20 then
        wrap(ActionAttackCore, "getCritState", readCritical)
        wrap(ActionsManager, "applyModifiers", applyModernModifiers)
        wrap(EffectManager, "buildEffectDiceModOutput", effectOutput)
        -- Current d20 damage is sent as a roll object. The host applies it
        -- through ActionHealthD20 for both weapon and spell damage.
        wrap(ActionHealthD20, "onPostApplyResolve", observeHealth)
        bTracksDamage = wrap(ActionHealthD20, "apply", applyDamage)
    else
        wrap(attack, "isCrit", readCritical)
        wrap(damage, "setupModRoll", setupAutoCritical)
    end
    if not bTracksDamage then bTracksDamage = wrap(damage, "applyDamage", applyDamage) end
    wrap(attack, "getRoll", markAttack)
    wrap(attack, "onAttackResolve", observeNativeResolve)
    wrap(CharManager, "getWeaponAttackRollStructures", linkWeapon)
    wrap(CharManager, "getWeaponDamageRollStructures", linkWeaponDamage)
    wrap(SpellManager, "getSpellAction", linkCast)
    wrap(SpellManager, "onSpellAction", observeSpellAction)
    wrap(damage, "getRoll", markDamage)
    wrap(CombatManager2, "parseAttackLine", pairNPCRecords)
    wrap(ActionsManager, "performMultiAction", nativeMultiAction)
    wrap(ActionsManager, "actionDirect", nativeDirect)
    wrap(ActionsManager, "actionDrop", nativeDrop)
    bTagDamageNotice = wrap(damage, "notifyApplyDamage", tagDamageNotice)
    wrap(ActionsManager, "createActionMessage", cleanActionMessage)
    wrap(ActionsManager, "outputResult", cleanResultOutput)
    -- Final delivery catches descriptions rebuilt after createActionMessage.
    -- Some older engines do not allow writes to the built-in Comm package.
    pcall(wrap, Comm, "deliverChatMessage", cleanChatDelivery)
    pcall(wrap, Comm, "addChatMessage", cleanChatDelivery)
    if nativeEvents then
        GameManager.addEventFunction("onEffectDelayedUpdateComplete",function()
            local sequence=rSequence
            if sequence and sequence.waitingEffects then
                sequence.waitingEffects=nil
                defer(function() PF1AutoDamage.advance(sequence) end)
            end
        end)
        GameManager.addEventFunction("onActionPostTargeting", prepareAttackGroup)
        GameManager.addEventFunction("onActionPostTargeting", prepareDamageGroup)
        GameManager.addEventFunction("onAttackPostResolve", rememberNativeResult)
        GameManager.addEventFunction("onDamagePostResolve", nativeDamageResolved)
        GameManager.addEventFunction("onPF1AttackCheckResolved", skillCheckResolved)
    end
    Data.install()
end

function onTabletopInit()
    onInit()
    if sSessionKey then return end
    local ok, err = pcall(install)
    if not ok then
        bReady = false
        sStartupError = tostring(err)
        if Debug and Debug.console then Debug.console("PF1 Auto Damage", err) end
    end
end
