-- Run lua5.1 tests/history.lua from PF1-Power-Words. Use the real State
-- registry, publication and continuation lifetime, with simulated FG actors.
local function loadScript(name, path)
    local env = setmetatable({}, { __index = function(_, key)
        if key ~= "ipairs" and key ~= "select" and key ~= "unpack" and key ~= "require"
            and key ~= "setmetatable" and key ~= "os" then return _G[key] end
    end })
    _G[name] = env
    setfenv(assert(loadfile(path)), env)()
    return env
end
local function unavailable(result, reason)
    assert(result == nil and type(reason) == "string" and #reason > 0, tostring(result))
end
Session = { IsHost = true }
Comm = { registerSlashHandler = function() end, addChatMessage = function() end }
OOBManager = { registerOOBMsgHandler = function() end }
ActionsManager = { getResultHandler = function() end, registerResultHandler = function() end }
GameManager = { addEventFunction = function() end }
local app = {}
local xml = assert(io.open("src/extension.xml"))
for name, file in xml:read("*a"):gmatch('<script name="(.-)" file="(.-)"') do
    app[#app + 1] = loadScript(name, "src/" .. file)
end
xml:close()
for _, script in ipairs(app) do
    if script.onInit then script.onInit() end
    if script.onTabletopInit then script.onTabletopInit() end
end
local pw = PF1StatEffects
assert(pw.API_VERSION == 1 and pw.STATE_API_VERSION == 1)
assert(pw.evaluateNumber("2 + 4 * 3") == 14)
unavailable(pw.evaluateCondition("BEFORE.TARGET.HP != 0"))
unavailable(pw.evaluateNumber("ACTION.DAMAGEAPPLIED", nil, "expired"))

local root = "../PF1-Trigger-Reaction-Manager/src/scripts/"
for name, file in pairs({ TRRegistry="registry", TRSpace="space", PF1TR="engine", TRState="state" }) do
    loadScript(name, root .. file .. ".lua")
end
local deferred
Timer = { start = function(_, fn) assert(not deferred); deferred = fn end }
PF1StatHistory.onTabletopInit()
local problems, ran = {}, {}
local env = { live = function() return true end,
    error = function(msg) problems[#problems + 1] = msg end }
local tr = PF1TR.new(env)
PF1TR.api = tr
local st = TRState.install(tr, env)
assert(deferred and deferred())
assert(tr.conditions.powerwords_state.events.state)
local copies, reads = 0, 0
local history, read = st.history, st.read
st.history = function(...) copies = copies + 1; return history(...) end
st.read = function(...) reads = reads + 1; return read(...) end

local target, source, owner = "ct.target", "ct.source", "ct.owner"
local live = { hp = 40, wounds = 43, hptemp = 0 }
DB = { getValue = function(node, field, default) return node[field] or default end }
ActorManager = {
    resolveActor = function(path) assert(path == target); return live end,
    isPC = function() return false end,
    getCTNode = function(actor) return actor end,
    getCreatureNode = function(actor) return actor end,
}
local actors = { TARGET = target, SOURCE = source, SELF = owner }
assert(pw.evaluateNumber("TARGET.HP", actors) == -3)
assert(pw.evaluateNumber("ACTION.HP", { ACTION = target }) == -3)
assert(copies == 0 and reads == 0)

env.execute = function(r, e, _, begin, done)
    assert(begin())
    ran[#ran + 1] = r.id
    if r.run then r.run(e.id, r.id) end
    done()
end
local function add(id, category, phase, tests, run, priority, property)
    local conditions = {}
    for i, text in ipairs(tests) do conditions[i] = { kind = "powerwords_state", value = text } end
    tr.register({ id=id, owner=owner, event="state", phase=phase, category=category,
        enabled=true, auto=true, property=property, conditions=conditions, run=run, priority=priority })
end
local serial = 0
local function publish(change, fn)
    serial = serial + 1
    change.key, change.producer = tostring(serial), "fixture"
    change.phase = change.proposed and "before" or "after"
    local finished
    local id = assert(st.publish(change, function(status, current)
        assert(status == "continue")
        if fn then fn(current) end
        finished = true
    end))
    assert(#problems == 0, table.concat(problems, "\n"))
    assert(finished)
    unavailable(pw.evaluateNumber("BEFORE.SUBJECT.HP", actors, id))
    return id
end

add("preview", "health", "before", { "BEFORE.T.HP > -10", "PROPOSED.TARGET.HP <= -10" })
publish({ category="health", target=target, before={hp=5}, proposed={hp=-10},
    context={DAMAGEAPPLIED=15} }, function(id)
    unavailable(pw.evaluateCondition("AFTER.T.HP <= -10", actors, id, "preview"))
    unavailable(pw.evaluateNumber("ACTION.DAMAGEAPPLIED", actors, id))
    assert(pw.evaluateNumber("PROPOSED.T.HP", actors, id) == -10)
end)
assert(ran[1] == "preview")
local previewCopies = copies
local hit = { category="health", source=source, target=target, total=19, modifier=0,
    before={hp=5, temp=3, max=40, wounds=35, nonlethal=0, status="Awake", conscious=true},
    after={hp=-3, temp=0, max=40, wounds=43, nonlethal=1, status="Dying", conscious=false},
    actors={ [owner]={before={hp=20,temp=1},after={hp=19,temp=0}},
             [source]={before={hp=10},after={hp=9}} },
    context={DAMAGEAPPLIED=12, HPBEFORE=8, HPAFTER=-3, adjusted=8, nonlethal=1} }
local crossing = { "BEFORE.TARGET.HP >= 0", "AFTER.TARGET.HP < 0" }
add("heal", "health", "after", crossing, function(parent, rid)
    assert(copies == previewCopies)
    hit.after.hp, hit.context.DAMAGEAPPLIED = 999, 999
    live.wounds = 35
    publish({category="recovery", target=target, before={hp=-3}, after={hp=5}}, function(child)
        assert(pw.evaluateNumber("AFTER.T.HP", actors, child, "child") == 5)
        assert(pw.evaluateNumber("AFTER.T.HP", actors, parent, rid) == -3)
        assert(pw.evaluateCondition("BEFORE.T.HP = TARGET.HP", actors, parent, rid))
        unavailable(pw.evaluateNumber("BEFORE.SOURCE.HP", actors, child))
        unavailable(pw.evaluateNumber("AFTER.T.HP", actors, child, rid))
    end)
end, 10)
add("child", "recovery", "after", { "AFTER.T.HP = 5" })
add("later", "health", "after", { crossing[1], crossing[2], "TARGET.HP = 5",
    "[BEFORE.SELF.HP] > [BEFORE.S.HP]", "AFTER.OWNER.HP = 19",
    "BEFORE.SELF.TEMPHP - AFTER.SELF.TEMPHP = 1" })
add("lower", "health", "after", { "BEFORE.T.HP > -10", "AFTER.T.HP <= -10" })
publish(hit, function(id)
    local function num(expr) return pw.evaluateNumber(expr, actors, id, "later") end
    local function check(expr) return pw.evaluateCondition(expr, actors, id, "later") end
    assert(check("BEFORE.SUBJECT.HP = 5") and check("AFTER.TARGET.HP = -3"))
    assert(check("AFTER.SOURCE.HP = 9") and check("BEFORE.T.HPEFFECTIVE = 8"))
    assert(check("AFTER.T.NONLETHAL - BEFORE.T.NONLETHAL = 1"))
    assert(check("AFTER.T.WOUNDS - BEFORE.T.WOUNDS = 8"))
    assert(check("[AFTER.T.STATUS:dying] = 1") and check("AFTER.T.CONSCIOUS = 0"))
    assert(check("BEFORE.T.CONSCIOUS = 1"))
    local result, why = check("AFTER.T.HP >= 0")
    assert(result == false and why == nil)
    unavailable(num("PROPOSED.T.HP"))
    unavailable(num("BEFORE.S.TEMPHP"))
    unavailable(num("AFTER.T.HD"))
    unavailable(num("BEFORE.MISSING.HP"))
    unavailable(num("d20 + AFTER.T.HP"))
    unavailable(pw.evaluateNumber("BEFORE.SELF.HP", actors, id))
    local baseline = copies
    assert(check("ACTION.DAMAGEAPPLIED * 100 >= ACTION.HPBEFORE * 50"))
    assert(copies == baseline + 1)
    assert(num("ACTION.DAMAGEAPPLIED / BEFORE.T.HPMAX * 100") == 30)
    assert(num("ACTION.DAMAGEAPPLIED / BEFORE.T.HP * 100") == 240)
    assert(num("ACTION.DAMAGEAPPLIED / 24 * 100") == 50)
    assert(num("ACTION.DAMAGEAPPLIED / AFTER.T.HP * 100") == -400)
    unavailable(num("ACTION.DAMAGEAPPLIED / AFTER.T.TEMPHP"))
    assert(check("ACTION.DAMAGEAPPLIED > BEFORE.S.HP") and check("ACTION.DAMAGEAPPLIED >= 12"))
    assert(num("ACTION.TOTAL + ACTION.MODIFIER") == 19)
    assert(num("[ACTION.VALUE:adjusted]") == 8 and num("ACTION.HPAFTER") == -3)
    unavailable(num("[ACTION.VALUE:resolved]"))
end)
assert(table.concat(ran, ",") == "preview,heal,child,later")
add("watch", "condition", "after", { "[BEFORE.T.CONDITION:Prone] = 0", "[AFTER.T.CONDITION:Prone] = 1" })
publish({category="condition", target=target, before={Prone=false}, after={Prone=true}}, function(id)
    unavailable(pw.evaluateCondition("[AFTER.T.CONDITION:Blind] != 1", actors, id))
    unavailable(pw.evaluateNumber("AFTER.S.HP", actors, id))
    unavailable(pw.evaluateNumber("ACTION.DAMAGEAPPLIED", actors, id))
end)
assert(ran[#ran] == "watch")
add("effect", "effect", "after", {})
local absent = {present=false}
local on = {present=true, label="Prone", active=1}
local off = {present=true, label="Prone", active=0}
local function effect(a,b,expr)
    publish({category="effect", target=target, before=a, after=b},function(id)
        assert(pw.evaluateCondition(expr, actors, id))
        unavailable(pw.evaluateNumber("[AFTER.T.CONDITION:Prone]", actors, id))
    end)
end
effect(absent, on, "AFTER.T.PRESENT > BEFORE.T.PRESENT")
effect(on, off, "BEFORE.T.ACTIVE > AFTER.T.ACTIVE")
effect(off, on, "[AFTER.T.LABEL:Prone] = 1")
effect(on, absent, "AFTER.T.PRESENT < BEFORE.T.PRESENT")
add("unknown", "manual", "after", {})
publish({ category="manual", subject="shared", before={pool=0}, after={pool=3},
    unknown={hp="no sample"}, context={DAMAGEAPPLIED=0, HPBEFORE=0} },function(id)
    assert(pw.evaluateNumber("[BEFORE.SUBJECT.FIELD:pool]", actors, id) == 0)
    unavailable(pw.evaluateNumber("[BEFORE.TARGET.FIELD:pool]", actors, id))
    unavailable(pw.evaluateCondition("AFTER.SUBJECT.HP != 5", actors, id))
    assert(pw.evaluateCondition("ACTION.DAMAGEAPPLIED > 0", actors, id) == false)
    unavailable(pw.evaluateNumber("ACTION.DAMAGEAPPLIED / ACTION.HPBEFORE", actors, id))
    Session.IsHost = false
    unavailable(pw.evaluateCondition("ACTION.DAMAGEAPPLIED = 0", actors, id))
    Session.IsHost = true
end)
-- Auto Damage uses a positive damage gate and, only for positive P,
-- a positive effective HP denominator and inclusive percentage comparison.
add("percent", "application", "after", { "ACTION.DAMAGEAPPLIED > 0", "ACTION.HPBEFORE > 0",
    "ACTION.DAMAGEAPPLIED * 100 >= ACTION.HPBEFORE * 50" })
for _, row in ipairs({ {4,8,true}, {3,8,false}, {5,8,true}, {4,-2,false}, {4,0,false}, {0,8,false} }) do
    local count = #ran
    publish({category="application", target=target, before={step=0}, after={step=1},
        context={DAMAGEAPPLIED=row[1], HPBEFORE=row[2]} })
    assert((#ran > count) == row[3])
end

-- Exercise the actual CT observer and native-condition projection contract.
local prefix, victim = "combattracker.list", "combattracker.list.id-1"
local observed, prone, queries = {}, false, 0
CombatManager = { getCombatantNodes=function() return { victim } end }
DB.getPath = function(path) return path end
DB.addHandler = function(path, event, fn) observed[path .. event] = fn end
DB.getChildList = function() return {} end
ActorManager.resolveActor = function(id) assert(id == victim); return id end
EffectManager = { hasCondition=function(id, name, options)
    assert(id == victim and name == "Prone" and options.bIgnoreExpire)
    queries = queries + 1
    return prone
end }
loadScript("TRStateDB", root .. "state_db.lua")
TRStateDB.install(tr, env)
tr.remove("watch")
add("stand", "condition", "after", { "[BEFORE.T.CONDITION:Prone] = 1",
    "[AFTER.T.CONDITION:Prone] = 0" }, nil, nil, "Prone")
local update = observed[prefix .. ".*.effects.*.isactiveonUpdate"]
prone = true
update(victim .. ".effects.id-1.isactive")
local count = #ran
prone = false
update(victim .. ".effects.id-1.isactive")
assert(#problems == 0, table.concat(problems, "\n"))
assert(#ran == count + 1 and ran[#ran] == "stand" and queries == 3)
print("Passed restricted startup, State v1 queue, nested history, live revalidation, effects and percentage checks")
