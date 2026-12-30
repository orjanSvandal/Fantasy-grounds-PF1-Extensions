-- Ranged overlays use the same directional cover calculation as /mgcover.
local dir="extensions/PF1-Map-Geometry-Manager/src/"
local manifest=assert(io.open(dir.."extension.xml")):read("*a")
local function loadScript(file,env)
    env=setmetatable(env or {},{__index=_G})
    setfenv(assert(loadfile(dir..file)),env)()
    return env
end
for name,file in manifest:gmatch('<script name="(.-)" file="(.-)"') do _G[name]=loadScript(file) end
local G,R,Q=MGGrid,MGRegistry,MGRanged
local m=R.register({id="archery",grid=50,ox=0,oy=0,bounds={left=0,top=0,right=12,bottom=10}})
local char={path="charsheet.id-00008"}
local weapon={type=1,rangeincrement=5,properties=""}
local ct={path="archer",friendfoe="friend"}
local wepId="id-00004"
local owner=true
local unknown={path="unknown"}
DB={
    getValue=function(n,k,d) if k=="shortcut" then return "item",n.item end; return n[k] or d end,
    getChild=function(n,k)
        if n==weapon and k=="..." then return char end
        if n==char and k=="weaponlist."..wepId then return weapon end
    end,
    findNode=function(path) if path=="axe" then return {subtype="Martial Melee"} end end,
    getPath=function(n) return type(n)=="string" and n or n.path end,getName=function() return wepId end,
    getOwner=function(n) if n==char then return "Alice" end end,
    isOwner=function(n) return owner and n==char end
}
assert(Q.limit(weapon)==50)
weapon.rangeincrement=110
assert(Q.limit(weapon)==110)
weapon.mg_range_steps=20
assert(Q.limit(weapon)==110)
weapon.rangeincrement,weapon.mg_range_steps=5,0
weapon.item="axe"
assert(Q.limit(weapon)==25)
weapon.item=nil
weapon.properties="Light, Thrown"
assert(Q.limit(weapon)==25)
weapon.mg_range_steps=3
assert(Q.limit(weapon)==15)
weapon.type=0
assert(not Q.limit(weapon))
weapon.type=2
assert(not Q.limit(weapon))
weapon.type,weapon.properties,weapon.mg_range_steps=1,"",0
weapon.rangeincrement=0
assert(not Q.limit(weapon))
weapon.rangeincrement=5
local function put(id,x,y,n)
    return R.put({id=id,map=m.id,token=m.id.."#"..n,x=x,y=y,px=x*50+25,py=y*50+25,
        size=1,base=5,pc=id=="archer",record=id=="archer" and char or unknown,faction=id=="archer" and "friend" or "foe"},0,nil,true)
end
local a=put("archer",1,1,1)
local b=put("target",4,1,2)
Session={IsHost=true}
weapon.mg_nearest=1
char["speed.final"]=30
G.reset()
local shots=Q.nearest(a,b,weapon)
assert(#shots==1 and shots[1].x==1 and not G.measurements().searches)
weapon.mg_target_distance="10"
shots=Q.nearest(a,b,weapon)
assert(#shots==3 and G.measurements().searches==1 and G.measurements().states<20)
for _,p in ipairs(shots) do assert(p.x==2 and G.distance(m,p,b)<=10) end
weapon.mg_target_distance=""
put("screen",2,1,3)
shots=Q.nearest(a,b,weapon)
assert(shots and (shots[1].x~=1 or shots[1].y~=1))
R.geometry(m,{{ax=3,ay=0,bx=3,by=10}})
assert(not Q.nearest(a,b,weapon))
R.geometry(m,{})
print("Passed stationary, tied minimum, optional distance, screen and full wall")
-- Simulate two separate OOB endpoints. Never give the client the live map.
local wire,requests,replies,widgets={},{},{},{}
local function encode(v) wire[#wire+1]=v; return tostring(#wire) end
local function decode(v) return wire[tonumber(v)] end
local function token(id,x,y,seen)
    local t={seen=seen}
    t.isVisible=function() return t.seen,t.setting end
    t.getContainerNode=function() return m.id end
    t.getId=function() return id end
    t.getPosition=function() return x*50+25,y*50+25 end
    t.addBitmapWidget=function()
        local w={}
        w.setSize=function() end
        w.setBitmap=function() end
        w.setVisible=function() end
        w.setColor=function(color) w.color=color end
        w.setPosition=function(_,u,v) w.x,w.y=u,v end
        w.destroy=function() w.dead=true end
        widgets[#widgets+1]=w
        return w
    end
    return t
end
local source,target,screen=token(1,1,1,true),token(2,4,1,true),token(3,2,1,false)
source.getTargets=function() return {2} end
a.instance,b.instance,m.actors.screen.instance=source,target,screen
local image={getDatabaseNode=function() return m.id end,getTokens=function() return {source,target,screen} end}
ActorManager={resolveActor=function(t) return t end,
    getRecordType=function(t) return t==ct and "charsheet" or "npc" end,
    getCreatureNode=function() return char end,getCTNode=function(n) if n==char then return ct end end,
    isVisible=function(id) return id~="screen" or screen.public end}
CombatManager={getTokenFromCT=function() return source end,getCTFromToken=function(t) return t==source and ct or t end}
ImageManager={getActiveImages=function() return {image} end}
Session={IsHost=true}
MGNative.ready=true
MGNative.actorForToken=function(key)
    for _,actor in pairs(m.actors) do if actor.token==key then return actor end end
end
local function endpoint(host)
    local callbacks={}
    local script=loadScript("scripts/player_range.lua",{
        Session={IsHost=host},Utility={encodeJSON=encode,decodeJSON=decode},
        OOBManager={registerOOBMsgHandler=function(k,f) callbacks[k]=f end},
        Comm={deliverOOBMessage=function(msg,to)
            if host then assert(to=="Alice"); replies[#replies+1]=msg
            else assert(to==""); requests[#requests+1]=msg end
        end},
        GameManager={addEventFunction=function(k,f) callbacks[k]=f end},
        Token={addEventHandler=function(k,f) callbacks[k]=f end}
    })
    script.install()
    return script,function(msg) callbacks[msg.type](msg) end,callbacks
end
local observer
DB.addHandler=function(n,k,f) assert(n==char and k=="onObserverUpdate" and not observer); observer=f end
DB.removeHandler=function(n,k,f) assert(n==char and k=="onObserverUpdate" and observer==f); observer=nil end
local server,host=endpoint(true)
local client,receive,events=endpoint(false)
owner=false
client.show(weapon,1)
assert(#requests==0)
owner=true
weapon.mg_nearest=0
client.show(weapon,1)
assert(#requests==0)
weapon.mg_nearest=1
source.getTargets=function() return {2,3} end
client.show(weapon,1)
assert(#requests==0)
source.getTargets=function() return {2} end
client.show(weapon,1)
local q=decode(requests[1].data)
assert(not q.list and q.target.token=="2")
G.reset()
host(requests[1])
local data=decode(replies[1].data)
assert(data.cells.nearest and not data.map and not data.target and G.measurements().searches==1)
local function checkCells(result)
    local start=#widgets
    receive(result)
    local count=#widgets
    receive(result)
    assert(count==#widgets and count>start)
    local seen={}
    for i=start+1,count do
        local w=widgets[i]
        local key=w.x..","..w.y
        assert(not seen[key])
        seen[key]=w.color
    end
    return seen
end
local tied=checkCells(replies[1])
for _,p in ipairs(shots) do assert(tied[(p.x-a.x)*100 ..","..(p.y-a.y)*100]==Q.color()) end
server.invalidate(m.id)
receive(replies[2])
for _,w in ipairs(widgets) do assert(w.dead) end
local count=#widgets
client.show(weapon,2)
host(requests[2])
events.onTargetUpdate(source)
receive(replies[3])
assert(#widgets==count)
client.show(weapon,3)
host(requests[3])
target.seen=false
receive(replies[4])
assert(#widgets==count)
target.seen=true
R.remove("screen")
G.reset()
client.show(weapon,4)
host(requests[4])
assert(checkCells(replies[5])["0,0"]==Q.color() and not G.measurements().searches)
client.hide(4)
weapon.mg_target_distance="5"
client.show(weapon,5)
host(requests[5])
local planned=decode(replies[6].data)
assert(#planned.cells.nearest==6 and #planned.cells.path>0 and G.measurements().searches==1)
local painted=checkCells(replies[6])
assert(painted["200,0"]==Q.color() and painted["100,0"]==MGOverlay.cellColor("path"))
client.hide(5)
char["speed.final"]=5
client.show(weapon,6)
host(requests[6])
assert(#replies==6)
client.hide(6)
owner=false
events.onHover(source,true)
owner=true
events.onHover(target,true)
assert(#requests==6)
events.onHover(source,true)
events.onHover(source,true)
assert(#requests==7)
host(requests[7])
local reach=checkCells(replies[7])
assert(reach["100,0"]==MGOverlay.cellColor("geometric"))
events.onHover(source,false)
for _,w in ipairs(widgets) do assert(w.dead) end
events.onHover(source,true)
host(requests[8])
events.onHover(source,false)
count=#widgets
receive(replies[8])
assert(#widgets==count)
events.onHover(source,true)
host(requests[9])
owner=false
receive(replies[9])
assert(#widgets==count)
owner=true
events.onHover(source,true)
host(requests[10])
receive(replies[10])
assert(#widgets>count)
events.onImageClose(image)
for _,w in ipairs(widgets) do assert(w.dead) end
assert(not observer)
-- Compare all three actual GM grades with received widget colors.
a.geometric={G.point(1,0)}
a.covered={G.point(2,0),G.point(2,1)}
local test=MGCover.test
MGCover.test=function(_,_,p,opt)
    assert(opt.shadeOnly)
    return {kind=p.y==0 and "partial" or "cover"}
end
events.onHover(source,true)
host(requests[11])
MGCover.test=test
local grades=checkCells(replies[11])
assert(grades["0,-100"]=="7549F1BC" and grades["100,-100"]=="8563D8FF" and grades["100,0"]=="8297ACFF")
owner=false
observer()
assert(not observer)
for _,w in ipairs(widgets) do assert(w.dead) end
print("Passed private reach, ties, routes, hidden screen, speed, ownership, late replies and invalidation")
