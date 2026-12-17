-- Simulate the documented CoreRPG integrations. No native files are loaded.
local dir="extensions/PF1-Map-Geometry-Manager/src/"
local function load(name)
    local env=setmetatable({}, {__index=_G})
    setfenv(assert(loadfile(dir..name)),env)()
    return env
end
local events,handlers,timers,commands,chat,widgets={},{},{},{},{},{}
local img={path="image.id-1.image",parent={path="image.id-1"}}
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

-- Regression from a module map on a host without Timer.start. Use the
-- observed inbound arrow (monster targets ally) with no outgoing CT rows.
Timer=nil
commands.mgoverlay("","off")
events.onImageClose(image)
img.path="image.id-00014.image@FG Battle Maps"
img.parent.path="image.id-00014@FG Battle Maps"
unit.tokenrefnode,npc.tokenrefnode=img.path,img.path
grid="square"
chosen=t
local source,format
local liveExport=DB.export
DB.export=function(filename,record,tag)
    source,format=record,tag
    assert(type(record)=="string" and record==img.parent.path)
    liveExport(filename,record,tag)
end
DB.getChildList=function() return {} end
t.getTargets=function() return {} end
other.getTargets=function() return {"1"} end
events.onImageInit(image)
assert(source==img.parent.path and format=="pf1mg_wall_snapshot")
assert(api.freshness(img.path)=="valid")
commands.mgdistance("","")
assert(chat[#chat]:find("Ally to Monster | distance"))
local third={path="combattracker.list.id-3",name="Other",space=5,reach=5,friendfoe="foe",tokenrefnode=img.path}
local thirdToken=token(third,3,485,195)
thirdToken.getTargets=function() return {1} end
events.onAdd(thirdToken)
commands.mgdistance("","")
assert(chat[#chat]:find("Multiple target links"))
events.onDelete(thirdToken)
commands.mgpath("","shortest")
assert(chat[#chat]:find("Ally toward Monster"))
image.getSelectedTokens=function() return {t,other} end
other.getTargets=function() return {} end
commands.mgloe("","")
assert(chat[#chat]:find("effect true"))
image.getSelectedTokens=function() return {t} end
t.getTargets=function() return {2} end
commands.mgoverlay("","selected")
commands.mgmovementdebug("","on")
t.move(160,120)
events.onMove(t)
assert(api.reach(t).status=="valid" and #api.reach(t).cells>0)
assert(chat[#chat]:find("Left") and chat[#chat]:find("Entered"))

-- Exercise the actual window controller for the conflicting profile in the report.
local editor=load("campaign/reach.lua")
editor.getDatabaseNode=function() return pc end
ActorCommonManager={getSpaceReach=function() return 10,5 end}
unit.reach=5
handlers.reach({parent=unit})
for _,name in ipairs({"mg_value1","mg_value2","unused1","unused2","max1","max2","summary","warning"}) do
    local control={}
    control.setVisible=function(v) control.visible=v end
    control.setValue=function(v) control.value=v end
    editor[name]=control
end
pc.mg_mode2,pc.mg_value2,pc.mg_min2="",20,10
handlers["charsheet.*.mg_mode2"]({parent=pc})
editor.update()
assert(editor.unused2.visible and not editor.mg_value2.visible and editor.max2.value=="5")
assert(editor.warning.value:find("No reach") and #api.reach(t,"raw").cells==0)
pc.mg_mode2="static"
handlers["charsheet.*.mg_mode2"]({parent=pc})
editor.update()
assert(editor.mg_value2.visible and editor.max2.value=="20" and editor.warning.value=="")
assert(#api.reach(t).cells>0)
pc.mg_mode2="add"
editor.update()
assert(editor.max2.value=="25")

-- Refused export must leave authority unavailable. Normal previews are
-- labeled estimates. A safe preview cannot rely on a missing wall index.
DB.export=function() error("export denied") end
commands.mgrefresh("","")
local module=api.getMap(img.path)
assert(module.trace:find("export denied") and module.problem and contents=="")
assert(not api.measure(img.path,t,other,"effect") and not api.reachable(t,30))
assert(api.reach(t).status=="unavailable" and not api.reach(t).cells)
commands.mgoverlay("","selected")
local function hasColor(c)
    for _,w in ipairs(widgets) do if w.visible and not w.dead and w.color==c then return true end end
end
assert(hasColor("86FFBB39"))
commands.mgreachable("","30")
assert(chat[#chat]:find("estimated stops") and hasColor("85FFA642"))
commands.mgpath("","shortest")
assert(chat[#chat]:find("unverified") and chat[#chat-1]:find("Walls and doors ignored"))
commands.mgpath("","safe")
assert(chat[#chat]:find("Safe preview needs"))
commands.mgreachable("","30 safe")
assert(chat[#chat]:find("Safe preview needs"))
local open=File.openTextFile
File.openTextFile=function(path)
    if path=="test/moduledb/FG Battle Maps.xml" then
        local saved='<image type="image"><occluders><occluder><points>310,0,310,-1550</points></occluder></occluders></image>'
        return '<root><image><id-00015>'..saved..'</id-00015><id-00014>'..saved..'</id-00014></image></root>'
    end
    return open(path)
end
commands.mgpath("","shortest")
assert(chat[#chat-1]:find("saved walls") and chat[#chat]:find("No adjacent"))
assert(api.freshness(img.path)=="unavailable")
File.openTextFile=open
DB.export=function(_,record,tag)
    if tag then return false end
    assert(record==img.parent.path)
    contents='<root><image type="image"><occluders/></image></root>'
end
commands.mgrefresh("","")
assert(api.freshness(img.path)=="valid" and module.trace:find("plain ok"))
assert(api.reach(t).status=="valid")
DB.export=function() contents='<root><image type="image"><layers/></image></root>' end
commands.mgrefresh("","")
assert(api.freshness(img.path)=="unavailable" and module.trace:find("omitted occluders"))
DB.export=liveExport
local save=File.saveTextFile
File.saveTextFile=function(path,value) if value~="" then save(path,value) end end
commands.mgrefresh("","")
assert(api.freshness(img.path)=="valid" and contents=="<pf1mg_wall_snapshot />")
File.saveTextFile=save
commands.mgrefresh("","")
assert(contents=="")
print("Passed module export, timerless movement, reach editor, target arrows and preview isolation")
events.onDelete(other)
assert(not api.getActor(other))
grid="hex"
MGNative.refresh()
assert(not api.getMap(img.path) and MGNative.problems()[img.path])
events.onImageClose(image)
assert(not next(MGNative.controls()))
print("Passed simulated client, host, timers, image events, widgets and slash commands")
