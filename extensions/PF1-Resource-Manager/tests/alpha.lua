local rm=PF1ResourceManager
local pc,ct="charsheet.id-00001","combattracker.list.id-00001"
assert(rm.API_VERSION==2 and RMPolicy.current().name==(arg[1] or "PFRPG"))
local ref=RMPolicy.identify(ct,true)
assert(ref.owner==pc and RMPolicy.valid(ref))
local snapshot=rm.snapshot().state
assert(rm.restoreSnapshot({version=1,records=snapshot.records,combat=snapshot.combat}).ok)
assert(rm.snapshot().state.version==2)
local legacy=Utility.encodeJSON({records=snapshot.records,combat=snapshot.combat})
DB.setValue("pf1rm.ledger","string",legacy)
RMStore.onInit()
RMRecovery.reconcile()
assert(DB.getValue("pf1rm.backup1")==legacy and next(RMStore.read(pc)))
local a,b="combattracker.list.id-00002","combattracker.list.id-00003"
local function ok(r) assert(r.ok,r.reason); return r end
local spec={name="Focus",boxes=true}
local focus=ok(rm.registerResource(a,"test:focus",spec))
local other=ok(rm.registerResource(b,"test:focus",spec))
assert(other.id~=focus.id)
local events=0
ok(rm.subscribeState("test",function(e)
    if e.kind=="balance" then events=events+1; assert(not rm.resetResource(a,focus.id).ok) end
end))
ok(rm.consumeResource(a,focus.id))
local before=DB.getValue("pf1rm.ledger")
assert(ok(rm.registerResource(a,"test:focus",spec)).duplicate)
assert(DB.getValue("pf1rm.ledger")==before and events==1)
assert(not ok(rm.getAvailability(a,focus.id)).ready)
assert(rm.registerResource(a,"test:focus",{name="Changed"}).conflict)
assert(ok(rm.updateResource(a,focus.id,{maximum=2},1)).value==0)
assert(not rm.updateResource(a,focus.id,{maximum=4},1).ok)
assert(ok(rm.registerResource(ct,"smite",{name="Smite",maximum=3})).owner==pc)
local shared=ok(rm.registerResource("shared:test","test:ki",{name="Ki",maximum=4,members={a,b},cost=2}))
assert(not rm.getAvailability(shared.owner,shared.id,{actor=ct}).ok)
assert(ok(rm.getAvailability(shared.owner,shared.id,{actor=b})).cost==2)
rm.unsubscribeState("test")
local function use(actor,r,id)
    return rm.reserveUse({actionId=id,actor=actor,uses={{id=r.id,owner=r.owner}}})
end
local hold=ok(use(a,shared,"hold"))
local second=ok(use(b,shared,"second"))
assert(not use(a,shared,"third").ok)
ok(rm.cancelUse(second.ticket))
assert(not rm.commitUse(hold.ticket,"hit").ok)
ok(rm.commitUse(hold.ticket,"declare"))
assert(ok(use(a,shared,"hold")).duplicate and not use(b,shared,"hold").ok)
local breathSpec={name="Breath",maximum=2,spendAt="dispatch",recharge={amount="1d4",restore="reset"}}
local breath=ok(rm.registerResource(a,"breath",breathSpec))
local ticket=ok(use(a,breath,"breath1"))
assert(not use(a,breath,"race").ok)
local rng=math.random
math.random=function(sides) assert(sides==4); return 4 end
ok(rm.commitUse(ticket.ticket,"dispatch"))
math.random=rng
assert(ok(rm.registerResource(a,"breath",breathSpec)).duplicate)
RMStore.onInit()
RMRecovery.reconcile()
assert(ok(rm.getAvailability(a,breath.id)).remaining==4)
assert(ok(use(a,breath,"breath1")).duplicate)
assert(not rm.consumeResource(a,breath.id).ok)
local round=RMStore.extra().timeline.round or 0
DB.setValue("combattracker.round","number",round+4)
RMRecovery.round(round+4)
RMRecovery.turn(a,"turnstart",true)
assert(not ok(rm.getAvailability(a,breath.id)).ready)
RMRecovery.turn(a,"turnstart")
assert(ok(rm.getAvailability(a,breath.id)).value==2)
local path=a..".actions.id-00001"
ok(rm.bindAction(a,path,a,breath.id))
ok(RMBridge.handle(a,{cmd="execute",path=path,targets={a,b,ct},rolls={"cast"}}))
assert(ok(rm.getAvailability(a,breath.id)).value==1)
ok(rm.adjustRecharge(a,breath.id,{clear=true},1))
assert(ok(rm.getAvailability(a,breath.id)).ready)
local stale=ok(use(a,breath,"removed"))
DB.setValue(a,"pf1rmidentity","string","")
assert(not rm.commitUse(stale.ticket,"dispatch").ok and not rm.registerResource(a,"breath",breathSpec).ok)
