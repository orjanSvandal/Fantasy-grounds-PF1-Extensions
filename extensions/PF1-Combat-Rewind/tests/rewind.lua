-- Run from the repository root with Lua 5.1. Simulated DB, tokens and UI.
-- Exercise the same approval, rollback and replay path as a GM click.
local add,ct,events,map = dofile("extensions/PF1-Map-Geometry-Manager/tests/token_fixture.lua")
local function loadPackage(pkg)
    local dir = "extensions/PF1-"..pkg.."/src/"
    local xml = assert(io.open(dir.."extension.xml"))
    for name,file in xml:read("*a"):gmatch('<script name="(.-)" file="(.-)"') do
        local env = setmetatable({}, { __index=function(_,key)
            if key~="ipairs" and key~="unpack" and key~="select" and key~="os" and key~="setmetatable" then return _G[key] end
        end })
        _G[name]=env
        setfenv(assert(loadfile(dir..file)),env)()
    end
    xml:close()
end
local base="combattracker.list"
local one,two,three=base..".one",base..".two",base..".three"
add(one,1,1,1)
add(two,4,4,1)
add(three,4,4,1)
local g=PF1MapGeometry
PF1MapGeometry=nil
for id,n in pairs(ct) do
    n.token.setHeight=function(z) n.token.height=z; events.onMove(n.token) end
end

-- A flat index with FG-style parent, field and list operations.
local nodes,handlers={},{}
local function path(n,k)
    local p=type(n)=="table" and n.path or n
    return k and p.."."..k or p
end
local function parent(p) return p:match("^(.*)%.[^.]+$") end
local function create(p,kind)
    if nodes[p] then return nodes[p] end
    local up=parent(p)
    if up then create(up) end
    local n=ct[p] or {path=p}
    n.kind=kind or "node"
    nodes[p]=n
    return n
end
DB.getPath=path
DB.findNode=function(p) return nodes[p] end
DB.getType=function(n) return n.kind end
DB.getName=function(n) return n.path:match("[^.]+$") end
DB.getParent=function(n) return nodes[parent(n.path)] end
DB.getChild=function(n,k) return nodes[path(n,k)] end
DB.createChild=function(n,k) return create(path(n,k)) end
DB.getChildList=function(n,k)
    local list,p={},path(n,k)
    for key,item in pairs(nodes) do if parent(key)==p then list[#list+1]=item end end
    return list
end
DB.getValue=function(n,k,d,extra)
    if type(n)=="string" then d,k,n=k,nil,nodes[n] end
    if not n then return d end
    if k then
        local field=DB.getChild(n,k)
        if field then return field.value,field.second end
        if n[k]~=nil then return n[k] end
        return d,extra
    end
    return n.value,n.second
end
DB.addHandler=function(pattern,event,fn)
    handlers[#handlers+1]={"^"..pattern:gsub("%.","%%."):gsub("%*","[^.]+").."$",event,fn}
end
local function fire(n,event)
    for _,h in ipairs(handlers) do if h[2]==event and n.path:match(h[1]) then h[3](n) end end
end
local fail
DB.setValue=function(n,k,kind,v,second)
    if type(n)=="string" then second,v,kind,k=v,kind,k,nil end
    local p=path(n,k)
    if p==fail then fail=nil; error("injected refusal") end
    local added=not nodes[p]
    local field=create(p,kind)
    if field.value==v then return end
    field.value,field.second=v,second
    local owner=ct[parent(p)]
    local name=DB.getName(field)
    if owner then
        owner[name]=v
        if events[name] then events[name](field) end
    end
    if added then fire(field,"onAdd") end
    fire(field,"onUpdate")
end
DB.deleteNode=function(n)
    for _,child in ipairs(DB.getChildList(n)) do DB.deleteNode(child) end
    local owner=DB.getParent(n)
    nodes[n.path]=nil
    if owner then owner[DB.getName(n)]=nil; fire(owner,"onChildDeleted") end
end
local function num(p,v) DB.setValue(p,"number",v) end
local function get(p) return DB.getValue(p,0) end
num("combattracker.round",1)
for p in pairs(ct) do
    create(p)
    for k,v in pairs({space=5,reach=5,hp=30,hptemp=4,wounds=2,aoo=0,aoomax=2,active=0,initresult=7}) do
        num(p.."."..k,v)
    end
end
local effect=one..".effects.prone"
num(effect..".isactive",1)
DB.setValue(effect..".label","string","Prone")
local messages,view,request={},nil,nil
local function noop() end
Comm.addChatMessage=function(msg) messages[#messages+1]=msg.text end
Comm.deliverChatMessage=Comm.addChatMessage
Interface={findWindow=noop,openWindow=function()
    return {loadMenu=function(v) view=v end,loadRequest=function(r) request=r end}
end}
local oob,delivery={},nil
OOBManager={registerOOBMsgHandler=function(k,fn) oob[k]=fn end}
Comm.deliverOOBMessage=function(msg) delivery=msg end
OptionsManager.registerOption2=noop
OptionsManager.getOption=function(k) return k=="PF1AD_MODE" and "always" or "auto" end
ActorManager.isPC=function() return false end
ActorManager.resolveActor=function(n) return type(n)=="table" and n or ct[n] end
ActorManager.getCreatureNode=function(n) return n end
ActorManager.getCTNode=ActorManager.resolveActor
ActorHealthManager={getHealthStatus=function() return "Healthy" end}
EffectManager={hasCondition=function(actor,k)
    return actor==ct[one] and k=="Prone" and get(effect..".isactive")==1
end}
CombatManager.getCombatantNodes=function() return ct end
CombatManager.getActiveCT=function()
    for _,n in pairs(ct) do if n.active==1 then return n end end
end
local starts,transitions=0,0
CombatManager.onInitChangeEvent=function() transitions=transitions+1 end
CombatManager.onTurnStartEvent=function(n)
    starts=starts+1
    if PF1TR then PF1TR.api.reset("once"); PF1TR.api.reset("turn",n.path) end
end
local function turn(id)
    local current=CombatManager.getActiveCT()
    CombatManager.onInitChangeEvent(current,ct[id])
    if current then num(current.path..".active",0) end
    num(id..".active",1)
    CombatManager.onTurnStartEvent(ct[id])
end
loadPackage("Combat-Rewind")
local rw,safety=PF1CombatRewind,PF1RewindSafety
local sample,busy,breakRestore=3,false,false
assert(rw.registerParticipant("test",{
    capture=function() return {sample=sample} end,
    validate=function(s) return s.sample~=nil end,
    busy=function() return busy end,
    restore=function(s)
        assert(rw.isRestoring())
        sample=s.sample
        s.sample=999
        if breakRestore then breakRestore=false; return false end
        return true
    end
}))
safety.onTabletopInit()
rw.onTabletopInit()
local function offer(first)
    request,view=nil,nil
    rw.openFromTracker()
    assert(view,messages[#messages])
    assert(rw.confirm(view,first and view.order[#view.order].id or view.current,0))
    return request.id
end
local function approve(id)
    rw.decide(id or offer(),true)
    assert(not rw.isRestoring())
    return messages[#messages] or ""
end
turn(one)
sample=7
num(one..".wounds",15)
turn(two)
approve(offer(true))
assert(get(one..".wounds")==2 and ct[one].active==1 and transitions==3 and starts==3)
assert(sample==3)
sample=9
busy=true
assert(approve():find("pending work") and sample==9)
busy=false
breakRestore=true
assert(approve():find("pre%-rewind") and sample==9)
num(one..".wounds",10)
fail=one..".wounds"
assert(approve():find("pre%-rewind") and get(one..".wounds")==10)
approve()
assert(get(one..".wounds")==2)
-- Player ownership, automatic approval and non-refundable checkpoint cost.
local sheet=create("charsheet.hero")
local pool=sheet.path..".spellset.id-1"
DB.setValue(pool..".castertype","string","points")
num(pool..".pointsused",0)
ActorManager.isPC=function(n) return n==ct[one] end
ActorManager.getCreatureNode=function(n) return n==ct[one] and sheet or n end
User={addEventHandler=function() end,getActiveIdentities=function() return {"hero"} end}
DB.getOwner=function() return "Ada" end
turn(two)
turn(one)
local function player()
    oob.pf1rw_open({identity="hero",user="Ada"})
    local menu=delivery
    assert(menu.type=="pf1rw_menu")
    local value=menu.id..":"..menu.current..":1"
    DB.setValue(sheet,"pf1rw_request","string",value)
    return menu,value
end
local menu,oldRequest=player()
assert(menu.approvals=="0" and get(pool..".pointsused")==2)
DB.setValue(sheet,"pf1rw_request","string",oldRequest)
assert(get(pool..".pointsused")==2)
player()
assert(get(pool..".pointsused")==4)
ActorManager.isPC=function() return false end
ActorManager.getCreatureNode=function(n) return n end
print("Restricted standalone host, previous initiative, replay, rollback and retry passed")

safety.onTabletopClose()
PF1MapGeometry=g
loadPackage("Trigger-Reaction-Manager")
loadPackage("Power-Words")
loadPackage("Auto-Damage")
local data=PF1AutoDamageData
local ready,choice=true,false
PF1AutoDamage.npcReady=function() return ready end
PF1AutoDamage.awaitingChoice=function() return choice end
safety.onTabletopInit()
local errors,observations={},{}
local env={live=function() return true end,user=function() return "Ada" end,prompt=noop,close=noop,
    count=TRRecords.count,spend=TRRecords.spend,reset=TRRecords.reset,aoo=TRRecords.aoo,
    error=function(e) errors[#errors+1]=e end}
local tr=PF1TR.new(env)
PF1TR.api=tr
local st=TRState.install(tr,env)
TRStateDB.install(tr,env)
MGState.onTabletopInit()
local pause
env.execute=function(r,e,job,begin,done)
    assert(begin())
    local h=assert(st.history(e.id,r.id))
    observations[#observations+1]=h
    if pause then pause(done,e) else done() end
end
for _,kind in ipairs({"health","effect","condition","mounted","position","reach"}) do
    tr.register({id=kind,event="state",phase="after",category=kind,owner=two,
        property=kind=="condition" and "Prone" or nil,enabled=true,auto=true})
end
tr.registerEvent("manual",{test=true})
local counter=tr.register({id="count",event="manual",phase="test",owner=two,enabled=true,costs={day=2,turn=2,round=2}})
local function spend()
    assert(tr.consume(assert(tr.reserve(counter,{source=one}))))
end
spend()
assert(g.setMount(two,"on",three))
num("combattracker.round",2)
turn(one)
spend()
assert(not tr.usage(counter))
num("pf1trdata.preference",1)
num(two..".aoo",2)
num(two..".aoomax",5)
num(one..".wounds",18)
num(one..".nonlethal",6)
num(one..".hptemp",0)
num(effect..".isactive",0)
DB.deleteNode(DB.findNode(effect))
local savedX=ct[one].token.px
assert(g.executeTeleport({anchor=one,tokens={one},position={x=8,y=2}}).status=="completed")
ct[one].token.setHeight(20)
assert(g.switchProfile(one,2))
ct[two].token.setPosition(ct[two].token.px+50,ct[two].token.py)
assert(g.mountedMovement(two).spent==5)
local stale=assert(g.reachable(one,10))
local count=#observations
local msg=approve()
assert(get(one..".wounds")==2,msg)
assert(get(one..".nonlethal")==0 and get(one..".hptemp")==4 and get(effect..".isactive")==1)
assert(#observations==count and #errors==0,table.concat(errors,"/"))
assert(tr.usage(counter) and get("pf1trdata.preference")==1 and get(two..".aoo")==0 and get(two..".aoomax")==2)
spend()
assert(not tr.usage(counter))
assert(g.getActor(one).px==savedX and g.getActor(one).z==10 and g.reach(one).config.active==1)
assert(not g.isCurrent(stale) and g.mountedMovement(two).spent==0 and g.shareMount(two,three))
num(one..".nonlethal",1)
local h=observations[#observations]
assert(h.before.hp==28 and h.before.temp==4 and h.before.nonlethal==0 and h.after.nonlethal==1)
assert(not st.history(h.id) and not PF1StatEffects.evaluateNumber("BEFORE.TARGET.HP",nil,h.id,"health"))
num(effect..".isactive",0)
assert(#observations==count+3)
assert(g.setMount(two,"off"))
approve()
assert(g.shareMount(two,three) and get(effect..".isactive")==1)
print("TR usage, HP, effects, condition, expired history, teleport, height, reach and mounted pair passed")
-- A sparse field restored to absence gets no onUpdate on deletion.
num(one..".nonlethal",7)
approve()
num(one..".nonlethal",3)
assert(observations[#observations].before.nonlethal==0,"stale sparse baseline")
assert(PF1StatEffects.evaluateNumber("TARGET.HP",{TARGET=one})==28)
local ticket=offer()
tr.register({id="child",event="state",phase="before",category="health",owner=one,enabled=true})
local old,child,continued
pause=function(done,e)
    pause=nil
    old=e.id
    child=assert(st.publish({phase="before",category="health",producer="test",key="child",
        target=one,before={hp=20},proposed={hp=10}},function() continued=true end))
    done()
end
num(one..".wounds",10)
assert(tr.context(old) and tr.context(child) and tr.parent(child).id==old)
local key=next(tr.context(child).prompts)
assert(approve(ticket):find("/trpending") and not continued and get(one..".wounds")==10)
assert(tr.answer(child,key,"Ada",{}) and continued and not next(tr.pending()))
approve()
assert(not tr.answer(child,key,"Ada",{child=true}) and not st.history(old))
assert(get(one..".wounds")==2)
tr.remove("child")
local resume
g.beforeMovement("test",function(_,fn) resume=fn; return "suspend" end)
local id,job=g.executeMovement(one,{{x=1,y=1},{x=2,y=1}},{delayMs=0})
assert(id and job.status=="suspended")
assert(approve():find("guided movement") and job.status=="suspended")
assert(g.cancelMovement(id,"GM stop"))
approve()
resume(true)
assert(g.getActor(one).x==1)
g.beforeMovement("test",nil)
print("Pending nested reactions, delayed approval, stale answers and guided movement cancellation passed")

choice=true
assert(approve():find("decisions"))
choice,ready=false,false
assert(approve():find("Full Attack"))
ready=true
local function roll(id,total)
    local _,lease=data.acquire(id,"test")
    data.publish(one,nil,{sType="skill",nTotal=total},"success",nil,id,id.."/roll")
    assert(data.getValue(id,one,"TOTAL")==total)
    return lease
end
local lease=roll("test-first",19)
assert(approve():find("linked actions"))
assert(data.release(lease))
approve()
assert(not data.getLast("test-first",one))
assert(data.release(roll("test-second",8)))
assert(safety.check())
local state=PF1RewindState
local a=state.capture(2,one)
a.actors[one].wall="pf1walldraw.walls.a"
local b=state.capture(2,one)
b.actors[one].wall=a.actors[one].wall
assert(state.canRestore(a,b))
b.actors[one].token.height=20
assert(not state.canRestore(a,b))
b.actors[two]=nil
assert(not state.canRestore(a,b))
assert(#errors==0,table.concat(errors,"/"))
print("Auto Damage context lifetime, decision checks, wall proxy and roster checks passed")

-- Host-visible decision windows and native movement approvals. Idle is
-- still a GM precondition for providers with no complete lifecycle query.
local visible
Interface.findWindow=function(name) if name==visible then return {} end end
MCMVersion={}
visible="mcm_config"
assert(approve():find("Minion control"))
visible="mcm_control"
assert(approve():find("/mcm stop"))
visible="mcm_select"
assert(approve():find("/mcm stop"))
visible="pf1mg_teleport"
assert(approve():find("teleport decisions"))
PF1SpellTargeting={}
visible="pf1at_cast_choices"
assert(approve():find("targeting"))
visible=nil
Token.getPlannedMovementDistance=function(t) return t==ct[one].token and 5 or 0 end
assert(approve():find("planned token"))
Token.getPlannedMovementDistance=nil
local previousWindow=Interface.findWindow
Interface.findWindow=function(name)
    if name=="manualrolls" then return {list={getWindowCount=function() return 1 end}} end
end
assert(approve():find("manual rolls"))
Interface.findWindow=previousWindow
EffectManager.isDelayedUpdate=function() return true end
assert(approve():find("effect changes"))
EffectManager.isDelayedUpdate=nil
assert(safety.check() and safety.needsReview())

-- No activation replay on direct CT selection. Once pools must remain
-- distinct across sources. Keep the live GM away decision through rewind.
local once=tr.register({id="once",event="manual",phase="test",owner=two,enabled=true,costs={once=1}})
assert(tr.consume(tr.reserve(once,{source=one})))
num(one..".active",0)
num(two..".active",1)
assert(tr.consume(tr.reserve(once,{source=three})))
tr.setAway("Ada",true)
num(one..".wounds",4)
local n=#observations
approve()
assert(not tr.usage(once,{source=one}) and tr.usage(once,{source=three}) and tr.isAway("Ada"))
assert(#observations==n and get(one..".wounds")==2)
num(one..".wounds",4)
assert(#observations==n+1 and observations[#observations].before.hp==28)
-- Inject an error after token and effect writes. Recovery must stay silent.
num(effect..".isactive",0)
ct[one].token.setPosition(savedX+50,ct[one].token.py)
n=#observations
fail=one..".wounds"
assert(approve():find("pre%-rewind"))
assert(#observations==n and get(effect..".isactive")==0 and g.getActor(one).px==savedX+50)
approve()
assert(#observations==n and g.getActor(one).px==savedX and get(effect..".isactive")==1)
ct[one].token.setPosition(savedX+50,ct[one].token.py)
assert(#observations>n and #errors==0,table.concat(errors,"/"))
print("Minion and targeting windows, native plans, per-source use, silent recovery and continued play passed")

-- Exercise non-State movement through TR's legacy queue and the real wall
-- wounds adapter. Native drawing and sight export remain tabletop tests.
TRSpace.sync()
tr.registerEvent("movement",{move=true})
tr.register({id="drag",event="movement",phase="move",owner=two,enabled=true,auto=true})
local legacy,execute=0,env.execute
env.execute=function(r,e,job,begin,done)
    if r.id~="drag" then return execute(r,e,job,begin,done) end
    assert(begin())
    legacy=legacy+1
    done()
end
approve()
assert(legacy==0)
ct[one].token.setPosition(savedX+50,ct[one].token.py)
assert(legacy==1)
approve()
assert(legacy==1 and get(two..".aoo")==0)
loadPackage("Wall-Draw")
PF1SpellTargeting.wallPlacementApiVersion=7
PF1SpellTargeting.registerWallPlacementProvider=function() return true end
PF1SpellTargeting.hasNativeCasting=function() return true end
PF1WallDraw.onTabletopInit()
-- Committed formation and individual batch (swap) use the same token path.
assert(g.setMount(two,"off"))
ct[three].token.setPosition(ct[three].token.px+150,ct[three].token.py)
turn(three)
local x1,x2=g.getActor(one).x,g.getActor(two).x
local y1,y2=g.getActor(one).y,g.getActor(two).y
assert(g.executeTeleport({anchor=one,tokens={one,two},position={x=10,y=10}}).status=="completed")
approve()
assert(g.getActor(one).x==x1 and g.getActor(two).x==x2)
local swap={anchor=one,tokens={one,two},destinations={[one]={x=x2,y=y2},[two]={x=x1,y=y1}}}
assert(g.executeTeleport(swap).status=="completed")
assert(g.getActor(one).x==x2 and g.getActor(two).x==x1)
approve()
assert(g.getActor(one).x==x1 and g.getActor(two).x==x2 and not g.shareMount(two,three))
print("Group teleport, creature swap and dismounted selection passed")

local wall="pf1walldraw.walls.test"
DB.setValue(wall..".proxy","string",one)
num(wall..".selected_column",1)
num(wall..".selected_level",1)
num(wall..".maxhp",30)
local panel=wall..".columns.c1.panels.p1.hp"
num(panel,28)
DB.setValue(one..".pf1wd_wall","string",wall)
turn(three)
num(one..".wounds",10)
assert(get(panel)==20)
approve()
assert(get(panel)==28 and get(one..".wounds")==2)
print("Legacy movement suppression and unchanged Wall Draw proxy damage passed")


ActorManager.isPC=function(n) return n==ct[one] end
ActorManager.getCreatureNode=function(n) return n==ct[one] and sheet or n end
turn(one)
local pending=player()
assert(pending.approvals=="1" and request.user=="Ada")
choice=true
approve(request.id)
assert(get(pool..".pointsused")==4)
choice=false
player()
approve(request.id)
assert(get(pool..".pointsused")==6)
print("Automatic standalone payment, stale player requests, GM safety review and deferred costs passed")

-- Reuse the full host fixture above. Optional native callback registry.
local native=os.getenv("FG_NATIVE")
if native then
    UtilityManager=setmetatable({},{__index=_G})
    setfenv(assert(loadfile(native.."/CoreRPG/scripts/manager_utility.lua")),UtilityManager)()
else
    UtilityManager={
        registerCallback=function(list,fn)
            for _,old in ipairs(list) do if old==fn then return end end
            table.insert(list,fn)
        end,
        unregisterCallback=function(list,fn)
            for i,old in ipairs(list) do if old==fn then table.remove(list,i); return end end
        end
    }
end
local log,broken={},nil
local function observe(stage,info)
    log[#log+1]={stage=stage,info=info,restoring=rw.isRestoring(),starts=starts,
        active=CombatManager.getActiveCT().path,hp=get(one..".wounds")}
end
local function faulty(stage,info)
    info.id=nil
    if stage==broken then error("listener failed") end
end
local lastID
local function expect(sequence)
    local stages={}
    local id=assert(log[1].info.id)
    assert(id~=lastID)
    for i,row in ipairs(log) do
        stages[i]=row.stage
        assert(row.info.id==id and not row.restoring)
    end
    assert(table.concat(stages," ")==sequence,table.concat(stages," "))
    lastID,log=id,{}
end
Session.IsHost=false
assert(not rw.subscribeLifecycle(observe))
Session.IsHost=true
assert(rw.lifecycleVersion==1 and rw.subscribeLifecycle(faulty))
assert(rw.subscribeLifecycle(observe) and rw.subscribeLifecycle(observe))
rw.openFromTracker()
assert(#log==1 and log[1].stage=="opened")
local closeMenu
do
    local control={setText=noop,setValue=noop}
    local window=setmetatable({confirm_button=control,status=control},{__index=_G})
    setfenv(assert(loadfile("extensions/PF1-Combat-Rewind/src/campaign/combat_rewind_menu.lua")),window)()
    window.loadMenu({id=view.id,fixedDestination=true,fixedLabel="test"})
    closeMenu=window.onClose
end
closeMenu()
closeMenu()
expect("opened cancelled")
local declined=offer()
rw.menuClosed(view.id) -- handoff to approval
rw.decide(declined,false)
rw.decide(declined,true)
expect("opened cancelled")
local closing=offer()
rw.decide(closing,false,true)
expect("opened cancelled")
choice=true
approve()
choice=false
expect("opened failed")
local before=get(one..".wounds")
num(one..".wounds",before+2)
broken="committing"
approve()
assert(get(one..".wounds")==before+2)
expect("opened committing failed")
broken=nil
fail=one..".wounds"
approve()
assert(get(one..".wounds")==before+2)
expect("opened committing failed")
broken="completed"
local liveStart=CombatManager.onTurnStartEvent
CombatManager.onTurnStartEvent=function() error("replay failed") end
approve()
CombatManager.onTurnStartEvent=liveStart
expect("opened committing failed")
for i=1,2 do
    num(one..".wounds",before+2)
    local prev=starts
    local ticket=offer()
    approve(ticket)
    rw.decide(ticket,true)
    local finish=log[3]
    assert(log[2].hp==before+2 and finish.hp==before and finish.starts==prev+1)
    assert(finish.active==one and finish.info.active==one and finish.info.round==2)
    assert(finish.info.turnStart and finish.info.checkpoint==view.current)
    expect("opened committing completed")
end
turn(two)
assert(#log==0)
rw.openFromTracker()
local prior=view.order[2]
assert(prior.point.active==one and rw.confirm(view,prior.id,0))
approve(request.id)
assert(log[2].active==two and log[3].active==one and log[3].info.checkpoint==prior.id)
expect("opened committing completed")
rw.unsubscribeLifecycle(observe)
rw.unsubscribeLifecycle(faulty)
approve()
assert(#log==0)
print("Host lifecycle, close/decline, rejection, recovery, replay, repeated completion and listener isolation passed")
