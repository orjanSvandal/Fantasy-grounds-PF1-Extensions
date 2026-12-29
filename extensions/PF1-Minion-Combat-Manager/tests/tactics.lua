-- Run from repository root, Lua 5.1. Real Geometry and NPC alternatives,
-- simulated native record parser, tracker, map commits and provider callbacks.
local function loadScript(name,path)
    -- FGU can load script bodies before exposing Lua globals such as pairs.
    local env={}
    _G[name]=env
    if not name:match("^MCM") then setmetatable(env,{__index=_G}) end
    setfenv(assert(loadfile(path)),env)()
    setmetatable(env,{__index=_G})
end
for _,package in ipairs({"Map-Geometry-Manager","Minion-Combat-Manager"}) do
    local dir="extensions/PF1-"..package.."/src/"
    local f=assert(io.open(dir.."extension.xml"))
    for name,path in f:read("*a"):gmatch('<script name="(.-)" file="(.-)"') do loadScript(name,dir..path) end
    f:close()
end
loadScript("PF1AutoDamageMechanics","extensions/PF1-Auto-Damage/src/scripts/mechanics.lua")
loadScript("PF1AutoDamageRecords","extensions/PF1-Auto-Damage/src/scripts/manager_auto_damage_records.lua")
local function approx(a,b) assert(math.abs(a-b)<1e-8,tostring(a).." vs "..tostring(b)) end
Session={IsHost=true}
DataCommon={isPFRPG=function() return true end}
local W=MCMWeapons
local function weapon(name,r)
    return W.classify({reach=10},{label=name,range=r},name)
end
assert(weapon("+2 masterwork cold iron glaive").max==20)
assert(weapon("glaive").min==15 and weapon("whip").min==0)
assert(weapon("unlisted blade").max==10 and weapon("bite").min==0)
assert(not weapon("mystery","R"))
assert(weapon("mwk composite long bow","R").increment==110)
assert(weapon("dagger","R").increments==5 and weapon("dagger","M").type=="melee")
assert(weapon("javelin","R").increment==30)
local function component(modifier)
    return {attack={modifier=modifier,crit=19},damage={clauses={{dice={"d4"},modifier=0,mult=2}}}}
end
local ref={line="test",key="test",profiles={{type="melee"},{type="melee"}},steps={component(0)}}
local t={id="p",hp=3,ac=11,flat=9,touch=8}
local n={sneak={count=1,sides=6}}
local function estimate(s) return MCMStats.compare({},n,ref,t,s or {}) end
local single=estimate()
approx(single.components[1].hit,.5)
approx(single.components[1].critical,.05)
approx(single.expected,1.375)
approx(single.kill,.45*.25+.05*13/16)
approx(single.effective,.45*2.25+.05*47/16)
local sneak=estimate({denied=true})
approx(sneak.expected-sneak.base.expected,.6*3.5)
approx(estimate({flank=true}).expected,sneak.expected)
approx(estimate({touch=true}).components[1].hit,.65)
approx(estimate({penalty=-100}).components[1].hit,.05)
approx(estimate({penalty=100}).components[1].hit,.95)
t.conceal=.2
assert(not estimate({denied=true}).sneak)
t.conceal=nil
ref.profiles[1].type="ranged"
assert(estimate({denied=true,distance=30}).sneak and not estimate({denied=true,distance=31}).sneak)
assert(estimate({penalty=-4}).expected<single.expected)
ref.profiles[1].type="melee"
ref.steps[2]=component(-5)
local full=estimate()
approx(full.components[2].hit,.25)
approx(full.expected,1.375*1.5)
-- Enumerate non-defeat outcomes with total damage 0 through 3.
local p0,p1,p2=.5,.45/4,.45/4+.05/16
local p3=.45/4+.05*2/16
approx(full.kill,1-((p0+p1+p2+p3)*.75+(p0+p1+p2)*p1/2+(p0+p1)*p2/2+p0*p3/2))
local flanked=estimate({flank=true})
approx(flanked.expected-flanked.base.expected,(.6+.35)*3.5)
n.effects="dmg: 1d6 precision"
assert(estimate({flank=true}).ambiguous and not estimate({flank=true}).sneak)
t.dr=100
assert(estimate().kill==0)
print("Weapon profiles, exact hit, confirmation, capped damage, defeat and precision passed")

Session={IsHost=true}
CombatManager={}
local db={}
local function node(id)
    db[id]=db[id] or {id=id,name=id}
    return db[id]
end
DB={createNode=node,findNode=function(id) return db[id] end,getPath=function(r) return r.id end,
    getValue=function(r,key,default)
        if key=="sourcelink" then return "npc",r.source end
        return r[key] or default
    end,
    setValue=function(r,key,_,v) r[key]=v end,
    getChildList=function(r,key)
        if key then return r[key] or {} end
        local out={}
        for id,item in pairs(db) do if id:sub(1,#r.id+1)==r.id.."." then out[#out+1]=item end end
        return out
    end}
ActorManager={resolveActor=function(id) return db[id] or id end,isRecordType=function() return true end,
    isPC=function() return false end}
ActorHealthManager={getHealthStatus=function() return "Healthy" end,isDyingOrDeadStatus=function() return false end,
    isDyingOrDead=function() return false end}
CombatManager2={parseAttackLine=function(_,line)
    local a,d,choices={},{},{}
    for name in line:gsub(" or "," "):gmatch("%w+") do
        local i=#a+1
        a[i]={label=name,count=name=="claws" and 2 or 1,range=(name=="longbow" or name=="pistol" or name=="revolver") and "R" or "M",modifier="+8"}
        d[i]={clauses={{dice={"d8"},modifier=4,mult=2}}}
        choices[i]={i}
    end
    return a,d,choices
end}
local map=MGRegistry.register({id="arena",bounds={left=0,top=0,right=32,bottom=24}})
local function put(id,x,y,z)
    local r=node(id)
    r.friendfoe=id=="m" and "foe" or "friend"
    r.hp,r.cmd,r.ac_final,r.ac_flatfooted,r.ac_touch=24,15,16,14,12
    MGRegistry.put({map=map.id,id=id,token=id,x=x,y=y,z=z or 0,record=r,size=1,base=5,faction=r.friendfoe},0,nil,true)
    return r
end
local mover=put("m",5,5)
mover.source,mover.speed,mover.skills,mover.specialattacks="npc.rogue","30 ft.","Acrobatics +12","sneak attack +2d6"
mover.attacks={{id="a",value="dagger"},{id="b",value="claws"}}
local target=put("victim",9,5)
target.effects={{label="Flat-footed"}}
for i,id in ipairs({"guard1","guard2"}) do
    put(id,4,4+i).ac_final=55
    assert(PF1MapGeometry.registerReaction(id,"pf1tr."..id,id))
end
local actor=MCMActor.read("m")
target.effects={{label="DR: 3 -; RESIST: 5 fire; Conceal"}}
target.hptemp,target.wounds=4,2
local defense=MCMActor.target("victim",actor)
assert(defense.dr==3 and defense.resist.fire==5 and defense.hp==26 and defense.conceal==.2)
target.effects,target.hptemp,target.wounds={{label="Flat-footed"}},nil,nil
assert(actor.sneak.count==2)
local templates=MCMTemplates
local template=templates.resolve(actor)
assert(template.name=="Mindless")
template=templates.get("Rogue")
template.persist=7
template.policy=1
template.count=1
node("pf1mcm.custom")
template=templates.save("Acrobat",template)
assert(templates.names()[11]=="Acrobat")
templates.remember(actor,template,true)
node("second").source=mover.source
assert(templates.resolve({id="second"}).persist==7)
templates.remember(actor,templates.get("Mindless"))
assert(templates.resolve(actor).rule==2)
templates.remember(actor,nil)
assert(templates.resolve(actor).name=="Acrobat")
local calls,cancels,hits,issues,advanced,moved,pending,paused,selection,listener
local function reset()
    MCMRun.cancel("test")
    put("m",5,5)
    calls,cancels,hits,issues,advanced,moved,pending,paused,selection={},0,{}, {},0,0,{},nil,nil
end
local g=PF1MapGeometry
local before,previous,acquired,released,overlap,mirror
local originalSuppress,originalRelease=g.suppressThreat,g.releaseSuppression
g.suppressThreat=function(mapID,scope)
    assert(scope.registration=="pf1tr."..scope.source and scope.mover=="m" and #scope.transitions>=1)
    assert(scope.execution:match("^mcm/") and scope.transitions[1]==1)
    local id=assert(originalSuppress(mapID,scope))
    acquired[id]=scope
    if mirror and not overlap then overlap=assert(originalSuppress(mapID,scope)) end
    return id
end
g.releaseSuppression=function(id)
    assert(acquired[id] and not released[id])
    released[id]=true
    return originalRelease(id)
end
local function checkReleased()
    for id in pairs(acquired) do assert(released[id]) end
end
local function begin()
    reset()
    acquired,released={},{}
    before=nil
end
local verdict,wait
PF1SkillChecks={apiVersion=1,rollScopeVersion=1,execute=function(req,callback)
    assert(req.source==mover and req.skill=="Acrobatics" and req.defense=="CMD" and req.opposed==false)
    assert(req.defenseModifier==#calls*2 and req.modifier==0)
    calls[#calls+1]={request=req,callback=callback}
    if not wait then
        callback({status="resolved",success=verdict,total=0,dc=50})
        callback({status="cancelled"})
    end
    return function() cancels=cancels+1; callback({status="cancelled"}) end
end}
PF1TR={version=1,api={pending=function() return pending end,subscribe=function(_,fn) listener=fn end,
    query=function(event)
        local id=next(event.candidates)
        return {{id=id,owner=id,costs={aoo=1}}}
    end}}
MCMModifiers.ready=function() return true end -- this harness replaces the native actions layer
PF1AutoDamageData={isActive=function() return false end,getRollContext=function() end,onContextClosed=function() end,actorId=function(a) return a.id end}
PF1AutoDamage={npcReady=function() return true end,awaitingChoice=function() return false end,
    executeNPCStep=function(source,victim,step,full,done)
        assert(source==mover and victim==target and not full)
        hits[#hits+1]=step
        done("attack")
        return "attack"
    end}
local pauseStep
MGNative.commitStep=function(a,q)
    moved=moved+1
    put(a.id,q.x,q.y)
    if moved==pauseStep then MCMRun.control("pause") end
    return true
end
g.beforeMovement("test",function(tr)
    if tr.index==1 then before=tr.movementExposure end
end)
CombatManager={getActiveCT=function() return mover end,nextActor=function() advanced=advanced+1 end}
Comm={addChatMessage=function(m) issues[#issues+1]=m.text end}
local realSelect=MCMUI.select
MCMUI.select=function(e) selection=e end
MCMUI.closeExecution=function() end
MCMUI.status=function(e) paused=e.stage=="Paused" end
begin()
local auto=MCMPlan.generate(actor,{id=101,auto=true})
local semi=MCMPlan.generate(actor,{id=102,auto=false})
local a=assert(auto.actions[1])
local b=semi.actions[1]
assert(a.checks and #a.checks==2 and a.target=="victim" and a.outcome.sneak)
assert(a.destination.x==b.destination.x and a.destination.y==b.destination.y and a.kind==b.kind)
assert(a.checks[1].id=="guard1" and a.checks[2].id=="guard2")
approx(a.checks[1].chance,.9)
approx(a.checks[2].chance,.8)
local fast=templates.get("Rogue")
assert(a.cost==20 and not a.fast)
do
    local ac=MCMAcrobatics
    assert(ac.dcOffset(0,false,true)==5 and ac.dcOffset(0,true,true)==15)
    local plan={owner={id=0},slow=true,npc=actor,byID=semi.byID}
    local function transition(i,id)
        return {terrain=1,to={x=5+i,y=5,size=1},index=i,cost=5,
            mcmThreats={{id=id,key="pf1tr."..id,target=plan.byID[id]}}}
    end
    local path={transitions={transition(1,"guard1"),transition(2,"guard2")}}
    local row={cost=10,options={budget=15}}
    local checks,fast,cost=ac.requirements(plan,row,path)
    assert(cost==15 and fast and not checks[1].fast and checks[1].dc==15 and checks[2].dc==27)
    row.options.budget=20
    checks,fast,cost=ac.requirements(plan,row,path)
    assert(cost==20 and not fast and checks[2].dc==17)
    path.transitions[2].to={x=4,y=5,size=1}
    assert(not ac.requirements(plan,row,path))
    assert(not g.placement("m",path.transitions[2].to).traverse)
end
put("victim",12,5)
local sprint=MCMPlan.generate(actor,{id=103,auto=true},fast).actions[1]
assert(sprint.fast and sprint.checks[1].adjust==10 and sprint.checks[2].adjust==12)
assert(sprint.cost>actor.speed/2 and sprint.cost<=actor.speed)
db.guard1.cmd=100
local limited=MCMPlan.generate(actor,{id=104,auto=true},fast).actions[1]
assert(limited.fast and limited.checks[1].chance==0)
db.guard1.cmd=15
put("victim",9,5)
assert(not g.isCurrent(semi.report))
semi=MCMPlan.generate(actor,{id=105,auto=false})
a=semi.actions[1]
local context=semi.report.context
MCMPlan.more(semi)
assert(semi.report.context==context and #semi.groups==2 and #semi.actions>=3 and #calls==0)
target.hp=20
assert(not MCMPlan.current(semi,actor))
target.hp=24
local independent=assert(originalSuppress(map.id,{source="guard1",mover="victim"}))
assert(not g.isCurrent(a.snapshot))
assert(not g.validatePath("m",a.path,a.options))
verdict,mirror=true,true
MCMRun.start("m",false)
previous=selection.plan.report
assert(#calls==0)
MCMRun.choose(selection.id,1)
assert(#calls==2 and advanced==1 and not next(before) and moved==3,issues[1])
assert(#hits[1].damage.clauses==2 and hits[1].damage.clauses[2].mult==1)
assert(not g.isCurrent(previous) and originalRelease(independent))
assert(overlap and originalRelease(overlap))
mirror=false
checkReleased()
begin()
verdict=false
MCMRun.start("m",true)
assert(#calls==2 and before.guard1 and before.guard2 and not next(acquired) and advanced==1,issues[1])
begin()
wait=true
MCMRun.start("m",true)
MCMRun.control("pause")
calls[1].callback({status="resolved",success=true})
assert(paused and #calls==1 and moved==0)
MCMRun.control("resume")
assert(#calls==2)
calls[1].callback({status="error"})
pending.reaction={prompts={gm=true}}
calls[2].callback({status="resolved",success=false})
assert(moved==0)
pending.reaction=nil
listener("finished",{id="reaction"})
assert(not before.guard1 and before.guard2 and advanced==1)
checkReleased()
begin()
MCMRun.start("m",true)
MCMRun.control("abort")
calls[1].callback({status="resolved",success=true})
assert(cancels==1 and moved==0 and advanced==0)
begin()
MCMRun.start("m",true)
MCMRun.removed("guard2")
assert(cancels==1 and moved==0 and advanced==0)
for _,status in ipairs({"error","cancelled"}) do
    begin()
    MCMRun.start("m",true)
    calls[1].callback({status=status})
    assert(#issues==1 and moved==0 and advanced==0)
end
begin()
MCMRun.start("m",true)
put("victim",10,5)
calls[1].callback({status="resolved",success=true})
assert(#issues==1 and moved==0 and advanced==0)
put("victim",9,5)
wait,verdict,pauseStep=false,true,1
for _,command in ipairs({"resume","abort"}) do
    begin()
    MCMRun.start("m",true)
    assert(paused and moved==1 and next(acquired) and not next(released))
    MCMRun.control(command)
    assert(advanced==(command=="resume" and 1 or 0) and #calls==2)
    checkReleased()
end
print("Persistence, search continuation, scoped leases, verdicts, callbacks, interruption and pauses passed")
-- A single guard has both an AoO and an unrelated reach trigger. Use TRM's
-- real query/geometry and Skill Checks' public callback, simulating the roll.
do
    local oldSkill,oldQuery=PF1SkillChecks,PF1TR.api.query
    local command,events=nil,{}
    Debug={console=function(tag,_,_,event,detail)
        assert(tag=="MCM Acrobatics")
        events[event]=detail
    end}
    Comm.registerSlashHandler=function(_,handler) command=handler end
    for _,key in ipairs({"setCustomTurnStart","setCustomTurnEnd","addAllCombatantFieldChangeHandler",
        "setCustomPreDeleteCombatantHandler"}) do CombatManager[key]=function() end end
    MCMTurn.onTabletopInit()
    assert(not MCMTurn.traceAcro())
    command("mcm","acro on")
    assert(MCMTurn.traceAcro() and not MCMTurn.debugEnabled())
    local tr="extensions/PF1-Trigger-Reaction-Manager/src/scripts/"
    loadScript("TRRegistry",tr.."registry.lua")
    loadScript("TRSpace",tr.."space.lua")
    TRRecords={ct=function(id) return id end}
    local registry=TRRegistry.new({aoo=function() return 0,1 end,live=function() return true end,
        error=error,geometry=TRSpace.geometry,reach=TRSpace.reach,relation=function() return "enemy" end})
    registry.registerEvent("movement",{leave=true,enter=true})
    PF1TR.api.query=registry.query
    g.unregisterReaction("guard2","pf1tr.guard2")
    registry.register({owner="guard1",id="guard1",enabled=true,event="movement",phase="leave",
        range="reach",source="enemy",costs={aoo=1}})
    local function recommendation()
        local plan=MCMPlan.generate(MCMActor.read("m"),{id=111,auto=true})
        return plan.actions[1] and plan.actions[1].checks
    end
    begin()
    assert(recommendation(),"single guard")
    assert(events.Planning:find("bonus=12") and events["Leave AoO"]:find("chance=90%%"))
    local guard=db.guard1
    guard.cmd=nil
    assert(recommendation()[1].chance==0)
    guard.cmd=25
    assert(recommendation()[1].chance==.4)
    guard.cmd=15
    mover.skills=""
    assert(not recommendation() and events.Rejected=="missing Acrobatics modifier")
    mover.skills="Acrobatics +12"
    mover.effects={{label="IFT: Prone; ATK: 2"}}
    assert(recommendation(),"target filter is not a movement restriction")
    mover.effects={{label="Prone"}}
    assert(not recommendation())
    mover.effects={}
    PF1SkillChecks=nil
    assert(not recommendation() and events.Providers:find("unavailable"))
    PF1SkillChecks=oldSkill
    registry.enable("guard1",false)
    assert(not recommendation())
    registry.enable("guard1",true)
    registry.register({owner="guard1",id="notice",enabled=true,event="movement",phase="enter",range="reach"})
    assert(recommendation(),"unrelated registration hid eligible AoO")
    mover.skills="Acrobatics + 12"
    assert(recommendation(),"spaced modifier")
    loadScript("PF1SkillChecks","extensions/PF1-Skill-Checks/src/scripts/manager_pf1_skill_checks.lua")
    ActorManager.getCTNode=function(a) return a end
    ActorManager.getDisplayName=function(a) return a.id end
    PF1FG={logIssue=error}
    loadScript("PF1SkillRolls","extensions/PF1-Skill-Checks/src/scripts/manager_pf1_skill_rolls.lua")
    pauseStep=nil
    for _,success in ipairs({true,false}) do
        begin()
        local count=0
        PF1AttackChecks={runPublicCheck=function(check,req)
            count=count+1
            assert(req.skill=="Acrobatics" and req.defense=="CMD" and req.source==mover and req.target==db.guard1)
            assert(req.defenseModifier==0 and req.modifier==0 and req.opposed==false and moved==0)
            check.config={effects={}}
            check.label=req.skill
            check.verdict(success,success and 25 or 13,15,"CMD")
        end}
        MCMRun.start("m",true)
        assert(advanced==1 and moved==3 and count==1,table.concat(issues," / "))
        assert(before.guard1["pf1tr.notice"] and (before.guard1["pf1tr.guard1"]~=nil)==not success)
        assert((next(acquired)~=nil)==success)
        checkReleased()
    end
    assert(events["Locked route"] and events["Skill Checks request"] and events["Result guard1"]:find("success=false"))
    assert(events["Suppress guard1"] and events.Released and events["Executing locked path"])
    assert(events.Search and events.Recommendation and events["No eligible leave AoO"])
    -- A candidate can have a conditional search predicate even though
    -- terrain precludes Acrobatics. The TRM hook must see real departures.
    do
        local api=PF1TR.api
        local gate,offers,notice=nil,0,0
        api.available={movement=true}
        api.has=function(event,phase) return event=="movement" and phase=="leave" end
        api.publish=function(event,done)
            if event.source~="m" or not event.transition.movementID then return end
            if event.candidates.guard1 then
                assert(done and not gate and event.transition.type=="normal")
                assert(event.transition.context.stateSource=="m")
                assert(event.transition.context.parentAction==event.transition.execution)
                gate=done
                offers=offers+1
            end
            if event.candidates.general then notice=notice+1 end
            if not event.candidates.guard1 and done then done() end
            return "test"
        end
        TRSpace.sync()
        local general={owner="guard1",id="general",enabled=true,event="movement",phase="leave",range="reach",costs={}}
        registry.register(general)
        local function selectMove(kind)
            begin()
            local tactics=templates.get("Rogue")
            tactics.full=0
            MCMRun.start("m",false,tactics)
            assert(selection,table.concat(issues," / "))
            for i,a in ipairs(selection.plan.actions) do
                if a.target=="victim" and a.movement==kind and a.attack and (kind=="step" or not a.attack.full) then
                    if kind=="normal" then assert(a.options.conditional and not a.checks) end
                    MCMRun.choose(selection.id,i)
                    return
                end
            end
            error("No "..kind.." choice")
        end
        -- Elevated movement cost on the destination removes the check.
        put("victim",7,5)
        assert(g.setTerrainProvider(map.id,function(_,x) return x==6 and 2 or 1 end))
        selectMove("normal")
        assert(gate and offers==1 and moved==0 and #hits==0,table.concat(issues," / "))
        local done=gate
        gate=nil
        done()
        assert(advanced==1 and moved==1 and offers==1 and #hits==1,table.concat(issues," / "))
        assert(g.setTerrainProvider(map.id,nil))
        notice=0
        selectMove("step")
        assert(not gate and offers==1 and notice==1 and advanced==1 and #hits==1,table.concat(issues," / "))
        local function strictChoice()
            begin()
            local strict=templates.get("Defensive")
            strict.step,strict.full,strict.count=0,0,20
            MCMRun.start("m",false,strict)
            assert(selection,table.concat(issues," / "))
            for i,a in ipairs(selection.plan.actions) do
                if a.target=="victim" and a.movement=="normal" and a.attack then
                    assert(not a.checks and a.safe==not next(a.movementRisk))
                    return i
                end
            end
        end
        local risky=assert(strictChoice(),"Exposed route hidden")
        assert(not selection.plan.actions[risky].safe)
        registry.enable("guard1",false)
        local index=assert(strictChoice(),"Zero-cost leave blocked a safe attack")
        notice=0
        MCMRun.choose(selection.id,index)
        assert(advanced==1 and #hits==1 and offers==1 and notice==1,table.concat(issues," / "))
        registry.enable("guard1",true)
        -- Explicitly interrupt a proposed normal move in the pre-step hook.
        -- A new loss of movement must prevent even the first token write.
        assert(g.setTerrainProvider(map.id,function(_,x) return x==6 and 2 or 1 end))
        selectMove("normal")
        done=assert(gate)
        gate=nil
        mover.effects={{label="Prone"}}
        done()
        assert(moved==0 and #hits==0 and advanced==0 and #issues==1)
        assert(issues[1]:find("knocked prone") and not issues[1]:find(".lua",1,true),issues[1])
        mover.effects={}
        assert(g.setTerrainProvider(map.id,nil))
        TRSpace.disconnect()
        api.has,api.available,api.publish=nil,nil,nil
        put("victim",9,5)
        g.registerReaction("guard1","pf1tr.guard1","guard1")
        print("Geo conditional planning cleared before real TRM departure, step exemption and zero-cost trigger passed")
    end
    command("mcm","acro off")
    assert(not MCMTurn.traceAcro())
    g.unregisterReaction("guard1","pf1tr.notice")
    g.registerReaction("guard2","pf1tr.guard2","guard2")
    PF1SkillChecks,PF1TR.api.query=oldSkill,oldQuery
    mover.skills="Acrobatics +12"
    print("Single guard, overlapping registrations, public check success and failure passed")
end
begin()
mover.attacks[1].value="dagger or longbow"
mover.attacks[2].value="claws or longbow"
for i=1,5 do put("extra"..i,10+i,6+i) end
local start=os.clock()
local count=0
for i=1,5 do
    local plan=MCMPlan.generate(MCMActor.read("m"),{id=i,auto=false},templates.get("Ranged"))
    assert(#plan.groups==5)
    count=count+#plan.objectives
end
print(string.format("Planning benchmark, 8 opponents, 4 routines, 5 choices: %.1f ms/plan, %d objectives/plan",
    (os.clock()-start)*200,count/5))

-- Offensive alternatives share the destination, movement and group limit.
local writes={}
EffectManager={addEffectByTable=function(actor,effect)
    assert(actor==mover and effect.nDuration==1)
    writes[#writes+1]=effect
    return effect
end}
mover.feats,mover.babgrp="Power Attack, Deadly Aim","+8/+12"
mover.attacks={{id="a",value="greataxe or longbow"},{id="b",value="claws"}}
mover.specialattacks=""
local attacker=MCMActor.read("m")
assert(attacker.bab==8)
local axe,bow,claws=unpack(attacker.attacks)
local function best(r,ac,template)
    local settings=templates.get(template or "Standard Melee")
    local plan={base=MCMStats.reference(attacker),npc=attacker,template=settings,choices={[r.key]=MCMFeats.alternatives(attacker,r)},cache={}}
    return MCMObjectives.variants(plan,{id="test",ac=ac,hp=100},r,{})[1].feat.key
end
assert(best(axe,5)=="Power Attack" and best(axe,26)=="")
assert(best(bow,5)=="Deadly Aim" and best(bow,26)=="")
assert(best(bow,26,"Mindless")=="Deadly Aim" and best(axe,26,"Mindless")=="Power Attack")
bow.steps[1].attack.touch=true
assert(best(bow,5)=="")
bow.steps[1].attack.touch=nil
assert(MCMFeats.multiplier(axe,1)==3 and MCMFeats.multiplier(claws,1)==2)
claws.steps[2].attack.secondary=true
assert(MCMFeats.multiplier(claws,2)==1)
MCMFeats.classify({str=3},claws)
assert(MCMFeats.multiplier(claws,1)==3)
local mixed={feat=MCMFeats.alternatives(attacker,claws)[2],bab=8}
assert(#writes==0)
MCMFeats.apply(attacker,mixed,claws,1)
assert(writes[1].sName=="Power Attack; ATK: -3 melee; DMG: 3 melee")
assert(claws.steps[1].damage.clauses[1].modifier==10)
local paNote=claws.steps[1].offense.powerAttack
assert(paNote.attack==-3 and paNote.damage==9 and paNote.representedDamage==3)
attacker.effects="power attack; atk: -3 melee; dmg: 3 melee"
MCMFeats.apply(attacker,mixed,claws,2)
assert(claws.steps[2].offense.powerAttack.damage==3 and paNote.damage==9)
assert(#writes==1 and #MCMFeats.alternatives(attacker,claws)==1)
attacker.effects=""
local grouped=MCMPlan.generate(attacker,{id=201,auto=false},templates.get("Mindless"))
assert(#grouped.groups==5 and #grouped.actions>6)
local group=grouped.groups[1]
assert(grouped.actions[group.indices[1]].feat.key~="" and grouped.actions[group.indices[2]].feat.key=="")
assert(#writes==1)
local offhand={steps={{attack={offhand=true}}},profiles={{type="melee"}}}
assert(MCMFeats.multiplier(offhand,1)==1)
-- Exercise real selector, expansion and row-to-action mapping with mock controls.
local window=setmetatable({close=function() end},{__index=function(w,k)
    local c={}
    c.setItems=function(items) c.items=items end
    c.setDefaultIndex=function(i) c.default=i end
    c.setIndex=function(i) c.value=c.items[i]; c.index=i end
    c.getIndex=function() return c.index end
    c.refreshDisplay=function() c.display=c.value end
    c.setValue=function(v) c.value=v end
    c.getValue=function() return c.value or 0 end
    c.setStateText=function(_,v) c.text=v end
    c.setVisible=function(v) c.visible=v end
    c.setTooltipText=function() end
    w[k]=c
    return c
end})
Interface={openWindow=function() return window end}
MCMUI.configure(mover,false,true)
assert(window.tactics.items[11]=="Acrobat" and window.tactics.display=="Acrobat" and window.tactics.default==11)
window.tactics.setValue("Ranged")
MCMUI.pickTemplate("Ranged")
MCMUI.edit()
assert(window.template.value=="Ranged")
MCMUI.editTemplate("Acrobat")
MCMUI.settings("apply")
assert(window.tactics.value=="Acrobat")
MCMUI.closeConfig()
realSelect({id=201,npc=attacker,plan=grouped})
assert(window.expand1.visible)
MCMUI.expand(1)
local choose=MCMRun.choose
local picked
MCMRun.choose=function(id,index) assert(id==201); picked=index end
MCMUI.pick(2)
assert(picked==group.indices[2])
MCMRun.choose=choose
local choice=grouped.actions[1]
local original=g.attackEligibility
g.attackEligibility=function(...)
    local r=assert(original(...))
    r.effective.cover="cover"
    r.effective.flanking=true
    return r
end
local option="none"
OptionsManager={getOption=function() return option end}
choice.feat=nil
local function modifier()
    local _,step=MCMPlan.dispatchStep(MCMActor.read("m"),choice,1)
    return step.attack.modifier
end
assert(modifier()==6)
option="foe"
assert(modifier()==8)
option="friend"
assert(modifier()==6)
g.attackEligibility=original
OptionsManager=nil
EffectManager=nil
mover.feats,mover.babgrp,mover.specialattacks="","","sneak attack +2d6"
local activeTemplate=templates.get("Defensive")
CombatManager.getCombatantNodes=function() return {mover,db.second} end
db.second.friendfoe="foe"
MCMTurn.apply("m","semi",true,true,false,false,activeTemplate)
assert(templates.resolve({id="second"}).name=="Defensive" and templates.resolve(attacker).name=="Defensive")
print("Feat priorities, mixed natural bonuses, duration, grouping, Geo handoff and group templates passed")

-- Run real Geo queries with simulated actors and native attack dispatch.
do
    for _,id in ipairs({"guard1","guard2","extra1","extra2","extra3","extra4","extra5"}) do
        MGRegistry.remove(id)
    end
    put("m",5,5)
    local saved=mover.attacks
    mover.specialattacks,mover.feats,target.effects="","Far Shot",{}
    local function shoot(name,x,z)
        put("victim",x,5,z)
        target.ac_final,target.ac_touch=26,10
        mover.attacks={{id="a",value=name}}
        local stationary,step
        local live,query=0,g.rangedAttack
        g.rangedAttack=function(a,b,w,opt)
            if not opt.position then live=live+1 end
            return query(a,b,w,opt)
        end
        local plan=MCMPlan.generate(MCMActor.read("m"),{id=301,auto=false},templates.get("Mindless"))
        g.rangedAttack=query
        assert(live==1)
        for _,a in ipairs(plan.actions) do
            if a.kind=="single" and not stationary then stationary=a end
            if a.kind=="stepSingle" and a.scenarios[1].touch then step=a end
        end
        return stationary,step
    end
    local a,b=shoot("pistol",10)
    assert(a.penalty==-1 and not a.scenarios[1].touch and b and b.penalty==0)
    approx(a.outcome.components[1].hit,.1)
    approx(b.outcome.components[1].hit,.95)
    local function dispatch(action,range,firearm)
        OptionsManager={getOption=function(key)
            if key=="PF1MG_RANGE" then return range end
            if key=="PF1MG_FIREARM" then return firearm end
            return "none"
        end}
        local _,step=MCMPlan.dispatchStep(MCMActor.read("m"),action,1)
        OptionsManager=nil
        assert(step.damage.clauses[1].modifier==4)
        return step.attack
    end
    assert(dispatch(a,"none","all").modifier==7 and dispatch(a,"foe","none").modifier==8)
    put("m",b.destination.x,b.destination.y)
    assert(dispatch(b,"foe","friend").touch and not dispatch(b,"none","foe").touch)
    put("m",5,5)
    mover.feats,mover.babgrp="Deadly Aim","+8/+12"
    EffectManager={addEffectByTable=function(_,effect)
        assert(effect.sName=="Deadly Aim; ATK: -3 ranged; DMG: 6 ranged")
        return effect
    end}
    local firearm=shoot("pistol",9)
    assert(firearm.feat.ranged==2 and dispatch(firearm,"none","none").touch)
    assert(firearm.attack.steps[1].damage.clauses[1].modifier==4)
    EffectManager=nil
    mover.feats,mover.babgrp="",""
    assert(shoot("pistol",10).penalty==-2)
    assert(not shoot("pistol",26))
    assert(shoot("revolver",25).scenarios[1].touch and not shoot("revolver",26).scenarios[1].touch)
    assert(not shoot("pistol",9,25).scenarios[1].touch)
    put("victim",9,5)
    mover.attacks,mover.specialattacks=saved,"sneak attack +2d6"
    print("Geo firearm bands, elevation, Far Shot, cache and native modifier ownership passed")
end

local root=os.getenv("FG_NATIVE")
if root then
    for key,file in pairs({StringManager="string",DiceManager="dice",ActionCore="action_core"}) do
        loadScript(key,root.."/CoreRPG/scripts/manager_"..file..".lua")
    end
    -- Exercise CoreRPG selection and refresh using a simulated text widget.
    local displayed
    local noop=function() end
    local c=setmetatable({sourceless={},unsorted={},listdirection={"up"},listmaxsize={"6"},
        getSize=function() return 271,28 end,addTextWidget=function(data)
            displayed=data.text
            return {setFont=noop,setText=function(text) displayed=text end,setColor=noop,
                setMaxWidth=noop,getSize=function() return 80,14 end,setPosition=noop}
        end},{__index=_G})
    c.self=c
    for _,file in ipairs({"control_select_base","combobox"}) do
        setfenv(assert(loadfile(root.."/CoreRPG/common/scripts/"..file..".lua")),c)()
    end
    c.performDisplayParamInit()
    c.performSourceInit()
    c.onSelect=MCMUI.pickTemplate
    window.tactics=c
    MCMUI.configure(mover,false,true)
    assert(displayed=="Defensive" and c.getValue()=="Defensive")
    c.setIndex(11)
    assert(displayed=="Acrobat")
    MCMUI.edit()
    assert(window.template.display=="Acrobat")
    MCMUI.closeConfig()
    print("CoreRPG template default and custom text refresh passed")
    loadScript("CombatManager2",root.."/3.5E/scripts/manager_combat2.lua")
    OptionsManager={getOption=function() return "off" end}
    DataCommon={isPFRPG=function() return true end,naturaldmgtypes={},weapondmgtypes={}}
    ActorManager35E={getAbilityBonus=function() return 3 end}
    ActionDamageCore={getDamageTypeArray=function() return {} end}
    mover.attacks[1].value="+1 longspear +10 melee (1d8+4/x3) or mwk composite longbow +9 ranged (1d8+2/x3)"
    mover.attacks[2].value="2 claws +8 melee (1d6+3) and bite +6 melee (1d4+1) or longbow +9/+4 ranged (1d8+2/x3)"
    local parsed=MCMActor.read("m")
    assert(#parsed.attacks==4 and parsed.attacks[1].profile.max==10 and parsed.attacks[2].profile.increment==110)
    assert(parsed.attacks[4].full and #parsed.attacks[4].steps==2 and not parsed.attacks[4].melee)
    local debug=MCMTurn.debugEnabled
    MCMTurn.debugEnabled=function() return true end
    local estimates=MCMPlan.generate(parsed,{id=22,auto=false},templates.get("Ranged")).estimates
    MCMTurn.debugEnabled=debug
    for _,r in ipairs(parsed.attacks) do
        local stats=estimates["victim/"..r.key]
        assert(not stats.normal.unknown and stats.normal.expected>0 and stats.denied.sneak)
    end
    print("Native parser fixture passed mixed alternatives, ranged iteratives and damage predictions")
    do
        ActionCore.buildEffectFilter=nil
        mover.babgrp,mover.specialattacks="+8/+12",""
        mover.attacks[1].value="rapier +12 melee (1d6+4)"
        local function check(line,scales,feats,str,training,haste)
            mover.strength=10+2*(str or 4)
            ActorManager35E.getAbilityBonus=function() return str or 4 end
            mover.feats="Power Attack, "..(feats or "")
            mover.specialqualities=training or ""
            mover.attacks[2].value=line
            EffectManager={addEffectByTable=function() return true end,
                hasTextOrTag=function(_,key) return haste and key=="Haste" end}
            local n=MCMActor.read("m")
            local r=assert(n.attacks[2],line)
            assert(#r.steps==#scales,line.." got "..#r.steps)
            local choice=assert(MCMFeats.alternatives(n,r)[2])
            local action={feat=choice,bab=8}
            local target={id="target",ac=18,hp=100}
            for i,scale in ipairs(scales) do
                local step=r.steps[i]
                assert(step.scale==scale,line.." slot "..i.." "..r.profiles[i].name.." "..step.scale.." "..step.evidence)
                local prediction=MCMFeats.evaluate(n,r,i,target,{},{},choice)
                assert(prediction.damage.modifier==scale*3 and prediction.attack.modifier==(haste and -2 or -3))
                local base=step.damage.clauses[1].modifier
                MCMFeats.apply(n,action,r,i,target,{},{})
                n.effects="power attack"
                assert(step.offense.powerAttack.damage==3*scale)
                assert(step.damage.clauses[1].modifier==base+scale*3-action.activated.powerAttack.damage)
            end
            return r
        end
        local ranger=check("+2 rapier +12/+7 melee (1d6+6) and +2 dagger +12/+7 melee (1d4+4)",
            {2,2,1,1,2},"Two-Weapon Fighting",4,nil,true)
        assert(ranger.haste==5 and ranger.steps[1].role=="mainhand" and ranger.steps[3].role=="offhand")
        assert(ranger.steps[1].damage.statmult==1.5 and ranger.steps[3].damage.statmult==1)
        check("dagger +12 melee (1d4+4) and dagger +12 melee (1d4+2)",{2,1},"Two-Weapon Fighting")
        check("rapier +12 melee (1d6+4)",{2})
        check("rapier +12 melee (1d6+4) and dagger +12 melee (1d4+4)",{2,1},"Double Slice, Two-Weapon Fighting")
        check("longsword +12 melee (1d8+4)",{2})
        check("longsword +12 melee (1d8+6)",{3})
        check("longsword +12 melee (1d8+4)",{3},"",3)
        check("+2 longsword +12 melee (1d8+6)",{2})
        check("+1 longsword +12 melee (1d8+11)",{2},"Weapon Specialization (longsword), Greater Weapon Specialization (longsword)",4,"Weapon Training (heavy blades +2)")
        check("longsword +12 melee (1d8+6)",{2},"Weapon Specialization (longsword)")
        check("longsword +12 melee (1d8+6)",{2},"",4,"Weapon Training (heavy blades +2)")
        check("longsword +12 melee (1d8+6)",{3},"",4,"Weapon Training (light blades +2)")
        mover.dexterity=22
        check("agile longsword +12 melee (1d8+6)",{2},"Weapon Finesse")
        check("greatsword +12 melee (2d6)",{3},"",0)
        check("bite +12 melee (1d8+6) and 2 claws +10 melee (1d6+4) and 2 wings +9 melee (1d4+2) and tail slap +8 melee (1d8+2)",{3,2,2,1,1,1})
        check("longsword +10 melee (1d8+4) and bite +5 melee (1d6+4)",{2,1})
        for _,str in ipairs({1,0,-1}) do
            assert(check("longsword +12 melee (1d8+1)",{2},"",str).steps[1].uncertain)
        end
        print("Native NPC component roles and Auto Damage prediction/dispatch parity passed")
    end
end
