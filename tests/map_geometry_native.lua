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
Session={RulesetName="PFRPG",IsHost=false}
Image={getGridSize=function() return 50,50 end,getDistanceBaseUnits=function() return 5 end,
    getDistanceSuffix=function() return "ft" end,getSize=function() return 1510,1520 end}
ImageManager={getActiveImages=function() return {image} end}
GameManager={addEventFunction=function(k,f) events[k]=f end}
GameSystem={getDistanceUnitsPerGrid=function() return 5 end}
ActorManager={resolveActor=function(ct) return ct end,getOwner=function(ct) return ct.record and "Alice" end,
    getCTNode=function(n) return n==pc and unit or n.ct end,
    getCreatureNode=function(ct) return ct.record end,
    getRecordType=function(ct) return ct.record and "charsheet" or "npc" end}
Token={addEventHandler=function(k,f) events[k]=f end,
    removeEventHandler=function(k,f) assert(events[k]==f);events[k]=nil end,
    getSelectedTokens=function(node) assert(node==img);return image.getSelectedTokens() end}
local function radius(ct) return ct.reach/5 end
TokenManager={calcTokenSpace=function(space) return space/5 end,getReachUnderlayGridUnits=radius,
    updateSizeHelper=function(tok,ct) tok.radius=TokenManager.getReachUnderlayGridUnits(ct) end}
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
assert(t.radius==0 and other.radius==0 and TokenManager.getReachUnderlayGridUnits({path="unused",reach=15})==3)
events.onHover(t,true)
assert(widgets[1].visible)
events.onHover(t,false)
assert(not widgets[1].visible)
-- The native action and slash handler share the same refresh routine.
do
    local button,focused
    ToolbarManager={registerButton=function(key,spec)
        assert(key=="pf1mg_refresh" and spec.sType=="action")
        button=spec.fnActivate
    end}
    WindowManager={callOuterWindowFunction=function(_,name) assert(name=="getImage"); return image end}
    image.setFocus=function() focused=true end
    local before=assert(api.reachable(unit.path,5))
    local n=MGGrid.measurements().exports
    MGRefresh.onInit()
    Session.IsHost=false
    button({})
    assert(MGGrid.measurements().exports==n)
    Session.IsHost=true
    -- A second control must not be read by a scoped refresh.
    MGNative.controls().other={getDatabaseNode=function() error("wrong image") end}
    button({})
    assert(not MGNative.problems().other and focused and MGGrid.measurements().exports==n+1)
    MGNative.controls().other=nil
    assert(not api.isCurrent(before))
end
local a=assert(api.getActor(t))
assert(a.owner=="Alice" and a.x==1 and a.y==1 and a.z==12 and #a.cells==4 and contents=="")
assert(api.switchProfile(t,2) and api.reach(t).effective==15)
commands.mgoverlay("mgoverlay","selected")
assert(#widgets>0 and widgets[1].visible and widgets[1].size==44)
local selectedEvent=assert(events.onSelectionChanged)
chosen=nil
selectedEvent(img)
assert(not widgets[1].visible)
events.onImageClose(image)
assert(widgets[1].dead)
chosen=t
events.onImageInit(image)
assert(events.onSelectionChanged==selectedEvent and widgets[#widgets].visible)
local current=widgets[#widgets]
local wx=current.x
camera=510
assert(not timers[.15])
MGOverlay.draw() -- an explicit redraw still projects image widgets after pan
assert(current.x==wx-10)
commands.mgactive("","on")
commands.mgmovementdebug("","on")
t.move(160,120)
events.onMove(t)
t.move(210,120)
events.onMove(t)
assert(api.reach(t).status=="pending" and #timers[1]==2)
timers[1][1]()
assert(api.reach(t).status=="pending")
timers[1][2]()
assert(#api.reach(t,"active").cells>0)
wall="<occluder><door/><points>310,0,310,-1500</points></occluder>"
local exports=MGGrid.measurements().exports
handlers[img.path](img)
timers[.4][1]()
assert(MGGrid.measurements().exports==exports and api.measure(img.path,t,other,"effect"))
commands.mgwatch("","on")
handlers[img.path](img)
timers[.4][2]()
commands.mgwatch("","off")
assert(MGGrid.measurements().exports==exports+1)
assert(api.measure(img.path,t,other,"effect")==false)
-- The optional event probe samples once at each end, with no listener
-- exports. Count even coalesced DB events and preserve the CoreRPG handler.
local originalState=function(x) return x,42 end
image.onStateChanged=originalState
local baseline=MGGrid.measurements().exports
commands.mgwatch("","probe")
assert(chat[#chat]:find("State attached") and chat[#chat]:find("0/1 open"))
wall=wall:gsub("<door/>","<door/><open/>")
local mark,n=image.onStateChanged(37)
assert(mark==37 and n==42)
handlers[img.path](img)
handlers[img.path](img)
timers[.4][3]()
assert(MGGrid.measurements().exports==baseline+1)
commands.mgwatch("","check")
assert(image.onStateChanged==originalState and MGGrid.measurements().exports==baseline+2)
assert(chat[#chat]:find("onUpdate 2 | onStateChanged 1 | onMove 0",1,true))
assert(chat[#chat]:find("0/1 open -> 1/1 open | Geometry changed",1,true))
assert(api.measure(img.path,t,other,"effect"))
commands.mgwatch("","probe")
events.onMove(other)
commands.mgwatch("","check")
assert(chat[#chat]:find("onMove 1") and chat[#chat]:find("Geometry unchanged"))
commands.mgwatch("","probe")
local replacement=function() end
image.onStateChanged=replacement
commands.mgwatch("","off")
assert(image.onStateChanged==replacement)
image.onStateChanged=nil
commands.mgwatch("","probe")
commands.mgwatch("","check")
assert(chat[#chat]:find("onStateChanged unavailable"))
setmetatable(image,{__index={onStateChanged=originalState},__newindex=function() error("read only") end})
commands.mgwatch("","probe")
assert(chat[#chat]:find("State unavailable") and image.onStateChanged==originalState)
commands.mgwatch("","off")
setmetatable(image,nil)
image.onStateChanged=originalState
assert(not image.onClickDown and not image.onClickRelease and not image.onHoverUpdate)
-- Token z is measured in image pixels. Changing height in place invalidates
-- old safe routes but never emits a departure or rebuilds planar reach.
local heightEvents=0
api.subscribe("test.height",function() heightEvents=heightEvents+1 end)
local oldSearch=assert(api.reachable(other,5,{safe=true}))
local oldBuilds=MGGrid.measurements().reachBuilds
local oldGetter=other.getHeight
other.getHeight=function() return 212 end
events.onMove(other)
assert(not api.isCurrent(oldSearch) and MGGrid.measurements().reachBuilds==oldBuilds and heightEvents==0)
local route={{x=7,y=3},{x=8,y=3}}
local check=api.validatePath(other,route,{safe=true})
assert(check.valid and check.exposure[unit.path] and not next(check.movementExposure))
assert(check.transitions[1].fromHeight==21.2)
-- Three horizontal layers and two vertical layers cost 20 feet.
other.getHeight=function() return 162 end
events.onMove(other)
assert(api.validatePath(other,route,{safe=true}).valid)
-- The Large guard occupies two layers. At +10 only one layer remains.
other.getHeight=function() return 112 end
events.onMove(other)
assert(not api.validatePath(other,route,{safe=true}).valid)
other.getHeight=oldGetter
events.onMove(other)
assert(heightEvents==0 and MGGrid.measurements().reachBuilds==oldBuilds)
api.subscribe("test.height",nil)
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
commands.mgwatch("","probe")
assert(image.onStateChanged~=originalState)
events.onImageClose(image)
assert(image.onStateChanged==originalState)
commands.mgwatch("","check")
assert(chat[#chat]:find("No active probe"))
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
local savedWall="<occluder><points>310,0,310,-1550</points></occluder>"
local reads=0
File.openTextFile=function(path)
    if path=="test/moduledb/FG Battle Maps.xml" then
        reads=reads+1
        local saved='<image type="image"><occluders>'..savedWall..'</occluders></image>'
        return '<root><image><id-00015><image type="image"><occluders/></image></id-00015><id-00014>'..saved..'</id-00014></image></root>'
    end
    return open(path)
end
commands.mgrefresh("","")
assert(reads==1 and chat[#chat-1]:find("Saved walls only"))
commands.mgpath("","shortest")
assert(chat[#chat-1]:find("saved walls") and chat[#chat]:find("No adjacent"))
assert(api.freshness(img.path)=="unavailable")
-- Saved walls must filter reach and direct lines without leaking into
-- live geometry. A closed barrier blocks an otherwise in-range shot.
commands.mgoverlay("","geometric")
assert(hasColor("9324D8FF") and not hasColor("86FFBB39"))
commands.mgreach("","")
local raw,filtered=chat[#chat]:match("raw (%d+) | geometric (%d+) estimated from saved walls")
assert(tonumber(filtered)>0 and tonumber(filtered)<tonumber(raw))
commands.mglos("","")
assert(chat[#chat]:find("saved wall estimate") and chat[#chat]:find("false"))
commands.mgloe("","")
assert(chat[#chat]:find("false"))
commands.mgoverlay("","raw")
assert(hasColor("86FFBB39") and not hasColor("9324D8FF"))
commands.mgoverlay("","selected")
assert(hasColor("9324D8FF"))
commands.mgactive("","on")
commands.mgoverlay("","active")
assert(not hasColor("8BD39BFF") and not next(module.reverse))
commands.mgpath("","safe")
assert(chat[#chat]:find("Safe preview needs"))
assert(not api.evaluate(other,{speed=50,meleeMin=5,meleeMax=5,increment=40,increments=5}))
image.getSelectedTokens=function() return {other} end
local function combat()
    local first=#chat+1
    commands.mgcombat("","50 5 5 40 5")
    return table.concat(chat,"\n",first)
end
local report=combat()
assert(report:find("Combat estimate") and report:find("3 Shortest ranged normal %- search limit"))
assert(not report:find("2 Shortest melee safe") and not report:find("leave none") and reads==1)
commands.mgshow("","1 11")
assert(chat[#chat]:find("estimate") and hasColor("85FFA642"))
commands.mgshow("","1 2")
assert(chat[#chat]:find("Choose an available"))
-- The updated saved wall permits a detour, though the direct shot is blocked.
savedWall="<occluder><points>310,0,310,-270</points></occluder>"
commands.mgrefresh("","")
commands.mgshow("","1 11")
assert(chat[#chat]:find("Choose an available"))
report=combat()
assert(report:find("1 Shortest melee normal %(estimate%)"))
commands.mgshow("","1 1")
assert(chat[#chat]:find("estimate") and hasColor("85FFA642"))

-- Simulate FGU refusing every direct module export but allowing the
-- exact record to be copied into a private campaign node.
local temp,fail,copies,deletes=nil,nil,0,0
local key="pf1mg_private_export"
DB.findNode=function(path) if path==key then return temp end end
DB.createNode=function(path)
    assert(path==key and not temp)
    temp={path=key}
    return temp
end
DB.setPublic=function(node,value) assert(node==temp and value==false); temp.private=true end
DB.copyNode=function(record,target)
    assert(record==img.parent and target==temp and target.private)
    copies=copies+1
    if fail=="copy" then error("copy refused") end
    temp.wall=wall
    return temp
end
DB.deleteNode=function(node)
    assert(node==temp and node~=img.parent)
    deletes=deletes+1
    temp=nil
end
DB.export=function(filename,record,tag)
    if record~=key then error("Only non-module database nodes can be exported") end
    assert(temp and temp.private and temp.wall==wall)
    if fail=="export" then error("temporary export error") end
    liveExport(filename,record,tag)
    -- A module image with a visual effect on a parent layer. Only the
    -- layer itself supplies the child door's map-space transformation.
    contents=contents:gsub("<occluders>","<layers><layer><id>11</id><effect><scale>1.5</scale></effect></layer>"
        .."<layer><id>12</id><parentid>11</parentid>"
        .."<matrix>1,0,0,0,0,1,0,0,0,0,1,0,600,-600,0,1</matrix><occluders>")
        :gsub("</occluders>","</occluders></layer></layers>")
    if fail=="transform" then
        contents=contents:gsub("<matrix>.-</matrix>","<matrix>1,2,3</matrix>")
    end
end
wall="<occluder><door/><points>-290,600,-290,-950</points></occluder>"
commands.mgrefresh("","")
assert(not temp and copies==1 and deletes==1 and contents=="")
-- Expired snapshots, generic DB updates, focus, commands and movement must
-- leave the module copy alone unless watch mode is explicitly enabled.
module.checked=os.time()-61
for i=1,3 do
    events.onImageInit(image)
    handlers[img.path](img)
    events.onHover(other)
    other.move(385,245)
    events.onMove(other)
    commands.mgstatus("","")
    other.move(385,195)
    events.onMove(other)
end
assert(copies==1 and deletes==1)
other.getTargets=function() return {1} end
commands.mgcover("","ranged")
assert(chat[#chat]:find("total cover"))
pc.mg_ignore_allies=1
handlers["charsheet.*.mg_ignore_allies"]({parent=pc})
assert(api.getActor(t).config.ignoreAllies and copies==1)
assert(module.trace=="module copy ok" and api.freshness(img.path)=="valid" and not MGNative.savedMap(module))
assert(api.measure(img.path,t,other,"effect")==false)
commands.mgbarriers("","")
assert(chat[#chat]:find("door | reach blocked") and copies==1)
commands.mgoverlay("","geometric")
assert(hasColor("7549F1BC") and not hasColor("9324D8FF"))
local closedCount=#api.reach(t).cells
report=combat()
assert(report:find("3 Shortest ranged normal %- search limit") and report:find("2 Shortest melee safe"))
wall=wall:gsub("<door/>","<door/><open/>")
commands.mgrefresh("","")
assert(api.measure(img.path,t,other,"effect") and #api.reach(t).cells>closedCount)
commands.mgbarriers("","")
assert(chat[#chat]:find("door | reach passes") and copies==2)
report=combat()
assert(report:find("3 Shortest ranged normal .-cost 0") and not report:find("estimate"))
commands.mgshow("","1 3")
assert(chat[#chat]:find("Shortest ranged"))
-- Only explicit refresh should reread this module after a door toggle.
local priorCopies=copies
module.checked=os.time()-60
wall=wall:gsub("<open/>","")
events.onHover(t,true)
commands.mgcover("","ranged")
assert(copies==priorCopies and api.measure(img.path,t,other,"effect"))
commands.mgrefresh("","")
assert(copies==priorCopies+1 and not api.measure(img.path,t,other,"effect"))
wall=wall:gsub("<door/>","<door/><open/>")
commands.mgrefresh("","")
assert(api.measure(img.path,t,other,"effect"))
-- A genuinely bad layer must invalidate live reach. Display the offending
-- layer in /mgbarriers even without a usable saved module record.
local savedReader=File.openTextFile
File.openTextFile=open
fail="transform"
commands.mgrefresh("","")
assert(module.problem and not next(module.reverse) and not MGNative.savedMap(module))
local beforeInspection=copies
commands.mgbarriers("","")
assert(chat[#chat]:find("layer 12, matrix=1,2,3") and copies==beforeInspection)
fail=nil
commands.mgrefresh("","")
assert(not module.problem and api.freshness(img.path)=="valid")
File.openTextFile=savedReader
print("Passed translated module door, nested effect, failure diagnostics and recovery")
for _,step in ipairs({"copy","export","empty"}) do
    fail=step
    if fail=="empty" then wall="" end
    commands.mgrefresh("","")
    assert(not temp and copies==deletes and contents=="" and module.problem)
    assert(MGNative.savedMap(module) and not next(module.reverse))
end
temp={unrelated=true}
commands.mgrefresh("","")
assert(temp.unrelated and module.trace:find("already in use") and deletes==copies)
temp=nil
DB.createNode,DB.deleteNode,DB.copyNode,DB.setPublic,DB.findNode=nil,nil,nil,nil,nil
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
-- Test the same token-local 100-unit grid projection before/after camera
-- changes. No delay or subsequent mouse motion required.
local tokenWidgets={}
local function localWidget(opt)
    assert(opt.displaytype=="underlay" and opt.displaymode=="2D")
    local w=image.addBitmapWidget()
    tokenWidgets[#tokenWidgets+1]=w
    return w
end
t.addBitmapWidget,other.addBitmapWidget=localWidget,localWidget
wall="<occluder><points>310,0,310,-146</points></occluder>"
commands.mgrefresh("","")
commands.mgoverlay("","hover")
events.onHover(t,true)
assert(#tokenWidgets>0 and hasColor("7549F1BC") and hasColor("8297ACFF"))
local w=tokenWidgets[1]
local pos=w.x
assert(w.visible and w.size==88)
image.getViewpoint=function() return 460,410,1.4 end
MGOverlay.draw()
assert(w.visible and w.size==88 and w.x==pos)
events.onHover(t,false)
assert(not w.visible)
events.onHover(other,true)
assert(hasColor("7549F1BC") and not MGRegistry.maps[img.path].allies[npc.path])
events.onHover(other,false)
wall=""
commands.mgrefresh("","")
local nativeEvents,commits=0,0
api.subscribe("native.once",function(e)
    if e.movementID then nativeEvents=nativeEvents+1 end
end)
other.setPosition=function(x,y)
    commits=commits+1
    other.move(x,y)
    events.onMove(other)
    events.onMove(other)
end
DB.findNode=function(k) return k==unit.path and unit or k==npc.path and npc end
commands.mgroute("","9 3")
commands.mgoverlay("","off")
assert(t.radius==radius(unit) and other.radius==radius(npc))
commands.mgmove("","")
assert(commits==0 and chat[#chat]:find("fresh route"))
commands.mgoverlay("","hover")
do
    local path={{x=7,y=3},{x=8,y=3},{x=9,y=3}}
    local snap=assert(api.evaluate(npc.path,{speed=30,safe=false}))
    assert(not snap.targets[unit.path][2])
    local first=assert(api.previewPath(npc.path,path,snap))
    assert(hasColor("9073BCFF") and hasColor("BEFFDE63"))
    local second=assert(api.previewPath(npc.path,{path[1],path[2]},snap,"step"))
    assert(not first() and not hasColor("9073BCFF") and hasColor("BEFFDE63"))
    assert(second() and not second() and not hasColor("BEFFDE63"))
    assert(not api.previewPath(npc.path,{path[1],path[3]},snap))
    local stale=assert(api.previewPath(npc.path,path,snap))
    api.registerReaction(unit.path,"test.stale")
    assert(not stale() and not hasColor("BEFFDE63") and not api.previewPath(npc.path,path,snap))
    api.unregisterReaction(unit.path,"test.stale")
    Session.IsHost=false
    assert(select(2,api.previewPath(npc.path,path,snap))=="host only")
    Session.IsHost=true
    assert(commits==0 and nativeEvents==0)
end
commands.mgroute("","9 3")
do
    local snap=assert(api.evaluate(npc.path,{speed=30}))
    local hide=assert(api.previewPath(npc.path,{{x=7,y=3},{x=8,y=3}},snap,"step"))
    assert(not hasColor("9073BCFF") and hide() and hasColor("9073BCFF"))
end
commands.mgmove("","speed 100")
commands.mgvalidate("","")
assert(commits==0 and chat[#chat]:find("Valid"))
commands.mgmove("","pause")
assert(commits==0 and chat[#chat]:find("suspended"))
commands.mgresume("","")
assert(commits==2 and nativeEvents==2 and api.getActor(other).x==9)
commands.mgmovestatus("","")
assert(chat[#chat]:find("completed") and chat[#chat]:find("Timer.start unavailable"))
events.onMove(other)
assert(nativeEvents==2)
commands.mgstep("","1")
commands.mgmove("","pause")
commands.mgcancelmove("","")
assert(commits==2 and chat[#chat]:find("cancelled"))
local tick
Timer={start=function(delay,fn) if delay==.175 then tick=fn end end}
commands.mgbarriers("","")
assert(chat[#chat]:find("flag groups") or chat[#chat]:find("reach "))
commands.mgmove("","speed 175")
commands.mgroute("","7 3")
commands.mgmove("","")
assert(tick and commits==3 and nativeEvents==3 and api.getActor(other).x==8)
tick()
tick()
assert(commits==4 and nativeEvents==4 and api.getActor(other).x==7)
commands.mgmovestatus("","")
assert(chat[#chat]:find("Timer.start") and chat[#chat]:find("175 ms"))
-- Weapon hover temporarily replaces a staged movement preview, then
-- restores it without destroying the route. Use the actual row script.
local bow={type=1,rangeincrement=30,mg_nearest=1}
pc["speed.final"]=30
t.getTargets=function() return {2} end
DB.getChild=function(n,k) if n==bow and k=="..." then return pc end end
local baseHover,baseClose=0,0
local row=setmetatable({getDatabaseNode=function() return bow end,self={},super={
    onHover=function() baseHover=baseHover+1 end,onClose=function() baseClose=baseClose+1 end}}, {__index=_G})
setfenv(assert(loadfile(dir.."campaign/ranged.lua")),row)()
commands.mgmove("","speed 0")
commands.mgroute("","9 3")
row.onHover(true)
assert(baseHover==1 and hasColor(MGRanged.color("none")) and not hasColor("BEFFDE63"))
row.onHover(false)
assert(baseHover==2 and hasColor("BEFFDE63"))
row.onHover(true)
events.onTargetUpdate(t)
assert(hasColor("BEFFDE63"))
row.onHover(true)
row.onClose()
assert(baseClose==1 and hasColor("BEFFDE63"))
commands.mgmove("","")
assert(commits==6 and nativeEvents==6 and chat[#chat]:find("completed"))
Timer=nil
commands.mgmove("","speed 500")
commands.mgroute("","7 3")
commands.mgmove("","")
assert(commits==8 and nativeEvents==8 and chat[#chat]:find("completed"))
assert(chat[#chat]:find("instant") and not chat[#chat]:find("/mgresume"))
print("Passed token-relative hover geometry, preview isolation and duplicate native callback checks")
events.onDelete(other)
assert(not api.getActor(other))
grid="hex"
MGNative.refresh()
assert(not api.getMap(img.path) and MGNative.problems()[img.path])
events.onImageClose(image)
assert(not next(MGNative.controls()))
MGNative.onClose()
assert(not events.onSelectionChanged)
assert(TokenManager.getReachUnderlayGridUnits==radius)
print("Passed simulated client, host, timers, image events, widgets and slash commands")
