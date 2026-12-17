-- Simulate the documented CoreRPG integrations. No native files are loaded.
local dir="extensions/PF1-Map-Geometry-Manager/src/"
local function load(name)
    local env=setmetatable({}, {__index=_G})
    setfenv(assert(loadfile(dir..name)),env)()
    return env
end
local events,handlers,timers,commands,chat,widgets={},{},{},{},{},{}
local img={path="image.id-1.image",parent={}}
local pc={path="charsheet.id-1",mg_mode2="static",mg_value2=15}
local unit={path="combattracker.list.id-1",name="Ally",record=pc,friendfoe="friend",
    space=10,reach=10,tokenrefnode=img.path}
local npc={path="combattracker.list.id-2",name="Monster",friendfoe="foe",space=5,reach=5,tokenrefnode=img.path}
local function token(ct,id,x,y)
    local t={ct=ct,getId=function() return id end,getContainerNode=function() return img end,
        getPosition=function() return x,y end,getHeight=function() return 12 end,
        move=function(u,v) x,y=u,v end}
    ct.token=t
    return t
end
local t=token(unit,1,110,120)
local other=token(npc,2,385,195)
local chosen=t
local camera=500
local grid="square"
local image={
    getDatabaseNode=function() return img end,getGridSize=function() return 50 end,
    getGridType=function() return grid end,getGridOffset=function() return 10,20 end,
    getViewpoint=function() return camera,500,1 end,getSize=function() return 1000,1000 end,
    getSelectedTokens=function() return {chosen} end,
    addBitmapWidget=function()
        local w={}
        w.setBitmap=function(name) assert(name=="pf1mg_cell") end
        w.setPosition=function(_,x,y) w.x,w.y=x,y end
        w.setSize=function(n) w.size=n end
        w.setColor=function(c) w.color=c end
        w.setVisible=function(v) w.visible=v end
        w.destroy=function() w.dead=true end
        widgets[#widgets+1]=w
        return w
    end
}
local contents=""
local wall=""
Session={IsHost=false}
Image={getGridSize=function() return 50,50 end,getDistanceBaseUnits=function() return 5 end,
    getDistanceSuffix=function() return "ft" end,getSize=function() return 1510,1520 end}
ImageManager={getActiveImages=function() return {image} end}
GameManager={addEventFunction=function(k,f) events[k]=f end}
GameSystem={getDistanceUnitsPerGrid=function() return 5 end}
ActorManager={resolveActor=function(ct) return ct end,getOwner=function(ct) return ct.record and "Alice" end,
    getCTNode=function(n) return n==pc and unit or n.ct end,
    getCreatureNode=function(ct) return ct.record end,
    getRecordType=function(ct) return ct.record and "charsheet" or "npc" end}
Token={addEventHandler=function(k,f) events[k]=f end}
TokenManager={calcTokenSpace=function(space) return space/5 end}
CombatManager={getCTFromToken=function(t2) return t2.ct end,getCombatantNodes=function() return {unit,npc} end,
    getTrackerPath=function() return "combattracker.list" end,getTokenFromCT=function(ct) return ct.token end,
    addAllCombatantFieldChangeHandler=function(field,_,fn) handlers[field]=fn end}
Comm={registerSlashHandler=function(k,f) commands[k]=f end,addChatMessage=function(msg) chat[#chat+1]=msg.text end}
Timer={start=function(s,f) timers[s]=timers[s] or {}; table.insert(timers[s],f) end}
File={getCampaignFolder=function() return "test" end,openTextFile=function() return contents end,
    saveTextFile=function(_,v) contents=v end}
Interface={getDistanceDiagMult=function() return 1.5 end}
OptionsManager={registerCallback=function(k,f) handlers[k]=f end}
DB={
    getValue=function(n,k,d) if n[k]~=nil then return n[k] end return d end,
    getPath=function(n,f) return n.path..(f and "."..f or "") end,
    getParent=function(n) return n.parent end,
    getChildren=function(id) return {{noderef=id==unit.path and npc.path or unit.path}} end,
    addHandler=function(path,_,fn) handlers[path]=fn end,
    removeHandler=function(path) handlers[path]=nil end,
    setValue=function(n,k,_,v) n[k]=v; handlers["charsheet.*."..k]({parent=n}) end,
    export=function(_,_,name)
        contents='<root><'..name..'><image type="image"><occluders>'..wall..'</occluders></image></'..name..'></root>'
    end
}
local manifest=assert(io.open(dir.."extension.xml")):read("*a")
for name,file in manifest:gmatch('<script name="(.-)" file="(.-)"') do _G[name]=load(file) end
local api=PF1MapGeometry
MGNative.onTabletopInit()
assert(not next(events) and not next(commands) and not api.getActor(t))
Session.IsHost=true
MGNative.onTabletopInit()
assert(not next(MGNative.problems()))
local a=assert(api.getActor(t))
assert(a.owner=="Alice" and a.x==1 and a.y==1 and a.z==12 and #a.cells==4 and contents=="")
assert(api.switchProfile(t,2) and api.reach(t).effective==15)
commands.mgoverlay("mgoverlay","selected")
assert(#widgets>0 and widgets[1].visible and widgets[1].size==44)
local wx=widgets[1].x
camera=510
timers[.15][1]()
assert(widgets[1].x==wx-10)
commands.mgactive("","on")
commands.mgmovementdebug("","on")
t.move(160,120)
events.onMove(t)
t.move(210,120)
events.onMove(t)
assert(api.reach(t).status=="pending" and #timers[5]==2)
timers[5][1]()
assert(api.reach(t).status=="pending")
timers[5][2]()
assert(#api.reach(t,"active").cells>0)
wall="<occluder><door/><points>310,0,310,-1500</points></occluder>"
handlers[img.path](img)
timers[.4][1]()
assert(api.measure(img.path,t,other,"effect")==false)
wall=wall:gsub("<door/>","<door/><open/>")
commands.mgrefresh("","")
assert(api.measure(img.path,t,other,"effect"))
pc.mg_disabled=1
handlers["charsheet.*.mg_disabled"]({parent=pc})
assert(api.reach(t).status=="disabled" and api.getActor(t))
pc.mg_disabled=0
handlers["charsheet.*.mg_disabled"]({parent=pc})
chosen=other
for _,name in ipairs({"help","distance","loe","los","spread","reach","status","stats"}) do
    commands["mg"..name]("","")
end
commands.mgpath("","shortest 9 4 30")
commands.mgreachable("","30 safe")
commands.mgcombat("","30 0 5 80 10")
commands.mgshow("","1 3")
assert(chat[#chat]:find("Shortest ranged"))
commands.mgoverlay("","off")
assert(widgets[1].dead)
contents="unrelated"
MGNative.refresh()
assert(contents=="unrelated" and api.freshness(img.path)=="unavailable")
contents=""
MGNative.refresh()
events.onDelete(other)
assert(not api.getActor(other))
grid="hex"
MGNative.refresh()
assert(not api.getMap(img.path) and MGNative.problems()[img.path])
events.onImageClose(image)
assert(not next(MGNative.controls()))
print("Passed simulated client, host, timers, image events, widgets and slash commands")
