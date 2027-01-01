-- From PF1-Power-Words run lua5.1 tests/selective_saves.lua [native ruleset root]
-- Use real Power Words and Spell Targeting hooks. Simulate the CT, OOB and dice.
local function script(path)
    local env = setmetatable({}, { __index = _G })
    setfenv(assert(loadfile(path .. ".lua")), env)()
    return env
end
local function noop() end
local function identity(v) return v end
local function path(v) return v.path end
local nodes = {}
local function actor(name, faction)
    local a = { path="combattracker.list." .. name, faction=faction, hp=20, wounds=0, hd="4d8" }
    nodes[a.path] = a
    return a
end
local source = actor("caster", "friend")
local targets = {actor("a","friend"), actor("b","friend"), actor("c","foe"), actor("d","foe")}
local cast = {path=source.path .. ".spellset.list.spells.spell.actions.cast", type="cast",
    ["pf1at.shape"]="circle", savetype="will", atktype="ranged"}
nodes[cast.path] = cast
local rows = {}
for _, trigger in ipairs({"RESOLVE", "RESOLVE", "PASSSAVE", "FAILSAVE"}) do
    local label = "ONCAST: " .. trigger .. "; APPLYIF: T.HD = 4; ROLLVAR: X = d6; STATDUR: X; "
        .. trigger .. " {_ X _}"
    rows[#rows+1] = {type="effect", label=label}
end
rows[#rows+1] = {type="effect", label="ONCAST: RESOLVE; APPLYIF: T.HD < 4; DEATHEFFECT"}
DB = {findNode=function(id) return nodes[id] end, getPath=path,
    getValue=function(node,k,d) return node[k] or d end,
    getChild=function(node,k) assert(node == cast and k == ".."); return rows end,
    getChildList=identity, setValue=function() error("Unexpected DB write") end}
ActorManager = {getCTNode=identity, getCreatureNode=identity, getCTNodeName=path,
    getFaction=function(a) return a.faction end, resolveActor=identity, isPC=function() return false end}
ActorManager35E = {getSpellDefense=function() return 15 end}
SpellManager = {getSpellAction=function(_,row) return {type="effect",sLabel=row.label} end}
ActionEffect = {getRoll=function(_,action) return {sType="effect", action=action} end}
local events, handlers, receiver, mail = {}, {}, nil, {}
GameManager = {
    addEventFunction=function(name, fn)
        events[name] = events[name] or {}
        table.insert(events[name],fn)
    end,
    callEventFunctions=function(name,...)
        for _, fn in ipairs(events[name]) do fn(...) end
    end
}
OOBManager = { registerOOBMsgHandler=function(_,fn) receiver=fn end }
Comm = { deliverOOBMessage=function(msg) mail[#mail+1]=msg end, addChatMessage=function(m) error(m.text) end }
Session = {IsHost=true, RulesetName="PFRPG"}
local queued, applied, calls, rolls, outcomes
local function shallow(t)
    local c = {}
    for k,v in pairs(t) do c[k]=v end
    return c
end
if arg[1] then
    UtilityManager = script(arg[1] .. "/CoreRPG/scripts/manager_utility")
    ActionsManager = script(arg[1] .. "/CoreRPG/scripts/manager_actions")
    ActionsManager.lockModifiers, ActionsManager.unlockModifiers = noop, noop
    ActionsManager.applyModifiersToRoll = noop
else
    ActionsManager = {applyModifiersToRolls=noop}
    function ActionsManager.actionRoll(src, groups, list)
        GameManager.callEventFunctions("onActionPostTargeting", src, groups, list)
        for _, group in ipairs(groups) do
            local copy = shallow(list)
            for i,r in ipairs(list) do copy[i] = shallow(r) end
            ActionsManager.applyModifiersToRolls(src,group,copy)
            for _,r in ipairs(copy) do ActionsManager.roll(src,group,r) end
        end
    end
end
ActionsManager.getResultHandler = function(k) return handlers[k] end
ActionsManager.registerResultHandler = function(k,fn) handlers[k]=fn end
ActionsManager.roll = function(src,group,r)
    assert(src == source and #group == 1)
    local q = queued[group[1]]
    assert(not q[r.sType])
    q[r.sType] = r
end
ActionsManager.actionDirect = function(src,kind,list,groups)
    assert(Session.IsHost and src == source and kind == "effect" and #list == 1)
    local target, action = groups[1][1], list[1].action
    local label, n = action.sName:match("^(%u+) (%d+)$")
    assert(label and action.nDuration == tonumber(n))
    local result = applied[target]
    assert(not result.n or result.n == n)
    result.n = n
    table.insert(result,label)
end
handlers.cast, handlers.attack, handlers.clc = noop, noop, noop
handlers.castclc = function(src,target)
    ActionsManager.roll(src,{target},{sType="clc",sDesc="[CLC]"})
end
local root = "src/scripts/manager_stat_"
PF1StatCompat, PF1StatExpression = script(root.."compat"), script(root.."expression")
PF1StatEffects, PF1StatCast = script(root.."effects"), script(root.."cast")
local resolve = PF1StatEffects.resolveCast
PF1StatEffects.resolveCast = function(src,target,id,save,...)
    assert(Session.IsHost and src == source and id == cast.path and not outcomes[target])
    outcomes[target] = save or "absent"
    return resolve(src,target,id,save,...)
end
PF1StatCast.onTabletopInit()
local at = "../PF1-Spell-Targeting/src/scripts/"
PF1SpellTargeting = script(at.."manager_spell_targeting")
local api = shallow(script(at.."target_saves"))
local predicate = api.requiresSave
api.requiresSave = function(id,src,target)
    assert(Session.IsHost and id == cast.path and src == source)
    calls[target] = (calls[target] or 0)+1
    return predicate(id,src,target)
end
local ad = "../PF1-Auto-Damage/src/scripts/manager_auto_damage_"
PF1AutoDamageAfter = script(ad.."after")
local links = script(ad.."cast")
math.random = function(sides)
    assert(sides == 6)
    rolls = rolls + 1
    return rolls
end
local function send(target, kind, result)
    local r = assert(queued[target][kind],kind)
    r.sResult = result
    handlers[kind](source,target,r)
end
local function save(target,result)
    local q = queued[target]
    GameManager.callEventFunctions("onSavePostResolve",target,source,
        {sSaveDesc=(q.castsave or q.cast).sDesc,sResult=result})
end
local function dispatch(mode, player, provider, noSave)
    Session.IsHost = not player
    PF1SpellSaves = provider
    cast["pf1at.saveFilter"], cast.savetype = mode, noSave and "" or "will"
    local groups, list = {}, {sDragType="cast"}
    queued, applied, calls, rolls, outcomes, mail = {}, {}, {}, 0, {}, {}
    for _,target in ipairs(targets) do
        groups[#groups+1] = {target}
        queued[target], applied[target] = {}, {}
    end
    if mode == "enemies" then groups = {targets} end
    for _,kind in ipairs({"cast","attack","castclc","castsave"}) do
        if kind ~= "castsave" or not noSave then
            local desc = "[WILL DC 17] [PF1AD-G link-1 " .. cast.path .. " ars @ctx-2]"
            list[#list+1] = {sType=kind, sDesc=desc, sActionPath=cast.path}
        end
    end
    local ok, id = PF1StatCast.observePreview(cast.path,function()
        ActionsManager.actionRoll(source,groups,list)
        return true
    end)
    assert(ok and id)
    return id
end

-- Native fallback before installing the optional roll filter.
for _,provider in ipairs({false, {API_VERSION=2,requiresSave=function() return false end},
    {API_VERSION=1}, {API_VERSION=1,requiresSave=function() error("offline") end}}) do
    dispatch("none",false,provider)
    for _,target in ipairs(targets) do
        queued[target].cast.sPF1ATSave = "not-required"
        send(target,"cast")
        send(target,"attack","hit")
        send(target,"castclc")
        send(target,"clc","success")
        assert(not outcomes[target])
        save(target,"failure")
        assert(outcomes[target] == "fail")
    end
end
PF1SpellSaves = api
api.onTabletopInit()
local ids = {}
for _,player in ipairs({false,true}) do
    Session.RulesetName = player and "3.5E" or "PFRPG"
    for _,mode in ipairs({"normal","enemies","allies","none","unconfigured"}) do
        local id = dispatch(mode,player,api,mode=="unconfigured")
        assert(not ids[id]); ids[id]=true
        local paths, placed = {}, 0
        for i,t in ipairs(targets) do
            paths[i] = t.path
            local required = mode=="normal" or mode=="enemies" and i>2 or mode=="allies" and i<=2
            local q = queued[t]
            assert((q.castsave ~= nil) == required)
            assert((q.cast.sPF1ATSave=="not-required") == (not required and mode~="unconfigured"))
            local link = links.read(q.cast.sDesc)
            assert(link.id=="link-1" and link.context=="ctx-2")
            assert(link.steps == ((required or mode=="unconfigured") and "ars" or "ar"))
            if player then q.cast.sPF1ATSave="not-required" end
        end
        if not player then cast["pf1at.saveFilter"] = mode=="none" and "normal" or "none" end
        for _,t in ipairs(targets) do
            send(t,"castclc")
            send(t,"attack","hit")
            send(t,"cast")
        end
        Session.IsHost = true
        PF1StatCast.afterPreviewCast(id,source.path,paths,function() placed=placed+1 end)
        if player then
            assert(#mail == 8 and not next(calls))
            for i=#mail,1,-1 do
                mail[i].sPF1ATSave = "not-required"
                receiver(mail[i])
            end
            cast["pf1at.saveFilter"] = mode=="none" and "normal" or "none"
        end
        assert(not next(outcomes) and placed==0)
        for i,t in ipairs(targets) do
            local required = queued[t].castsave ~= nil
            local result = i%2 == 0 and "failure" or "success"
            if i<=2 then save(t,result) end -- stray verdicts cannot assign an exempt save
            send(t,"clc","success")
            if i>2 and required then assert(not outcomes[t]) end
            save(t,result)
            save(t,"success")
            send(t,"clc","success")
            assert(calls[t] == (mode~="unconfigured" and 1 or nil))
            local expected = required and (result=="success" and "pass" or "fail") or "absent"
            assert(outcomes[t] == expected)
            local labels = {absent="RESOLVE RESOLVE", pass="PASSSAVE", fail="RESOLVE RESOLVE FAILSAVE"}
            assert(table.concat(applied[t]," ") == labels[expected])
        end
        assert(placed==1 and rolls==4)
        PF1StatCast.afterPreviewCast(id,source.path,paths,function() placed=placed+1 end)
        assert(placed==2)
    end
end
-- Failed attacks and failed CLC still stop an exempt target. A positive
-- resistance verdict alone cannot release a pending attack.
local id = dispatch("none",false,api)
local placed = 0
PF1StatCast.afterPreviewCast(id,source.path,{targets[1].path,targets[2].path},function() placed=placed+1 end)
for i,t in ipairs(targets) do
    send(t,"cast")
    send(t,"castclc")
    send(t,"clc",i==1 and "failure" or "success")
    assert(not outcomes[t])
    send(t,"attack",i==2 and "miss" or "hit")
end
assert(placed==1 and not outcomes[targets[1]] and not outcomes[targets[2]] and rolls==2)
-- A player cannot skip a host-required save by changing the phase list.
cast.atktype, cast.srnotallowed, cast["pf1at.saveFilter"] = "", 1, "enemies"
local packet = {id="player-1", path=cast.path, source=source.path, target=targets[4].path,
    phase="cast", steps="", result="ok", sPF1ATSave="not-required"}
outcomes, applied, rolls = {}, {[targets[4]]={}}, 0
receiver(packet)
assert(not outcomes[targets[4]])
packet.steps="s"
receiver(packet)
assert(not outcomes[targets[4]])
packet.phase, packet.result = "s", "pass"
receiver(packet)
assert(outcomes[targets[4]]=="pass")

-- With no attack or SR the exempt Cast alone completes, even for a
-- death row. Verify one write through the original DEATHEFFECT path.
local writes, oldWrite = 0, DB.setValue
local victim = targets[1]
DB.setValue = function(node,field,kind,value)
    assert(node==victim and field=="wounds" and kind=="number" and value==30)
    writes = writes + 1
end
ActorManager.getDisplayName = path
ActionsManager.outputResult = noop
rows[#rows+1] = {type="effect",label="ONCAST: RESOLVE; APPLYIF: T.HD = 4; DEATHEFFECT"}
applied[victim]={}
packet.id, packet.target, packet.phase, packet.result = "player-2", victim.path, "cast", "ok"
receiver(packet)
receiver(packet)
assert(writes==1 and outcomes[victim]=="absent")
rows[#rows], DB.setValue = nil, oldWrite

-- Let the real Trigger native adapter hold one save while the exempt
-- group resolves, and run Auto Damage's Cast gate on the same roll copies.
local tr = "../PF1-Trigger-Reaction-Manager/src/scripts/"
TRSpace = script(tr.."space")
TRManager = {report=error, parentFor=noop, ancestry=noop}
ActionSaveCore = {decodeLabelText=function() return "will" end}
ActionSave = {applySave=function(target,src,r)
    GameManager.callEventFunctions("onSavePostResolve",target,src,r)
end}
local resume
script(tr.."native").install({
    available={save=true}, id=function() return "pause" end,
    has=function(kind,phase) return kind=="save" and phase=="preliminary" end,
    publish=function(e,done) assert(e.event=="save"); resume=done end,
})
cast.atktype, cast.srnotallowed = "ranged", 0
dispatch("enemies",false,api)
local linked = {}
PF1AutoDamage = {enabled=function() return true end,
    linkedHit=function(src,target,route,chain,hidden,tower,critical,context)
        assert(context=="ctx-2" and not linked[target])
        linked[target]=true
    end}
PF1AutoDamageRecords = {actorKey=path, characterRoute=function() return {} end,
    addToChain=function() return "chain" end}
PF1AutoDamageData = {contextOf=function() return "ctx-2" end, acquire=identity, onContextClosed=noop,
    release=noop, acknowledge=noop, rollKey=noop, read=noop, publish=noop}
links.onTabletopInit()
local previousRoll = ActionsManager.roll
ActionsManager.roll = function(src,group,r,...)
    links.noteFollowUp(src,group,r)
    return previousRoll(src,group,r,...)
end
for _,t in ipairs(targets) do
    local q=queued[t]
    local gate=links.read(q.cast.sDesc)
    send(t,"cast")
    send(t,"attack","hit")
    links.report(gate,source,t,"a","passed")
    send(t,"castclc")
    send(t,"clc","success")
    if q.castsave then
        assert(not linked[t] and not outcomes[t])
        ActionSave.applySave(t,source,{sType="save",sResult="failure",sSaveDesc=q.castsave.sDesc})
        assert(resume and not linked[t] and not outcomes[t])
        resume()
        assert(linked[t] and outcomes[t]=="fail")
    else
        assert(linked[t] and outcomes[t]=="absent")
    end
end
print("Passed mixed selective Cast phases, OOB validation, ONCAST rows, linked markers and preview completion")
