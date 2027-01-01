-- Run from extensions/PF1-Resource-Manager. Use its real v2 provider,
-- transaction ledger, tagged save and immediate consequence handlers.
dofile("tests/run.lua")
local pc,ct="charsheet.id-00001","combattracker.list.id-00001"
local npc="combattracker.list.id-00003"
local rm=PF1ResourceManager
local links=setmetatable({},{__index=_G})
setfenv(assert(loadfile("../PF1-Auto-Damage/src/scripts/links.lua")),links)()
local id=assert(rm.saveResource(pc,nil,{name="Vials",maximum=3}).id)
local proof={status="injury",amount=2,target=ct,source=ct}
ActorManager.getCTNodeName=function(a) return a==pc and ct or a end
PF1AutoDamageData={isActive=function(c) return c=="context" end}
-- The matching native wound frame and opaque handles are tested in auto_damage.lua.
PF1AutoDamage={tell=function(why) error(why) end,verifyInjury=function(h) if h==proof then return proof end end,
    withInjury=function(t,h,fn) assert(t.target==pc and h==proof); proof.id=rm.newActionId(); return fn(h) end}
local roll,done=nil,0
ActionsManager.actionDirect=function(_,kind,rs)
    assert(kind=="save" and #rs==1 and not roll)
    roll=rs[1]
end
local function finish() done=done+1 end
local function run(consume,injury)
    local t={source=pc,target=pc,context="context",receipt={hit=true,injury=injury},
        route={once="row",spec={key="rm:marsh",dc=18,resource=id,consume=consume}}}
    links.expose(t,finish)
end
local function save(outcome)
    local r=assert(roll)
    assert(r.nTarget==18 and r.tActionTags[1]=="disease")
    r.sResult=outcome
    roll=nil
    emitFinal("onSavePostResolve",pc,nil,r)
    emitFinal("onSavePostResolve",pc,nil,r)
end
run("hit")
assert(done==1 and not roll and rm.getResource(pc,id).value==2)
run("delivery",proof)
assert(done==1 and rm.getResource(pc,id).value==1)
save("success")
assert(done==2 and not rm.getAfflictions().pending)
run("injury",proof)
assert(done==2 and rm.getResource(pc,id).value==0)
save("failure")
assert(done==3 and not rm.getAfflictions().pending and next(rm.getAfflictions().cases))
print("Auto Damage + RM v2 ledger, delayed saves and future disease progression passed")

-- Immediate effects use the same native queue without scheduling another case.
local added={}
EffectManager.isDelayedUpdate=function() return false end
EffectManager.addEffectByTable=function(_,e)
    added[#added+1]=e.sName
    return DB.findNode(ct)
end
local before=next(rm.getAfflictions().cases)
local row={value="instant",name="Touch",items={{kind="abilityDamage",ability="STR",amount="1d6"},
    {kind="abilityDrain",ability="CHA",amount=2}}}
local t={source=pc,target=pc,context="context",route={spec=row}}
links.immediate(t,finish)
assert(done==4 and #added==2 and added[1]:match("STACK; Touch; Ability Damage; STR: %-([1-6])$") and added[2]:match("CHA: %-2$"))
row.save,row.dc="will",17
for _,result in ipairs({"success","failure"}) do
    links.immediate(t,finish)
    local pending=assert(roll)
    roll=nil
    pending.sResult=result
    emitFinal("onSavePostResolve",pc,nil,pending)
    emitFinal("onSavePostResolve",pc,nil,pending)
    assert(#added==(result=="success" and 2 or 4))
end
assert(done==6 and next(rm.getAfflictions().cases)==before and not rm.getAfflictions().pending)
print("Immediate STACK links, saved and unsaved, passed")
