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
