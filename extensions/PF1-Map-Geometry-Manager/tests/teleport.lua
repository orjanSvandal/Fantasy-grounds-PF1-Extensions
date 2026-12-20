-- From the repository root, run lua5.1 extensions/PF1-Map-Geometry-Manager/tests/teleport.lua
local dir="extensions/PF1-Map-Geometry-Manager/src/"
local function loadScript(file)
    local env=setmetatable({},{__index=_G})
    setfenv(assert(loadfile(dir..file)),env)()
    return env
end
for name,file in assert(io.open(dir.."extension.xml")):read("*a"):gmatch('<script name="(.-)" file="(.-)"') do
    _G[name]=loadScript(file)
end
Session={IsHost=true}
local G,R,A=MGGrid,MGRegistry,PF1MapGeometry
local image={path="image.test.image"}
local m=R.register({id=image.path,grid=50,ox=7,oy=11,bounds={left=0,right=24,top=0,bottom=24}})
local calls,events,callbacks,ct={},0,{},{}
DB={getPath=function(n) return n.path end,findNode=function(id) return ct[id] end,
    addHandler=function() end,getValue=function(n,k,d) return n[k] or d end}
GameManager={addEventFunction=function() end}
ImageManager={getActiveImages=function() return {} end}
TokenManager={}
Token={addEventHandler=function(key,fn) callbacks[key]=fn end}
OptionsManager={registerCallback=function() end}
Comm={registerSlashHandler=function() end}
CombatManager={getTrackerPath=function() return "combattracker.list" end,
    getCTFromToken=function(t) return ct[t.id] end,getTokenFromCT=function(c) return c.token end,
    addAllCombatantFieldChangeHandler=function() end}
ActorManager={resolveActor=function(c) return c end,getRecordType=function() return "npc" end,
    getOwner=function(c) return c.owner end}
GameSystem={getDistanceUnitsPerGrid=function() return 5 end}
MGNative.onTabletopInit()
local function add(id,x,y,n)
    local t={id=id,getId=function() return id end,getContainerNode=function() return image end,
        px=m.ox+(x+n/2)*m.grid,py=m.oy+(y+n/2)*m.grid}
    t.getPosition=function() return t.px,t.py end
    t.setPosition=function(u,v)
        calls[#calls+1]=id
        if t.fail then error("write refused") end
        t.px,t.py=u,v
        callbacks.onMove(t)
        if t.after then t.after() end
    end
    ct[id]={path=id,name=id,token=t,space=n*5,friendfoe="friend"}
    callbacks.onAdd(t)
    return R.actors[id]
end
local a,b=add("a",1,1,1),add("b",2,2,2)
local q={anchor="a",tokens={"a","b"},position={x=5.5,y=6}}
local r=assert(A.calculateTeleport(q))
assert(r.dx==5 and r.dy==5 and r.tokens[2].requested.x==7 and #r.tokens[2].footprint==4)
local function polar(d,angle) return {anchor="a",tokens={"a"},distance=d,direction=angle} end
assert(A.calculateTeleport(polar(15,90)).dy==3)
assert(A.calculateTeleport(polar(10,-45)).dy==-1)
assert(A.calculateTeleport(polar(10,-45)).dx==1)
assert(not A.calculateTeleport({tokens={"a","a"},anchor="a",position=q.position}))
assert(#calls==0)
local function observe() events=events+1 end
R.listeners.test=observe
MGTravel.subscribe("test",observe,true)
MGTravel.subscribe("test",function(stage) if stage=="before" or stage=="committed" then observe() end end)
local function move(x,y,kind)
    local body=R.actors.a
    local id,s=A.executeMovement("a",{G.point(body.x,body.y),G.point(x,y)},{type=kind,delayMs=0,before=observe})
    assert(id,s)
    assert(s.status=="completed",s.reason)
    return s
end
assert(move(8,1,"teleport").cost==0 and events==0 and #calls==1)
callbacks.onMove(a.instance)
assert(events==0 and R.actors.a.x==8)
assert(move(7,1,"normal").cost==5 and events==5)
move(1,1,"teleport")
assert(events==5)
print("Teleport projection, direct movement and ordinary transitions passed")
local wall={ax=4,ay=0,bx=4,by=24,move=true}
R.geometry(m,{wall})
local epoch=m.epoch
local beforeBuilds=G.measurements().reachBuilds
b.instance.after=function()
    assert(R.actors.a.x==1 and G.measurements().reachBuilds==beforeBuilds)
end
local executed=assert(A.executeTeleport(q))
b.instance.after=nil
assert(executed.status=="completed" and executed.tokens[2].distance==0 and executed.tokens[2].displacement==35)
assert(m.epoch>epoch and #R.actors.b.cells==4 and m.occupied["8,8"].b and not m.occupied["2,2"])
assert(m.reverse["6,5"].a and not m.reverse["1,0"] and events==5)
q.position={x=7,y=7}
assert(A.validateTeleport(q).valid) -- lands in departing b footprint
local c=add("c",9,9,3)
local invalid=assert(A.validateTeleport(q))
assert(not invalid.valid and invalid.tokens[1].valid and invalid.tokens[2].conflicts[1]=="occupied")
assert(invalid.canPlace and invalid.tokens[2].alternativeDistance==5)
assert(not G.covers(invalid.tokens[2].alternative,7,7))
assert(A.executeTeleport(q).status=="invalid" and R.actors.a.x==6)
q.radius=0
assert(A.validateTeleport(q).search=="none")
q.radius=nil
q.position={x=2,y=1}
assert(A.validateTeleport(q).tokens[2].conflicts[1]=="wall")
q.position={x=21,y=20}
local outside=A.validateTeleport(q)
assert(outside.valid)
q.position.x=22
assert(not A.validateTeleport(q).canForce)
local shared=add("d",9,9,1)
local stack={anchor="c",tokens={"c","d"},position={x=12,y=13}}
local solve=A.validateTeleport(stack)
assert(solve.canPlace and not solve.valid and solve.tokens[1].found and solve.tokens[2].found)
assert(not G.covers(solve.tokens[1].alternative,solve.tokens[2].alternative.x,solve.tokens[2].alternative.y))
stack.tokens={"d","c"}
local reverse=A.validateTeleport(stack)
assert(reverse.tokens[1].alternative.x==solve.tokens[2].alternative.x)
q.position={x=14,y=2}
b.instance.fail=true
local failed=assert(A.executeTeleport(q))
assert(failed.status=="failed" and failed.tokens[1].actual.x==6 and not MGNative.relocatingActor("b"))
b.instance.fail=false
assert(events==5)
print("Group validation, reservations, wall crossing, occupancy, rollback and final reach passed")

-- Load the actual window script with mock controls and exercise close callbacks.
local window,opened=nil,0
local function open(name,path)
    assert(name=="pf1mg_teleport" and Session.IsHost and path=="")
    opened=opened+1
    local w=loadScript("campaign/teleport.lua")
    w.self=w
    for k in assert(io.open(dir.."campaign/teleport.xml")):read("*a"):gmatch('name="(%w+)"') do
        local v={}
        w[k]=v
        v.setValue=function(s) v.text=s end
        v.setEnabled=function(s) v.enabled=s end
    end
    w.close=function() w.closed=true; w.onClose() end
    window=w
    w.onInit()
    return w
end
Interface={openWindow=open}
local answers,last=0
local function done(r) answers,last=answers+1,r end
local id=assert(A.requestTeleport(q,done))
assert(answers==1 and last.status=="completed" and last.operationID==id and opened==0)
q.position={x=9,y=9}
local count=#calls
assert(A.requestTeleport(q,done))
assert(answers==1 and window.nearest.enabled and window.force.enabled and #calls==count)
assert(window.name1.text:match("occupied"))
window.choose("cancel")
window.choose("force")
assert(answers==2 and last.status=="cancelled" and #calls==count)
assert(A.requestTeleport(q,done))
window.close()
assert(answers==3 and last.status=="cancelled" and #calls==count)
assert(A.requestTeleport(q,done))
local proposed=A.validateTeleport(q).tokens[1].alternative
R.geometry(m,{wall,{ax=proposed.x+.5,bx=proposed.x+.5,ay=proposed.y,by=proposed.y+1,move=true}})
window.choose("nearest")
assert(answers==3 and #calls==count and window.notice.text:match("Map changed"))
window.choose("nearest")
assert(answers==4 and last.status=="completed" and last.tokens[1].usedAlternative and not last.override)
assert(last.tokens[1].actual.x~=proposed.x or last.tokens[1].actual.y~=proposed.y)
q.radius=0
assert(A.requestTeleport(q,done))
assert(not window.nearest.enabled)
window.choose("nearest")
assert(answers==4)
window.choose("force")
assert(answers==5 and last.override and last.status=="completed" and last.tokens[1].actual.x==9)
assert(events==5)
q.position={x=-1,y=0}
assert(A.requestTeleport(q,done))
assert(not window.force.enabled)
window.choose("force")
assert(answers==5)
window.close()
q.position={x=14,y=3}
assert(A.requestTeleport(q,done))
assert(last.status=="completed")
-- A failed rollback must report real positions and clear both guards.
a=R.actors.a
a.instance.after=function() a.instance.fail=true end
b.instance.fail=true
q.position={x=16,y=5}
assert(A.requestTeleport(q,done))
assert(last.status=="partial" and last.tokens[1].actual.x==16 and last.tokens[2].actual.x==last.tokens[2].original.x)
assert(not MGNative.relocatingActor("a") and not MGNative.relocatingActor("b") and events==5)
a.instance.after,a.instance.fail,b.instance.fail=nil,nil,nil
move(15,5,"normal")
assert(events==10)
q.position={x=9,y=9}
assert(A.requestTeleport(q,done))
local old=answers
callbacks.onDelete(b.instance)
assert(answers==old+1 and last.status=="failed" and window.closed)
window.choose("force")
assert(answers==old+1)
R.geometry(m,{},"export unavailable")
assert(A.requestTeleport(polar(10,90),done))
assert(last.status=="failed" and last.reason:match("unavailable"))
R.geometry(m,{wall})
print("GM window, stale placement review, forced placement, deletion and exactly-once cleanup passed")

-- Two independent request environments sharing a simulated FG database.
local host=MGTeleportRequest
local client=loadScript("scripts/teleport_request.lua")
local inbox,onReply,outbox
local sheet={path="charsheet.id-1",owner="Alice"}
local sheet2={path="charsheet.id-2",owner="Bob"}
a=R.actors.a
a.record=sheet
c.record=sheet2
DB.getOwner=function(record) return record.owner end
DB.isOwner=function(record) return record.owner=="Alice" end
DB.addHandler=function(path,kind,fn) assert(kind=="onUpdate"); inbox=fn end
DB.getParent=function(n) return n.parent end
DB.setValue=function(node,key,kind,value)
    node[key]=value
    if value~="" then
        Session.IsHost=true
        inbox({parent=node})
        Session.IsHost=false
    end
end
ActorManager.getCreatureNode=function(node) return R.actors[node.path].record end
local messages={}
Utility={encodeJSON=function(v)
    local key=tostring(#messages+1)
    messages[#messages+1]=v
    return key
end,decodeJSON=function(key) return messages[tonumber(key)] end}
OOBManager={registerOOBMsgHandler=function(key,fn) onReply=fn end}
Comm.deliverOOBMessage=function(msg,user)
    assert(Session.IsHost and user=="Alice")
    outbox=msg
end
host.install()
Session.IsHost=false
client.install()
local function reply()
    Session.IsHost=false
    assert(outbox)
    onReply(outbox)
    onReply(outbox)
    outbox=nil
end
local imageCtrl={getDatabaseNode=function() return image end,getGridSize=function() return 50 end,
    getGridOffset=function() return 7,11 end,getGridType=function() return "square" end}
Image={getGridSize=function() return 50,50 end,getDistanceBaseUnits=function() return 5 end,
    getDistanceSuffix=function() return "ft" end,getSize=function() return 1207,1211 end}
Interface.getDistanceDiagMult=function() return 1.5 end
ImageManager.getActiveImages=function() return {imageCtrl} end
a.instance.isVisible=function() return true,true end
c.instance.isVisible=function() return true,true end
old=answers
assert(not A.validateTeleport(q) and not A.executeTeleport(q))
local request={anchor="a",tokens={"a","c"},position={x=9,y=9}}
assert(A.calculateTeleport(request).tokens[2].requested)
assert(client.request(request,done))
reply()
assert(answers==old+1 and last.status=="failed" and #last.tokens==0)
request.tokens={"a"}
assert(client.request(request,done))
assert(not outbox and not window.closed and not client.request(request,done))
Session.IsHost=true
window.choose("nearest")
reply()
assert(answers==old+2 and last.status=="completed" and last.tokens[1].usedAlternative)
assert(not last.reason and not last.map and not last.tokens[1].name and not last.tokens[1].conflicts)
request.position={x=1,y=10}
assert(client.request(request,done))
reply()
assert(last.status=="completed" and answers==old+3 and last.tokens[1].actual.x==1)
assert(events==10)
print("Simulated owner projection, authorization, private results and duplicate replies passed")

Session.IsHost=true
local guard=add("guard",1,11,1)
guard.faction="foe"
assert(A.registerReaction("guard","leave",true,{index=true}))
assert(A.threats(m.id,{G.point(1,10)},true).guard.leave)
local departure=0
assert(A.beforeMovement("aoo",function(e)
    if e.movementExposure.guard then departure=departure+1 end
end))
local tree=assert(A.reachable("a",10))
assert(A.requestTeleport(polar(10,0),done))
assert(last.status=="completed" and not A.isCurrent(tree) and events==10 and departure==0)
move(1,10,"teleport")
assert(events==10 and departure==0)
local path=assert(A.path("a",G.point(2,10),5))
assert(path.movementExposure.guard.leave)
move(2,10,"normal")
assert(departure==1 and events==15)
local guardMove={tokens={"guard"},anchor="guard",position={x=6,y=18}}
assert(A.executeTeleport(guardMove).status=="completed")
assert(not A.threats(m.id,{G.point(1,10)},true).guard)
assert(A.threats(m.id,{G.point(6,17)},true).guard.leave)
local commandLines={}
Comm.addChatMessage=function(v) commandLines[#commandLines+1]=v.text end
MGNative.controls()[m.id]={getSelectedTokens=function() return {guard.instance,R.actors.a.instance} end}
MGDebug.run("teleport","list")
assert(commandLines[1]:match("1 | a"))
MGDebug.run("teleport","check 1 dir 5 90")
assert(commandLines[3]:match("valid"))
MGDebug.run("teleport","go 1 xy 2 11")
assert(R.actors.a.y==11 and R.actors.guard.y==19 and departure==1 and events==15)
MGNative.controls()[m.id]=nil
print("Active AoO, path freshness, registration migration and /mgteleport passed")
