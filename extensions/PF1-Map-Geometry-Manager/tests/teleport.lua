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
assert(A.version==1 and A.teleportVersion==2)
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
    t.height,t.facing=n*10,n*45
    t.getHeight=function() return t.height end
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
for _,case in ipairs({
    {0,0,-2},{45,1,-1},{90,2,0},{135,1,1},{180,0,2},
    {225,-1,1},{270,-2,0},{315,-1,-1},{-45,-1,-1},{450,2,0}
}) do
    local req=polar(10,case[1])
    req.tokens={"a","b"}
    local result=assert(A.calculateTeleport(req))
    assert(result.dx==case[2] and result.dy==case[3],case[1])
    assert(result.tokens[2].requested.x==2+case[2] and result.tokens[2].requested.y==2+case[3])
end
local function reject(req)
    for _,fn in ipairs({A.calculateTeleport,A.validateTeleport,A.executeTeleport,A.requestTeleport}) do
        local value,why=fn(req)
        assert(value==nil and type(why)=="string")
    end
end
local xy={x=2,y=4}
for _,bad in ipairs({{}, {a=xy,c=xy}, {a=xy,b=xy,c=xy}, {a=xy,b=xy,[a.instance]=xy},
    {a=xy,b={x=4}}, {a=xy,b={x=0/0,y=1}}, {a=xy,b={x=1,y=math.huge}}, false}) do
    reject({anchor=a,tokens={a,b},destinations=bad})
end
for _,mixed in ipairs({{position=xy},{direction=45},{distance=10},{direction=0,distance=5}}) do
    mixed.anchor,mixed.tokens,mixed.destinations="a",{"a"},{a=xy}
    reject(mixed)
end
reject({anchor=a,tokens={a},position=xy,direction=0,distance=10})
reject({anchor=a,tokens={a},direction=0})
reject({anchor=a,tokens={a},distance=10})
local single=assert(A.calculateTeleport({anchor=b,tokens={a},destinations={[a.instance]={x=2.5,y=5.49}}}))
assert(single.tokens[1].requested.x==3 and single.tokens[1].requested.y==5)
assert(not single.destination and not single.dx and not single.dy)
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
-- Send references as keys, round-trip normalized IDs through the client inbox.
local independent={anchor="a",tokens={"c","a"},destinations={[c]={x=15,y=15},[a.instance]={x=1,y=12}}}
assert(A.calculateTeleport(independent).tokens[1].requested.size==3)
assert(client.request(independent,done))
reply()
assert(last.status=="failed" and #last.tokens==0 and a.y==10 and c.x==9)
sheet2.owner="Alice"
assert(client.request(independent,done))
reply()
assert(last.status=="completed" and last.tokens[1].actual.x==15 and last.tokens[2].actual.y==12)
assert(not last.tokens[1].conflicts and not last.tokens[1].name and not last.map)
independent.destinations={a={x=1,y=10},c={x=15,y=15}}
assert(client.request(independent,done))
reply()
assert(last.status=="completed" and a.y==10 and answers==old+6)
sheet2.owner="Bob"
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
assert(A.requestTeleport(polar(10,90),done))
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
MGDebug.run("teleport","check 1 dir 5 180")
assert(commandLines[3]:match("valid") and commandLines[4]:match("to %(2,11%)"))
MGDebug.run("teleport","go 1 xy 2 11")
assert(R.actors.a.y==11 and R.actors.guard.y==19 and departure==1 and events==15)
MGDebug.run("teleport","go 2 each 6 19 2 11 0")
assert(R.actors.a.x==6 and R.actors.a.y==19 and R.actors.guard.x==2 and R.actors.guard.y==11)
MGDebug.run("teleport","go 1 each 6 12")
assert(R.actors.a.y==19 and events==15)
MGNative.controls()[m.id]=nil
print("Active AoO, path freshness, registration migration and /mgteleport passed")

-- The anchor can stay behind. Each endpoint uses the moving body's own size.
local first,second,third=add("first",5,3,1),add("second",10,3,2),add("third",15,3,3)
local function point(t) return {x=t.x,y=t.y} end
local function checkBody(t,x,y)
    assert(t.x==x and t.y==y and #t.cells==t.size*t.size)
    assert(t.z==10*t.size and t.instance.facing==45*t.size)
    for _,p in ipairs(t.cells) do assert(m.occupied[G.key(p.x,p.y)][t.id]==t) end
end
local swap={anchor="a",tokens={second,first},destinations={[first]=point(second),[second]=point(first)}}
local landing=assert(A.validateTeleport(swap))
assert(landing.valid and #landing.tokens[1].footprint==4 and #landing.tokens[2].footprint==1)
local start=#calls
assert(A.executeTeleport(swap).status=="completed" and #calls==start+2)
checkBody(first,10,3)
checkBody(second,5,3)
assert(not m.occupied["11,4"] and R.actors.a.y==19)
local cycle={anchor=second,tokens={third,first,second},destinations={
    first=point(second),second=point(third),third=point(first)}}
assert(A.requestTeleport(cycle,done))
assert(last.status=="completed" and last.tokens[1].actual.size==3)
checkBody(first,5,3)
checkBody(second,15,3)
checkBody(third,10,3)
local individual={anchor=first,tokens={first,second,third},destinations={
    first={x=1,y=15},second={x=14,y=1},third={x=19,y=7}}}
third.instance.fail=true
assert(A.executeTeleport(individual).status=="failed")
checkBody(first,5,3)
checkBody(second,15,3)
checkBody(third,10,3)
third.instance.fail=nil
assert(A.executeTeleport(individual).status=="completed")
checkBody(first,1,15)
checkBody(second,14,1)
checkBody(third,19,7)
individual.destinations={first=point(guard),second={x=3,y=1},third={x=22,y=19}}
local blocked=assert(A.validateTeleport(individual))
assert(blocked.tokens[1].conflicts[1]=="occupied" and blocked.tokens[2].conflicts[1]=="wall")
assert(blocked.tokens[3].conflicts[1]=="outside map" and not blocked.canForce)
individual.destinations={first={x=9,y=1},second={x=9,y=8},third={x=10,y=9}}
local conflict=assert(A.validateTeleport(individual))
assert(not conflict.valid and conflict.canPlace and conflict.tokens[1].valid)
-- d still occupies (9,9), while both requested footprints share (10,9).
assert(conflict.tokens[2].conflicts[1]=="occupied" and conflict.tokens[2].conflicts[2]=="group overlap")
assert(conflict.tokens[3].conflicts[1]=="group overlap")
start=#calls
assert(A.requestTeleport(individual,done))
window.choose("cancel")
assert(last.status=="cancelled" and #calls==start)
assert(A.requestTeleport(individual,done))
-- Changes to caller data must not alter the operation under review.
individual.destinations.first.x=17
window.choose("nearest")
assert(last.status=="completed" and (last.tokens[2].usedAlternative or last.tokens[3].usedAlternative))
checkBody(first,9,1)
for _,cell in ipairs(third.cells) do assert(not G.covers(second,cell.x,cell.y)) end
assert(events==15 and departure==1)
local solo={anchor=first,tokens={first},destinations={[first]={x=8,y=2}}}
assert(A.executeTeleport(solo).status=="completed")
checkBody(first,8,2)
print("Individual swaps, three-way cycle, mixed sizes, rollback, alternatives and cancellation passed")
