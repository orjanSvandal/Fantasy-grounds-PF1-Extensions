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
        size=1,base=5,record=id=="archer" and char or unknown,faction=id=="archer" and "friend" or "foe"},0,nil,true)
end
local a=put("archer",1,1,1)
local b=put("target",4,1,2)
local function grade(x,y,d)
    for _,run in pairs(Q.rows(m,a,d or 50,300,250,1,600,500)) do
        if run.y==y and x>=run.x and x<run.x+run.width then return run.color end
    end
end
assert(not grade(1,1) and grade(4,1,15)=="none" and not grade(4,1,10))
assert(grade(3,3,15)=="none" and not grade(3,3,10))
local stamp=G.measurements().rangedBuilds
assert(grade(2,2,10)=="none" and G.measurements().rangedBuilds==stamp)
R.geometry(m,{{ax=2,ay=1.5,bx=2,by=2}})
assert(grade(2,1)=="partial")
R.geometry(m,{{ax=3,ay=0,bx=3,by=10}})
assert(not grade(4,1))
R.geometry(m,{})
put("screen",2,1,3)
assert(grade(4,1)=="cover")
assert(Q.color("none")~=Q.color("partial") and Q.color("partial")~=Q.color("cover") and not Q.color("total"))
assert(not next(Q.rows(m,a,10,500,300,1,100,100)))
print("Passed ranged limits, diagonal costs, three cover grades, cache and viewport filtering")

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
        w.setPosition=function() end
        w.destroy=function() w.dead=true end
        widgets[#widgets+1]=w
        return w
    end
    return t
end
local source,target,screen=token(1,1,1,true),token(2,4,1,true),token(3,2,1,false)
a.instance,b.instance,m.actors.screen.instance=source,target,screen
local image={getDatabaseNode=function() return m.id end,getTokens=function() return {source,target,screen} end}
ActorManager={getCTNode=function(n) if n==char then return ct end end,
    isVisible=function(id) return id~="screen" or screen.public end}
CombatManager={getTokenFromCT=function() return source end,getCTFromToken=function(t) return t end}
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
local _,host=endpoint(true)
local client,receive,events=endpoint(false)
owner=false
client.show(weapon,1)
assert(#requests==0)
owner=true
client.show(weapon,1)
local q=decode(requests[1].data)
assert(#q.list==1 and q.list[1].token=="2")
host(requests[1])
local data=decode(replies[1].data)
assert(#data.grades==1 and data.grades[1].codes=="n" and not data.map and not data.walls)
receive(replies[1])
receive(replies[1])
assert(#widgets==1 and widgets[1].color==Q.color("none"))
client.hide(1)
assert(widgets[1].dead)
-- A hidden token added to a forged request cannot grant itself visibility.
q.list[2]={token="3",x=125,y=75}
host(requests[1])
assert(#decode(replies[2].data).grades==1 and decode(replies[2].data).grades[1].codes=="n")
q.weapon="../fake"
host(requests[1])
assert(#replies==2)
-- A late result after hover exit or loss of visibility must never paint.
client.show(weapon,2)
host(requests[2])
client.hide(2)
receive(replies[3])
client.show(weapon,3)
host(requests[3])
target.seen=false
receive(replies[4])
assert(#widgets==1)
target.seen,screen.seen,screen.public=true,true,true
client.show(weapon,4)
host(requests[4])
receive(replies[5])
assert(#widgets==3 and widgets[2].color==Q.color("cover"))
events.onMove(target)
assert(widgets[2].dead and widgets[3].dead)
-- GM-hidden token settings override an otherwise visible CT entry.
screen.setting=false
client.show(weapon,5)
host(requests[5])
local filtered=decode(replies[6].data)
assert(#filtered.grades==1 and filtered.grades[1].codes=="n")
filtered.actor="anotherArcher"
receive(replies[6])
assert(#widgets==3)
print("Passed owned sheet, private replies, hidden blockers, stale replies and visible token highlights")

-- A composite longbow can shoot farther, but the overlay stops at 110 ft.
-- The player may request an override. The GM derives the capped range.
m.bounds.right=32
weapon.rangeincrement,weapon.mg_range_steps=110,20
screen.seen=false
R.remove("screen")
local at=put("at",23,1,4)
local beyond=put("beyond",24,1,5)
at.instance,beyond.instance=token(4,23,1,true),token(5,24,1,true)
local function rowAt(x)
    for _,run in ipairs(Q.rows(m,a,1100,800,250,1,1600,500)) do
        if run.y==1 and x>=run.x and x<run.x+run.width then return run.color end
    end
end
assert(rowAt(23) and not rowAt(24))
-- This limit applies only to the preview, including for GM-initiated shots.
assert(MGCover.test(m,a,beyond,{ranged=true,limit=1100}))
local checks,traces=0,0
local review,test=MGDoors.review,MGCover.test
MGDoors.review=function(_,limit) assert(limit==110); checks=checks+1 end
MGCover.test=function(view,src,dest,opt)
    traces=traces+1
    assert(opt.limit==110 and G.distance(view,src,dest)<=110)
    return test(view,src,dest,opt)
end
image.getTokens=function() return {source,beyond.instance} end
client.show(weapon,6)
host(requests[6])
assert(checks==0 and traces==0 and #replies==6)
image.getTokens=function() return {source,at.instance,beyond.instance} end
client.show(weapon,7)
decode(requests[7].data).limit=1100
host(requests[7])
local grades=decode(replies[7].data).grades
assert(#grades==1 and grades[1].i==1 and grades[1].codes~="-")
assert(checks==1 and traces==1)
receive(replies[7])
assert(#widgets==4)
client.hide(7)
-- A 2x2 target at the boundary gets two shaded and two blank cells.
R.remove("beyond")
at.size,at.cells=2,G.cells(G.point(23,1,2))
image.getTokens=function() return {source,at.instance} end
client.show(weapon,8)
host(requests[8])
assert(decode(replies[8].data).grades[1].codes:match("^[npc]%-[npc]%-$"))
assert(checks==2 and traces==3)
MGDoors.review,MGCover.test=review,test
print("Passed 110 ft Actions cap on host and player, overrides, skipped door reads and partial footprints")
