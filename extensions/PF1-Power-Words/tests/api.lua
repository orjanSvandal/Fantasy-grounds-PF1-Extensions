-- From PF1-Power-Words run lua5.1 tests/api.lua [path-to-manager_actor_35E.lua]
local function loadScript(path)
    local env = setmetatable({}, { __index = _G })
    setfenv(assert(loadfile(path)), env)()
    return env
end

local pc = { path = "charsheet.id-1", level = 10, ["attackbonus.base"] = 7,
    ["abilities.strength.score"] = 16, ["hp.total"] = 41, ["hp.wounds"] = 5, ["hp.temporary"] = 0,
    skilllist = { { label = "Knowledge", sublabel = "Arcana", ranks = 4.5 }, { label = "Stealth", ranks = 0 } },
    spellset = { { label = "Wizard", cl = 8 } }, type = "humanoid" }
local npc = { path = "combattracker.list.id-2", hd = "5d8+4d10+59", babgrp = "+6/+10",
    hp = 30, wounds = 32, hptemp = 3, intelligence = "-", type = "undead",
    skills = "Stealth +10", spellset = { { label = "Sorcerer", cl = 6 } } }
local actors = { [pc.path] = pc, [npc.path] = npc }
local actions = 0
local function forbidden() actions = actions + 1; error("unexpected action") end
DB = {
    findNode = function(path) return actors[path] end,
    getPath = function(node) return node.path end,
    getValue = function(node, field, default) return node[field] or default end,
    getChildList = function(node, list) return node[list] or {} end,
    setValue = forbidden, createChild = forbidden, deleteNode = forbidden,
}
ActorManager = {
    resolveActor = function(ref) return actors[ref] or (type(ref) == "table" and ref or nil) end,
    getCreatureNode = function(actor) return actors[actor.path] end,
    getCTNode = function(actor) if actor == npc then return npc end end,
    isPC = function(actor) return actor == pc end,
    isRecordType = function(actor, kind) return actor == npc and kind == "npc" end,
}
GameManager = { getRecordFieldValue = DB.getValue }
ActorCommonManager = { isCreatureTypeDnD = function(actor) return actor.type == "undead" end }
DataCommon = { abilities = { "strength" }, isPFRPG = function() return Session.RulesetName == "PFRPG" end }
StringManager = { contains = function(list, key) return list[1] == key end }
ActorManager35E = arg[1] and loadScript(arg[1]) or {
    getAbilityScore = function(actor, key)
        if key == "bab" then return actor["attackbonus.base"] or tonumber(actor.babgrp:match("[+-]?%d+")) end
        return actor[key] or 0
    end,
    getAbilityBonus = function() return 3 end,
}
Comm = { registerSlashHandler = function() end, addChatMessage = forbidden }
EffectManager = { addEffect = forbidden, removeEffect = forbidden, notifyApply = forbidden }
ActionsManager = { actionDirect = forbidden }
math.random = forbidden
PF1StatExpression = loadScript("src/scripts/manager_stat_expression.lua")
PF1StatCompat = loadScript("src/scripts/manager_stat_compat.lua")
local api = loadScript("src/scripts/manager_stat_effects.lua")
assert(api.API_VERSION == 1)
local function fails(result, err)
    assert(result == nil and type(err) == "string" and #err > 0, tostring(result))
end
local ctx = { source = pc.path, OWNER = npc, TARGET = npc.path, ally_2 = pc }
for _, ruleset in ipairs({ "PFRPG", "3.5E" }) do
    for _, host in ipairs({ false, true }) do
        Session = { IsHost = host, RulesetName = ruleset }
        for _, test in ipairs({ "1 < 2", "2 <= 2", "2 > 1", "2 >= 2", "2 = 2", "2 == 2", "2 != 1", "2 ~= 1" }) do
            assert(api.evaluateCondition(test))
        end
        assert(api.evaluateCondition("[SOURCE.HD] > [OWNER.HD] - 5", ctx))
        assert(api.evaluateCondition("[SOURCE.BAB] >= [TARGET.BAB]", ctx))
        local result, err = api.evaluateCondition("{_ T.HD _} >= {_ [S.LVL] _}", ctx)
        assert(result == false and err == nil)
        assert(api.evaluateNumber("[TARGET.HD] * 2 + 5", ctx) == 23)
        assert(api.evaluateNumber("{_ -([+S.STR] - [STR]) // 2 + .5 / 2 _}", ctx) == -6.75)
        assert(api.evaluateNumber("[ALLY_2.RANKS:Knowledge (Arcana)] + [SOURCE.CL:wizard]", ctx) == 12.5)
        assert(api.resolveStat(pc, "RANKS:Stealth") == 0)
        assert(api.resolveStat(npc, "CL:Sorcerer") == 6)
        assert(api.resolveStat(npc, "INT") == 0)
        assert(api.evaluateNumber("[T.LIVING] + [S.LIVING]", ctx) == 1)
        assert(api.evaluateNumber("[T.HPEFFECTIVE] + [S.TEMPHP]", ctx) == 1)
        assert(api.resolveStat(pc, "HP") == 36)
        pc["hp.wounds"] = nil
        fails(api.resolveStat(pc, "HP"))
        assert(api.resolveStat(pc, "HPMAX") == 41)
        pc["hp.wounds"] = 5
        pc.level = 12
        assert(api.evaluateNumber("[LVL]", ctx) == 12)
        pc.level = 10
        for _, stat in ipairs({ "LVL", "DEX", "RANKS:Stealth", "CL:Wizard", "UNKNOWN", "HD]+[S.HD" }) do
            fails(api.resolveStat(npc, stat))
        end
        fails(api.resolveStat("npc.missing", "HD"))
        fails(api.evaluateNumber("[INT]", { S = npc }))
        fails(api.evaluateCondition("[S.HD] > [T.HD]", { SOURCE = pc }))
        assert(api.evaluateNumber("T.HD + [-S.HD]", { S = npc, SOURCE = pc, T = pc }) == 1)
        npc.babgrp, npc.type = nil, nil
        fails(api.resolveStat(npc, "BAB"))
        fails(api.resolveStat(npc, "LIVING"))
        npc.babgrp, npc.type = "+6/+10", "undead"
        pc.spellset[2] = { label = "Wizard", cl = 3 }
        fails(api.resolveStat(pc, "CL:Wizard"))
        pc.spellset[2] = nil
        fails(api.resolveStat({}, "LIVING"))
        fails(api.evaluateNumber("[missing.HD]", ctx))
        fails(api.evaluateNumber("[S.HD]", { S = pc, s = npc }))
        fails(api.evaluateCondition("3 > d6"))
        fails(api.evaluateCondition("1 < 2 < 3"))
        fails(api.evaluateCondition("1"))
        fails(api.evaluateNumber(nil))
        for _, text in ipairs({ "", "1 / 0", "3 +", "2D6", "(4", "1 + d4", "DEATHEFFECT", "1000000001" }) do
            fails(api.evaluateNumber(text))
        end
        assert(actions == 0)
    end
end

-- Host effect application still rolls, shares variables and clones its input.
local applied, rolls = nil, 0
math.random = function(sides) assert(sides == 6); rolls = rolls + 1; return 4 end
EffectManager.notifyApply = function(effect) applied = effect end
api.onTabletopInit()
local label = "APPLYIF: [T.HD] < [S.LVL]; ROLLVAR: R = d6; STATDUR: R + [S.CL:Wizard]; ATK: {_ R + [T.HD] _}"
local effect = { sName = label, sSource = pc.path }
EffectManager.notifyApply(effect, npc.path)
assert(applied.sName == "ATK: 13" and applied.nDuration == 12 and rolls == 1)
assert(effect.sName == label and not effect.nDuration)
applied = nil
pc.level = 1
EffectManager.notifyApply(effect, npc.path)
assert(not applied and rolls == 1 and actions == 0)
print("Power Words API and effect regression checks passed")
