-- Run after reactions.lua. Load the real optional providers in manifest order.
-- With FG_NATIVE, use the private 3.5E comparison code shared by PFRPG.
local function noop() end
local function loadPackage(name,filename)
    local scope=setmetatable({},{__index=_G})
    _G[name]=scope
    setfenv(assert(loadfile(filename)),scope)()
end
local function packageFiles(dir,prefix,files)
    for name,suffix in pairs(files) do
        loadPackage(name,"extensions/PF1-"..dir.."/src/scripts/"..prefix..suffix..".lua")
    end
end
local attacker={id="combattracker.list.enemy"}
local mount={id="combattracker.list.mount"}
local rider={id="charsheet.rider"}
local weapon=rider.id..".weaponlist.ride"
local blade=attacker.id..".weaponlist.blade"
local nodes={[weapon]={path=weapon,name="Saddle",["pf1attackcheck.rollmode"]="skill",["pf1attackcheck.rollskill"]="Ride",
    ["pf1attackcheck.targetmode"]="stored",["pf1attackcheck.targetstored"]="TARGET.TOTAL",
    ["pf1attackcheck.targetmod"]=1,["pf1ad_damage_link"]="off"},
    [blade]={path=blade,name="Blade",["pf1ad_damage_link"]=""}}
for _,actor in ipairs({attacker,rider,mount}) do nodes[actor.id]=actor end
local function node(v) return type(v)=="table" and v or nodes[v] end
local function path(v) return type(v)=="table" and (v.path or v.id) or v end
local handlers,events,applied,checks,errors={}, {}, {}, {}, {}
local damage,comparisons,rideTotal=0,0,28
Session={IsHost=true,RulesetName="PFRPG"}
Comm={registerSlashHandler=noop,deliverChatMessage=noop,addChatMessage=function(msg) errors[#errors+1]=msg.text end}
OptionsManager={getOption=function(k) if k=="PF1AD_MODE" then return "always" end end,
    isOption=function(k,v) return k=="HRCC" and v=="on" end}
OOBManager={registerOOBMsgHandler=noop}
DB={findNode=node,getPath=path,getChild=noop,addHandler=noop,
    getChildList=function(n,key)
        if key=="weaponlist" and n==rider then return {nodes[weapon]} end
        return {}
    end,
    getValue=function(n,field,default) return (node(n) or {})[field] or default end}
ActorManager={getCTNodeName=path,getCTNode=node,getCreatureNode=node,getCreatureNodeName=path,hasCT=node,
    isPC=function(v) return v==rider end,getDisplayName=path,resolveActor=node}
ActorManager35E={getDefenseValue=function(_,_,r) comparisons=comparisons+1; r.nDefenseVal=20 end}
ActionCore={isActionText=function() return false end,encodeActionText=function(data) return data.label end,
    decodeLabelText=function() return "Ride" end}
ActionAttackCore={decodeRollData=noop}
DataCommon={isPFRPG=function() return Session.RulesetName=="PFRPG" end,skilldata={Ride={stat="dexterity"}}}
PF1CheckEffects={read=function() return {} end,hasFeint=noop,apply=noop}
GameManager={
    addEventFunction=function(event,fn)
        events[event]=events[event] or {}
        table.insert(events[event],fn)
    end,
    callEventFunctions=function(event,s,t,r)
        if event=="onPF1AttackCheckResolved" then checks[#checks+1]=r.sResult end
        for _,fn in ipairs(events[event] or {}) do fn(s,t,r) end
    end}
ActionsManager={registerResultHandler=function(k,v) handlers[k]=v end,getResultHandler=function(k) return handlers[k] end,
    createActionMessage=function(_,r) return {text=r.sDesc} end,
    resolveAction=function(s,t,r) handlers[r.sType](s,t,r) end,
    roll=function(s,t,r)
        if r.sType=="skill" then
            r.nTotal=rideTotal
            r.aDice={{type="d20",result=rideTotal-10}}
        end
        ActionsManager.resolveAction(s,t[1],r)
    end,
    actionDirect=function(s,_,rolls,targets)
        GameManager.callEventFunctions("onActionPostTargeting",s,targets,rolls)
        ActionsManager.roll(s,targets[1],rolls[1])
    end}
CharManager={getWeaponAttackRollStructures=function(item)
    return rider,{label=item.name,range="M"}
end,getSkillValue=function() return 10 end,
getWeaponDamageRollStructures=function() damage=damage+1 end}
local damageRequests,receipt=0
ActionDamageD20={getRoll=function(_,action)
    if action.label=="NPC axe" then return {sType="damage",sDesc="NPC axe",aDice={{type="d8",result=4}},nTotal=4} end
end}
handlers.damage=function(s,t,r)
    damageRequests=damageRequests+1
    receipt=function() ActionHealthD20.apply(s,t,r) end
end
ActionHealthD20={apply=noop}
ActionSaveCore={decodeLabelText=function() return "Reflex" end}
local saved
ActionSave={applySave=function(s,t,r) saved=r.sResult end}
local ext=os.getenv("FG_NATIVE")
if ext then
    loadPackage("ActionAttack",ext.."/3.5E/scripts/manager_action_attack.lua")
else
    ActionAttack={onAttack=function(s,t,r)
        ActorManager35E.getDefenseValue(s,t,r)
        r.sResult=r.nTotal>=r.nDefenseVal and "hit" or "miss"
        r.bCritThreat=r.aDice[1].result==20
        r.aMessages={"["..r.sResult:upper().."]"}
        ActionAttack.onAttackResolve(s,t,r,{text=r.sDesc})
        ActionAttack.onPostAttackResolve(s,t,r)
        GameManager.callEventFunctions("onAttackPostResolve",s,t,r)
    end,onPostAttackResolve=noop}
end
ActionAttack.applyAttack=function(s,t,r)
    if not r.sPF1ACPath then applied[#applied+1]={result=r.sResult,who=t,threat=r.bCritThreat} end
end
ActionAttack.onAttackResolve=function(s,t,r) ActionAttack.applyAttack(s,t,r) end
ActionAttack.getRoll=function(_,action)
    if action.label=="NPC axe" then
        return {sType="attack",sDesc="NPC axe",nTotal=24,nMod=10,aDice={{type="d20",result=14}}}
    end
    return {sType="attack",sDesc="Saddle",aDice={}} end
handlers.attack=ActionAttack.onAttack
handlers.grapple=ActionAttack.onGrapple or ActionAttack.onAttack
handlers.skill=noop
TRNative.onInit()
packageFiles("Skill-Checks","manager_pf1_",{PF1FG="fg",PF1SkillRolls="skill_rolls",PF1CheckFormula="check_formula",PF1AttackChecks="attack_checks"})
packageFiles("Auto-Damage","manager_auto_damage",{PF1AutoDamage="",PF1AutoDamageData="_data",
    PF1AutoDamageRecords="_records",PF1AutoDamageCasts="_cast",PF1AutoDamageAfter="_after",PF1AutoDamageRoll="_roll"})
PF1AttackChecks.onTabletopInit()
PF1AutoDamage.onTabletopInit()
assert(PF1AutoDamage.enabled())
assert(#PF1AutoDamageRecords.listActions(rider)>=2)
assert(not PF1AutoDamage.executeLink(rider,attacker,"attack:weaponlist.missing",{}))
local api
-- Use the production service initializer, replacing only persistence and UI.
TRPrompt.install=noop
TRPrompt.user=function() return "rider" end
local prompt
TRPrompt.offer=function(e,p) prompt={e=e,p=p} end
TRRecords.install=noop
TRRecords.live=function() return true end
TRRecords.relation=function(_,id) return id==attacker.id and "enemy" or "ally" end
TRRecords.count=function() return 0 end
TRRecords.spend=noop
TRManager.onTabletopInit()
api=PF1TR.api
local config={id="ride",owner=rider.id,enabled=true,event="attack",phase="preliminary",name="Mounted example",
    source="enemy",target="ally",outcome="hit",costs={round=1},link="attack:weaponlist.ride",producer="",
    destination="source",mode="conditional",pass="miss",fail="unchanged"}
api.register(config)
local function answer(yes)
    local e,p=prompt.e,prompt.p
    assert(api.answer(e.id,p.key,p.user,{ride=yes}))
    assert(e.finished,table.concat(errors,"; "))
end
local function attack(kind,die,total)
    local r={sType=kind or "attack",sDesc="Blade [PF1AD W "..blade.."]",nTotal=total or 24,
        nMod=10,aDice={{type="d20",result=die or 14}}}
    ActionsManager.resolveAction(attacker,mount,r)
    return r
end
for _,ruleset in ipairs({"PFRPG","3.5E"}) do
    Session.RulesetName=ruleset
    for _,value in ipairs({28,24,19}) do
        local n,prior,before=#applied,damage,comparisons
        rideTotal=value
        local r=attack()
        assert(#applied==n and prompt.e.total==24 and prompt.e.defense==20 and prompt.e.result=="hit")
        answer(true)
        assert(#checks>0,table.concat(errors,"; "))
        local hit=value<=24
        assert(checks[#checks]==(hit and "miss" or "hit"),table.concat(errors,"; "))
        assert(#applied==n+1 and applied[n+1].result==(hit and "hit" or "miss"),table.concat(errors,"; "))
        assert(comparisons==before+1 and r.nTotal==24)
        assert(damage==prior+(hit and 1 or 0),"Auto Damage must see the final verdict only")
    end
end
Session.RulesetName="PFRPG"
rideTotal=28
local threat=attack("attack",20)
answer(true)
assert(not threat.bCritThreat and threat.sResult=="miss")
local n=#applied
local fumble=attack("attack",1,11)
assert(#applied==n+1 and not next(api.pending()))
config.phase,config.outcome,config.mode="before","","defense"
api.register(config)
for _,v in ipairs({28,24,19}) do
    rideTotal=v
    local count=comparisons
    local roll=attack()
    assert(prompt.e.total==24 and not prompt.e.result and comparisons==count)
    answer(true)
    assert(roll.nDefenseVal==math.max(20,v),table.concat(errors,"; ").." AC "..tostring(roll.nDefenseVal))
    assert(roll.nTotal==24 and comparisons==count+1 and roll.sResult==(v>24 and "miss" or "hit"))
end
config.phase,config.outcome,config.mode="preliminary","always","defense"
api.register(config)
local missed=attack("attack",5,15)
assert(prompt.e.phase=="before" and not missed.sResult)
answer(false)
assert(missed.sResult=="miss" and missed.nDefenseVal==20)
config.outcome,config.mode="miss","none"
api.register(config)
local provisional=attack("attack",5,15)
assert(prompt.e.result=="miss" and prompt.e.phase=="preliminary")
answer(false)
assert(provisional.sResult=="miss")
config.phase,config.outcome,config.mode="preliminary","hit","conditional"
config.event="cmb"
api.register(config)
local cmb=attack("grapple")
answer(false)
assert(cmb.sResult=="hit")
api.remove("ride")
api.register({id="save",owner=rider.id,event="save",phase="preliminary",enabled=true})
ActionSave.applySave(rider,attacker,{sType="save",sResult="failure",nTarget=18,nTotal=16})
assert(not saved and api.modify(prompt.e.id,"success"))
api.resume(prompt.e.id)
assert(saved=="success")
local d=PF1AutoDamageData
local id,lease=d.acquire(nil,"test")
local fired
d.initializeLink(id,{producer=weapon,seed={actor=attacker,total=0,dice={{result=0}}}},function(v) fired=v end)
assert(d.getValue(id,attacker,"TOTAL")==0 and d.getValue(id,attacker,"NATURAL")==0)
assert(d.getValue(id,rider,"TOTAL")==nil)
local child=d.retain(id)
d.designate(id,weapon,"hit")
d.designate(id,blade,"miss")
d.release(lease)
assert(not fired)
d.release(child)
assert(fired=="hit" and not d.isActive(id))
print("Auto Damage + Skill Checks + TRM passed in both ruleset modes ("..(ext and "private comparison" or "mock comparison")..")")

-- Two native target callbacks can wait concurrently. Editing the verdict of
-- one callback cannot touch its sibling, even with the same original total.
api.remove("save")
config.event="attack"
api.register(config)
rideTotal=28
local first=attack()
local p1=prompt
local second=attack()
local p2=prompt
assert(p1.e.id~=p2.e.id)
assert(api.answer(p2.e.id,p2.p.key,"rider",{}))
assert(api.answer(p1.e.id,p1.p.key,"rider",{ride=true}))
assert(first.sResult=="miss" and second.sResult=="hit")
assert(not api.answer(p1.e.id,p1.p.key,"rider",{ride=true}))
api.remove("ride")

-- Real Auto Damage dispatch with a deferred native health receipt.
CombatManager=CombatManager or {}
CombatManager.isCTHidden=function() return false end
local step={attack={label="NPC axe",range="M",modifier=10},label="NPC axe",damage={label="NPC axe",clauses={{}}}}
local completed,issue=0,nil
local before=#applied
local context=assert(PF1AutoDamage.executeNPCStep(attacker,mount,step,true,function(_,why)
    completed=completed+1
    issue=why
end))
assert(#applied==before+1 and applied[#applied].who==mount)
assert(damageRequests==1 and completed==0 and d.isActive(context),table.concat(errors,"; "))
receipt()
assert(completed==1 and not issue and not d.isActive(context) and damageRequests==1,issue)
print("Native NPC component waited for one explicit-target Auto Damage application")

-- Provider absence and an explicitly manual verdict. No AD API is required
-- for the queue, and an unset automatic return cannot silently consume a use.
PF1AutoDamage=nil
PF1AutoDamageData=nil
PF1AttackChecks=nil
local manual=api.register({id="manual",owner=rider.id,name="No integrations",event="manual",phase="test",
    enabled=true,mode="conditional",pass="miss",auto=true})
local e={event="manual",phase="test",result="hit",validate=function() return true end}
api.publish(e,noop)
assert(e.job.manual and not e.job.started)
assert(not api.submit(e.id,e.job.key,"success"))
assert(e.job.begin())
assert(api.submit(e.id,e.job.key,"success") and e.finished and e.finalResult=="miss")
api.remove(manual.id)
print("Concurrent target verdicts and manual fallback passed")
