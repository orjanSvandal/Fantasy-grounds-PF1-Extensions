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
    emitFinal("onSavePostResolve",item[1],nil,roll)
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
