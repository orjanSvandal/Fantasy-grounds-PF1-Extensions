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
