-- Regression fixture with real Minion, geometry, NPC alternatives and synthetic
-- CT data. Native rolls and UI remain explicit, inspectable seams.
local root="extensions/PF1-Minion-Combat-Manager/"
local function load(name,path)
    local env={}
    _G[name]=env
    setfenv(assert(loadfile(path)),env)()
    setmetatable(env,{__index=_G})
end
for _,dir in ipairs({"extensions/PF1-Map-Geometry-Manager/",root}) do
    local fp=assert(io.open(dir.."src/extension.xml"))
    for name,path in fp:read("*a"):gmatch('<script name="(.-)" file="(.-)"') do load(name,dir.."src/"..path) end
    fp:close()
end
load("PF1AutoDamageMechanics","extensions/PF1-Auto-Damage/src/scripts/mechanics.lua")
load("PF1AutoDamageRecords","extensions/PF1-Auto-Damage/src/scripts/manager_auto_damage_records.lua")
local function eq(a,b) assert(math.abs(a-b)<1e-7,tostring(a).." ~= "..tostring(b)) end
Session={IsHost=true}
DataCommon={isPFRPG=function() return true end}
local db={}
DB={findNode=function(id) return db[id] end,getPath=function(n) return n.id end,
    getValue=function(n,k,d) if n=="combattracker.round" then return 1 end; if k=="sourcelink" then return "npc","" end; return n[k] or d end,
    getChildList=function(n,k) return n[k] or {} end,setValue=function(n,k,_,v) n[k]=v end}
ActorManager={resolveActor=function(n) return db[n] or n end,isPC=function() return false end,isRecordType=function() return true end}
ActorHealthManager={isDyingOrDead=function() return false end,getHealthStatus=function() return "OK" end,isDyingOrDeadStatus=function() return false end}
local f=MCMTemplates
for i,v in pairs({[0]="Mindless",[1]="Animal",[2]="Animal",[3]="Low",[9]="Low",[10]="Moderate",[15]="Moderate",[16]="High"}) do
    assert(f.default({intelligence=i})==v)
end
assert(f.default({})=="Mindless" and #f.names()==10 and #f.fields==22)
local u=MCMUtility
eq(u.direct(f.get("High"),{expected=50,effective=3,kill=.3},10),.4425)
eq(u.direct(f.get("High"),{expected=50,effective=3,kill=0},10),.3)
eq(u.direct(f.get("Animal"),{expected=50,effective=3,kill=.3},10),5)
local p={template=f.get("High"),base=10,inReach={},canHit={},families={}}
local old={actor="a",attack={},target="x",family="blade",outcome={expected=6,effective=6,kill=0}}
local new={actor="a",attack={},target="y",family="bow",outcome={expected=11,effective=11,kill=0}}
p.engaged,p.inReach.x,p.canHit.x,p.families.blade=true,true,true,true
u.remember(old,true)
p.template=f.get("Moderate")
eq(u.score(p,new),80)
assert(u.score(p,new)>u.score(p,old))
p.template=f.get("Low")
assert(u.score(p,new)<u.score(p,old))
p.canHit.x=nil
eq(u.score(p,new),85)
u.forget("a")
local loss,fall=MCMStats.incoming({{chance=.25,damage={[10]=.5,[11]=.5}}},10)
eq(loss,.25); eq(fall,.125)
local function st(s,l) return MCMEconomy.state({speed=30,effects=s},l) end
assert(st("staggered").chargeBudget==30 and st("staggered").charge and not st("staggered").full)
assert(st("prone; staggered").stand and not st("prone; staggered").charge)
assert(not st("staggered",{move=true}).standard and not st("prone; pinned").stand)
assert(st("prone").react and not st("grappled").react and not st("stunned").standard)
assert(not st("dazed").move and not st("unconscious").react and st("grappled").standard)
local spent={}
MCMEconomy.spend(spent,"move")
assert(st("",spent).step and st("",spent).standard and not st("",spent).full)
MCMEconomy.spend(spent,"step")
MCMEconomy.spend(spent,"swift")
assert(not st("",spent).step and not st("",spent).swift and st("",spent).free)
print("Template boundaries, overkill, persistence, fall probability and combined restrictions passed")

local map=MGRegistry.register({id="arena",bounds={left=0,top=0,right=30,bottom=26}})
local function put(id,x,y,side)
    local n=db[id] or {id=id,hp=40,ac_final=16,ac_flatfooted=12,grapple=9,cmd=18,speed="30 ft.",
        name=id,type="humanoid",intelligence=16,babgrp="+5",wisdom=12,effects={},
        attacks={{id=id.."1",value="dagger"},{id=id.."2",value="swords"}}}
    db[id]=n
    n.friendfoe=side or "friend"
    MGRegistry.put({map=map.id,id=id,token=id,x=x,y=y,record=n,size=1,base=5,faction=n.friendfoe},0,nil,true)
    return n
end
local n,t=put("a",5,5,"foe"),put("x",6,5)
n.initresult,t.initresult=18,9
n.feats,n.skills,n.specialattacks="Improved Trip, Quick Dirty Trick, Improved Feint","Bluff +14","Sneak Attack +2d6"
CombatManager2={parseAttackLine=function(_,line)
    local a={label="dagger",range="M",count=1,modifier="+8"}
    local b={label="sword",range="M",count=1,modifier="+3",offhand=true}
    local d={label="blade",clauses={{dice={"d6"},modifier=3,mult=2}}}
    if line=="dagger" then return {a},{d},{{1}} end
    return {a,b},{d,d},{{1,2}}
end}
local events={}
local function effects(actor,e)
    local v={label=e.sName,source_name=e.sSource,id="fx"..(#events+1),rounds=e.nDuration}
    events[#events+1]=v
    db[v.id]=v
    actor.effects[#actor.effects+1]=v
    return v
end
EffectManager={addEffectByTable=effects,removeCondition=function(actor) actor.effects={} end,
    removeEffectByNode=function(actor,v)
        db[v.id]=nil
        for i,x in ipairs(actor.effects) do if x==v then table.remove(actor.effects,i); break end end
    end}
local rules={}
OptionsManager={getOption=function(key) return rules[key] or "off" end}
local advances,selected,errors,hits,listener,record,miss,wait,callback=0,nil,{},{},nil,{}
CombatManager={getActiveCT=function() return n end,nextActor=function() advances=advances+1 end}
Comm={addChatMessage=function(m) errors[#errors+1]=m.text end}
MCMUI.select=function(e) selected=e end
MCMUI.status=function() end
MCMUI.closeExecution=function() end
PF1TR={version=1,api={pending=function() return {} end,subscribe=function() end,query=function() return {} end}}
PF1SkillChecks={apiVersion=1,rollScopeVersion=1,execute=function(req,cb)
    assert(req.dc==16 and req.skill=="Bluff" and req.modifier==0 and not req.opposed)
    callback=cb
    if not wait then cb({status="resolved",success=true}) end
    return function() cb({status="cancelled"}) end
end}
MCMModifiers.ready=function() return true end -- this harness replaces the native actions layer
PF1AutoDamageData={isActive=function() return false end,getRollContext=function() end,onContextClosed=function() end,actorId=function(a) return a.id end}
PF1AutoDamage={npcReady=function() return true end,awaitingChoice=function() return false end,
    executeNPCStep=function(src,dst,step,full,cb)
        assert(src==n and dst==t)
        hits[#hits+1]=step
        callback=cb
        if not wait then cb("hit"); cb("duplicate") end
        return "hit"
    end}
PF1AutoDamageData.getValue=function(_,_,key) return record[key] end
PF1AutoDamageData.onResolved=function(fn) listener=fn; return true end
PF1AutoDamageData.offResolved=function(fn) if listener==fn then listener=nil end end
PF1AutoDamageData.onContextClosed=function(id,fn) fn(id) end
ActionAttack={getGrappleRoll=function(_,a) return {sType="grapple",sDesc=a.label,nMod=a.modifier} end}
ActionDamageD20={getRoll=function() return {sType="damage",sDesc="Grapple"} end}
local previousRoll={}
ActionsManager={actionDirect=function(src,kind,rolls,dest)
    assert(src==n and dest[1][1]==t and listener)
    record={TYPE=kind,DESCRIPTION=rolls[1].sDesc,RESULT=miss and "miss" or "hit",TOTAL=miss and 8 or 24}
    local fn=listener
    if previousRoll[kind] then
        local current=record
        record=previousRoll[kind]
        fn(1,"a","x")
        assert(listener,"stale receipt incorrectly resolved a later native action")
        record=current
    end
    previousRoll[kind]=record
    fn(1,"wrong","x")
    assert(listener)
    if kind=="damage" then fn(1,"a","x"); assert(listener); record.DAMAGEAPPLIED=6 end
    fn(1,"a","x"); fn(1,"a","x")
end}
local settings=f.get("High")
settings.count,settings.step,settings.move,settings.away,settings.approach=20,0,0,0,0
local function start()
    selected=nil
    hits={}
    MCMRun.start("a",false,settings)
    assert(selected,table.concat(errors," / "))
end
local function find(kind,slot,full)
    for i,a in ipairs(selected.plan.actions) do
        local m=a.special
        if m and m.kind==kind and m.slot==(slot or 1) and not not a.attack.full==(full or false) then return i,a end
    end
end
local function choose(kind,slot,full)
    local i,a=find(kind,slot,full)
    assert(i,kind.." missing")
    local old=advances
    MCMRun.choose(selected.id,i)
    assert(#errors==0,table.concat(errors," / "))
    assert(wait or advances==old+1)
    return a
end
-- Source-linked ownership, authoritative Skill Checks and automatic damage.
do
    local oldSkill,oldSource,oldRoll,oldParse=PF1SkillChecks.execute,EffectManager.setEffectSource,ActionDamageD20.getRoll,CombatManager2.parseAttackLine
    local skills,feats,special=n.skills,n.feats,n.specialattacks
    local rolls,requests={},0
    local verdict=false
    EffectManager.setEffectSource=function(node,owner) node.source_name=owner.id end
    ActionDamageD20.getRoll=function(_,d)
        rolls[#rolls+1]=d.label
        if d.label=="Constrict" then
            assert(d.clauses[1].dice[1]=="d8" and d.clauses[1].modifier==9 and d.clauses[1].mult==1)
        end
        return {sType="damage",sDesc=d.label}
    end
    PF1SkillChecks.execute=function(req,done)
        assert(req.skill=="Escape Artist" and req.target==t and req.defense=="CMD" and req.rollScope)
        requests=requests+1
        done({status="resolved",success=verdict})
        done({status="resolved",success=not verdict})
        return function() end
    end
    local function bind(owner,victim,pin)
        local a,b=MCMActor.target(owner.id),MCMActor.target(victim.id)
        MCMResolve.apply({action={}},a,b,{kind="Grapple"},{success=true},function() end)
        if pin then MCMResolve.apply({action={}},a,b,{kind="Pin"},{success=true},function() end) end
    end
    local function locate(kind,skill)
        for i,a in ipairs(selected.plan.actions) do
            if a.kind==kind and a.special and a.special.skill==skill then return i,a end
        end
    end
    local function run(kind,skill)
        local i=assert(locate(kind,skill))
        MCMRun.choose(selected.id,i)
        assert(#errors==0,table.concat(errors," / "))
        assert(not MCMRun.running())
    end
    n.skills="Escape Artist +22"
    bind(t,n,true)
    start()
    assert(not locate("Reverse"))
    for _,a in ipairs(selected.plan.actions) do assert(not a.attack) end
    local _,art=locate("Escape","Escape Artist")
    local _,cmb=locate("Escape")
    assert(art.special.chance>cmb.special.chance and cmb.manualOnly)
    run("Escape","Escape Artist")
    assert(#n.effects==2)
    verdict=true
    MCMRun.start("a",true,settings)
    assert(requests==2 and #n.effects==0 and #t.effects==0,errors[1])
    bind(t,n,true)
    settings.away=1
    start()
    local i=locate("Escape","Escape Artist")
    MCMRun.choose(selected.id,i)
    assert(selected.remainingMove and selected.spent.standard and selected.stage=="GM selection",errors[1])
    for _,a in ipairs(selected.plan.actions) do
        assert(not a.attack and not a.special and (a.movement=="normal" or a.kind=="end"))
    end
    MCMRun.choose(selected.id,#selected.plan.actions)
    settings.away=0
    n.skills="Escape Artist +1"
    bind(t,n)
    start()
    local _,low=locate("Escape","Escape Artist")
    assert(low.manualOnly)
    local single,full
    for _,a in ipairs(selected.plan.actions) do
        if a.attack and not a.special then
            if a.attack.full then full=a else single=a end
        end
    end
    assert(single and full and not full.release)
    local r=full.attack
    r.steps[1].attack.twohanded=true
    assert(not MCMEconomy.weapon(selected.npc.state,r))
    miss=true
    run("Reverse")
    assert(t["mcm.holding"]=="a")
    miss=false
    local path=t["mcm.grip"]
    n.specialattacks="constrict (1d8+9), grab"
    start()
    local _,rev=locate("Reverse")
    assert(rev.outcome.expected>0 and rev.outcome.expected<13.5)
    run("Reverse")
    assert(n["mcm.held"]==path and db[path].source_name=="a" and #n.effects==1 and #t.effects==1)
    assert(#rolls==1 and rolls[1]=="Constrict")
    local src=MCMActor.read("a")
    local dst=MCMActor.target("x",src)
    dst.hp,dst.dr=10,3
    local reduced=MCMStats.constrict({},src,dst,MCMStats.empty(dst))
    eq(reduced.expected,10.5)
    eq(reduced.kill,.5)
    eq(reduced.effective,9.25)
    start()
    local _,maintenance=find("Maintain")
    eq(maintenance.outcome.expected,13.5*maintenance.special.chance)
    choose("Maintain")
    start()
    choose("Pin")
    assert(#rolls==3 and #t.effects==2)
    n.feats="Improved Grapple, Greater Grapple, Rapid Grappler"
    start()
    local index
    for i,a in ipairs(selected.plan.actions) do
        if a.special and a.special.follow then index=i; break end
    end
    MCMRun.choose(selected.id,assert(index))
    assert(#rolls==7 and rolls[5]=="Constrict" and rolls[7]=="Constrict",errors[1] or #rolls)
    miss=true
    n.feats=feats
    start()
    choose("Maintain")
    assert(#rolls==7 and #n.effects==0 and #t.effects==0)
    miss=false
    n.specialattacks="rake (2 claws +8, 1d4+2) without penalty"
    CombatManager2.parseAttackLine=function(actor,line)
        local a,d,c=oldParse(actor,line)
        if line:find("2 claws") then
            for _,v in ipairs(a) do v.label="claw";v.modifier="+8" end
        end
        return a,d,c
    end
    MCMAbilities.startTurn(n)
    bind(n,t)
    start()
    local _,before=find("Maintain")
    assert(not before.opening)
    MCMRun.cancel("Test")
    MCMAbilities.startTurn(n)
    start()
    local _,after=find("Maintain")
    assert(after.opening and after.outcome.expected>0 and after.outcome.kill~=nil)
    choose("Maintain")
    assert(#hits==2 and hits[1].attack.modifier==10 and hits[2].attack.modifier==10)
    assert(n["mcm.holding"]=="x")
    -- The first check in this activation consumed the Rake grant.
    assert(not MCMAbilities.rakeReady(MCMActor.read("a"),MCMActor.target("x")))
    MCMAbilities.startTurn(n)
    assert(MCMAbilities.rakeReady(MCMActor.read("a"),MCMActor.target("x")))
    MCMAbilities.clear()
    assert(not MCMAbilities.rakeReady(MCMActor.read("a"),MCMActor.target("x")))
    start()
    local _,spent=find("Maintain")
    assert(not spent.opening)
    run("Release")
    bind(t,n)
    MCMAbilities.startTurn(n)
    local oldCT,oldT=ActorManager.getCTNode,TargetingManager
    ActorManager.getCTNode=function(v) return v end
    TargetingManager={getFullTargets=function() return {t} end}
    hits={}
    assert(MCMManual.intercept(n,n.attacks[1],"dagger",{1}))
    assert(#hits==3 and hits[1].rake and hits[2].rake and not hits[3].rake and not MCMManual.busy(),errors[1])
    ActorManager.getCTNode,TargetingManager=oldCT,oldT
    MCMResolve.release(MCMActor.target("x"))
    local owner,victim=MCMActor.target("a"),MCMActor.target("x")
    MCMResolve.apply({action={attack={profiles={{name="bite"}}}}},owner,victim,
        {kind="Grapple",slot=1,grab=true},{success=true},function() end)
    owner,victim=MCMActor.target("a"),MCMActor.target("x")
    owner.sizeCategory,victim.sizeCategory=1,0
    owner.generated={swallow={internal="1d6 acid",ac=12,cut=8}}
    assert(not MCMResolve.canSwallow(owner,victim))
    MCMAbilities.startTurn(n)
    assert(MCMResolve.canSwallow(owner,victim))
    local note=MCMTurn.tell
    MCMTurn.tell=function() end
    local path=MCMResolve.swallow(owner,victim)
    MCMTurn.tell=note
    assert(db[path].label:find("DMGO: 1d6 acid") and db[path].source_name=="a" and #n.effects==0 and #t.effects==1)
    assert(not MCMResolve.canSwallow(owner,victim))
    EffectManager.removeEffectByNode(t,db[path])
    n.skills,n.feats,n.specialattacks=skills,feats,special
    PF1SkillChecks.execute,EffectManager.setEffectSource,ActionDamageD20.getRoll,CombatManager2.parseAttackLine=oldSkill,oldSource,oldRoll,oldParse
    MCMAbilities.clear()
    MCMUtility.clearHistory()
    advances,miss=0,nil
    print("Escape Artist, pinned escape, reversal, Constrict, Rapid Grappler and opening Rake passed")
end
-- Resolved hit continuations must not request a new action. Hold native
-- context closure explicitly and replay both duplicate attack receipts.
do
    local parse,execute,roll,close=CombatManager2.parseAttackLine,PF1AutoDamage.executeNPCStep,
        ActionAttack.getGrappleRoll,PF1AutoDamageData.onContextClosed
    local old,stats,traits=n.attacks,n.babgrp,n.specialattacks
    local count,checks,gate=0,{}
    local function routine(tag)
        n.attacks={{id="a1",value="dagger"},{id="a2",value="bite (1d6 plus "..tag..") and claw (1d4)"}}
    end
    n.babgrp="Base Atk +4; CMB +9 (+13 grapple); CMD 18"
    n.specialattacks=""
    t.babgrp="CMB +9; CMD 18 (22 vs. trip)"
    CombatManager2.parseAttackLine=function(actor,text)
        local a,d,c=parse(actor,text)
        if text:find("^bite") then
            a[1].label,a[2].label="bite","claw"
            d[1].startpos,d[1].endpos=6,text:find(")")
            d[2]={clauses=d[1].clauses,startpos=text:find("claw"),endpos=#text}
        end
        return a,d,c
    end
    PF1AutoDamage.npcVerdictVersion=function() return 1 end
    PF1AutoDamage.executeNPCStep=function(_,_,step,full,cb)
        count=count+1
        assert(full and (count%2==1 or not step.grab and not step.trip))
        cb(count,nil,{hit=true}); cb(count,nil,{hit=true})
        return count
    end
    ActionAttack.getGrappleRoll=function(actor,args)
        checks[#checks+1]=args
        return roll(actor,args)
    end
    local function full()
        MCMAbilities.clear()
        start()
        for i,a in ipairs(selected.plan.actions) do
            if not a.special and a.attack and a.attack.full then
                if a.attack.trip then
                    assert((MCMUI.describe(a):find("Hit may trigger Trip")~=nil)==(#t.effects==0),MCMUI.describe(a))
                end
                MCMRun.choose(selected.id,i); break
            end
        end
        assert(#errors==0,errors[1])
    end
    routine("trip")
    PF1AutoDamageData.onContextClosed=function(id,fn) gate=function() fn(id); fn(id) end; return function() end end
    full()
    assert(count==1 and #checks==1 and #t.effects==0)
    gate()
    assert(count==2 and #t.effects==1 and checks[1].modifier==9+2-4)
    PF1AutoDamageData.onContextClosed=close
    full()
    assert(#checks==1 and count==4)
    t.effects={}
    miss=true
    full()
    assert(count==6 and #checks==2 and #n.effects==0 and #t.effects==0)
    local damageRoll,squeezes=ActionDamageD20.getRoll,0
    ActionDamageD20.getRoll=function(actor,d)
        if d.label=="Constrict" then squeezes=squeezes+1 end
        return damageRoll(actor,d)
    end
    n.specialattacks="constrict (1d8+9)"
    routine("improved grab")
    full()
    assert(squeezes==0)
    assert(count==8 and #checks==3 and #n.effects==0 and #t.effects==0)
    miss=false
    routine("grab")
    local src=MCMActor.read("a")
    local dst=MCMActor.target("x",src)
    local ref=src.attacks[2]
    local sc=MCMPlan.details(src,ref,dst,src,MCMPlan.partners(src))
    sc[2].skip=true
    dst.hp=18
    local extra=src.abilities.constrict
    local with=MCMStats.compare({},src,ref,dst,sc)
    src.abilities.constrict=nil
    local without=MCMStats.compare({},src,ref,dst,sc)
    src.abilities.constrict=extra
    local chance=MCMSpecial.onHitGrab(src,ref,1,dst,sc[1]).chance
    eq(with.expected-without.expected,with.components[1].hit*chance*13.5)
    assert(with.kill>without.kill and with.effective>without.effective)
    PF1AutoDamageData.onContextClosed=function(id,fn)
        if record.TYPE~="damage" then fn(id); return end
        gate=function() fn(id); fn(id) end
        return function() end
    end
    full()
    assert(count==9 and MCMRun.running() and squeezes==1)
    gate()
    PF1AutoDamageData.onContextClosed=close
    assert(count==10 and #checks==4 and checks[4].modifier==13 and n["mcm.holding"]=="x")
    local function relationship(kind)
        start()
        for i,v in ipairs(selected.plan.actions) do
            if v.kind==kind then MCMRun.choose(selected.id,i); assert(not MCMRun.running(),errors[1]); return end
        end
        error(kind.." missing")
    end
    start()
    local _,hold=find("Maintain")
    assert(hold.special.bonus==18)
    choose("Damage")
    relationship("Release")
    assert(#n.effects==0 and #t.effects==0)
    local function bind()
        local a,b=MCMActor.target("x"),MCMActor.read("a")
        MCMResolve.apply({action={}},a,b,{kind="Grapple"},{success=true},function() end)
        MCMResolve.apply({action={}},a,MCMActor.read("a"),{kind="Pin"},{success=true},function() end)
    end
    bind()
    miss=true
    relationship("Escape")
    assert(#n.effects==2)
    miss=false
    relationship("Escape")
    assert(#n.effects==0 and #t.effects==0)
    n.effects={{id="victim1",label="Grappled",source_name="x"}}
    t.effects={{id="owner1",label="Grappled",source_name="x"}}
    db.victim1,db.owner1=n.effects[1],t.effects[1]
    relationship("Escape")
    assert(#n.effects==0 and #t.effects==0)
    local actor=MCMActor.read("a")
    local target=MCMActor.target("x",actor)
    actor.sizeCategory,target.sizeCategory=0,1
    assert(not MCMSpecial.onHitGrab(actor,actor.attacks[2],1,target,{}))
    target.sizeCategory,target.traits=0,"freedom of movement"
    assert(not MCMSpecial.onHitGrab(actor,actor.attacks[2],1,target,{}))
    local oldCT,oldT=ActorManager.getCTNode,TargetingManager
    ActorManager.getCTNode=function(v) return v end
    TargetingManager={getFullTargets=function() return {t} end}
    MCMAbilities.clear()
    assert(MCMManual.intercept(n,n.attacks[2],n.attacks[2].value,{1,2}))
    assert(squeezes==3)
    assert(count==12 and not MCMManual.busy() and #n.effects==1,errors[1])
    MCMResolve.release(MCMActor.read("a"))
    ActorManager.getCTNode,TargetingManager=oldCT,oldT
    MCMAbilities.clear()
    MCMRun.start("a",true,f.get("Mindless"))
    assert(squeezes==4)
    ActionDamageD20.getRoll=damageRoll
    assert(count==14 and #n.effects==1 and not MCMRun.running(),errors[1] or count)
    MCMResolve.release(MCMActor.read("a"))
    routine("trip")
    n.specialattacks=""
    put("x",11,5)
    local previous=#checks
    ActorManager.getCTNode=function(v) return v end
    TargetingManager={getFullTargets=function() return {t} end}
    MCMAbilities.clear()
    assert(MCMManual.intercept(n,n.attacks[2],n.attacks[2].value,{1,2}))
    assert(#checks==previous+1 and #t.effects==1 and count==16,errors[1] or count)
    ActorManager.getCTNode,TargetingManager=oldCT,oldT
    t.effects={}
    put("x",6,5)
    local r=actor.attacks[2]
    assert(MCMEconomy.usableBound(r,2))
    r.steps[2].attack.twohanded=true
    assert(not MCMEconomy.usableBound(r,2))
    local x={cmb=11,recordedCMB=11,hasGrab=true,feats="",maneuverText=""}
    assert(MCMCMB.base(x,nil,{kind="Grapple"},{})==15)
    x.maneuverText="base atk +4; cmb +11 (+15 grapple); cmd 23 (27 vs. trip)"
    x.feats="improved grapple, greater grapple, weapon finesse"
    x.bab,x.dex=4,18
    assert(MCMCMB.base(x,nil,{kind="Grapple"},{replace=true})==15)
    assert(MCMCMB.base(x,nil,{kind="Maintain",maintain=true},{})==20)
    assert(MCMCMB.defense(x,"trip",4)==27)
    PF1AutoDamage.npcVerdictVersion=nil
    CombatManager2.parseAttackLine,PF1AutoDamage.executeNPCStep,ActionAttack.getGrappleRoll=parse,execute,roll
    n.attacks,n.babgrp,n.specialattacks,t.babgrp=old,stats,traits,"+5"
    advances,miss=0,nil
    MCMAbilities.clear()
    MCMUtility.clearHistory()
    print("Full-slot Trip/Grab, delayed barrier, manual Grab, specific totals, release and pinned escape passed")
end
do
    local parse,execute=CombatManager2.parseAttackLine,PF1AutoDamage.executeNPCStep
    local line="bite +8 melee (1d6+3 plus trip)"
    n.attacks[1].value=line
    CombatManager2.parseAttackLine=function(actor,text)
        if text~=line then return parse(actor,text) end
        local attacks,damage,combos=parse(actor,"dagger")
        attacks[1].label="bite"
        damage[1].startpos,damage[1].endpos=15,#line
        return attacks,damage,combos
    end
    PF1AutoDamage.npcVerdictVersion=function() return 1 end
    for trial=1,3 do
        miss=trial==2
        PF1AutoDamage.executeNPCStep=function(_,_,step,_,done)
            assert(step.trip)
            done(trial,nil,{hit=trial~=3})
            done(trial,nil,{hit=true})
            return trial
        end
        start()
        local picked
        for i,a in ipairs(selected.plan.actions) do
            if not a.special and a.attack and a.attack.trip then picked=i; break end
        end
        assert(picked)
        MCMRun.choose(selected.id,picked)
        assert(#errors==0,table.concat(errors," / "))
        assert((trial==1 and #t.effects==1 and t.effects[1].label=="Prone") or trial>1 and #t.effects==0)
        assert(#n.effects==0)
        t.effects={}
    end
    advances,miss=0,nil
    PF1AutoDamage.npcVerdictVersion=nil
    CombatManager2.parseAttackLine,PF1AutoDamage.executeNPCStep=parse,execute
    n.attacks[1].value="dagger"
    MCMAbilities.clear()
    MCMUtility.clearHistory()
end
do
    local old,oldFX,oldMod,oldRng=DB.setValue,EffectManager.addEffectByTable,ModifierManager,math.random
    local function unsafe() error("Planning attempted a live operation") end
    local oldCheck,oldAttack,oldMove=PF1SkillChecks.execute,PF1AutoDamage.executeNPCStep,PF1MapGeometry.executeMovement
    DB.setValue,EffectManager.addEffectByTable,math.random=unsafe,unsafe,unsafe
    PF1TR.api.publish,PF1SkillChecks.execute,PF1AutoDamage.executeNPCStep,PF1MapGeometry.executeMovement=unsafe,unsafe,unsafe,unsafe
    ModifierManager={getKey=unsafe,getRawKey=function() return true end}
    start()
    local e=selected
    local plan=e.plan
    local score=plan.actions[1].score
    assert(next(plan.estimates)==nil)
    MCMRun.navigate(e.id,"reset")
    assert(e.plan~=plan and e.plan.actions[1].score==score)
    MCMRun.update(e.id,nil,true)
    assert(#errors==0 and #hits==0 and not next(t.effects))
    MCMRun.cancel("test")
    DB.setValue,EffectManager.addEffectByTable,ModifierManager,math.random=old,oldFX,oldMod,oldRng
    PF1TR.api.publish,PF1SkillChecks.execute,PF1AutoDamage.executeNPCStep,PF1MapGeometry.executeMovement=nil,oldCheck,oldAttack,oldMove
    local oldData=PF1AutoDamageData
    PF1AutoDamageData=nil
    MCMRun.start("a",false,settings)
    PF1AutoDamageData=oldData
    assert(#errors==1 and errors[1]:find("1.8.4",1,true))
    errors={}
    print("Read-only planning, Reset, More and incompatible provider preflight passed")
end
do
    local d=PF1AutoDamageData
    local inline,deliver,removed=d.onContextClosed
    d.onContextClosed=function(id,fn) deliver=fn; return function() removed=true end end
    local old=advances
    start()
    MCMRun.choose(selected.id,find("Trip",1,true))
    assert(#hits==0 and advances==old and not next(t.effects))
    MCMRun.control("abort")
    deliver(1)
    assert(removed and #hits==0 and advances==old)
    start()
    MCMRun.choose(selected.id,find("Trip",1,true))
    deliver(2)
    assert(#hits==0 and advances==old)
    deliver(1); deliver(1)
    assert(#hits==1 and advances==old+1 and #errors==0)
    t.effects={}
    d.onContextClosed=inline
    print("Native verdict waits for closure, abort and duplicate notification passed")
end
do
    local hasted=true
    EffectManager.hasTextOrTag=function(actor,key) return hasted and actor==n and key=="Haste" end
    start()
    local i,a=find("Trip",1,true)
    assert(i and a.attack.haste==3 and not find("Trip",3,true))
    assert(a.attack.steps[3].original==1 and a.attack.steps[3].damage~=a.attack.steps[1].damage)
    assert(a.attack.steps[2].damage.clauses~=a.attack.steps[1].damage.clauses)
    assert(not selected.npc.attacks[1].haste)
    local printed={full=true,line="two swords (haste)",steps={a.attack.steps[1],a.attack.steps[2]}}
    MCMWeapons.sequence(selected.npc,printed)
    assert(printed.printedHaste and not printed.haste and #printed.steps==2)
    local repeatAttack={full=true,key="same",line="swords or bite (haste)",label="swords",
        steps={a.attack.steps[1],a.attack.steps[1]},profiles={a.attack.profiles[1],a.attack.profiles[1]}}
    MCMWeapons.sequence(selected.npc,repeatAttack)
    assert(repeatAttack.uncertainHaste and repeatAttack.haste==3 and #repeatAttack.steps==3)
    MCMRun.choose(selected.id,i)
    assert(#hits==2 and hits[2].grant=="haste" and hits[2].attack.modifier==9,table.concat(errors," / "))
    t.effects={}
    wait=true
    start()
    choose("Trip",1,true)
    assert(#hits==1)
    hasted=false
    local done=callback
    done("hit"); done("duplicate")
    assert(#hits==1 and #errors==0,table.concat(errors," / "))
    wait=false
    t.effects={}
    EffectManager.hasTextOrTag=nil
    print("Haste first original, paired damage, replacement and mid-routine loss passed")
end
do
    local old=n.feats
    n.feats=old..", Power Attack"
    start()
    local on,off,chosen
    for i,a in ipairs(selected.plan.actions) do
        if a.special and a.special.kind=="Trip" and a.attack.full and a.special.slot==1 then
            if a.feat.melee then on,chosen=a,i else off=a end
        end
    end
    assert(on and off and on.special.modifier==off.special.modifier-2)
    eq(on.outcome.expected,on.special.chance*on.special.onSuccess+(1-on.special.chance)*on.special.onFailure)
    assert(on.special.onSuccess~=off.special.onSuccess)
    local maneuverNote
    PF1AutoDamage.annotateNPC=function(roll,offense)
        assert(roll.sType=="grapple" and not maneuverNote)
        maneuverNote=offense.powerAttack
    end
    MCMRun.choose(selected.id,chosen)
    PF1AutoDamage.annotateNPC=nil
    assert(maneuverNote.active and maneuverNote.attack==-2 and maneuverNote.representedAttack==-2)
    assert(hits[1].offense.powerAttack.attack==-2)
    assert(#hits==1 and hits[1].original==2 and #n.effects==1 and n.effects[1].label:find("Power Attack"))
    n.feats,n.effects,t.effects=old,{},{}
    local parse=CombatManager2.parseAttackLine
    CombatManager2.parseAttackLine=function(...)
        local attacks,dmg,indices=parse(...)
        attacks[1].label="longspear"
        return attacks,dmg,indices
    end
    start()
    local i,a=find("Trip",1,true)
    assert(i and a.attack.onlySlot==1)
    MCMRun.choose(selected.id,i)
    assert(#hits==1 and hits[1].original==2)
    t.effects={}
    CombatManager2.parseAttackLine=parse
    print("Round choice plus Trip, body reach substitution and paid slot passed")
end
do
    local pending,ready=true,nil
    EffectManager.isDelayedUpdate=function() return pending end
    GameManager={addEventFunction=function(key,fn) assert(key=="onEffectDelayedUpdateComplete"); ready=fn end,
        removeEventFunction=function(_,fn) assert(ready==fn); ready=nil end}
    local before=advances
    selected=nil
    MCMRun.start("a",false,settings)
    assert(ready and not selected)
    local stale=ready
    MCMRun.cancel("test")
    assert(not ready)
    MCMRun.start("a",false,settings)
    pending=false
    stale()
    assert(not selected)
    local run=ready
    run(); run()
    assert(not ready and selected and advances==before)
    MCMRun.cancel("test")
    EffectManager.isDelayedUpdate=nil
    GameManager=nil
    t.effects={{label="Combo; Prone; Blinded"}}
    start()
    assert(not find("Trip") and not find("Blind") and not find("Feint"))
    MCMRun.cancel("test")
    t.effects={}
end
n["mcm.tactics"]="Saved|damage=1|effective=3|kill=15|single=0|nearest=0|exposed=0"
local legacy=f.resolve(n)
assert(legacy.eff==75 and legacy.single==0 and legacy.policy==0 and not n["mcm.tactics"]:find("schema"))
n["mcm.tactics"]=nil
do
    local prior=CombatManager2.parseAttackLine
    local oldPC=ActorManager.isPC
    local oldType=t.type
    local calls=0
    local original=PF1SkillChecks.execute
    local penalty=0
    PF1SkillChecks.execute=function(req,cb)
        assert(req.skill=="Bluff" and req.modifier==penalty and req.dc==16 and not req.defense)
        calls=calls+1
        cb({status="resolved",success=true})
        return function() end
    end
    local sheet={race="Human",["abilities.intelligence.score"]=12}
    t.type=""
    ActorManager.isPC=function(a) return a==t end
    ActorManager.getCreatureNode=function() return sheet end
    local function check(race,kind,int,mod)
        sheet.race,sheet.creaturetype,sheet["abilities.intelligence.score"]=race,kind,int
        local actor=MCMActor.target("x",MCMActor.read("a"))
        assert(MCMSpecial.feintModifier(actor)==mod,race)
    end
    for _,race in ipairs({"Human","ELF","Dwarf","halfling","Gnome","Half-Elf","Half Orc","Orc","Goblin","Custom","", "Dragon Knight"}) do
        check(race,"",12,0)
    end
    check("Human","Large Monstrous Humanoid",12,-4)
    check("Dragon","Medium Humanoid (Human)",12,0)
    check("Human","Undead (augmented humanoid)",12,-4)
    check("Elephant","Animal",2,-8)
    check("Human","Humanoid",1,-8)
    check("Human","Humanoid",0,nil)
    start()
    assert(not find("Feint"))
    MCMRun.cancel("test")
    check("Human","",12,0)
    n.feats=""
    start()
    assert(not find("Feint",1,true))
    MCMRun.cancel("test")
    rules.MCM_REPLACE="on"
    -- Inspect the whole pool, including grouped and lower-ranked options.
    for _,case in ipairs({
        {{"longsword","longsword","longsword"},{11,6,1},3},
        {{"rapier","rapier","dagger"},{11,6,11},3},
        {{"bite","claw","claw"},{11,11,11},0},
        {{"longsword","longsword","bite"},{11,6,6},2}
    }) do
        CombatManager2.parseAttackLine=function(actor,line)
            local _,damage=prior(actor,line)
            local weapons,order={},{}
            for i,label in ipairs(case[1]) do
                if line=="swords" or i==1 then
                    weapons[i]={label=label,range="M",count=1,modifier=case[2][i],offhand=label=="dagger"}
                    damage[i]=damage[1]
                    order[i]=i
                end
            end
            return weapons,damage,{order}
        end
        start()
        local slots={}
        for _,item in ipairs(selected.plan.pool) do
            local m=item.special
            if m and m.cost=="replace" and item.attack.full then
                assert(m.slot<=case[3],case[1][m.slot])
                slots[m.kind]=slots[m.kind] or {}
                slots[m.kind][m.slot]=true
            end
        end
        for i=1,case[3] do
            assert(slots.Trip and slots.Trip[i] and slots.Feint and slots.Feint[i],case[1][i])
        end
        if case[3]==0 then
            local _,standalone=find("Trip")
            assert(standalone and standalone.special.cost=="standard")
            local fake={cost="replace",kind="Feint",slot=1}
            assert(not MCMEconomy.legal(selected.npc.state,{attack=standalone.attack,special=fake}))
            local ok,why=pcall(MCMResolve.dispatch,{action=standalone},selected.npc,{},fake,function() error("rolled") end)
            assert(not ok and why:find("Invalid maneuver substitution"))
        end
        MCMRun.cancel("test")
    end
    CombatManager2.parseAttackLine=function(actor,line)
        local weapons,damage,order=prior(actor,line)
        if line=="swords" then
            weapons[3]={label="dagger",modifier="-2",range="M",count=1}
            damage[3]=damage[1]
            order[1][3]=3
        end
        return weapons,damage,order
    end
    start()
    local _,choice=find("Feint",3,true)
    assert(choice and choice.special.cost=="replace")
    assert(choice.special.bonus==14 and choice.special.onSuccess>choice.special.onFailure)
    choose("Feint",3,true)
    assert(#hits==2 and hits[1].attack.label:find("CA") and not hits[2].attack.label:find("CA"))
    assert(#hits[1].damage.clauses==2 and #hits[2].damage.clauses==1)
    check("Human","Outsider",13,-4)
    penalty=-4
    start()
    choose("Feint",1,true)
    assert(#hits==2)
    check("Elephant","Animal",2,-8)
    penalty=-8
    start()
    local single=choose("Feint")
    assert(single.special.alone and #hits==0 and n["mcm.feint"]=="x" and calls==3)
    n["mcm.feint"],n["mcm.feintUntil"]=nil,nil
    n.feats="Improved Trip, Quick Dirty Trick, Improved Feint"
    PF1SkillChecks.execute=original
    CombatManager2.parseAttackLine=prior
    rules.MCM_REPLACE="off"
    t.type=oldType
    ActorManager.isPC,ActorManager.getCreatureNode=oldPC,nil
    print("PC race, explicit type, animal and mindless Feint, full and standard replacements and one-strike scope passed")
end
start()
assert(find("Grapple") and not find("Blind",2,true))
local _,first=find("Trip",1,true)
local _,second=find("Trip",2,true)
assert(first.special.bonus-second.special.bonus==5 and first.outcome.expected>0)
choose("Trip",1,true)
assert(#hits==1 and t.effects[1].label=="Prone")
start()
assert(not find("Trip"))
MCMRun.cancel("test")
t.effects={}
miss=true
start(); choose("Trip")
assert(n.effects[1].label=="Prone")
n.effects={}
rules.MCM_NOBACKFIRE="on"
rules.MCM_REPLACE="on"
start(); choose("Trip")
assert(#n.effects==0)
miss=false
start(); choose("Blind",2,true)
assert(#hits==1 and t.effects[1].label=="Blinded" and t.effects[1].rounds==2)
t.effects={}
wait=true
start(); choose("Feint")
MCMRun.control("pause")
local stale=callback
stale({status="resolved",success=true})
assert(#hits==0)
wait=false
MCMRun.control("resume")
assert(#hits==1 and #hits[1].damage.clauses==2 and hits[1].attack.label:find("CA"))
stale({status="resolved",success=true})
assert(#hits==1)
n.feats="Two-Weapon Feint, Improved Two-Weapon Feint"
start(); choose("Feint",1,true)
assert(#hits==1 and #hits[1].damage.clauses==2)
t.specialattacks="Spells prepared"
do
    rules.MCM_REPLACE="on"
    start()
    local _,grip=find("Grapple",1,true)
    assert(grip.special.onSuccess<grip.special.onFailure)
    MCMRun.cancel("grapple forecast")
end
rules.MCM_REPLACE="off"
start(); choose("Grapple")
assert(n["mcm.holding"]=="x" and #hits==0)
start(); choose("Damage")
assert(#hits==0 and record.DAMAGEAPPLIED==6)
start(); choose("Pin")
assert(t.effects[2].label=="Pinned")
miss=true
start(); choose("Maintain")
assert(#t.effects==0 and #n.effects==0)
miss=false
n.effects={{label="Prone"},{label="Staggered"}}
start()
for _,a in ipairs(selected.plan.actions) do assert(not a.attack or not a.attack.full and not a.stand) end
MCMRun.cancel("test")
n.effects={}
wait=true
start()
local ran=false
for i,a in ipairs(selected.plan.actions) do
    if a.attack and a.attack.full and not a.special then
        MCMRun.choose(selected.id,i)
        assert(#hits==1)
        n.effects={{label="Staggered"}}
        callback("first")
        assert(#hits==1 and #errors==0)
        ran=true; break
    end
end
assert(ran)
n.effects={}
local before=advances
start()
for i,a in ipairs(selected.plan.actions) do
    if a.attack and a.attack.full and not a.special then
        MCMRun.choose(selected.id,i)
        ActorHealthManager.isDyingOrDead=function(actor) return actor==t end
        callback("final damage")
        assert(#hits==1 and #errors==0)
        ActorHealthManager.isDyingOrDead=function() return false end
        break
    end
end
assert(advances==before+1)
print("Native maneuver bridge, slot costs, options, Feint, grapple, pin, damage and interruption passed")
n.effects={}
wait=false
n.feats,n.skills,n.specialattacks="","",""
t.specialattacks=""
local seq=0
local function plan(name)
    seq=seq+1
    return MCMPlan.generate(MCMActor.read("a"),{auto=true,id=100+seq},f.get(name))
end
-- The shorter footprint distance requires crossing expensive ground.
put("x",8,5)
put("y",5,9)
assert(PF1MapGeometry.setTerrainProvider(map.id,function(_,x) return x==7 and 5 or 1 end))
local paths=plan("Mindless")
assert(paths.byID.x.distance<paths.byID.y.distance)
assert(paths.costs.x>paths.costs.y and paths.actions[1].target=="y")
PF1MapGeometry.setTerrainProvider(map.id,nil)
t.ac_final=35
db.y.ac_final=5
assert(plan("Animal").actions[1].target=="y")
put("x",6,5)
t.ac_final,t.hp=12,1
assert(plan("High").actions[1].target=="x")
local search=PF1MapGeometry.tacticalSearch
PF1MapGeometry.tacticalSearch=function(actor,opt)
    opt.maxUniqueResults=1
    local result=assert(search(actor,opt))
    result.status,result.reason="inconclusive","search limit"
    return result
end
local limited=plan("Moderate")
assert(limited.actions[1].attack and limited.reason=="search limit")
PF1MapGeometry.tacticalSearch=search
MGRegistry.remove("y")
n.attacks={{id="bow",value="bow"}}
local parse=CombatManager2.parseAttackLine
CombatManager2.parseAttackLine=function(actor,line)
    if line~="bow" then return parse(actor,line) end
    return {{label="longbow",range="R",modifier="+8",count=1}},{{clauses={{dice={"d8"},modifier=4,mult=2}}}},{{1}}
end
put("x",8,5)
t.hp=50
local ranged=plan("Ranged")
local best=ranged.actions[1]
assert(best.path and best.attack and best.scenarios[1].distance>ranged.byID.x.distance and best.position>0)
CombatManager2.parseAttackLine=parse
n.attacks={{id="a1",value="dagger"},{id="a2",value="swords"}}
put("x",6,5)
t.ac_final=16
local ally=put("ally",7,5,"foe")
ally.initresult=14
start()
local _,team=find("Trip",1,true)
assert(team and team.ally>0)
MCMRun.cancel("test")
ally.initresult=4
start()
local _,late=find("Trip",1,true)
assert(late.ally<team.ally)
MCMRun.cancel("test")
local risk={npc=MCMActor.read("a"),self=MCMActor.target("a"),byID={x=MCMActor.target("x")}}
local guard=risk.byID.x
local function weapon(id,mod,damage)
    return {weaponPath="charsheet.pc.weaponlist."..id,key=id,line="blade",profiles={{type="melee"}},
        steps={{attack={modifier=mod},damage={clauses={{modifier=damage,mult=2}}}}}}
end
guard.attacks={weapon("fast",9,6),weapon("heavy",0,8)}
local linked=MCMDanger.profile(risk,guard,"attack:weaponlist.heavy")
local fallback=MCMDanger.profile(risk,guard)
assert(linked.expected<fallback.expected and not fallback.fallback)
guard.attacks={}
risk.threats={}
assert(MCMDanger.profile(risk,guard).fallback)
t.aoomax,t.aoo=1,1
assert(not MCMDanger.available("x"))
print("Verified route cost, raw prey, defeat, bounded search, spacing, allied initiative and linked threats passed")

-- Standing commits the move before a legal step, and waits for a provider
-- acknowledgement. No movement leave event is synthesized.
MGRegistry.remove("ally")
t.aoo=0
n.effects={{label="Prone"}}
put("x",7,5)
MGRegistry.put({map=map.id,id="x",token="x",x=7,y=5,record=t,size=1,base=10,faction="friend"},0,nil,true)
settings.step=1
do
    local hp=n.hp
    n.hp=1
    start()
    local risky=false
    for _,a in ipairs(selected.plan.actions) do
        if a.stand and a.movement=="step" and not a.special then
            assert(a.fall>settings.limit/100 and a.fall<1 and not a.attack.full)
            risky=true
        end
    end
    assert(risky,"Lost a legal stand, step and attack at 10 ft")
    MCMRun.cancel("test")
    n.hp=hp
    local pick=MCMPlan.generate(MCMActor.read("a"),{id=404,auto=true},settings).actions[1]
    assert(pick.stand and pick.movement=="step" and pick.fall==0 and pick.loss>0)
end
local release
PF1TR.api.has=function(event,phase) return event=="mcm_provoke" and phase=="stand" end
PF1TR.api.publish=function(event,resume)
    assert(event.source=="a" and event.phase=="stand" and event.target==nil and event.map==map.id)
    assert(event.metadata.execution==selected.id and n.effects[1].label=="Prone")
    release=resume
    return 101
end
MGNative.commitStep=function(_,pos) put("a",pos.x,pos.y,"foe"); return true end
do
    local before=advances
    EffectQueryManager={getEffectsDataByText=function(_,name,data)
        assert(name=="Prone" and data.bIgnoreExpire)
        return {{node=n.effects[1]}}
    end}
    for _,reason in ipairs({"knocked prone","incapacitated","remaining action"}) do
        n.effects={{label="Prone",id="first"}}
        start()
        local index
        for i,a in ipairs(selected.plan.actions) do
            if a.stand and a.movement=="step" and not a.special then index=i; break end
        end
        MCMRun.choose(selected.id,assert(index))
        if reason=="knocked prone" then n.effects={{label="Prone",id="again"}}
        elseif reason=="incapacitated" then n.wounds=n.hp+1
        else
            EffectManager.removeCondition=function(actor) actor.effects={{label="Staggered"}} end
        end
        release({}); release({})
        assert(#hits==0 and advances==before and #errors==1,table.concat(errors," / "))
        assert(errors[1]:find(reason) and not errors[1]:find(".lua",1,true),errors[1])
        if reason=="knocked prone" then assert(n.effects[1].id=="again") end
        n.wounds=nil
        errors={}
        EffectManager.removeCondition=function(actor) actor.effects={} end
    end
    EffectQueryManager=nil
    n.effects={{label="Prone"}}
end
start()
local step
for i,a in ipairs(selected.plan.actions) do
    if a.stand and a.movement=="step" and not a.special then step=i end
end
MCMRun.choose(selected.id,assert(step))
assert(#hits==0 and #n.effects==1 and release)
release({}); release({})
assert(#hits==1 and #n.effects==0,table.concat(errors," / "))
t.specialattacks="Spells known"
n.feats="Greater Grapple, Improved Grapple, Rapid Grappler"
start(); choose("Grapple")
start()
local rapid
for i,a in ipairs(selected.plan.actions) do
    if a.special and a.special.follow then rapid=i; break end
end
local old=advances
MCMRun.choose(selected.id,assert(rapid))
assert(#hits==1 and advances==old+1,table.concat(errors," / "))
print("Standing opportunity, step plus standard, Greater Grapple and Rapid Grappler passed")

ActorManager35E={getAbilityBonus=function(actor,key) return key=="dexterity" and 4 or -2 end}
n.skills,n.dexterity,n.charisma="",18,6
local untrained=MCMActor.read("a")
assert(untrained.acrobatics==4 and untrained.bluff==-2)
print("Untrained native skill bonuses and stale same-type receipts passed")

-- A single visible recommendation must not erase lower-ranked alternatives.
MCMResolve.release(MCMActor.read("a"))
put("a",5,5,"foe"); put("x",6,5)
n.effects,t.effects={},{}
n.feats,n.skills,n.specialattacks="Improved Feint, Quick Dirty Trick","Bluff +14","Sneak Attack +2d6"
t.aoo,t.aoomax=0,1
settings=f.get("Rogue")
settings.count,settings.move,settings.step,settings.away,settings.approach=1,0,0,0,0
local function stop() MCMRun.cancel("test") end
start()
assert(#selected.plan.groups==1 and #selected.plan.specialGroups>=3)
local _,feint=find("Feint")
assert(feint and feint.special.onSuccess>feint.special.onFailure and feint.outcome.sneak)
eq(feint.outcome.expected,feint.special.chance*feint.special.onSuccess+(1-feint.special.chance)*feint.special.onFailure)
local _,trip=find("Trip",2,true)
assert(trip and not trip.outcome.sneak and trip.special.onSuccess>trip.special.onFailure)
local _,mixed=find("Trip",1,true)
local routine=mixed.attack
local component=routine.profiles[2]
component.type="ranged"
local context=selected.plan
context.cache={}
local checked=false
for _,item in ipairs(MCMSpecial.generate(context,mixed,context.byID.x)) do
    if item.special.kind=="Trip" and item.special.slot==1 then
        assert(item.special.onSuccess<item.special.onFailure and not item.outcome.sneak)
        checked=true
    end
end
assert(checked)
component.type="melee"
local _,blind=find("Blind",1,true)
assert(blind.outcome.sneak)
stop()
ActorManager35E.hasFeat=function(_,name) return name=="Blind-Fight" end
start()
local _,resist=find("Blind",1,true)
assert(resist.special.onSuccess<blind.special.onSuccess)
stop()
ActorManager35E.hasFeat=nil
settings=f.get("Moderate")
settings.count,settings.step,settings.move,settings.away,settings.approach=1,0,0,0,0
local function checkBefore()
    assert(#hits==0,"attack dispatched before maneuver")
end
local oldRoll=ActionsManager.actionDirect
ActionsManager.actionDirect=function(...) checkBefore(); return oldRoll(...) end
local beforeCount=0
PF1TR.api.has=function(_,phase) return phase=="maneuver" end
PF1TR.api.publish=function(event,resume)
    beforeCount=beforeCount+1
    checkBefore(); resume({}); resume({}); return 123
end
start()
local _,normal=find("Blind",1,true)
assert(normal.special.provokes and normal.loss>0)
miss=true
choose("Blind",1,true)
assert(beforeCount==1 and #hits==1 and #hits[1].damage.clauses==1)
miss=false
rules.MCM_NO_PROVOKE="on"
start()
local _,free=find("Blind",1,true)
assert(not free.special.provokes and free.loss==0 and free.score>normal.score)
choose("Blind",1,true)
assert(beforeCount==1 and #hits==1 and t.effects[1].label=="Blinded")
t.effects={}
start(); choose("Trip",2,true)
assert(#hits==1 and hits[1].attack.modifier==8)
t.effects={}
wait=true
start(); choose("Feint")
wait=false
callback({status="resolved",success=false})
assert(#hits==1 and not hits[1].attack.label:find("CA") and #hits[1].damage.clauses==1)
print("Rogue and Moderate alternatives, branch outcomes, Blind-Fight, replacement order and Homebrew passed")

n.attacks={{id="bow",value="bow"}}
n.feats=""
CombatManager2.parseAttackLine=function(actor,line)
    if line~="bow" then return parse(actor,line) end
    return {{label="longbow",range="R",modifier="+8",count=1}},{{clauses={{dice={"d8"},modifier=4,mult=2}}}},{{1}}
end
local guard2=put("guard2",4,5)
local function rangedChoice()
    local i,a
    for j,v in ipairs(selected.plan.actions) do
        if v.target=="x" and v.kind=="single" then i,a=j,v; break end
    end
    assert(i)
    return a,i
end
settings.count=20
PF1TR.api.has=function(_,phase) return phase=="ranged" end
PF1TR.api.query=function(event)
    assert(event.phase=="ranged")
    return {{id="one",owner="x",costs={aoo=1}},{id="duplicate",owner="x",costs={aoo=1}},
        {id="two",owner="guard2",costs={aoo=1}}}
end
local ack
PF1TR.api.publish=function(event,resume)
    assert(event.candidates.one and event.candidates.two and not event.candidates.duplicate)
    assert(not ack)
    ack=resume
    return 55
end
start()
local shot,index=rangedChoice()
assert(shot.attackRisk.x and shot.attackRisk.guard2 and shot.loss>0)
MCMRun.choose(selected.id,index)
assert(ack and #hits==0)
ack({}); ack({})
assert(#hits==1)
guard2.aoomax=0
start()
local less=rangedChoice()
assert(not less.attackRisk.guard2 and less.loss<shot.loss)
stop()
n.feats="Point-Blank Master (longbow)"
start()
assert(rangedChoice().loss==0)
stop()
n.feats=""
settings.move=1
start()
local safe=false
for _,a in ipairs(selected.plan.actions) do
    if a.kind=="advanceShot" and not next(a.attackRisk) then safe=true end
end
assert(safe)
stop()
put("x",12,5)
start()
assert(rangedChoice().loss==0)
stop()
print("Ranged threats, multiple guards, step/shot separation, resource limits and single reaction gate passed")

do
    local cfg={enabled=true,count=3,below=15,maneuver=25}
    local function last(n) return n end
    local function pick(list,score,count)
        local a,why,normal,preferred=MCMSelector.choose(list,cfg,last)
        assert(a and a.score==score and #normal==count,why)
        return #preferred
    end
    local list={{score=200,valid=false},{score=199,executable=false},{score=150,disabled=true},
        {score=110,special={disabled=true}},{score=100},{score=95,special={kind="Feint"}},
        {score=88},{score=86},{score=83},{score=82,special={kind="Trip"},attack={}},
        {score=78,special={kind="Blind"}},{score=65,special={kind="Grapple"}}}
    pick(list,88,3)
    cfg.prefer=true
    assert(pick(list,78,3)==2)
    cfg.count=1
    assert(pick(list,82,1)==1)
    cfg.count,cfg.maneuver=3,10
    assert(pick(list,88,3)==0)
    pick({{score=0},{score=0},{score=-1}},0,2)
    pick({{score=-100},{score=-115},{score=-116}},-115,2)
    cfg.enabled=false
    assert(MCMSelector.choose(list,cfg,error).score==100)
    assert(MCMSelector.choose({{score=1,provokingShot=true}},cfg,error))
    print("Deterministic, injected X/Y/Z, Feint exclusion, unsafe and invalid filters, negative and zero pools passed")
end

do
    local attacker={bab=6,str=2,dex=5,baseSize=1,feats="weapon finesse, improved trip, greater trip, weapon focus (rapier)"}
    MCMCMB.inspect(attacker)
    assert(attacker.cmb==9)
    local r={steps={{attack={modifier=13,label="+2 rapier"}},{attack={modifier=8,label="+2 rapier"}}},
        profiles={{name="rapier"},{name="rapier"}}}
    local trip={kind="Trip",slot=1,cost="replace"}
    local value,stat=MCMCMB.base(attacker,r,trip,{})
    assert(value==19 and stat=="dexterity")
    trip.slot=2
    assert(MCMCMB.base(attacker,r,trip,{})==14)
    local blind={kind="Blind",cost="standard",slot=1}
    assert(MCMCMB.base(attacker,r,blind,{})==9)
    blind.cost,blind.slot="replace",2
    assert(MCMCMB.base(attacker,r,blind,{replace=true})==7)
    local heavy={cmb=18,bab=6,dex=4,str=3,baseSize=-1,feats="weapon finesse, improved trip"}
    MCMCMB.inspect(heavy)
    assert(MCMCMB.base(heavy,r,trip,{replace=true})==15)
    assert(MCMCMB.base(heavy,r,{kind="Maintain",maintain=true},{replace=true})==23)
    heavy.cmb,heavy.feats=0,""
    MCMCMB.inspect(heavy)
    assert(MCMCMB.base(heavy,r,blind,{replace=true})==-5)
    assert(MCMCMB.base(heavy,r,{kind="Grapple",cost="standard"},{replace=true})==0)
    attacker.feats="agile maneuvers, greater grapple, improved grapple"
    MCMCMB.inspect(attacker)
    assert(attacker.cmb==12 and attacker.cmbStat=="dexterity")
    assert(MCMCMB.base(attacker,r,{kind="Maintain",maintain=true,cost="move"},{})==21)
    attacker.cmb,attacker.baseSize,attacker.feats=nil,-2,""
    MCMCMB.inspect(attacker)
    assert(attacker.cmb==9 and attacker.cmbStat=="dexterity")
    eq(MCMStats.maneuverChance({},9,20,{"d4"}),.625)
    eq(MCMSpecial.feintDC({bab=8,wis=2,sense=15}),25)
    print("Weapon CMB, special size, Agile, Finesse, typed feats, substitution, maintenance and Feint passed")
end

do
    n.intelligence=1
    for _,i in ipairs({1,2,0}) do
        n.intelligence=i
        assert(f.resolve(MCMActor.read("a")).name==(i==0 and "Mindless" or "Animal"))
    end
    n.intelligence=nil
    assert(f.resolve(MCMActor.read("a")).name=="Mindless")
    f.remember(n,f.get("Rogue"))
    n.intelligence=1
    assert(f.resolve(MCMActor.read("a")).name=="Rogue")
    n["mcm.tactics"],n.intelligence=nil,16
    local previous=advances
    local current=n
    local queue={}
    local oldNext=CombatManager.nextActor
    CombatManager.getActiveCT=function() return current end
    EffectManager.hasCondition=function(a,key,opt) assert(opt.bIgnoreExpire); return a.condition==key end
    ActorHealthManager.getHealthStatus=function(a) return a.health or "Healthy" end
    ActorHealthManager.isDyingOrDeadStatus=function(s) return s=="Dead" or s=="Dying" end
    ActorHealthManager.STATUS_DEAD,ActorHealthManager.STATUS_UNCONSCIOUS="Dead","Unconscious"
    ActorHealthManager.STATUS_STAGGERED,ActorHealthManager.STATUS_DISABLED="Staggered","Disabled"
    for i,key in ipairs({"Unconscious","Dying","Dead","Dazed","Stunned","Paralyzed","SKIPTURN","Petrified","Negative"}) do
        local id="blocked"..i
        db[id]={id=id,health=i<=3 and key or nil,condition=i>3 and key or nil,friendfoe="foe",hp=10,wounds=i==9 and 11 or 0}
        queue[i]=db[id]
    end
    local i,depth=1,0
    current=queue[i]
    selected=nil
    local err=#errors
    CombatManager.nextActor=function()
        depth=depth+1
        assert(depth==1)
        i=i%#queue+1
        current=queue[i]
        MCMRun.start(current.id,i%2==0)
        depth=depth-1
    end
    MCMRun.start(current.id,false)
    assert(i==1 and depth==0 and not selected and #errors==err)
    MCMRun.resetSkips()
    current=n
    CombatManager.nextActor=oldNext
    n.health,n.wounds,n.feats="Dying",41,"Diehard"
    assert(MCMActor.canAct(n) and MCMActor.read("a").state.one)
    n.health,n.wounds,n.feats="Staggered",0,""
    assert(MCMActor.read("a").state.standard and not MCMActor.read("a").state.full)
    n.health=nil
    local refreshed,back=0,false
    MCMUI.refresh=function(offset) assert(offset==0); refreshed=refreshed+1 end
    MCMUI.configure=function(node,_,initial) back=node==n and initial end
    rules.MCM_RANDOM="on"
    start()
    local old=selected.plan
    assert(old.recommendation)
    put("a",6,5,"foe")
    MCMRun.navigate(selected.id,"reset")
    assert(selected.plan~=old and selected.npc.x==6 and refreshed==1 and selected.plan.recommendation~=old.recommendation)
    MCMRun.navigate(selected.id,"back")
    MCMRun.choose(selected.id,1)
    assert(back and #hits==0 and advances==previous)
    start()
    MCMRun.choose(selected.id,#selected.plan.actions)
    assert(#hits==0 and advances==previous+1)
    rules.MCM_RANDOM="off"
    print("INT and overrides, incapacitated cycle, Diehard, limited actions, Reset, Back and explicit GM end passed")
end

do
    put("a",5,5,"foe")
    put("x",6,5)
    t.aoomax,t.aoo=1,0
    settings=f.get("Moderate")
    settings.step,settings.away,settings.approach,settings.move=1,0,0,0
    local function best()
        return MCMPlan.generate(MCMActor.read("a"),{id=501,auto=true},settings).actions[1]
    end
    assert(best().kind=="stepSingle")
    rules.MCM_RANDOM="on"
    assert(best().kind=="stepSingle")
    settings.step=0
    assert(best().kind=="single" and best().provokingShot)
    MGRegistry.remove("guard2")
    PF1TR.api.publish=function(event,resume) assert(event.candidates.one and not event.candidates.two); resume({}); return 56 end
    local before=advances
    hits={}
    MCMRun.start("a",true,settings)
    assert(#hits==1 and advances==before+1,table.concat(errors," / "))
    n.feats="Point-Blank Master (longbow)"
    assert(best().kind=="single")
    n.feats=""
    t.condition="Stunned"
    assert(best().kind=="single")
    t.condition=nil
    n.attacks[2]={id="knife",value="dagger"}
    rules.MCM_RANDOM="off"
    MCMUtility.forget("a")
    settings.protect=300
    local melee=best()
    assert(melee.attack.melee)
    rules.MCM_RANDOM="off"
    n.attacks={{id="knife",value="dagger"}}
    n.feats,n.strength,n.dexterity="Weapon Finesse, Improved Trip",12,18
    CombatManager2.parseAttackLine=function(...)
        local a,d,c=parse(...)
        a[1].label="+2 dagger"
        return a,d,c
    end
    local sent
    local native=ActionAttack.getGrappleRoll
    ActionAttack.getGrappleRoll=function(actor,args) sent=args; return native(actor,args) end
    start()
    local _,candidate=find("Trip")
    local m=candidate.special
    assert(m.stat=="dexterity" and m.bonus==16)
    choose("Trip")
    assert(sent.stat==m.stat and sent.modifier==m.bonus+m.modifier)
    print("Automatic safe step, provoking fallback, Point-Blank Master, condition, melee switch and dispatched CMB passed")
end

do
    local before,issues=advances,#errors
    local pending={one={prompts={choice=true}}}
    local original=PF1TR.api.pending
    PF1TR.api.pending=function() return pending end
    MCMRun.resetSkips()
    n.condition="SKIPTURN"
    MCMRun.start(n.id,true)
    assert(advances==before)
    MCMRun.control("pause")
    pending={}
    MCMRun.reaction("finished",{id="one"})
    assert(advances==before)
    MCMRun.control("resume")
    MCMRun.reaction("finished",{id="one"})
    assert(advances==before+1 and #errors==issues)
    n.condition=nil
    PF1TR.api.pending=original
    local options={}
    OptionsManager.registerOptionData=function(opt) options[opt.sKey]=opt.tCustom.default end
    MCMSelector.onInit()
    MCMEconomy.onInit()
    assert(options.MCM_REPLACE=="on" and options.MCM_NO_PROVOKE=="off" and options.MCM_NOBACKFIRE=="off")
    assert(rules.MCM_REPLACE=="off" and not MCMEconomy.options().replace)
    assert(options.MCM_RANDOM=="off" and options.MCM_RANDOM_PREFER=="off")
    assert(options.MCM_RANDOM_X=="3" and options.MCM_RANDOM_Y=="15" and options.MCM_RANDOM_Z=="25")
    local printed={maneuverText="cmb +9 (+13 trip); cmd 24 (28 vs. trip)",cmd=24,cmb=9,feats="improved trip, greater trip"}
    assert(MCMCMB.defense(printed,"trip",4)==28 and MCMCMB.defense(printed,"grapple",0)==24)
    assert(MCMCMB.base(printed,{}, {kind="Trip"}, {})==13)
    print("Paused skip waits for reactions, one advance, host option defaults and printed maneuver totals passed")
end

-- Host lifecycle v1. The provider owns restore, Minion owns its discarded
-- plan and must never infer an unspent turn from a replay callback.
do
    local listener,turn,command,restoring,hidden
    local get=DB.getValue
    DB.getValue=function(node,k,...)
        if node=="combattracker.round" then return 3 end
        return get(node,k,...)
    end
    PF1CombatRewind={lifecycleVersion=1,isRestoring=function() return restoring end,
        subscribeLifecycle=function(fn) listener=fn; return true end,
        unsubscribeLifecycle=function(fn) assert(listener==fn); listener=nil end}
    CombatManager.setCustomTurnStart=function(fn) turn=fn end
    CombatManager.setCustomTurnEnd=function() end
    CombatManager.addAllCombatantFieldChangeHandler=function() end
    CombatManager.setCustomPreDeleteCombatantHandler=function() end
    Comm.registerSlashHandler=function(_,fn) command=fn end
    MCMUI.closeExecution=function() hidden=true end
    MCMUI.select=function(e) selected=e; hidden=false end
    MCMTurn.onTabletopInit()
    local point={id="first",active="a",round=3,checkpoint="p",turnStart=true}
    n["mcm.mode"]="semi"
    n.effects,t.effects={},{}
    start()
    local prior,initial=selected,advances
    assert(not MCMRun.rewindStatus())
    listener("opened",point)
    listener("opened",{id="second"})
    MCMRun.choose(prior.id,#prior.plan.actions)
    assert(hidden and MCMRun.rewindStatus() and advances==initial)
    listener("cancelled",point)
    assert(hidden)
    listener("cancelled",{id="second"})
    assert(not hidden and selected==prior)
    point.id="third"
    listener("opened",point)
    listener("committing",point)
    restoring=true
    turn(n,false)
    restoring=false
    listener("completed",point)
    assert(hidden and advances==initial)
    put("x",8,5)
    assert(MCMTurn.canRefresh("a") and not MCMTurn.canRefresh("x"))
    MCMTurn.refreshTurn("x")
    assert(hidden)
    local pending=PF1TR.api.pending
    PF1TR.api.pending=function() return {test={}} end
    MCMTurn.refreshTurn("a")
    assert(hidden and MCMTurn.canRefresh("a"))
    PF1TR.api.pending=pending
    MCMTurn.refreshTurn("a")
    local refreshed=selected
    assert(not MCMTurn.canRefresh("a"))
    command("mcm","fresh")
    assert(selected==refreshed)
    assert(not hidden and selected.id~=prior.id and selected.plan~=prior.plan and selected.plan.byID.x.distance==15)
    MCMRun.choose(prior.id,#prior.plan.actions)
    assert(advances==initial)
    listener("opened",{id="fourth"})
    listener("failed",{id="fourth",reason="rejected"})
    assert(hidden and MCMRun.rewindStatus())
    put("x",6,5)
    wait=true
    start()
    local index
    for j,a in ipairs(selected.plan.actions) do
        if a.kind=="single" and not a.special then index=j end
    end
    MCMRun.choose(selected.id,assert(index))
    local late=callback
    listener("opened",{id="fifth"})
    assert(not MCMRun.rewindStatus())
    late("hit")
    assert(MCMRun.rewindStatus() and advances==initial)
    listener("cancelled",{id="fifth"})
    assert(advances==initial)
    MCMRun.control("resume")
    assert(advances==initial+1)
    late("duplicate")
    assert(advances==initial+1)
    MCMTurn.onTabletopClose()
    assert(not listener)
    print("Rewind overlapping offers, detached selection, commit, suppressed replay, fresh CT, failure and paused native receipt passed")
end
