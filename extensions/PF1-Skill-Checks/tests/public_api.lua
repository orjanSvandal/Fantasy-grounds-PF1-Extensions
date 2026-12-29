-- Run from the repository root with Lua 5.1. Engine services are simulated.
local function loadManager(package, file)
    local manager = setmetatable({}, { __index = _G })
    local path = "extensions/PF1-" .. package .. "/src/scripts/" .. file .. ".lua"
    setfenv(assert(loadfile(path)), manager)()
    return manager
end
local function noop() end
local function path(actor) return actor.path end
local function identity(actor) return actor end
local source = { path = "combattracker.list.a", skills = "Acrobatics +7, Ride +6" }
local target = { path = "combattracker.list.b", skills = "Ride +4" }
local handlers, queue, results, messages = {}, {}, {}, {}
Session = { IsHost = true, RulesetName = "PFRPG" }
DB = {
    getPath = path, findNode = identity,
    getValue = function(node, key, default) return node[key] or default end,
}
ActorManager = { getCTNode = identity, getCreatureNode = identity, getDisplayName = path,
    getCTNodeName = path, isPC = function() return false end }
ActorManager35E = { getDefenseValue = function(_, _, roll)
    return roll.sType == "grapple" and 18 or 14, 0, 1
end }
ActionAttack = { getRoll = function(_, action)
    return { sType = action.cm and "grapple" or "attack", sDesc = "Attack" }
end }
ActionSkill = { getRoll = function(_, name, bonus)
    return { sType = "skill", sDesc = name, nMod = bonus, aDice = { "d20" } }
end }
ActionAbility = { getRoll = function(_, name)
    return { sType = "ability", sDesc = name, nMod = 3, aDice = { "d20" } }
end }
ActionCore = { decodeLabelText = identity }
DataCommon = { skilldata = {} }
GameManager = {}
local deleted
CombatManager = { setCustomDeleteCombatantHandler = function(fn) deleted = fn end,
    removeCustomDeleteCombatantHandler = function(fn) assert(fn == deleted) end }
OOBManager = { registerOOBMsgHandler = noop }
Comm = { registerSlashHandler = noop, deliverChatMessage = noop,
    addChatMessage = function(msg) messages[#messages + 1] = msg.text end }
handlers.skill, handlers.ability = noop, noop
ActionsManager = {
    outputResult = function(_, actor, other, long, short)
        assert(not short.text:find(" = "))
        messages[#messages + 1] = long.text
    end,
    registerResultHandler = function(kind, fn) handlers[kind] = fn end,
    getResultHandler = function(kind) return handlers[kind] end,
    createActionMessage = function() return {} end,
    actionDirect = function(actor, kind, batch, targets)
        assert(#batch == 1 and kind == batch[1].sType)
        queue[#queue + 1] = { actor, targets[1][1], batch[1] }
    end,
    resolveAction = function(actor, other, roll) handlers[roll.sType](actor, other, roll) end,
}
local function skill(file) return loadManager("Skill-Checks", "manager_pf1_" .. file) end
PF1FG, PF1SkillRolls, PF1CheckFormula = skill("fg"), skill("skill_rolls"), skill("check_formula")
PF1SkillChecks, PF1AttackChecks = skill("skill_checks"), skill("attack_checks")
PF1CheckEffects = { read = function() return {} end, hasFeint = function() return false end }
PF1SkillChecks.onTabletopInit()
PF1AttackChecks.onTabletopInit()

local function run(request)
    request.source, request.target = source, target
    return PF1SkillChecks.execute(request, function(result) results[#results + 1] = result end)
end
local function land(die, index)
    local job = assert(table.remove(queue, index or 1))
    job[3].nTotal = die + job[3].nMod
    ActionsManager.resolveAction(unpack(job))
    return job
end
local function expect(status, success, total, dc)
    assert(#results == 1, "Expected exactly one result, got " .. #results)
    local r = table.remove(results)
    assert(r.status == status, r.message or r.status)
    assert(r.success == success and r.total == total and r.dc == dc)
    if dc then assert(r.margin == total - dc) else assert(r.margin == nil) end
end

do
    local fire
    Timer = {start = function(_, fn) fire = fn; return true end}
    assert(PF1SkillChecks.rollScopeVersion == 1)
    run({skill="Acrobatics", rollScope="bad scope"})
    expect("error")
    local stop = run({skill="Acrobatics", rollScope="test.42"})
    assert(#queue==0 and fire)
    fire()
    assert(#queue==1 and queue[1][3].sPF1SkillScope=="test.42")
    stop()
    land(12)
    expect("cancelled")
    Timer = nil
end

local acrobatics = { skill = "Acrobatics", defense = "CMD", modifier = 2, defenseModifier = 1 }
-- Exercise the shared native skill filter and condition path when private
-- references are available. Simulate a +4 skill effect and Sickened (-2).
local native = os.getenv("FG_NATIVE")
if native then
    local oldCore, oldSkill = ActionCore, ActionSkill
    local function loadNative(file)
        local env = setmetatable({}, { __index = _G })
        setfenv(assert(loadfile(native .. "/" .. file)), env)()
        return env
    end
    ActionCore = loadNative("CoreRPG/scripts/manager_action_core.lua")
    ActionSkill = loadNative("3.5E/scripts/manager_action_skill.lua")
    Interface = { getString = function() return "SKILL" end }
    StringManager = {
        contains = function() return false end, capitalizeAll = identity,
        trim = function(s) return s:match("^%s*(.-)%s*$") end,
        parseWords = function(s) return { s } end,
        appendLine = function(s, line) return s .. " " .. line end,
    }
    DataCommon.skilldata.Acrobatics = { stat = "dexterity" }
    DataCommon.ability_ltos, DataCommon.ability_stol = { dexterity = "DEX" }, { DEX = "dexterity" }
    Input = { isShiftPressed = function() return false end }
    ActorManagerD20 = { getAbilityEffectsBonus = function() return 0, 0 end }
    EffectManager = {
        getBonusDiceMod = function(actor, kind, data)
            assert(actor == source and kind == "SKILL" and data.tFilter[2] == "acrobatics")
            return {}, 4, 1
        end,
        hasCondition = function(_, condition) return condition == "Sickened" end,
        getBonusMod = function() return 0, 0 end,
        buildEffectDiceModOutput = function() return "[EFFECTS]" end,
    }
    DiceRollManager = {
        getActorDice = identity,
        addRollEffectDiceMod = function(_, roll, _, mod) roll.nMod = roll.nMod + mod end,
    }
    run(acrobatics)
    ActionSkill.modSkill(source, target, queue[1][3])
    land(9)
    expect("resolved", true, 20, 20)
    ActionCore, ActionSkill = oldCore, oldSkill
end
local cancel = run(acrobatics)
assert(queue[1][3].nMod == 9)
local job = land(11)
ActionsManager.resolveAction(unpack(job))
cancel()
expect("resolved", true, 20, 20)
assert(messages[1]:find("SUCCESS"))
run(acrobatics)
run({ ability = "Dexterity", formula = "12 | 10 + 1d6" })
land(10, 2)
land(5, 2)
expect("resolved", false, 13, 15)
land(10)
expect("resolved", false, 19, 20)
cancel = run(acrobatics)
cancel()
cancel()
land(20)
expect("cancelled")
run(acrobatics)
PF1AttackChecks.cancelManualCheck(queue[1][3].sDesc)
land(20)
expect("cancelled")
run(acrobatics)
deleted(target)
land(10)
expect("cancelled")
Session.IsHost = false
run(acrobatics)
expect("error")
Session.IsHost = true
Session.RulesetName = "3.5E"
run(acrobatics)
expect("error")
run({ skill = "Ride", formula = "2d" })
expect("error")
assert(#queue == 0)
local saved = { path = source.path .. ".weaponlist.id", ["pf1attackcheck.rollmode"] = "skill",
    ["pf1attackcheck.rollskill"] = "Ride", ["pf1attackcheck.targetmode"] = "skill",
    ["pf1attackcheck.targetskill"] = "Ride", ["pf1attackcheck.targetopposed"] = 1 }
run({ node = saved })
land(10)
assert(#results == 0 and queue[1][1] == target)
land(12)
expect("resolved", false, 16, 16)
assert(messages[#messages]:find("Ride (+6) = 16 vs combattracker.list.b — Ride (+4) = 16 — FAILURE", 1, true), messages[#messages])
local dispatch = ActionsManager.actionDirect
ActionsManager.actionDirect = function() error("dispatch failed") end
run({ ability = "Wisdom", defense = "AC" })
expect("error")
ActionsManager.actionDirect = dispatch

-- No Auto Damage or reaction provider. A nil target stays untargeted.
local function solo(request)
    request.source = source
    return PF1SkillChecks.execute(request, function(result) results[#results + 1] = result end)
end
assert(PF1SkillChecks.apiVersion == 1)
for _, ruleset in ipairs({ "PFRPG", "3.5E" }) do
    Session.RulesetName = ruleset
    solo({ skill = "Ride", modifier = 2 })
    assert(queue[1][2] == nil)
    local standalone = land(10)
    ActionsManager.resolveAction(unpack(standalone))
    expect("resolved", nil, 18)
    run({ ability = "Dexterity" })
    assert(queue[1][2] == target)
    land(11)
    expect("resolved", nil, 14)
    solo({ ability = "Dexterity", dc = 13 })
    land(10)
    expect("resolved", true, 13, 13)
    solo({ rollValue = 0, dc = 0, strict = true })
    expect("resolved", false, 0, 0)
    run({ rollValue = 17, modifier = 2, defenseValue = 20, defenseModifier = -1, opposed = true })
    expect("resolved", false, 19, 19)
    run({ skill = "Ride", defenseValue = 17, strict = true })
    land(12)
    expect("resolved", true, 18, 17)
    run({ rollValue = 15, defense = "AC" })
    expect("resolved", true, 15, 15)
    run({ skill = "Ride", static = true, defenseSkill = "Ride", defenseModifier = 2 })
    expect("resolved", true, 6, 6)
    run({ rollValue = 16, defenseSkill = "Ride", opposed = true })
    assert(queue[1][1] == target and queue[1][2] == source)
    land(12)
    expect("resolved", false, 16, 16)
    run({ skill = "Ride", reverseActors = true, defenseAbility = "Wisdom", opposed = true })
    assert(queue[1][1] == target and queue[1][2] == source)
    land(10)
    assert(queue[1][1] == source and queue[1][2] == target)
    land(9)
    expect("resolved", true, 14, 12)
    assert(messages[#messages]:find("combattracker.list.b — Ride (+4) = 14 vs combattracker.list.a", 1, true), messages[#messages])
    run({ node = saved, dc = 16, strict = true })
    land(10)
    expect("resolved", false, 16, 16)
    run({ rollValue = 16, formula = "10 | Skill(Ride) + d20" })
    land(12)
    expect("resolved", true, 16, 16)
    for _, invalid in ipairs({
        { rollValue = 0, skill = "Ride" }, { rollValue = math.huge },
        { skill = "Ride", dc = 0, defenseValue = 0 }, { skill = "Ride", defense = "AC" },
        { skill = "Ride", reverseActors = true }, { ability = "Strength", strict = true },
    }) do
        solo(invalid)
        expect("error")
    end
    assert(#queue == 0)
end

-- Run the optional provider's real native wrapper and queue with manual offers.
Session.RulesetName = "PFRPG"
local function reaction(file) return loadManager("Trigger-Reaction-Manager", file) end
TRSpace = reaction("space")
TRRegistry, PF1TR, TRNative = reaction("registry"), reaction("engine"), reaction("native")
TRManager = { parentFor = noop, ancestry = noop, report = error }
local api = PF1TR.new({ error = error, user = function() return "GM" end,
    live = function() return true end, prompt = noop })
PF1TR.api = api
TRNative.catalog(api)
TRNative.install(api)
local function register(event, phase)
    api.register({ id = phase, owner = target.path, enabled = true, event = event, phase = phase })
end
register("skill", "rolled")
register("skill", "final")
register("pf1skillcheck", "preliminary")
local function resume(phase, op)
    assert(#results == 0)
    local id, event = next(api.pending())
    assert(event and event.phase == phase, phase)
    if op then assert(api.modify(id, op)) end
    assert(api.resume(id, "decline"))
end
solo({ skill = "Ride" })
land(10)
resume("rolled")
resume("final")
expect("resolved", nil, 16)
run({ rollValue = 12, defenseValue = 14 })
resume("preliminary", "success")
expect("resolved", true, 12, 14)
local cancelPending = run({ rollValue = 15, defenseSkill = "Ride", opposed = true })
land(8)
resume("rolled")
cancelPending()
expect("cancelled")
resume("final")
assert(#results == 0 and not next(api.pending()))
for _, op in ipairs({ "failure", "cancel" }) do
    run(acrobatics)
    land(15)
    resume("rolled")
    resume("final")
    resume("preliminary", op)
    if op == "cancel" then expect("cancelled") else expect("resolved", false, 24, 20) end
end
run(acrobatics)
PF1SkillChecks.onTabletopClose()
PF1AttackChecks.onTabletopClose()
expect("cancelled")
print("Public check API, native dispatch simulations and delayed TRM reactions passed")
