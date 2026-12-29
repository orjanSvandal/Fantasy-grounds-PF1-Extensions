-- Real Geometry reach, occupancy and cover. Run the dialog on both sides
-- of the authenticated mailbox, keeping target paths on the host.
local root="extensions/PF1-Trigger-Reaction-Manager/src/"
local function load(file)
    local env=setmetatable({},{__index=_G})
    setfenv(assert(loadfile(root..file)),env)()
    return env
end
for name,file in assert(io.open(root.."extension.xml")):read("*a"):gmatch('<script name="(.-)" file="(.-)"') do
    _G[name]=load(file)
end
local add,ct,events,map=dofile("extensions/PF1-Map-Geometry-Manager/tests/token_fixture.lua")
local function put(id,x,y,faction,size)
    local key="combattracker.list."..id
    add(key,x,y,size or 1)
    local row=ct[key]
    row.friendfoe=faction or "foe"
    row.name=id
    row.token.isVisible=function() return true,not row.hidden end
    events.onAdd(row.token)
    return key
end
local source=put("actor",5,5,"friend")
local original=put("original",7,5)
local one=put("one",3,5)
local two=put("two",5,7,nil,2)
local hidden=put("hidden",5,3)
ct[hidden].hidden=true
local adjacent=put("adjacent",6,5)
put("far",10,5)
put("ally",3,3,"friend")
ct[source].mg_mode1,ct[source].mg_value1,ct[source].mg_min1="static",10,10
events.onAdd(ct[source].token)
local sheet="charsheet.hero"
ActorManager.getCTNodeName=function(v) return v==sheet and source or v end
ActorManager.resolveActor=function(id) return id end
ActorManager.getFaction=function(v) return ct[v].friendfoe end
ActorManager.isVisible=function(id) return not ct[id].invisible end
ActorManager.getDisplayName=function(id) return ct[id].name end
Interface={findWindow=function() end}
local user,reply,delivered,shown="Ada"
local box="pf1trmail.id-00001"
local mail,values={},{}
DB.findNode=function(id) return ct[id] or id end
DB.getPath=function(id) return id end
DB.getParent=function() return box end
DB.getOwner=function() return user end
DB.isOwner=function() return true end
DB.createChild=function() return box end
DB.createNode=function(id) return id end
DB.getChildList=function() return {} end
DB.setOwner=function() end
DB.deleteNode=function() end
DB.addHandler=function(_,_,fn) reply=fn end
DB.getValue=function(path,d) return values[path] or d end
DB.setValue=function(path,_,value) values[path]=value end
Utility={encodeJSON=function(t) mail[#mail+1]=t; return tostring(#mail) end,
    decodeJSON=function(k) return mail[tonumber(k)] end}
Comm.deliverOOBMessage=function(msg) if msg.data then delivered=Utility.decodeJSON(msg.data) end end
DialogManager={openDialog=function(_,data) shown=data end}
User={getActiveUsers=function() return {"Ada"} end}
TRPrompt.install()
local count,finished,target=0,0
local errors={}
local api=PF1TR.new({error=function(why) errors[#errors+1]=why end,user=TRPrompt.user,prompt=TRPrompt.offer,close=TRPrompt.close,
    live=function() return true end,execute=function(r,e,job,begin,done)
        target=assert(TRSpace.otherTarget(r,e,source))
        assert(begin())
        count=count+1
        done()
    end})
PF1TR.api=api
api.registerEvent("test",{rolled={}})
local r=api.register({id="finish",owner=sheet,event="test",phase="rolled",enabled=true,
    name="Finish",destination="otherReach"})
local function publish()
    delivered,shown=nil,nil
    local e={event="test",phase="rolled",secret=true,source=source,target=original}
    api.publish(e,function() finished=finished+1 end)
    return e
end
local function control()
    local field={}
    field.setValue=function(v) field.v=v end
    field.getValue=function() return field.v end
    field.setVisible,field.setText,field.setTooltipText=field.setValue,field.setValue,field.setValue
    return field
end
local function dialog(data)
    local w=load("campaign/prompt.lua")
    local row={chosen=control(),ctpick=control(),targets=control(),targetscroll=control(),detail=control(),title=control(),yes=control()}
    local buttons={}
    row.targets.createWindow=function()
        local b={pick=control()}
        buttons[#buttons+1]=b
        return b
    end
    row.targets.getWindows=function() return buttons end
    w.choices={createWindow=function() return row end,getWindows=function() return {row} end}
    w.summary=control()
    w.close=w.onClose
    w.setData(data)
    row.yes.setValue(1)
    return w,row,buttons
end

local e=publish()
assert(not e.finished and delivered and not shown)
local names=delivered.rows[1].targets
assert(#names==2 and names[1]=="one" and names[2]=="two",table.concat(names,","))
local w,row,buttons=dialog(delivered)
Session.IsHost=false
w.submit("confirm")
assert(not row.selected and w.summary.v:find("Choose") and not values[box..".reply"])
assert(row.chosen.v=="Choose one enemy" and #buttons==2 and row.ctpick.v)
row.yes.setValue(0)
w.selectTarget(row,2)
assert(row.chosen.v=="Target: two" and row.yes.v==1 and w.summary.v==delivered.summary)
assert(buttons[2].pick.v:find("Selected"))
w.submit("confirm")
Session.IsHost=true
local msg=Utility.decodeJSON(values[box..".reply"])
assert(msg.targets.finish==2)
user="Other"
reply(box..".reply")
assert(count==0 and not e.finished)
user="Ada"
reply(box..".reply")
reply(box..".reply")
assert(count==1 and target==two and finished==1)
-- Host prompt keeps its one choice, even when a second becomes available.
user=""
ct[two].invisible=true
e=publish()
assert(shown and not delivered)
w,row=dialog(shown)
assert(row.selected==1 and count==1 and not e.finished)
ct[two].invisible=false
w.submit("confirm")
assert(count==2 and target==one and finished==2)
-- A wall inserted after selection invalidates the actual chosen path.
e=publish()
w,row=dialog(shown)
w.selectTarget(row,1)
MGRegistry.geometry(map,{{ax=4,ay=0,bx=4,by=20}})
w.submit("confirm")
assert(count==2 and finished==3 and #errors==1 and errors[1]:find("skipped"))
ct[two].invisible=true
assert(publish().finished and not shown and finished==4)
MGRegistry.geometry(map,{})
ct[two].invisible=false
local g=PF1MapGeometry
local height=g.getActor(one).z
g.getActor(one).z=g.getActor(source).z+101
local high=TRSpace.otherTargets(r,{target=original})
assert(#high==1 and high[1]==two)
g.getActor(one).z=height
-- A movement rebuild elsewhere on the same map blocks melee eligibility.
local delayed
Timer={start=function(_,fn) delayed=fn end}
local moving=PF1MapGeometry.getActor(source)
moving.due,moving.scheduled=100000,true
local waiting=publish()
assert(not waiting.finished and not shown and delayed)
moving.due,moving.scheduled=nil,nil
delayed()
assert(shown and not waiting.finished)
assert(api.declinePlayers()==0)
assert(api.resume(waiting.id))
delayed()
assert(waiting.finished and finished==5)
Timer=nil
local selection={original,two}
TargetingManager={getFullTargets=function(who) assert(who==source); return selection end}
local function useCT()
    local pending=publish()
    w,row,buttons=dialog(shown)
    w.selectTarget(row,"ct")
    assert(row.chosen.v=="Target: CT / map")
    w.submit("confirm")
    assert(pending.finished)
end
useCT()
assert(target==two and count==3 and #selection==2)
selection={original,one,two}
useCT()
assert(count==3)
selection={original}
useCT()
assert(count==3)
-- Real Geo 0.11.0. The active band is exactly 10 ft. A planar
-- neighbour enters the band at +10, then leaves it again at +15.
local function raise(id,feet)
    MGRegistry.raise(map,g.getActor(id),g.getActor(source).z+feet*10)
end
local function eligible(id)
    local ids=TRSpace.otherTargets(r,{target=original,selectedTargets={finish=id}})
    return ids[1]==id
end
local presets={}
for _,kind in ipairs({"ranged","stand","movement"}) do
    local record=TRRecords.opportunity(kind,kind,sheet)
    TRSpace.reach(record,true)
    presets[kind]=record
end
local fired=0
PF1TR.api={available={movement=true},has=function(_,phase) return phase=="leave" end,
    publish=function(event)
        assert(event.candidates.movement)
        assert(TRSpace.geometry(presets.movement,event))
        fired=fired+1
    end}
local function check(id,feet,expected)
    raise(id,feet)
    assert(eligible(id)==expected,id.." target at "..feet)
    for _,kind in ipairs({"stand","ranged"}) do
        local rec=presets[kind]
        local ok=TRSpace.geometry(rec,{event=rec.event,phase=rec.phase,source=id,attack="ranged"})
        assert(ok==expected,kind.." at "..feet)
    end
    local a=g.getActor(id)
    local m=assert(g.traceMovement(id,{{x=a.x,y=a.y},{x=a.x+1,y=a.y}}))
    local n=fired
    TRSpace.movement(m)
    assert(fired==n+(expected and 1 or 0),"departure at "..feet)
end
check(adjacent,0,false)
check(adjacent,10,true)
check(adjacent,15,false)
check(adjacent,0,false)
check(one,0,true)
check(one,15,false)
-- The general XY registration survives here, but the exact departure
-- does not. Moving back down before dispatch must never add an AoO.
local path={{x=3,y=5},{x=2,y=5}}
local highMove=assert(g.traceMovement(one,path))
assert(highMove.exposure[source] and not highMove.movementExposure[source])
local n=fired
raise(one,0)
TRSpace.movement(highMove)
assert(fired==n)
local step=highMove.transitions[1]
assert(not TRSpace.geometry(presets.movement,{event="movement",phase="leave",source=one,
    map=map.id,location=step.from,transition=step,metadata=highMove}))
local lowMove=assert(g.traceMovement(one,path))
raise(one,15)
TRSpace.movement(lowMove)
assert(fired==n+1)
-- Large lower body spans two layers. Its top overlaps the owner's
-- layer at -5 and its nearest layer is still in the band at -15.
check(two,-5,true)
check(two,-15,true)
check(two,-20,false)
print("Elevation, Large bodies, inner reach, ranged, stand and movement opportunities passed")
PF1TR.api=api
PF1MapGeometry=nil
assert(publish().finished and not shown and finished==9)
assert(#errors==1)
print("Geometry reach, multiple footprints, visibility, player and GM target dialog, stale choices and replay protection passed")
