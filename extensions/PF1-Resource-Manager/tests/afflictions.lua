local rm=PF1ResourceManager
local pc,ct="charsheet.id-00001","combattracker.list.id-00001"
local npc="combattracker.list.id-00003"
local function ok(r) assert(r.ok,r.reason); return r end
local function state() return rm.getAfflictions() end
local function case() local _,c=next(state().cases); return c end
local pending={}
local immune=false
EffectManager={getCompsDataByTag=function() return immune and {{remainder={"poison"}}} or {} end}
StringManager.simplify=function(s) return s:lower():gsub("%-","") end
ActionsManager.actionDirect=function(victim,kind,rolls)
    assert(kind=="save" and #rolls==1 and rolls[1].bVsSave)
    local r=rolls[1]
    if os.getenv("PF1_NATIVE") then r=UtilityManager.decodeRollFromOOB(UtilityManager.encodeRollToOOB(r)) end
    pending[#pending+1]={victim,r}
end
local function resolve(dc,outcome,tag)
    local item=assert(table.remove(pending,1))
    local roll=item[2]
    assert(roll.nTarget==dc and roll.tActionTags[1]==(tag or "poison"))
    roll.sResult=outcome
    if os.getenv("PF1_NATIVE") then
        ActorManager.getDisplayName=tostring
        ActionCore.decodeLabelText=tostring
        ActionSaveCore.handleSaveSuccess=function() end
        ActionSaveCore.handleSaveFail=function() end
        ActionsManager.outputResult=function() end
        roll.nTotal=10
        ActionSave.applySave(item[1],nil,roll)
    else emitFinal("onSavePostResolve",item[1],nil,roll) end
    emitFinal("onSavePostResolve",item[1],nil,roll)
end
local function expose(key,id,overrides,source,count,fn)
    return ok(rm.exposeAffliction({target=ct,source=source,key=key,actionId=id,
        verified=true,overrides=overrides,count=count},fn))
end
local function jump(n)
    local r=RMStore.extra().timeline.round+n
    DB.setValue("combattracker.round","number",r)
    RMRecovery.round(r); RMRecovery.round(r)
end
ok(rm.defineAffliction({key="oil",name="Oil",kind="poison",baseDC=13,checks=4,cure={successes=1}}))
local calls=0
expose("oil","x1",nil,npc,nil,function(r) assert(r.status=="contracted"); calls=calls+1 end)
expose("oil","x2")
assert(#pending==1)
resolve(13,"failure")
assert(case().remaining==4 and calls==1 and expose("oil","x1",nil,npc).duplicate)
local pf=DataCommon.isPFRPG()
resolve(pf and 15 or 13,"success")
assert(case().doses==1 and case().successes==0)
expose("oil","x3")
resolve(pf and 15 or 13,"failure")
assert(case().remaining==(pf and 6 or 4))
jump(1)
assert(#pending==0)
RMRecovery.turn(ct,"turnstart"); RMRecovery.turn(ct,"turnstart")
resolve(pf and 15 or 13,"failure")
assert(case().remaining==(pf and 5 or 3))
expose("oil","x4",nil,npc)
resolve(pf and 17 or 13,"failure")
assert(case().remaining==(pf and 7 or 3))
expose("oil","x5",{baseDC=20})
resolve(20,"failure")
for id,c in pairs(state().cases) do if c.dc==20 then ok(rm.controlAffliction(id,"remove")) end end
jump(10000)
assert(#pending==1)
resolve(pf and 17 or 13,"critsuccess")
assert(not case() and #pending==0)
immune=true
assert(expose("oil","im").result.status=="immune")
immune=false
if pf then
    expose("oil","bulk",{method="ingested"},nil,3)
    resolve(17,"failure")
    assert(case().remaining==8)
    ok(rm.controlAffliction(case().id,"remove"))
end
ok(rm.defineAffliction({key="fever",kind="disease",name="Fever",baseDC=12,onset={amount=1,unit="day"},
    frequency={amount=1,unit="day"},cure={successes=2,consecutive=false}}))
expose("fever","d")
resolve(12,"failure","disease")
jump(14400*5)
assert(#pending==1)
resolve(12,"success","disease")
resolve(12,"failure","disease")
assert(case().streak==0 and case().successes==1)
resolve(12,"success","disease")
assert(#pending==0 and not case())
expose("oil","cancel")
local w=state().pending
ok(RMAffliction.resolve(w.request,"cancelled"))
assert(state().pending.review)
ok(rm.adjudicate(w.id,"cancel"))
resolve(13,"failure")
assert(not case())
local effects={}
ActionCore.isCondition=function(s) return s=="unconscious" end
EffectManager.isDelayedUpdate=function() return false end
EffectManager.addEffectByTable=function(actor,e)
    assert(e.sName:find("^STACK; "))
    if NativeEffect then
        local keep=EffectManager
        EffectManager=NativeEffect
        local copy=RMStore.copy(e)
        assert(not NativeEffect.onCheckEffectAddIgnoreDuplicate(actor,copy))
        assert(not copy.sName:find("STACK"))
        local phrases=NativeEffect.parseEffect(copy.sName)
        if #phrases==3 then assert(NativeEffect.parseEffectCompSimple(phrases[3]).mod<0) end
        EffectManager=keep
    end
    effects[#effects+1]={actor,e}
    return "effects.id-"..#effects
end
expose("rm:glassfang","glass")
resolve(17,"failure")
if state().pending then error(state().pending.review) end
assert(effects[1][1]==pc and effects[1][2].sName:find("Ability Damage; STR: %-"))
jump(3)
resolve(17,"success"); resolve(17,"failure"); resolve(17,"success")
assert(case().streak==1 and #effects==2)
jump(2); resolve(17,"success")
assert(not case() and #effects==2)
ok(rm.exposeAffliction({target=npc,key="rm:ash",verified=true,actionId="ash"}))
resolve(15,"failure","curse")
assert(effects[3][1]==npc and effects[3][2].sName:find("Ability Drain; STR: %-1"))
jump(14400); resolve(15,"failure","curse")
assert(effects[4][2].nDuration==600)
ok(rm.controlAffliction(case().id,"cure"))
expose("rm:dusk","dusk")
resolve(14,"failure")
jump(2)
resolve(14,"failure")
assert(effects[6][2].nDuration>=600)
resolve(14,"failure")
assert(not case())
expose("rm:marsh","m")
resolve(12,"failure","disease")
assert(#effects==7)
jump(14400*3)
resolve(12,"failure","disease")
assert(#effects==9)
resolve(12,"success","disease")
resolve(12,"success","disease")
assert(not case())
local proof={id="proof",target=ct,source=npc}
PF1AutoDamage={verifyInjury=function(handle) if handle==proof then return proof end end}
assert(not rm.exposeInjury({}, "rm:rustthorn").ok)
local delivered=0
ok(rm.exposeInjury(proof,"rm:rustthorn",nil,function() delivered=delivered+1 end))
assert(ok(rm.exposeInjury(proof,"rm:rustthorn")).duplicate)
resolve(13,"success")
assert(delivered==1)
local src="0"
local pool=ok(rm.createResourcePool(src,{name="scope",maximum=3}))
local action=ok(rm.beginAction(src,{{op="consume",id=pool.id,timing="complete"}},
    {rolls={"cast","castsave"},targets={ct,npc},suppressed={[npc]=true}}))
ok(rm.actionDispatched(src,action.actionId))
ok(rm.resolveResult(src,action.actionId,1,ct))
ok(rm.resolveResult(src,action.actionId,1,npc))
assert(ok(rm.resolveResult(src,action.actionId,2,ct)).complete)
assert(rm.getResource(src,pool.id).value==2)
TRSpace={ordered=ipairs}
TRRecords={ct=function(path) return path end}
TRRegistry={}
setfenv(assert(loadfile("../PF1-Trigger-Reaction-Manager/src/scripts/registry.lua")),setmetatable(TRRegistry,{__index=_G}))()
local registry=TRRegistry.new({error=error})
registry.registerEvent("save",{preliminary={}})
local charge=ok(rm.registerResource(npc,"react",{name="Reaction",maximum=1}))
local reaction=registry.register({id="test",event="save",phase="preliminary",enabled=true,
    owner=npc,resourceUse={uses={{id=charge.id}}}})
local offer=assert(registry.reserve(reaction,{}))
assert(not rm.getAvailability(npc,charge.id).ready)
assert(registry.release(offer))
local accepted=assert(registry.reserve(reaction,{}))
assert(registry.consume(accepted) and not registry.consume(accepted))
assert(rm.getResource(npc,charge.id).value==0)
local participant,listener
local restoring=false
PF1CombatRewind={participantVersion=function() return 1 end,
    registerParticipant=function(key,p) assert(key=="pf1rm"); participant=p; return true end,
    subscribeLifecycle=function(fn) listener=fn end,isRestoring=function() return restoring end}
RMRewind.onTabletopInit()
local breath=ok(rm.registerResource(npc,"ice",{name="Ice",recharge={amount=3,restore="reset"}}))
ok(rm.transact({owner=npc,actionId="spent",durable=true,operations={{id=breath.id,op="consume"}}}))
expose("rm:glassfang","rewind")
assert(participant.busy() and not participant.validate(participant.capture()))
resolve(17,"failure")
jump(1); RMRecovery.turn(ct,"turnstart")
resolve(17,"success")
local checkpoint=participant.capture()
assert(participant.validate(checkpoint) and not participant.busy())
jump(10)
resolve(17,"success")
assert(not case() and rm.getAvailability(npc,breath.id).ready)
listener("opened",{id=1})
assert(not rm.consumeResource(npc,breath.id).ok)
listener("committing",{id=1})
local count=#effects
restoring=true
assert(participant.restore(checkpoint))
RMRecovery.turn(ct,"turnstart")
restoring=false
listener("completed",{id=1})
assert(#effects==count and #pending==0 and case().streak==1)
assert(rm.getAvailability(npc,breath.id).remaining==2)
assert(ok(rm.transact({owner=npc,actionId="spent",durable=true,operations={{id=breath.id,op="consume"}}})).duplicate)
local path=npc..".actions.id-00009"
local daily=ok(rm.registerResource(npc,"daily",{name="Daily",maximum=3}))
ok(rm.bindAction(npc,path,npc,daily.id))
local cancel
PF1SpellTargeting={attachExecution=function(p,id,fn) assert(p==path); cancel=fn; return true end}
local preview=ok(rm.reserveTargeting(path))
assert(rm.getResource(npc,daily.id).value==3 and rm.getResource(npc,daily.id).available==2)
cancel()
assert(rm.getResource(npc,daily.id).available==3)
local function submit(hold)
    return RMBridge.handle(npc,{cmd="execute",path=path,execution=hold.ticket,previewHold=true,
        rolls={"cast"},targets={npc,ct}})
end
assert(not pcall(submit,preview))
local accepted=ok(rm.reserveTargeting(path))
assert(ok(submit(accepted)).executionId==accepted.actionId and not pcall(submit,accepted))
assert(rm.getResource(npc,daily.id).value==2)
local paid=ok(rm.reserveUse({actor=npc,source=path,actionId="paid",uses={{id=daily.id}}}))
ok(rm.commitUse(paid.ticket,"declare"))
local function launch()
    assert(RMBridge.handle(npc,{cmd="execute",path=path,rolls={"cast"},targets={ct,npc}}).paid)
end
ok(rm.dispatchPaid(paid.ticket,path,launch))
assert(not rm.dispatchPaid(paid.ticket,path,launch).ok)
assert(rm.getResource(npc,daily.id).value==1)
-- Failed second component must never replay the successful first one.
ok(rm.controlAffliction(case().id,"remove"))
local adds=0
local nativeAdd=EffectManager.addEffectByTable
EffectManager.addEffectByTable=function()
    adds=adds+1
    if adds==1 then return "ct.effect.one" end
end
expose("rm:marsh","partial",{onset=false})
resolve(12,"failure","disease")
local w=assert(state().pending)
assert(w.review and w.index==2 and adds==2)
RMStore.onInit()
RMAffliction.invalidate()
assert(state().pending.review and adds==2)
ok(rm.adjudicate(w.id,"waived"))
assert(not state().pending and adds==2)
ok(rm.controlAffliction(case().id,"remove"))
-- Late save after cancellation and a new request cannot complete the new one.
expose("oil","late")
ok(rm.adjudicate(state().pending.id,"cancel"))
expose("oil","fresh")
resolve(13,"failure")
assert(state().pending and not case())
resolve(13,"success")
assert(not state().pending and not case())
-- The slash panel uses the same ledger, not widget-local balances.
local function control()
    local v={}
    v.setValue=function(n) v.value=n end
    v.getValue=function() return v.value end
    v.setText=v.setValue
    v.setVisible=function(b) v.visible=b end
    return v
end
local panel={chosen=control(),definition=control(),status=control(),value=control()}
for _,key in ipairs({"query","position","earlier","later","filterlabel","jlabel"}) do panel[key]=control() end
for i=1,6 do panel["b"..i]=control() end
local rows
panel.entries={closeAll=function() rows={} end,createWindow=function()
    return {setup=function(text,data) rows[#rows+1]=data end}
end}
setfenv(assert(loadfile("src/campaign/gm.lua")),setmetatable(panel,{__index=_G}))()
panel.onInit()
panel.choose({kind="actors",data=npc})
panel.list("resources")
for _,row in ipairs(rows) do if row.data.id==daily.id then panel.choose(row) end end
assert(panel.b3.value=="Use")
panel.run(3)
assert(rm.getResource(npc,daily.id).value==0)
panel.list("definitions")
assert(#rows>=5)
panel.onClose()
if pf then
    panel.onInit()
    panel.list("definitions")
    assert(#rows==30)
    panel.page(1)
    assert(panel.position.value:match("^31%-60"))
    panel.query.setValue("standard manual liquid leprosy")
    panel.filterCatalog()
    assert(#rows==1)
    panel.choose(rows[1])
    assert(not panel.b1.visible and panel.status.value:find("Manual") and panel.definition.value:find("distinct"))
    panel.query.setValue("dire rat")
    panel.filterCatalog()
    panel.choose(rows[1])
    assert(panel.value.value=="11")
    panel.query.setValue("standard automated wyvern")
    panel.filterCatalog()
    panel.choose(rows[1])
    assert(panel.b1.visible and panel.value.value=="17")
    panel.run(3)
    assert(Utility.decodeJSON(panel.definition.value).baseDC==17)
    panel.onClose()

    EffectManager.addEffectByTable=nativeAdd
    local key="pf1:poison-wyvern-poison"
    local count=#effects
    expose(key,"standard-one")
    resolve(17,"failure")
    assert(case().remaining==6 and #effects==count+1)
    expose(key,"standard-two")
    resolve(19,"failure")
    assert(case().remaining==9 and #effects==count+2 and case().doses==2)
    assert(expose(key,"standard-two").duplicate and #effects==count+2)
    local p=ok(rm.getDefinition(key)).definition
    p.key,p.name,p.checks="gm:alternate","Wyvern Poison",1
    ok(rm.defineAffliction(p))
    assert(case().profile.checks==6 and case().dc==19 and case().remaining==9)
    ok(rm.controlAffliction(case().id,"remove"))
    expose("pf1:poison-shadow-essence","secondary")
    resolve(17,"failure")
    assert(effects[#effects][2].sName:find("Ability Drain; STR: %-1"))
    jump(2)
    resolve(17,"failure")
    assert(effects[#effects][2].sName:find("Ability Damage; STR: %-"))
    resolve(17,"success")
    assert(not case())
end
