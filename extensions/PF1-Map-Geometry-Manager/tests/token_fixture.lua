-- Native callback fixture shared by teleport and mounted movement tests.
local dir="extensions/PF1-Map-Geometry-Manager/src/"
local function loadScript(file)
    local env=setmetatable({},{__index=_G})
    setfenv(assert(loadfile(dir..file)),env)()
    return env
end
for name,file in assert(io.open(dir.."extension.xml")):read("*a"):gmatch('<script name="(.-)" file="(.-)"') do
    _G[name]=loadScript(file)
end
Session={RulesetName=Session and Session.RulesetName or "PFRPG",IsHost=true}
local G,R,A=MGGrid,MGRegistry,PF1MapGeometry
assert(A.version==1 and A.teleportVersion==2)
local image={path="image.test.image"}
local m=R.register({id=image.path,grid=50,ox=7,oy=11,bounds={left=0,right=24,top=0,bottom=24}})
local calls,callbacks,ct={},{},{}
DB={getPath=function(n) return n.path end,findNode=function(id) return ct[id] end,
    addHandler=function() end,getValue=function(n,k,d) return n[k] or d end}
GameManager={addEventFunction=function(name,fn) callbacks[name]=fn end}
ImageManager={getActiveImages=function() return {} end}
TokenManager={}
Token={addEventHandler=function(key,fn) callbacks[key]=fn end}
OptionsManager={registerCallback=function() end}
Comm={registerSlashHandler=function() end}
CombatManager={getTrackerPath=function() return "combattracker.list" end,
    getCTFromToken=function(t) return ct[t.id] end,getTokenFromCT=function(c) return c.token end,
    addAllCombatantFieldChangeHandler=function(k,_,f) callbacks[k]=f end}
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
    ct[id]={path=id,tokenrefnode=image.path,name=id,token=t,space=n*5,friendfoe="friend"}
    callbacks.onAdd(t)
    return R.actors[id]
end
return add,ct,callbacks,m,calls,image,loadScript,dir
