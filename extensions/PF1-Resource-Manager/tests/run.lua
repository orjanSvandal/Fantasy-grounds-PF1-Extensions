-- Lua 5.1. With PF1_NATIVE set, exercise selected private ruleset functions
-- directly, keeping FG's database, transport, widgets and dice simulated.
local native=os.getenv("PF1_NATIVE")
local function load(name,file)
    local env={}
    _G[name]=env
    if file:match("^src/") then
        setfenv(assert(loadfile(file)),env)()
        setmetatable(env,{__index=function(_,k)
            if k~="ipairs" and k~="unpack" and k~="select" then return _G[k] end
        end})
    else
        setmetatable(env,{__index=_G})
        setfenv(assert(loadfile(file)),env)()
    end
    return env
end
local function module(name,file) return load(name,"src/scripts/"..file..".lua") end
local pc,ct="charsheet.id-00001","combattracker.list.id-00001"
local db,handlers,encoded,chat,timers={},{},{},{},{}
local function field(node,key) return key and node.."."..key or node end
local function noop() end
local function same(a) return a end
Session={IsHost=true,UserName="alice"}
DB={getPath=field,findNode=same,getOwner=function() return "alice" end,isOwner=function() return true end,
    getParent=function(path) return path:match("^(.*)%.[^.]+$") end,
    getValue=function(node,...)
        local key,default=...
        if select("#",...)==2 then return db[field(node,key)] or default end
        return db[node] or key
    end,
    setValue=function(node,...)
        local key,kind,value=...
        if select("#",...)==3 then db[field(node,key)]=value else db[node]=kind end
    end,
    getChildList=function(node,key) return db[field(node,key)] or {} end,
    deleteNode=noop,addHandler=function(path,event,fn) handlers[path]=fn end}
Utility={encodeJSON=function(t) encoded[#encoded+1]=RMStore.copy(t); return tostring(#encoded) end,
    decodeJSON=function(s) if s=="{}" then return {} end; return RMStore.copy(encoded[tonumber(s)]) end}
UtilityManager={copyDeep=function(t) return RMStore.copy(t) end}
Comm={addChatMessage=noop,deliverChatMessage=noop,deliverOOBMessage=noop}
ChatManager={createBaseMessage=function() return {} end,SystemMessage=function(s) chat[#chat+1]=s end,sendMessage=noop}
Interface={getString=same}
Timer={start=function(_,fn) timers[#timers+1]=fn end}
OptionsManager={isOption=function() return false end,getOption=function() return "off" end}
ActorManager={resolveActor=function(path) return path==ct and pc or path end,
    getCreatureNode=same,getCreatureNodeName=same,isPC=function(actor) return actor==pc end,
    getCTNode=function(actor) if actor==pc then return ct end end}
DataCommon={isPFRPG=function() return arg[1]~="3.5E" end,abilities={"intelligence","wisdom"}}
StringManager={contains=function() return true end}
CombatManager={CT_ROUND="combattracker.round",isActive=function() return db[ct..".active"]==1 end,
    setCustomTurnStart=function(fn) handlers.start=fn end,setCustomTurnEnd=function(fn) handlers.stop=fn end,
    setCustomRoundStart=function(fn) handlers.round=fn end,setCustomCombatReset=function(fn) handlers.reset=fn end}
GameManager={getFunction=function() return function() return true end end,
    setFunction=function(key,fn) handlers[key]=fn end,addEventFunction=function(key,fn) handlers[key]=fn end,
    getMultiKeyFunction=noop,setMultiKeyFunction=function(key,_,fn) handlers[key]=fn end}
ActorManager35E={getAbilityScore=function(actor,key)
    return db[field(actor,key=="bab" and "attackbonus.base" or key)] end,
    getAbilityBonus=function(actor,key) return math.floor((db[actor..".abilities."..key..".score"]-10)/2) end}
local function roll(_,action) return {sType=action.type} end
ActionAttack={getRoll=roll,handleApplyAoO=function() db[ct..".aoo"]=db[ct..".aoo"]+1 end,onPostAttackResolve=noop}
ActionCast,ActionHealD20,ActionDamageD20,ActionEffect={getRoll=roll},{getRoll=roll},{getRoll=roll},{getRoll=roll}
ActionSpell,ActionSpellSave={getCLCRoll=roll},{getSaveVsRoll=roll}
CharManager={getWeaponAttackRollStructures=function() return pc,{type="attack"} end,
    getWeaponDamageRollStructures=function() return pc,{type="damage"} end}
local launched={}
local function launch(_,targets,r) launched[#launched+1]={targets=targets,roll=r} end
ActionsManager={getTargetingGroups=function(_,targets) return targets end,
    actionRoll=function(s,t,rolls)
        for _,group in ipairs(ActionsManager.getTargetingGroups(s,t,rolls)) do
            for _,r in ipairs(rolls) do launch(s,group,r) end
        end
    end}
local function emit(name,...) return handlers[name](...) end
if native then
    local function ref(name,file) return load(name,native.."/"..file..".lua") end
    ref("ActorManager35E","3.5E/scripts/manager_actor_35E")
    ref("ActionAttack","3.5E/scripts/manager_action_attack")
    ref("CombatManager2","3.5E/scripts/manager_combat2")
    ref("ActionsManager","CoreRPG/scripts/manager_actions")
    ref("GameManager","CoreRPG/scripts/manager_game")
    ref("UtilityManager","CoreRPG/scripts/manager_utility")
    ModifierStack={getTargeting=function() return false end}
    ref("SpellManager","3.5E/scripts/manager_spell")
    ref("ActionCast","3.5E/scripts/manager_action_cast")
    GameManager.setFunction("onActorRest",function() return true end)
    ActionsManager.lockModifiers=noop
    ActionsManager.unlockModifiers=noop
    ActionsManager.applyModifiersToRolls=noop
    ActionsManager.roll=launch
    ActionCore={encodeActionText=function() return "cast" end}
    ActionAttackCore={encodeActionText=function() return "attack" end}
    DiceRollManager={getActorDice=same}
    emit=GameManager.callEventFunctions
end
module("RMFormula","formula")
module("RM35","rules")
module("RMPolicy","policy")
module("RMStore","store").onInit()
local api=module("PF1ResourceManager","manager")
module("RMRecovery","recovery").onInit()
module("RMExecution","execution")
module("RMBridge","bridge").onInit()
module("RMHooks","hooks").onInit()
local function ok(r) assert(r.ok,r.reason); return r end
local function bad(r) assert(not r.ok and r.reason); return r end
local function value(id,n,owner)
    local r=ok(api.getResource(owner or pc,id))
    assert(r.value==n, id.." expected "..n.." got "..r.value)
end
local function save(t,id) return ok(api.saveResource(pc,id,t)).id end
local function consume(id,n) return {op="consume",id=id,amount=n} end
local function cost(n) return {op="consume",native=n} end
local function tx(ops,id) return {owner=pc,operations=ops,actionId=id} end
db[pc..".level"]=8
db[pc..".abilities.intelligence.score"]=18
db[pc..".abilities.wisdom.score"]=16
db[pc..".attackbonus.base"]=6
db[pc..".classes"]={"class"}
db["class.name"],db["class.level"]="Wizard",6
db[pc..".skilllist"]={"skill"}
db["skill.label"],db["skill.ranks"]="Stealth",3
db[ct..".active"],db[ct..".immediate"],db[ct..".aoo"],db[ct..".aoomax"]=1,0,0,1
local focus=save({name="Focus",boxes=true})
value(focus,1)
save({name="Combat Focus",boxes=true,maximum=2},focus)
value(focus,1)
ok(api.resetResource(pc,focus)); value(focus,2)
local points=save({name="Points",maximum="3 + intmod"})
value(points,7)
db[pc..".abilities.intelligence.score"]=14
value(points,5)
ok(api.consumeResource(pc,points,1))
db[pc..".abilities.intelligence.score"]=18
value(points,4)
ok(api.restoreResource(pc,points,100)); value(points,7)
local other=save({name="Other",maximum="min(10, wismod + [class:Wizard] / 2)",
    initial="ceil(hd / 4)+[ranks:Stealth]"})
value(other,5)
local dep=save({name="Linked",maximum="[res:"..focus.."] + max(bab,level) + floor(1.5)"})
value(dep,11)
for _,expr in ipairs({"os.execute('bad')","1/0","1+","1d6","[pw:BAB]","[class:Absent]"}) do
    bad(api.saveResource(pc,nil,{name="Invalid",maximum=expr}))
end
bad(api.saveResource(pc,focus,{name="Loop",maximum="[res:"..dep.."]"}))
PF1StatEffects={API_VERSION=1,resolveStat=function(_,key) assert(key=="BAB"); return 6 end}
value(save({name="Optional",maximum="[pw:BAB]"}),6)
PF1StatEffects=nil
local changes=0
api.registerResourceChangeListener("test",function(e)
    assert(e.owner and e.transactionId and e.actionId and e.delta==e.value-e.previous)
    bad(api.consumeResource(pc,focus))
    changes=changes+1
end)
for _,cmp in ipairs({"=",">=","<=",">","<"}) do
    ok(api.transact(tx({{op="require",id=focus,amount=cmp==">" and 1 or cmp=="<" and 3 or 2,compare=cmp}})))
end
assert(changes==0)
local mixed={consume(focus,1),cost("immediate"),cost("aoo"),consume(points,2)}
bad(api.transact(tx({consume(focus,1),cost("immediate"),cost("swift")})))
bad(api.transact(tx({cost("aoo"),consume(points,8)})))
value(focus,2); assert(db[ct..".aoo"]==0 and db[ct..".immediate"]==0)
local offer=ok(api.reserveTransaction(tx(mixed,"offer")))
bad(api.reserveTransaction(tx(mixed)))
ok(api.cancelTransaction(offer.transactionId)); value(focus,2)
assert(not api.commitTransaction(offer.transactionId).committed)
local stale=ok(api.reserveTransaction(tx(mixed)))
db[ct..".aoo"]=1
bad(api.commitTransaction(stale.transactionId)); value(points,7)
db[ct..".aoo"]=0
local r=ok(api.transact(tx(mixed,"one")))
assert(r.committed and changes==4 and #r.changes==4)
assert(api.commitTransaction(r.transactionId).duplicate and api.transact(tx(mixed,"one")).duplicate)
value(points,5); value(focus,1)
bad(api.requestNativeAction(pc,"swift"))
assert(ok(api.getNativeActionAvailability(pc,"aoo")).available==0)
if native then CombatManager2.onTurnEnd(ct) else db[ct..".immediate"]=0 end
db[ct..".active"]=0
bad(api.requestNativeAction(pc,"swift"))
ok(api.requestNativeAction(pc,"immediate"))
db[ct..".active"]=1
bad(api.requestNativeAction(pc,"swift"))
db[ct..".immediate"]=0
ok(api.transact(tx({cost("swift"),{id=focus,op="restore"}})))
value(focus,2)
api.unregisterResourceChangeListener("test")
-- Failure during native application must not leave the other debits behind.
db[ct..".aoo"],db[ct..".immediate"]=0,0
local realHandler=ActionAttack.handleApplyAoO
ActionAttack.handleApplyAoO=function() error("Native failure") end
bad(api.transact(tx(mixed)))
value(focus,2); value(points,5)
assert(db[ct..".immediate"]==0 and db[ct..".aoo"]==0)
ActionAttack.handleApplyAoO=realHandler
local sent=0
DB.removeHandler=function(key) handlers[key]=nil end
Comm.deliverOOBMessage=function(q)
    assert(q.sSourceNode==pc)
    sent=sent+1
end
if not native then
    ActionAttack.notifyApplyAoO=function(owner) Comm.deliverOOBMessage({sSourceNode=owner}) end
end
local tracking=ok(api.requestAoOTracking(pc,"native-request"))
assert(tracking.requested and sent==1 and db[ct..".aoo"]==0)
bad(api.commitTransaction(tracking.transactionId))
bad(api.requestNativeAction(pc,"aoo"))
db[ct..".aoo"]=1
handlers[ct..".aoo"]()
bad(api.requestAoOTracking(pc,"native-request"))
Comm.deliverOOBMessage=noop
local expiring=ok(api.reserveTransaction(tx({consume(points,1)})))
timers[#timers]()
bad(api.commitTransaction(expiring.transactionId))
local variable=ok(api.reserveTransaction(tx({consume(points,"level / 2")})))
db[pc..".level"]=20
bad(api.commitTransaction(variable.transactionId)); value(points,5)
db[pc..".level"]=8
local conditional=ok(api.beginAction(pc,{{op="require",id=focus,amount=2},
    {op="consume",id=focus,timing="hit"}},{rolls={"attack"}}))
ok(api.cancelAction(pc,conditional.actionId))
local saved=api.snapshot().state
local held=ok(api.reserveTransaction(tx({consume(focus,2)})))
bad(api.consumeResource(pc,focus)); bad(api.deleteResource(pc,focus))
ok(api.cancelTransaction(held.transactionId))
local action=ok(api.beginAction(pc,{
    consume(points,1),{id=points,op="consume",scope="attack"},
    {id=points,op="restore",timing="hit",scope="target"},
    {id=focus,op="consume",timing="miss",scope="full"},
    {id=other,op="set",amount=1,timing="complete"}},
    {rolls={"attack","attack"},targets={"a","b"},actionId="batch"}))
value(points,2); value(focus,2)
bad(api.beginAction(pc,{consume(points,1)},{actionId="batch"}))
ok(api.actionDispatched(pc,action.actionId))
ok(api.resolveResult(pc,"batch",1,"a","hit"))
ok(api.resolveResult(pc,"batch",1,"a","hit"))
ok(api.resolveResult(pc,"batch",2,"a","hit")); value(points,3)
ok(api.resolveResult(pc,"batch",1,"b","miss")); value(focus,1)
assert(ok(api.resolveResult(pc,"batch",2,"b","miss")).complete)
value(other,1)
local cancel=ok(api.beginAction(pc,{{id=focus,op="consume",timing="hit"}}))
ok(api.cancelAction(pc,cancel.actionId)); value(focus,1)
local rewindEvents=0
api.registerResourceChangeListener("rewind",function() rewindEvents=rewindEvents+1 end)
ok(api.beginRewind()); handlers.start(ct); bad(api.consumeResource(pc,focus))
ok(api.restoreSnapshot(saved)); assert(rewindEvents==0)
api.unregisterResourceChangeListener("rewind")
value(focus,2); value(points,5)
local regen=save({name="Recovery",maximum=30,initial=1,rules={
    {event="combatstart",amount=1},{event="turnstart",amount=2},{event="turnend",amount=3},
    {event="round",amount=4},{event="combatend",amount=5},{event="short",amount=2},
    {event="long"},{event="manual",amount="1d4"}}})
PF1CombatRewind={isRestoring=function() return true end}
handlers.start(ct); value(regen,1)
PF1CombatRewind=nil
handlers.start(ct); handlers.start(ct); value(regen,4)
handlers.stop(ct); handlers.stop(ct); value(regen,7)
handlers.round(2); handlers.round(2); value(regen,11)
handlers.reset(); handlers.reset(); value(regen,16)
local rest=native and GameManager.getFunction("onActorRest") or handlers.onActorRest
rest(pc,"short"); value(regen,18)
rest(pc,"long"); value(regen,1)
ok(api.recover(pc,"manual",regen))
local rolled=api.getResource(pc,regen).value
assert(rolled>=2 and rolled<=5)
local pool=ok(api.createResourcePool("spell:a",{name="HD",maximum=10,association={token="t"}})).id
local perm=ok(api.createResourcePool("spell:b",{name="HP",maximum=9,persistent=true})).id
local heldPool=ok(api.reserveTransaction({owner="spell:a",operations={consume(pool,6)}}))
bad(api.transact({owner="spell:a",operations={consume(pool,5)}}))
ok(api.consumeResource("spell:a",pool,4)); ok(api.commitTransaction(heldPool.transactionId))
value(pool,0,"spell:a")
local ctxPool=ok(api.createResourcePool("token:a",{name="Token",maximum="2 * cl",
    context={casterLevel=4}})).id
value(ctxPool,8,"token:a")
local split=ok(api.transact({owner="spell:b",operations={{id=perm,op="consume",amount=1},
    {owner="token:a",id=ctxPool,op="consume",amount=3}}}))
assert(#split.changes==2)
value(ctxPool,5,"token:a"); value(perm,8,"spell:b")
ok(api.resetResource("spell:b",perm))
local snap=api.snapshot().state
ok(api.removeResourcePool("spell:a",pool))
ok(api.restoreSnapshot(snap)); value(pool,0,"spell:a")
module("RMStore","store").onInit()
assert(not api.hasResource("spell:a",pool)); value(perm,9,"spell:b"); value(points,5)
local weapon=pc..".weaponlist.id-00001"
local function configure(path,ops) db[path..".pf1rmlinks"]=Utility.encodeJSON(ops) end
configure(weapon,{{id=points,op="consume",channel="attack",scope="attack"},
    {id=points,op="restore",channel="attack",timing="hit"}})
local actor,structure=CharManager.getWeaponAttackRollStructures(weapon)
local rolls={ActionAttack.getRoll(actor,structure),ActionAttack.getRoll(actor,structure)}
ActionsManager.actionRoll(pc,{{"a"},{"b"}},rolls)
ActionsManager.actionRoll(pc,{{"a"},{"b"}},rolls)
assert(#launched==4,chat[#chat]); value(points,3)
for _,item in ipairs(launched) do
    item.roll.sResult="hit"
    emit("onAttackPostResolve",pc,item.targets[1],item.roll)
end
value(points,4)
configure(weapon,{{op="consume",id=points,amount=12,channel="attack"}})
ActionsManager.actionRoll(pc,{{"a"}},{ActionAttack.getRoll(actor,structure)})
assert(#launched==4 and chat[#chat]:find("Points")); value(points,4)
local spell=pc..".spellset.id-00001.levels.level1.spells.id-00001.actions.id-00001"
local duplicate=spell.."2"
configure(spell,{{op="consume",id=points,amount="cl / 2"}})
db[duplicate..".pf1rmlinks"]=db[spell..".pf1rmlinks"]
db[duplicate.."........cl"]=4
if native then
    DB.getChild=function() return pc end
    SpellManager.getSpellAction=function(_,node) return {type="cast",nodeAction=node} end
    SpellManager.onSpellAction(nil,duplicate)
else ActionsManager.actionRoll(pc,{{}},{ActionCast.getRoll(pc,{type="cast",nodeAction=duplicate})}) end
value(points,2)
-- Each configured sub-action tags its own record. Test the CoreRPG
-- default post-resolve handler and the corresponding per-result credit.
local function postResult(target,r)
    if native then GameManager.callMultiKeyFunctionPostLayered("onActionPostResolve",r.sType,pc,target,r)
    else handlers.onActionPostResolve(pc,target,r) end
end
for kind,builder in pairs({damage=ActionDamageD20,heal=ActionHealD20,effect=ActionEffect}) do
    configure(spell,{{id=points,op="consume",scope="target"},
        {id=points,op="restore",timing="after",scope="result"}})
    local sub=builder.getRoll(pc,{type=kind,nodeAction=spell})
    ActionsManager.actionRoll(pc,{{"a","b"}},{sub})
    value(points,0)
    postResult("a",sub); postResult("a",sub); value(points,1)
    postResult("b",sub); value(points,2)
end
local box=pc..".pf1rminbox.id-00001.body"
local receive=handlers["charsheet.*.pf1rminbox.*.body"]
db[box]=Utility.encodeJSON({user="eve",nonce="a",cmd="minus",id=points})
receive(box); value(points,2)
db[box]=Utility.encodeJSON({user="alice",nonce="b",cmd="minus",id=points})
receive(box); receive(box); value(points,1)
-- Simulate a full client request, owner-checked host command and response.
local reply,pending
Session.IsHost=false
OOBManager={registerOOBMsgHandler=function(_,fn) reply=fn end}
RMBridge.onInit()
DB.createChild=function(parent,name) return parent.."."..(name or "id-00002") end
Comm.deliverOOBMessage=function(msg,user)
    assert(user=="alice")
    pending=msg
end
local observed=0
RMBridge.send(pc,{cmd="plus",id=points},function(r) ok(r); observed=observed+1 end)
assert(observed==0)
Session.IsHost=true
receive(pc..".pf1rminbox.id-00002.body")
value(points,2)
Session.IsHost=false
reply(pending); reply(pending)
assert(observed==1)
bad(api.consumeResource(pc,points))
DB.isOwner=function() return false end
RMBridge.send(pc,{cmd="plus",id=points},bad)
Session.IsHost=true
-- Exercise standalone window controller logic without the widget engine.
local function control()
    local c={}
    c.setValue=function(v) c.value=v end
    c.getValue=function() return c.value end
    c.setVisible=function(v) c.visible=v end
    c.setTooltipText=noop
    c.setMaxValue=c.setValue
    c.setCurrentValue=function(v) c.current=v end
    return c
end
local row=load("testRow","src/campaign/row.lua")
row.title,row.ticks,row.amount,row.manual=control(),control(),control(),control()
row.display(api.getResource(pc,focus))
assert(row.ticks.visible and row.ticks.value==2 and row.ticks.current==2)
row.step("minus"); value(focus,1)
local editor=load("testEditor","src/campaign/editor.lua")
for _,k in ipairs({"heading","title","maximum","minimum","initial","description","boxes",
    "remove","applyvalue","current"}) do editor[k]=control() end
editor.close=noop
editor.rules={getWindows=function() return {} end}
editor.setData({owner=pc,row=api.getResource(pc,focus).resource})
editor.title.setValue("Renamed focus")
editor.maximum.setValue("1")
editor.save()
row.display(api.getResource(pc,focus))
assert(row.title.value=="Renamed focus" and row.ticks.value==1 and row.ticks.current==1)
ok(api.deleteResource(pc,points))
bad(api.consumeResource(pc,points))
dofile("tests/alpha.lua")
module("RMRewind","rewind")
module("RMStandard","standard")
module("RMCatalog","catalog")
module("RMConsequences","consequences").onInit()
module("RMSaves","saves").onInit()
module("RMPoison","poison")
module("RMDrain","drain")
module("RMAffliction","affliction").onInit()
if native then
    load("ActionSave",native.."/3.5E/scripts/manager_action_save.lua")
    ActionSaveCore={encodeActionText=function(q) return q.label end}
else ActionSave={getRoll=function(_,save) return {sType="save",sDesc=save} end} end
ActionCore=ActionCore or {encodeActionText=function(q) return q.label end}
if native then
    load("EffectQueryManager",native.."/CoreRPG/scripts/manager_effect_query.lua")
    load("NativeEffect",native.."/CoreRPG/scripts/manager_effect.lua")
    load("DiceManager",native.."/CoreRPG/scripts/manager_dice.lua")
    StringManager=load("NativeString",native.."/CoreRPG/scripts/manager_string.lua")
end
emitFinal=emit
dofile("tests/afflictions.lua")
dofile("tests/catalog.lua")
print("Resource Manager checks passed",arg[1] or "PFRPG",native and "native scripts + simulated FG" or "simulated FG")
