-- Exercise the extension's save, dispatch and resolution hooks with a small
-- model of the shared 3.5E/PFRPG Cast Action and result registry.
local action = { type = "cast", atktype = "rtouch", ["...name"] = "Test spell" }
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
    OOBManager = { registerOOBMsgHandler = noop },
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
end

print("Passed Cast Action Attack Check selection and resolution in PFRPG and 3.5E simulations")
