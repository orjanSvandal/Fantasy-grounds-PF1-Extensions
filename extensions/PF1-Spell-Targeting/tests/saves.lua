-- From repository root. Pass an optional local native ruleset root as arg[1].
-- No ruleset files are distributed. Both paths simulate the tabletop.
local function loadScript(path)
    local env = setmetatable({}, { __index = _G })
    setfenv(assert(loadfile(path)), env)()
    return env
end
local root = "extensions/PF1-Spell-Targeting/src/scripts/"
local function noop() end
local function copy(value)
    if type(value) ~= "table" then return value end
    local out = {}
    for k, v in pairs(value) do out[k] = copy(v) end
    return out
end
local values = { ["pf1at.shape"] = "circle", savetype = "will" }
DB = {
    findNode = function(id) return id end,
    getValue = function(_, key, default) return values[key] or default end,
    setValue = function(_, key, _, v) values[key] = v end,
}
local factions = { pc = "friend", fighter = "friend", wizard = "friend", orc = "foe", mage = "foe", neutral = "neutral" }
ActorManager = { getFaction = function(id) return factions[id] end, getCTNodeName = DB.findNode }
PF1SpellTargetRules = loadScript(root .. "target_rules.lua")
PF1SpellTargeting = loadScript(root .. "manager_spell_targeting.lua")
local rules = PF1SpellTargetRules
local config = rules.read("cast")
assert(config.saveFilter == "normal")
config.shape, config.saveFilter, config.excludeSelf, config.targetRange = "teleport", "enemies", 1, "80"
config.rangeMode, config.rangeFixed, config.participants = "fixed", 60, "targets"
rules.save("cast", config)
assert(values["pf1at.excludeSelf"] == 0 and values.savetype == "will")
values["pf1at.excludeSelf"] = 1
config = rules.read("cast")
local settings = assert(rules.resolve(config, 5, "", 5))
assert(config.excludeSelf == 0 and not settings.excludeSelf and not settings.firstSelf)
assert(settings.range == 60 and settings.targetRange == 80 and config.saveFilter == "enemies")
config.targetRange = "unlimited"
assert(not rules.resolve(config, 5, "", 5).targetRange)
config.targetRange = ""
assert(rules.resolve(config, 5, "", 5).targetRange == 60)
assert(rules.eligible({ path="pc" }, { path="pc" }, settings))

local post, delivered
GameManager = {
    addEventFunction = function(name, fn) assert(name == "onActionPostTargeting"); post = fn end,
    callEventFunctions = function(name, ...) assert(name == "onActionPostTargeting"); post(...) end
}
if arg[1] then
    local native = arg[1]
    UtilityManager = loadScript(native .. "/CoreRPG/scripts/manager_utility.lua")
    ActionsManager = loadScript(native .. "/CoreRPG/scripts/manager_actions.lua")
    ActionSpellSave = loadScript(native .. "/3.5E/scripts/manager_action_spell_save.lua")
    DataCommon = { save_stol = { WILL = "will" } }
    ActionSpellSave.notifyApplySaveVs = function(_, target) delivered[#delivered+1] = target end
    ActionsManager.lockModifiers, ActionsManager.unlockModifiers = noop, noop
    ActionsManager.applyModifiersToRoll = noop
else
    ActionsManager = { applyModifiersToRolls = noop }
    ActionsManager.actionRoll = function(source, groups, rolls)
        post(source, groups, rolls)
        for _, group in ipairs(groups) do
            local private = copy(rolls)
            ActionsManager.applyModifiersToRolls(source, group, private)
            for _, roll in ipairs(private) do ActionsManager.roll(source, group, roll) end
        end
    end
end
local function test(source, mode, expected, shape)
    values["pf1at.saveFilter"], values["pf1at.shape"] = mode, shape or "targets"
    local targets = { "fighter", "wizard", "orc", "mage", "neutral", "unknown" }
    local rolls = { { sType = "cast", sActionPath = "cast" }, { sType = "attack" },
        { sType = "castclc" }, { sType = "castsave" }, sDragType = "cast" }
    for _, roll in ipairs(rolls) do roll.sDesc = "[WILL DC 17] [PF1AD-G c-1 path.id-5 ars @ctx-2]" end
    local seen = {}
    delivered = {}
    ActionsManager.roll = function(src, group, roll)
        local id = group[1]
        assert(src == source and #group == 1)
        local required = expected:find(id, 1, true)
        local marked = roll.sPF1ATSave == "not-required"
        assert(marked == (not required) and not roll.sResult)
        assert(roll.sDesc:find(required and "ars @ctx-2" or "ar @ctx-2", 1, true))
        seen[id] = seen[id] or {}
        assert(not seen[id][roll.sType])
        seen[id][roll.sType] = true
        if roll.sType == "castsave" then
            if ActionSpellSave then assert(ActionSpellSave.onCastSaveVs(src, id, roll))
            else delivered[#delivered+1] = id end
        end
    end
    local groups = {}
    for _, id in ipairs(targets) do groups[#groups+1] = { id } end
    if mode == "enemies" and shape ~= "off" then groups = { targets } end
    ActionsManager.actionRoll(source, groups, rolls)
    for _, id in ipairs(targets) do
        assert(seen[id].cast and seen[id].attack and seen[id].castclc)
    end
    assert(table.concat(delivered, " ") == expected)
    assert(#rolls == 4 and not rolls[1].sPF1ATSave and rolls[1].sDesc:find("ars @ctx-2", 1, true))
    assert(values.savetype == "will")
end
for _, ruleset in ipairs({ "PFRPG", "3.5E" }) do
    Session = { RulesetName = ruleset, IsHost = ruleset == "PFRPG" }
    PF1SpellSaves = loadScript(root .. "target_saves.lua")
    PF1SpellSaves.onTabletopInit()
    PF1SpellSaves.onTabletopInit()
    local all = "fighter wizard orc mage neutral unknown"
    test("pc", "normal", all)
    test("pc", "enemies", "orc mage", "circle")
    test("pc", "allies", "fighter wizard")
    test("pc", "none", "")
    test("mage", "enemies", "fighter wizard", "teleport")
    test("mage", "allies", "orc mage")
    assert(PF1SpellSaves.requiresSave("cast", "unknown", "unknown"))
    assert(not PF1SpellSaves.requiresSave("cast", "unknown", "neutral"))
    test("pc", "none", all, "off")
end
print("Passed selective save and backward compatibility tests with " .. (arg[1] and "native CoreRPG and 3.5E scripts" or "simulated roll copies"))
