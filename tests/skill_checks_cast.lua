-- Exercise the extension's save, dispatch and resolution hooks with a small
-- model of the shared 3.5E/PFRPG Cast Action and result registry.
local action = { type = "cast", atktype = "rtouch", ["...name"] = "Test spell" }
local pending, receive, request
local handlers, rolls, verdicts = {}, {}, {}
local source, target = {}, {}
local actionPath = "charsheet.id-00001.spellset.id-00001.actions.id-00001"

local function noop() end
local env = setmetatable({
    Session = { IsHost = true },
    DB = {
        getValue = function(node, field, default) return node and node[field] or default end,
        setValue = function(node, field, _, value) node[field] = value end,
        getPath = function() return actionPath end,
        findNode = function(path) if path == actionPath then return action end end,
        getChild = noop,
    },
    Comm = { addChatMessage = noop, deliverChatMessage = noop },
    OOBManager = { registerOOBMsgHandler = function(_, callback) receive = callback end },
    ActionsManager = {
        registerResultHandler = function(kind, handler) handlers[kind] = handler end,
        getResultHandler = function(kind) return handlers[kind] end,
        createActionMessage = function() return {} end,
        performMultiAction = function(_, _, _, batch) rolls = batch end,
    },
    ActorManager = {
        isPC = function() return true end,
        getCreatureNode = function(actor) return actor end,
        getDisplayName = function() return "Defender" end,
    },
    ActorManager35E = { getAbilityBonus = function(_, stat) return stat == "dexterity" and 4 or 2 end },
    PF1CheckEffects = {
        read = function() return {} end, validate = function() return true end,
        save = function() return true end, hasFeint = function() return false end, apply = noop,
    },
    GameManager = {
        callEventFunctions = function(event, _, _, result)
            assert(event == "onPF1AttackCheckResolved" and result.sRecordPath == actionPath)
            verdicts[#verdicts + 1] = result.sResult
        end,
    },
    ActionAttack = {
        getRoll = function(_, data)
            return { sType = "attack", sDesc = data.touch and "[TOUCH]" or "Attack",
                nMod = data.modifier, sRange = data.range, aDice = { "d20" } }
        end,
    },
}, { __index = _G })
handlers.attack = noop

local spell = {}
env.SpellManager = spell
function spell.getCastActionData(node, data)
    local kind = node.atktype
    local ranged = kind == "ranged" or kind == "rtouch"
    local stat = ranged and "dexterity" or "strength"
    return { type = "cast", atktype = kind, range = ranged and "R" or "M",
        touch = kind == "rtouch", modifier = 3 + env.ActorManager35E.getAbilityBonus(data.rActor, stat),
        stat = stat, label = "Test spell" }
end
function spell.getSpellAction(actor, node)
    return spell.getCastActionData(node, { rActor = actor })
end
function spell.onSpellAction(drag, node, subRoll)
    local data = spell.getSpellAction(source, node, subRoll)
    local batch = {}
    if not subRoll then batch[#batch + 1] = { sType = "cast" } end
    if (not subRoll or subRoll == "atk") and data.atktype ~= "" then
        batch[#batch + 1] = env.ActionAttack.getRoll(source, data)
    end
    if not subRoll then batch[#batch + 1] = { sType = "castclc" } end
    env.ActionsManager.performMultiAction(drag, source, nil, batch)
end
function spell.getActionAttackText(node)
    return node.atktype
end

local function loadManager(name)
    local manager = setmetatable({}, { __index = env })
    local file = "extensions/PF1-Skill-Checks/src/scripts/manager_pf1_" .. name .. ".lua"
    setfenv(assert(loadfile(file)), manager)()
    return manager
end
env.PF1FG = loadManager("fg")
env.PF1SkillRolls = loadManager("skill_rolls")
env.PF1CheckFormula = loadManager("check_formula")
local checks = loadManager("attack_checks")
checks.onTabletopInit()

local function modeIndex(modes, key)
    for index, mode in ipairs(modes) do
        if mode.key == key then return index - 1 end
    end
    error("Missing check mode " .. key)
end

-- Hold the callbacks until the test supplies the final native roll total.
env.User = { getUsername = function() return "player" end }
env.Comm.deliverOOBMessage = function(message) request = message end
env.ActorManager.getCTNode = function(actor) return actor end
env.DB.getChildList = function() return {} end
env.DataCommon = { skilldata = { Ride = { stat = "dexterity" } } }
env.CharManager = { getSkillValue = function() return 5 end }
env.ActionSkill = {
    getRoll = function(_, name, bonus, stat)
        assert(name == "Ride" and bonus == 5 and stat == "dexterity")
        return { sType = "skill", sDesc = "[SKILL] Ride", nMod = bonus, aDice = { "d20" } }
    end,
}
env.ActionAttack.checkAttackDefense = function(data) data.nDefenseVal = 18 end
handlers.skill = noop
env.ActionsManager.actionDirect = function(actor, kind, batch, targets)
    assert(not pending and #batch == 1)
    pending = { actor = actor, other = targets[1][1], kind = kind, roll = batch[1] }
end

local function complete(actor, kind, dice, total)
    local current = assert(pending)
    pending = nil
    assert(current.actor == actor and current.kind == kind)
    assert(table.concat(current.roll.aDice, ",") == dice)
    current.roll.nTotal = total
    handlers[kind](actor, current.other, current.roll)
end

local formula = env.PF1CheckFormula
for _, invalid in ipairs({ "0d6", "d0", "101d6", "2d", "1d6 |", "1d6d8", "99d6 + 2d4" }) do
    assert(not formula.parse(invalid), invalid)
end
assert(formula.evaluate("10 + 2 | 9 - 1", source) == 12)
assert(formula.evaluate("10 | Trained(Ride) + 15", source) == 10)

for _, ruleset in ipairs({ "PFRPG", "3.5E" }) do
    env.Session.RulesetName = ruleset
    local rollModes, targetModes = checks.getEditorModes()
    action = { type = "cast", atktype = "rtouch", ["...name"] = "Test spell" }
    local options = { "", "melee", "ranged", "mtouch", "rtouch", "cm" }
    local checkMode
    checks.addCastAttackOption({
        addItem = function(item)
            assert(item.sText == "Attack Check")
            options[#options + 1] = item.sValue
            checkMode = item.sValue
        end,
    })
    assert(table.concat(options, "|") == "|melee|ranged|mtouch|rtouch|cm|" .. checkMode)

    local config = checks.read(action)
    config.rollmode = modeIndex(rollModes, "d20")
    config.targetmode = modeIndex(targetModes, "formula")
    config.rollstatic, config.rollmod, config.targetterms = 1, 14, "12"
    assert(checks.save(action, config))
    assert(action.atktype == checkMode)
    assert(spell.getActionAttackText(action) == "14")
    spell.onSpellAction(nil, action)
    assert(#rolls == 3 and rolls[1].sType == "cast" and rolls[3].sType == "castclc")
    assert(rolls[2].sType == "pf1staticcheck" and rolls[2].sPF1ACRange == "R")
    handlers[rolls[2].sType](source, target, rolls[2])
    assert(verdicts[#verdicts] == "hit")

    action.atktype = ""
    spell.onSpellAction(nil, action, "atk")
    assert(#rolls == 0)
    action.atktype = "melee"
    spell.onSpellAction(nil, action, "atk")
    assert(#rolls == 1 and rolls[1].sType == "attack" and not rolls[1].sPF1ACPath)
    assert(spell.getActionAttackText(action) == "melee")
    action.atktype = checkMode
    spell.onSpellAction({}, action, "atk")
    assert(#rolls == 1 and rolls[1].nMod == 14 and rolls[1].sPF1ACRange == "R")
    local outcomes = #verdicts
    handlers[rolls[1].sType](source, target, rolls[1])
    assert(#verdicts == outcomes + 1 and verdicts[#verdicts] == "hit")

    -- Earlier campaign records used a native selection to schedule the check.
    action["pf1attackcheck.castmode"], action.atktype = nil, "rtouch"
    spell.onSpellAction(nil, action, "atk")
    assert(rolls[1].sType == "pf1staticcheck")
    checks.migrateCastSelector(action)
    assert(action.atktype == checkMode)
    assert(checks.read(action).rollmod == 14)

    -- A disabled legacy check stays disabled as the player selects native attacks.
    action["pf1attackcheck.castmode"], action.atktype = nil, ""
    checks.migrateCastSelector(action)
    assert(action.atktype == "")
    action.atktype = "ranged"
    spell.onSpellAction(nil, action, "atk")
    assert(rolls[1].sType == "attack" and not rolls[1].sPF1ACPath)

    local function start(rollTerms, againstTerms, static, opposed, reverse)
        config.rollterms, config.targetterms = rollTerms, againstTerms
        config.rollmod, config.rollstatic = 0, static
        config.targetopposed, config.reverseactors = opposed, reverse
        assert(checks.save(action, config))
        spell.onSpellAction(nil, action, "atk")
        assert(#rolls == 1 and #rolls[1].aDice == 0)
        local before = #verdicts
        handlers[rolls[1].sType](source, target, rolls[1])
        assert(pending and #verdicts == before)
        return function(expected)
            assert(not pending and #verdicts == before + 1 and verdicts[#verdicts] == expected)
        end
    end

    local ride = "AC | Skill(Ride) + 1d20"
    -- AC wins on a low Ride roll. A native effect can put Ride above AC.
    local verify = start("18", ride, 1, 0, 0)
    complete(target, "skill", "d20", 9)
    verify("hit")
    verify = start("17", ride, 1, 0, 0)
    complete(target, "skill", "d20", 9)
    verify("miss")
    verify = start("19", ride, 1, 0, 0)
    complete(target, "skill", "d20", 12 + 5 + 3)
    verify("miss")

    verify = start(ride, "12 + 2d6 | 25 - d4", 0, 1, 0)
    complete(source, "skill", "d20", 22)
    complete(target, "pf1formula", "d6,d6", 8)
    complete(target, "pf1formula", "d4", 3)
    verify("miss") -- Opposed tie, with no additional d20.
    verify = start("1D20 + Skill(Ride) | 15", "AC | 2d6", 1, 0, 1)
    complete(target, "skill", "d20", 18)
    complete(source, "pf1formula", "d6,d6", 12)
    verify("hit")

    -- A player's base total travels to the host. The host rolls both formulas
    -- and rejects duplicate deliveries of the same request.
    local sourceCT, targetCT = "combattracker.list.source", "combattracker.list.target"
    local nodes = { [sourceCT] = source, [targetCT] = target }
    env.DB.findNode = function(path) return path == actionPath and action or nodes[path] end
    env.DB.getOwner = function() return "player" end
    env.DB.getPath = function(node) return node.path or actionPath end
    source.path, target.path = sourceCT, targetCT
    env.ActorManager.resolveActor = function(node) return node end
    env.ActorManager.getCreatureNode = function() return { path = "charsheet.id-00001" } end
    config.reverseactors, config.rollterms, config.targetterms = 0, "2d6 + 10", ride
    assert(checks.save(action, config))
    local before = #verdicts
    env.Session.IsHost = false
    spell.onSpellAction(nil, action, "atk")
    handlers[rolls[1].sType](source, target, rolls[1])
    assert(request and not pending)
    env.Session.IsHost = true
    receive(request)
    complete(source, "pf1formula", "d6,d6", 9)
    complete(target, "skill", "d20", 20)
    receive(request)
    assert(not pending and #verdicts == before + 1 and verdicts[#verdicts] == "miss")
    request = nil
    env.ActorManager.getCreatureNode = function(actor) return actor end
end

-- The term picker must append to the current sum and start alternatives.
local function control(value)
    return {
        getValue = function() return value end,
        setValue = function(updated) value = updated end,
        addItems = noop, setVisible = noop,
    }
end
local picker = setmetatable({}, { __index = env })
for _, name in ipairs({ "skill", "customskill", "termkind", "ability", "number", "dice",
    "sizemultiplier", "valuelabel", "title", "expression", "status" }) do
    picker[name] = control()
end
setfenv(assert(loadfile("extensions/PF1-Skill-Checks/src/campaign/scripts/pf1_attackcheck_terms.lua")), picker)()
local field = control("AC | Skill(Ride)")
picker.onInit()
picker.bindTerms(field, true, target)
picker.termkind.setValue("Dice")
picker.addTerm(false)
assert(field.getValue() == "AC | Skill(Ride) + 1d20")
picker.dice.setValue("2d6")
picker.addTerm(true)
assert(field.getValue() == "AC | Skill(Ride) + 1d20 | 2d6")

print("Passed Cast Action selection, dice alternatives and native skill dispatch simulations")
