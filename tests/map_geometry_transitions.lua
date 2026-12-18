-- Exercise parsed FG barriers through the public API and pace real registry events.
local dir="extensions/PF1-Map-Geometry-Manager/src/"
local manifest=assert(io.open(dir.."extension.xml")):read("*a")
for name,file in manifest:gmatch('<script name="(.-)" file="(.-)"') do
    local env=setmetatable({}, {__index=_G})
    _G[name]=env
    setfenv(assert(loadfile(dir..file)),env)()
end
Session={IsHost=true}
local G,R,A=MGGrid,MGRegistry,PF1MapGeometry
local p=G.point
local id="transitions"
local m=R.register({id=id,bounds={left=0,top=0,right=14,bottom=12}})
local function put(name,x,y,n)
    return R.put({map=id,id=name,token=name,x=x,y=y,size=n or 1,base=20,
        faction=name=="actor" and "friend" or "foe"},0,nil,true)
end
local function barrier(flags,x,attrs)
    x=x or 4
    local xml='<root version="4.6"><image type="image"><occluders><occluder '..(attrs or "")..'>'
        ..flags..'<points>'..x..',0,'..x..',-12</points></occluder></occluders></image></root>'
    local data=assert(MGWalls.parse(xml))
    R.geometry(m,data.segments)
end
local a=put("actor",2,4,2)
local t=put("target",5,4)
local function check(flags,pass,sight,attrs)
    barrier(flags,4,attrs)
    assert(A.cover(id,a.id,t.id).kind==(pass and "none" or "total"),flags)
    assert(A.measure(id,a.id,t.id,"effect")==pass,flags)
    assert(A.measure(id,a.id,t.id,"sight")==sight,flags)
    assert((not not A.threats(id,t.cells,false).actor)==pass,flags)
    assert(A.validatePath(a.id,{p(2,4,2),p(3,4,2)}).valid==pass,flags)
end
check("<wall/><open/>",false,false)
check("<door/><open/>",true,true)
check("<door/><open>0</open>",false,false)
check("<toggleable/><closed/><single_sided/>",false,false)
check("<toggleable/><closed/><open/>",true,true)
check("",false,false,'type="toggleable_wall" open="false"')
check("<toggleable/><closed/><allow_vision/>",false,true)
check("<window/><state>open</state>",true,true)
check("<illusionary_wall/>",true,false)
check("<allow_move/>",true,false)
check("<pit/>",true,true)
check("<pit/><active/>",true,true)
check("<pit/><trapped/>",false,true)
check("<toggleable/><terrain/><allow_move/>",true,false)
check("<pit/><triggered/>",false,true)
check("<pit/><triggered>0</triggered>",true,true)
-- A large creature's outer corners can protrude beyond a slightly inset door.
barrier("<door/>",3.95)
assert(A.cover(id,a.id,t.id).kind=="total")
assert(not A.threats(id,t.cells,false).actor)
local options={speed=50,meleeMin=5,meleeMax=5,increment=40,increments=5,targets={t.id}}
assert(A.evaluate(a.id,options))
local away=assert(A.path(a.id,p(1,4,2),5))
assert(A.validatePath(a.id,away.path).valid)
assert(not A.validatePath(a.id,{p(2,4,2),p(3,4,2)}).valid)
barrier("<wall/>",3)
local report,why=A.evaluate(a.id,options)
assert(not report and why:find("invalid start"))
R.geometry(m,{})
put("target",3,4)
assert(not A.evaluate(a.id,options))
R.remove("target")
print("Passed FG barrier states, corner occlusion and large creature wall starts")

local function reset() a=put("actor",2,4) end
reset()
local route={p(2,4),p(3,4),p(4,5),p(5,6)}
local events,done,queue,phases={},{},{},{}
MGNative.commitStep=function(old,q) a=put(old.id,q.x,q.y); return true end
A.subscribe("moves",function(e) if e.movementID then events[#events+1]=e end end)
A.subscribeMovement("stages",function(stage) phases[#phases+1]=stage end)
local function finish(s) done[#done+1]=s.status end
MGNative.Timer={start=function(seconds,fn) queue[#queue+1]={seconds,fn} end}
local reply
local function wait(e,go) if e.index==2 then reply=go; return "suspend" end end
A.beforeMovement("react",wait)
local mid,s=A.executeMovement(a.id,route,{budget=20},finish)
assert(mid and s.waitingFor=="timer" and #queue==1 and queue[1][1]==.1 and #events==1)
assert(a.x==3 and a.y==4 and s.cost==5 and s.remaining==15)
queue[1][2]()
assert(s.waitingFor=="reaction" and #events==1 and #queue==1 and not A.advanceMovement(mid))
queue[1][2]()
assert(reply(true) and not reply(true) and #events==2 and a.x==4 and a.y==5 and #queue==2)
queue[1][2]()
assert(s.waitingFor=="timer" and #events==2)
queue[2][2]()
queue[2][2]()
assert(s.status=="completed" and #done==1 and #events==3 and s.cost==20 and s.remaining==0)
assert(table.concat(phases,",")=="planned,before,committed,before,suspended,committed,before,committed,completed")
for i,e in ipairs(events) do
    assert(e.transitionID==mid.."/"..i and e.position.x==route[i+1].x and e.position.y==route[i+1].y)
end
A.beforeMovement("react",nil)
reset()
mid,s=A.executeMovement(a.id,route,{delayMs=250},finish)
assert(queue[3][1]==.25 and A.cancelMovement(mid))
queue[3][2]()
assert(s.status=="cancelled" and #events==4 and #done==2)
reset()
mid,s=A.executeMovement(a.id,route,{},finish)
barrier("<door/>",4)
queue[4][2]()
assert(s.status=="interrupted" and #events==5 and #done==3 and a.x==3)
R.geometry(m,{})
reset()
assert(not A.executeMovement(a.id,route,{delayMs=-1}))
assert(not A.executeMovement(a.id,route,{delayMs=1.2}))
mid,s=A.executeMovement(a.id,route,{delayMs=0},finish)
assert(s.status=="completed" and #events==8 and s.cost==20 and #queue==4)
reset()
MGNative.Timer=false
MGMoveClock.OOBManager=false
mid,s=A.executeMovement(a.id,route,{before=wait},finish)
assert(s.waitingFor=="manual" and A.advanceMovement(mid) and s.waitingFor=="reaction")
assert(not A.advanceMovement(mid) and reply(false) and a.x==3 and s.status=="interrupted")
-- Simulate asynchronous and synchronous host-local dispatch without a native timer.
local now,inbox,handler=0,{},nil
G.os={clock=function() return now end}
MGMoveClock.OOBManager={registerOOBMsgHandler=function(_,fn) handler=fn end}
MGMoveClock.Comm={deliverOOBMessage=function(msg,who) assert(who==""); inbox[#inbox+1]=msg end}
reset()
mid,s=A.executeMovement(a.id,route,{})
assert(s.timing=="host pulse" and #inbox==1 and a.x==3)
now=.05
handler(inbox[1])
handler(inbox[1])
assert(#inbox==2 and a.x==3)
now=.101
handler(inbox[2])
assert(#inbox==3 and a.x==4)
assert(A.cancelMovement(mid))
now=.25
handler(inbox[3])
assert(a.x==4)
reset()
MGMoveClock.Comm.deliverOOBMessage=handler
mid,s=A.executeMovement(a.id,route,{})
assert(s.waitingFor=="manual" and a.x==3)
assert(A.advanceMovement(mid) and A.advanceMovement(mid) and s.status=="completed")
MGMoveClock.onClose()
print("Passed animated exact paths, reactions, stale timers, cancellation and host clock fallback")
