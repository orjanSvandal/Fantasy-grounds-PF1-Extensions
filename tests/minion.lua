-- Real geometry, planning, CT hooks and executor. Replace native token writes,
-- UI, attack parser, scheduler and callback providers at their boundaries.
local function load(name,path)
    local env=setmetatable({},{__index=_G})
    _G[name]=env
    setfenv(assert(loadfile(path)),env)()
end
for _,package in ipairs({"Map-Geometry-Manager","Minion-Combat-Manager"}) do
    local dir="extensions/PF1-"..package.."/src/"
    local xml=assert(io.open(dir.."extension.xml")):read("*a")
    for name,path in xml:gmatch('<script name="(.-)" file="(.-)"') do load(name,dir..path) end
end
load("PF1AutoDamageMechanics","extensions/PF1-Auto-Damage/src/scripts/mechanics.lua")
load("PF1AutoDamageRecords","extensions/PF1-Auto-Damage/src/scripts/manager_auto_damage_records.lua")
Session={IsHost=true}
DataCommon={isPFRPG=function() return true end}
local nodes,active,begin,ending,changed,advance,config,selected,state={},nil,nil,nil,nil,0
local errors,attacks,moves,pending,listener,manual={}, {},0,{}
local function node(id,faction,kind)
    nodes[id]={id=id,name="Orc Barbarian "..id,friendfoe=faction or "foe",kind=kind or "npc",
        source="npc.orc",speed="30 ft.",hp=30,rows={{id=id.."a",value="axe"},{id=id.."b",value="claws"}}}
end
for i=1,5 do node(tostring(i)) end
node("pc","friend","charsheet")
node("friend","friend")
node("neutral","neutral")
node("evilpc","foe","charsheet")
DB={findNode=function(id) return nodes[id] end,getPath=function(n) return n.id end,
    getValue=function(n,k,d) if k=="sourcelink" then return "npc",n.source end; return n[k] or d end,
    setValue=function(n,k,_,v) n[k]=v end,
    getChildList=function(n,k) return k=="attacks" and n.rows or {} end}
ActorManager={resolveActor=function(n) return nodes[n] or n end,isRecordType=function(n,t) return n.kind==t end,
    isPC=function(n) return n.kind=="charsheet" end}
ActorHealthManager={getHealthStatus=function(n) return n.dead and "Dead" or "Healthy" end,
    isDyingOrDeadStatus=function(s) return s=="Dead" end,isDyingOrDead=function(n) return n.dead end}
CombatManager2={parseAttackLine=function(_,line)
    return {{label=line,range=line:find("bow") and "R" or "M",startpos=1,endpos=#line+1,
        count=line=="claws" and 2 or 1,modifier="+7"}},{{clauses={{}}}},{{1}}
end}
local function turn(id)
    if active then ending(active) end
    active=nodes[id]
    changed()
    if active then begin(active) end
end
local chain
CombatManager={getActiveCT=function() return active end,getCombatantNodes=function() return nodes end,
    setCustomTurnStart=function(fn) begin=fn end,setCustomTurnEnd=function(fn) ending=fn end,
    addAllCombatantFieldChangeHandler=function(_,_,fn) changed=fn end,setCustomPreDeleteCombatantHandler=function() end,
    nextActor=function()
        advance=advance+1
        turn(chain and tostring(tonumber(active.id)+1) or "pc")
    end}
Comm={registerSlashHandler=function() end,addChatMessage=function(m) errors[#errors+1]=m.text end}
local uiSelect=MCMUI.select
MCMUI.configure=function(n,warn) config=n; n.warn=warn end
MCMUI.closeConfig=function() config=nil end
MCMUI.select=function(e) selected=e end
MCMUI.closeExecution=function() state=nil; selected=nil end
MCMUI.status=function(e) state=e.stage end
PF1TR={version=1,api={pending=function() return pending end,subscribe=function(_,fn) listener=fn end}}
MCMModifiers.ready=function() return true end -- this harness replaces the native actions layer
PF1AutoDamageData={isActive=function() return false end,getRollContext=function() end,onContextClosed=function() end,actorId=function(a) return a.id end}
PF1AutoDamage={npcReady=function() return true end,awaitingChoice=function() return manual end,
    executeNPCStep=function(source,target,step,full,callback)
        attacks[#attacks+1]={source=source,target=target,step=step,full=full,done=callback}
        return "context"
    end}
local function resolve()
    local last=attacks[#attacks]
    last.done("context")
    last.done("context")
end
local map=MGRegistry.register({id="test",bounds={left=0,top=0,right=30,bottom=25}})
local function put(id,x,y)
    return MGRegistry.put({map=map.id,id=id,token=id,x=x,y=y,size=1,base=5,faction=nodes[id].friendfoe},0,nil,true)
end
local failMove,pauseAt
MGNative.commitStep=function(a,q)
    if failMove then return false,"mock failure" end
    moves=moves+1
    put(a.id,q.x,q.y)
    if moves==pauseAt then MCMRun.control("pause") end
    return true
end
MCMTurn.onTabletopInit()
for _,id in ipairs({"pc","friend","neutral","evilpc"}) do turn(id); assert(not config) end
local orc=nodes["1"]
orc.specialattacks="Spell-like abilities"
turn("1")
assert(config==orc and orc.warn)
MCMTurn.apply("1","manual",false,false,true,true)
turn("1")
assert(config==orc and not orc.warn)
MCMTurn.apply("1","manual",true,true,false,true)
turn("2")
assert(not config and MCMTurn.mode(active)=="manual" and MCMTurn.mode(nodes.pc)=="")
nodes["2"].source=""
assert(MCMActor.identical(orc,nodes["2"]))
nodes["2"].source="npc.other"
assert(not MCMActor.identical(orc,nodes["2"]))
nodes["2"].source="npc.orc"
turn("1")
MCMTurn.apply("1","auto",true,true,false,false)
turn("1")
assert(#errors==1 and advance==0) -- missing token
put("pc",9,4)
put("friend",9,18)
for i=1,5 do put(tostring(i),4,({4,7,15,18,21})[i]) end
chain=true
turn("1")
for i=1,5 do
    assert(#attacks==i,errors[#errors])
    assert(attacks[i].source==nodes[tostring(i)] and not attacks[i].full)
    assert(attacks[i].target==nodes[i<3 and "pc" or "friend"])
    resolve()
    assert(advance==i)
end
chain=false
assert(moves>0 and #errors==1)
print("Five grouped orcs moved, selected independent targets, attacked and advanced once each")
for i=2,5 do MGRegistry.remove(tostring(i)) end
MGRegistry.remove("friend")
local function reset(x,mode)
    turn("pc")
    moves,attacks,advance,errors=0,{},0,{}
    orc["mcm.mode"]=mode or "auto"
    put("1",x,4)
    turn("1")
end
reset(8)
assert(attacks[1].full and attacks[1].step.attack.order==1)
MCMRun.control("pause")
resolve()
assert(state=="Paused" and #attacks==1)
MCMRun.control("resume")
assert(attacks[2].step.attack.order==2)
pending.wait={prompts={one=true}}
resolve()
assert(advance==0)
pending.wait=nil
listener("finished",{id="wait"})
assert(advance==1)
reset(8)
MCMRun.control("pause"); resolve(); MCMRun.control("abort")
assert(not state and advance==0 and #attacks==1)
reset(1)
assert(advance==1 and moves==7 and #attacks==0,errors[1])
pauseAt=1
reset(4)
assert(state=="Paused" and moves==1,errors[1])
MCMRun.control("resume")
assert(moves==4 and #attacks==1,errors[1])
resolve()
assert(advance==1)
reset(4)
MCMRun.control("abort")
assert(moves==1 and #attacks==0 and advance==0)
pauseAt=nil
failMove=true
reset(4)
assert(#errors==1 and #attacks==0 and advance==0)
failMove=nil
do
    local function find(kind)
        for i,a in ipairs(selected.plan.actions) do if a.kind==kind then return i,a end end
    end
    reset(7,"semi")
    local index,full=find("stepFull")
    local singleIndex,single=find("advance")
    assert(singleIndex and index and full.attack.full and full.cost==5 and #full.path==2)
    assert(single.movement=="normal" and single.destination.x==full.destination.x and single.destination.y==full.destination.y)
    assert(MCMUI.describe(full):find("5 ft step and full attack"))
    local moveType
    PF1MapGeometry.subscribeMovement("test.step",function(stage,id,info)
        if stage=="planned" then moveType=info.type end
    end)
    MCMRun.choose(selected.id,index)
    assert(moveType=="step" and moves==1 and #attacks==1 and attacks[1].full,errors[1])
    resolve()
    assert(#attacks==2 and advance==0)
    resolve()
    assert(advance==1)
    reset(7,"semi")
    MCMRun.choose(selected.id,find("advance"))
    assert(moveType=="normal" and moves==1 and #attacks==1 and not attacks[1].full)
    resolve()
    assert(advance==1)
    reset(6,"semi")
    assert(not find("stepFull"))
    orc.speed="5 ft."
    reset(7,"semi")
    assert(not find("stepFull"))
    orc.speed="30 ft."
    assert(PF1MapGeometry.setTerrainProvider("test",function(_,x) return x==8 and 2 or 1 end))
    reset(7,"semi")
    assert(not find("stepFull") and find("advance"))
    PF1MapGeometry.setTerrainProvider("test",nil)
    reset(7,"semi")
    local step=find("stepFull")
    orc.speed="5 ft."
    MCMRun.choose(selected.id,step)
    assert(moves==0 and advance==0 and #errors==1)
    orc.speed="30 ft."
    reset(7)
    assert(moves==1 and not attacks[1].full and moveType=="normal")
    resolve()
    PF1MapGeometry.subscribeMovement("test.step",nil)

    -- Run the real picker callbacks against a fake window.
    reset(7,"semi")
    local original=PF1MapGeometry.previewPath
    local shown
    PF1MapGeometry.previewPath=function(id,path,snapshot,kind)
        assert(id=="1" and PF1MapGeometry.isCurrent(snapshot))
        shown=path
        return function() shown=nil end
    end
    local function noop() end
    local button={setValue=noop,setVisible=noop,setStateText=noop,setTooltipText=noop}
    Interface={openWindow=function() return setmetatable({close=noop},{__index=function() return button end}) end}
    uiSelect(selected)
    MCMUI.hover(1,true)
    assert(shown==selected.plan.actions[1].path)
    MCMUI.hover(2,true)
    MCMUI.hover(1,false)
    assert(shown==selected.plan.actions[2].path)
    MCMUI.hover(2,false)
    assert(not shown)
    MCMUI.hover(1,true)
    MCMUI.page(1)
    assert(not shown)
    MCMUI.hover(1,true)
    MCMUI.closed("select")
    assert(not shown and not selected and moves==0 and advance==0)
    PF1MapGeometry.previewPath=original
    Interface=nil
    print("Five-foot full routines, normal singles, terrain, stale speed and picker hover cleanup passed")
end
reset(4,"semi")
assert(selected and selected.plan.actions[1].safe)
MCMRun.choose(selected.id,nil)
assert(advance==0 and moves==0)
reset(4,"semi")
selected.plan.actions[1].path[2]={x=21,y=21}
MCMRun.choose(selected.id,1)
assert(#errors==1 and advance==0 and moves==0)
reset(4,"semi")
orc.rows[1].value="changed"
MCMRun.choose(selected.id,1)
assert(#errors==1 and moves==0 and advance==0)
orc.rows[1].value="axe"
local service=PF1TR
PF1TR=nil
reset(4)
assert(#errors==1 and moves==0 and advance==0)
PF1TR=service
reset(4,"semi")
put("pc",10,4)
MCMRun.choose(selected.id,1)
assert(#errors==1 and moves==0)
put("pc",9,4)
reset(4,"semi")
MCMRun.choose(selected.id,1)
assert(moves==4 and #attacks==1)
resolve()
assert(advance==1)
put("friend",4,5)
assert(PF1MapGeometry.registerReaction("friend","guard"))
reset(4,"semi")
local unsafe
for _,a in ipairs(selected.plan.actions) do
    if a.target=="pc" and a.path then unsafe=a end
end
assert(unsafe and not unsafe.safe and MCMUI.describe(unsafe):find("Unsafe"))
MGRegistry.remove("friend")
reset(8)
local stale=attacks[1].done
turn("pc")
reset(8)
stale("old")
assert(#attacks==1 and advance==0)
orc.dead=true
resolve()
assert(#attacks==1 and advance==0 and #errors==1)
orc.dead=nil
reset(8)
local victim=nodes.pc
nodes.pc=nil
resolve()
assert(#attacks==1 and #errors==1 and advance==0)
nodes.pc=victim
orc.rows={{id="shot",value="bow ranged range increment 60 ft"}}
reset(4)
assert(#attacks==1 and moves==0 and not attacks[1].full)
resolve()
assert(advance==1)
orc.rows[1].value="bow ranged range increment 10 ft"
reset(4)
assert(moves==3 and #attacks==1 and advance==0)
resolve()
assert(advance==1)
orc.rows[1].value="bow ranged"
reset(4)
assert(#attacks==0 and advance==0)
local timers={}
Timer={start=function(sec,fn) if sec==1 then timers[#timers+1]=fn else fn() end end}
orc.rows[1].value="axe"
reset(8)
manual=true
for i=1,125 do table.remove(timers,1)() end
assert(state and #errors==0)
manual=false
for i=1,120 do table.remove(timers,1)() end
assert(not state and #errors==1 and errors[1]:find("timeout"))
resolve()
assert(advance==0)
print("Minion modes, eligibility, full attacks, ranged, double move, risks, pauses, failures and timeout passed")

local root=os.getenv("FG_NATIVE")
if root then
    for key,file in pairs({StringManager="string",DiceManager="dice",ActionCore="action_core"}) do
        load(key,root.."/CoreRPG/scripts/manager_"..file..".lua")
    end
    load("CombatManager2",root.."/3.5E/scripts/manager_combat2.lua")
    OptionsManager={getOption=function() return "off" end}
    DataCommon.naturaldmgtypes,DataCommon.weapondmgtypes={},{}
    ActorManager35E={getAbilityBonus=function() return 3 end}
    ActionDamageCore={getDamageTypeArray=function() return {} end}
    local line="2 claws +8 melee (1d6+3) and bite +6 melee (1d4+1) or axe +9/+4 melee (1d8+4)"
    CombatManager2.parseAttackLine(orc,line)
    local choices=PF1AutoDamageRecords.npcChoices(orc,line)
    assert(#choices==2 and #choices[1].steps==3 and #choices[2].steps==2)
    assert(choices[1].steps[3].attack.modifier==6 and choices[2].steps[2].attack.modifier==4)
    orc.rows[1].value="Javelin +6 ranged (1d6+3) range increment 30 ft."
    local npc=MCMActor.read("1")
    assert(npc.attacks[1].profile.increment==30 and npc.attacks[1].steps[1].damage.clauses[1].modifier==3)
    orc.rows[1].value="Javelin +6 ranged range increment 30 ft. (1d6+3)"
    assert(#MCMActor.read("1").attacks==0)
    print("Private shared CT parser passed natural, iterative, alternative and ranged routines")
end

-- Repeat acceptance through real Auto Damage context tracking. The mocked
-- native engine separates attack results, damage rolls and HP application.
Timer=nil
local dir="extensions/PF1-Auto-Damage/src/"
for name,file in assert(io.open(dir.."extension.xml")):read("*a"):gmatch('<script name="(.-)" file="(.-)"') do
    load(name,dir..file)
end
local rolls,receipts,hits,hp={}, {},0,0
local handlers={
    attack=function(s,t,r)
        r.sResult="hit"
        hits=hits+1
        if hits==2 then
            r.bCritThreat=true
            ActionsManager.actionDirect(s,"critconfirm",{{sType="critconfirm",sDesc="Confirmation",
                nTotal=24,aDice={{type="d20",result=14}}}},{{t}})
        end
    end,
    critconfirm=function(s,t,r) r.sResult="crit" end,
    damage=function(s,t,r) receipts[#receipts+1]=function() ActionHealthD20.apply(s,t,r) end end
}
OptionsManager={getOption=function(k) return k=="PF1AD_MODE" and "always" or "off" end}
ActorManager.getCTNode=ActorManager.resolveActor
ActorManager.getCreatureNode=ActorManager.resolveActor
ActorManager.getCTNodeName=DB.getPath
ActorManager.getDisplayName=DB.getPath
CombatManager.isCTHidden=function() return false end
local postTargeting,isolated=nil,0
GameManager={addEventFunction=function(name,fn) if name=="onActionPostTargeting" then postTargeting=fn end end}
ModifierManager={getRawKey=function() return true end,getKey=function() error("manual key consumed") end}
ActionsManager={
    applyModifiers=function(_,_,r,skip)
        assert(skip and not ModifierManager.getKey("DEF_CONC"),"Manual modifier leaked into "..r.sType)
        isolated=isolated+1
    end,
    getResultHandler=function(k) return handlers[k] end,
    registerResultHandler=function(k,f) handlers[k]=f end,
    resolveAction=function(s,t,r) handlers[r.sType](s,t,r) end,
    roll=function(s,t,r)
        rolls[#rolls+1]=function() ActionsManager.resolveAction(s,t[1],r) end
    end,
    actionDirect=function(s,kind,r,t)
        assert(#r==1 and #t==1 and #t[1]==1 and t[1][1].friendfoe=="friend")
        postTargeting(s,t,r)
        ActionsManager.applyModifiers(s,t[1][1],r[1])
        ActionsManager.roll(s,t[1],r[1])
    end
}
ActionAttack={getRoll=function(_,a) return {sType="attack",sDesc=a.label,nTotal=24,aDice={{type="d20",result=14}}} end}
ActionDamageD20={getRoll=function() return {sType="damage",sDesc="Axe",nTotal=5,aDice={{type="d8",result=5}}} end}
ActionHealthD20={apply=function() hp=hp+1 end}
PF1AutoDamage.onTabletopInit()
MCMModifiers.onTabletopInit()
assert(PF1AutoDamage.npcReady())
for _,mode in ipairs({"auto","semi"}) do
    turn("pc")
    errors,advance,hits,hp,chain={},0,0,0,true
    put("friend",9,18)
    for i=1,5 do
        local id=tostring(i)
        nodes[id].rows={{id=id.."a",value="Axe +7 melee (1d8+3)"},{id=id.."b",value="Axe +7 melee (1d8+3)"}}
        nodes[id]["mcm.mode"]=mode
        put(id,4,({4,7,15,18,21})[i])
    end
    turn("1")
    for i=1,5 do
        if mode=="semi" then MCMRun.choose(selected.id,1) end
        assert(#rolls==1,errors[1])
        table.remove(rolls,1)()
        assert(hits==i and #rolls==1 and advance==i-1,errors[1])
        if i==2 then
            table.remove(rolls,1)()
            assert(#receipts==0 and #rolls==1 and advance==i-1,errors[1])
        end
        table.remove(rolls,1)()
        assert(#receipts==1 and advance==i-1 and hp==i-1,errors[1])
        table.remove(receipts,1)()
        assert(advance==i and hp==i,errors[1])
    end
    assert(#rolls==0 and #errors==0,errors[1])
    print("Five "..mode.." turns waited for five Auto Damage applications")
end

assert(isolated==22 and not MCMModifiers.busy() and ModifierManager.getRawKey("DEF_CONC"))
print("Auto Damage provider bound all 22 isolated rolls through final closure")
