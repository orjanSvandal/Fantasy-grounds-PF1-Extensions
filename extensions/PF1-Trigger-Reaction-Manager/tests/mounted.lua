-- Run from repo root. Use Geometry's actual token fixture and public API.
local root="extensions/PF1-Trigger-Reaction-Manager/src/"
local function load(name,file)
    local env=setmetatable({},{__index=_G})
    _G[name]=env
    setfenv(assert(loadfile(root..file)),env)()
end
for name,file in assert(io.open(root.."extension.xml")):read("*a"):gmatch('<script name="(.-)" file="(.-)"') do
    load(name,file)
end
local add,ct,events,map=dofile("extensions/PF1-Map-Geometry-Manager/tests/token_fixture.lua")
local g=PF1MapGeometry
DB.getParent=function(n) return n.parent end
DB.getChildren=function(n,k) return n[k] or {} end
DB.setValue=function(n,k,_,v)
    if n[k]==v then return end
    n[k]=v
    if events[k] then events[k]({parent=n}) end
end
CombatManager.getCombatantNodes=function() return ct end
ActorManager.getCTNodeName=function(p) return p end
ActorManager.getCreatureNode=function(a) return a end
ActorManager.hasCT=function(a) return ct[a.path]~=nil end
ActorManager.resolveActor=function(v) return type(v)=="table" and v or ct[v] end
local function actor(id,x,y)
    add(id,x,y,1)
    ct[id].speed="40 ft."
    ct[id].reach=5
    events.onAdd(ct[id].token)
    return id
end
local rider=actor("rider",4,4)
local horse=actor("horse",4,4)
local spare=actor("spare",4,4)
local other=actor("other",7,4)
local pony=actor("pony",7,4)
local enemy=actor("enemy",3,4)
ct[enemy].friendfoe="foe"
events.onAdd(ct[enemy].token)
assert(g.setMount(other,"on",pony))
local count=0
local api=TRRegistry.new({relation=function(_,id) return id==enemy and "enemy" or "ally" end,
    live=function(p) return ct[p]~=nil end,error=error,geometry=TRSpace.geometry,
    count=function() return count end,spend=function() count=count+1 end,reset=function() count=0 end})
TRNative.catalog(api)
TRRecords.conditions(api)
local config=TRRecords.mountedCombat("ride",rider,"attack:weaponlist.ride")
assert(not config.enabled and not config.auto and config.destination=="source")
config.enabled=true
local r=api.register(config)
local e={event="attack",phase="preliminary",source=enemy,target=horse,result="hit"}
local function qualifies(id)
    e.target=id
    return #api.query(e)==1
end
local picker={refreshDisplay=function() end,refreshSourceData=function() end}
local options
picker.initialize=function(_,values) options="|"..values.."|" end
TRSpace.rolePicker(picker,{},"target","All","Self","self","target")
assert(options:find("|owner_mount|") and options:find("|not_source_rider|") and not options:find("|target_mount|"))
assert(not qualifies(horse)) -- overlapping only
assert(g.setMount(rider,"on",horse))
assert(qualifies(horse) and not qualifies(spare) and not qualifies(pony))
e.result="miss"
assert(not qualifies(horse))
e.result="hit"
assert(qualifies(horse))
local token=assert(api.reserve(r,e))
assert(api.consume(token) and count==1 and not qualifies(horse))
api.reset("round")
assert(qualifies(horse))
assert(TRSpace.matchRole("not_owner_mount",pony,r,e))
assert(not TRSpace.matchRole("not_owner_mount",horse,r,e))
assert(TRSpace.resolveRole("target_rider",r,e)==rider)
assert(TRSpace.resolveRole("owner_rider",{owner=horse},e)==rider)
assert(TRSpace.resolveRole("source_mount",r,{source=other})==pony)
assert(TRSpace.resolveRole("source_rider",r,{source=pony})==other)
assert(TRSpace.resolveRole("target_mount",r,{target=rider})==horse)
assert(TRManager.targets({owner=rider,destination="owner_mount"},e)[1]==ct[horse])
assert(TRManager.targets({owner=rider,destination="target_rider"},e)[1]==ct[rider])
assert(api.conditions.actor.test({who="owner_mount",value=horse},r,e))
PF1StatEffects={API_VERSION=1,evaluateCondition=function(text,roles)
    return text=="[OWNER_MOUNT.HD] > 2" and roles.OWNER_MOUNT==ct[horse] and roles.TARGET_RIDER==ct[rider]
end}
assert(api.conditions.powerwords.test({value="[OWNER_MOUNT.HD] > 2"},r,e))
assert(TRSpace.geometry({owner=enemy,endpoint="target_rider",range="static",base=5},e))
assert(g.setMount(rider,"off").selected==horse and not qualifies(horse))
assert(TRSpace.matchRole("not_owner_mount",horse,r,e))
assert(g.setMount(rider,"on",spare) and not qualifies(horse) and qualifies(spare))
assert(g.setMount(rider,"off") and g.setMount(horse,"on",spare))
assert(not qualifies(spare) and TRSpace.resolveRole("target_rider",r,e)==horse)
assert(g.setMount(horse,"off") and g.setMount(rider,"on",horse))
for _,provider in ipairs({false,{version=1}}) do
    PF1MapGeometry=provider
    TRSpace.rolePicker(picker,{},"target","All","Self","self","target")
    assert(options=="|self|")
    TRSpace.rolePicker(picker,{target="owner_mount"},"target","All","Self","self","target")
    assert(options=="|self|owner_mount|")
    assert(not qualifies(horse) and not TRSpace.matchRole("not_owner_mount",pony,r,e))
    local plain=api.register({id="plain",event="attack",phase="preliminary",owner=rider,target="ally",enabled=true})
    assert(api.eligible(plain,e))
    api.remove("plain")
end
PF1MapGeometry=g
assert(qualifies(horse))
print("Dynamic Geometry pairs, exclusions, subjects, targeting, range, round reset and standalone passed")

-- Exercise both member exposures and a single executor continuation.
events.onDelete(ct[spare].token)
local leave={owner=enemy,id="guard",event="movement",phase="leave",costs={aoo=1}}
local offered,waiting={},nil
PF1TR.api={available={movement=true},has=function(_,phase) return phase=="leave" end,
    publish=function(event,done)
        assert(event.candidates.guard and not waiting)
        offered[#offered+1]=event.source
        waiting=done
    end}
TRSpace.sync()
TRSpace.reach(leave,true)
local function move(from,to,kind,conditional)
    local _,s=g.executeMovement(horse,{MGGrid.point(from,4),MGGrid.point(to,4)},{type=kind,delayMs=0,conditional=conditional})
    return s
end
local function decline()
    local cb=assert(waiting)
    waiting=nil
    cb()
end
local state=move(4,5,"normal")
assert(state.status=="suspended" and #offered==1,state.reason)
decline()
assert(state.status=="suspended" and #offered==2)
decline()
assert(state.status=="completed" and #offered==2 and not waiting)
assert(offered[1]==horse and offered[2]==rider)
assert(move(5,4,"step").status=="completed" and move(4,5,"step").status=="completed")
assert(#offered==2)
assert(g.resetMountedMovement(rider,40))
assert(move(5,4,"step").status=="completed")
local one=move(4,5,"normal",function(mover) return mover.id==horse end)
assert(one.status=="suspended" and #offered==3 and offered[3]==rider)
decline()
assert(one.status=="completed" and #offered==3 and not waiting)
TRSpace.disconnect()
assert(g.executeTeleport({anchor=rider,tokens={rider,horse},position={x=9,y=4}}).status=="completed")
assert(qualifies(horse))
events.onDelete(ct[horse].token)
assert(not qualifies(horse))
events.onDelete(ct[rider].token)
assert(not qualifies(horse))
print("Mounted executor, two distinct departures, step exception, joint teleport and removal passed")

-- Exercise the actual Add preset button handler and DB readback.
local rootNode={path="charsheet.demo"}
local saved={path=rootNode.path..".pf1tr.test"}
local picked=false
DB.createChild=function(n) return n==rootNode and {} or saved end
DB.getChildList=function() return {} end
DB.setValue=function(n,key,_,value) n[key]=value end
ActorManager.isOwner=function(n) return n==rootNode end
Interface={openWindow=function(name,node)
    if name=="pf1tr_picker" then
        return {loadOptions=function(title,rows,pick)
            assert(title=="Add Trigger" and #rows==2 and rows[2].label=="Mounted Combat")
            pick(rows[2])
        end}
    end
    assert(name=="pf1tr_edit" and node==saved)
    return {selectAction=function(output) picked=not output end}
end}
load("list","campaign/list.lua")
list.getDatabaseNode=function() return rootNode end
list.choosePreset()
local created=TRRecords.readReaction(saved)
assert(picked and created.target=="owner_mount" and created.costs.round==1 and not created.enabled)
assert(created.mode=="conditional" and created.pass=="miss" and created.fail=="unchanged")
assert(created.outcome=="hit" and created.source=="enemy" and created.destination=="source")

-- Reuse the monorepo attack fixture (including the real Skill Checks
-- and Auto Damage dispatchers). Substitute the preset at registration
-- for the first six Ride trials, retaining the fixture's other cases.
PF1MapGeometry=nil
local init=TRManager.onTabletopInit
local used=false
function TRManager.onTabletopInit()
    init()
    local tr=PF1TR.api
    local register=tr.register
    function tr.register(def)
        if not used and def.id=="ride" then
            used=true
            PF1MapGeometry={version=1,mountedStatus=function(id)
                assert(id==def.owner)
                return {id=id,mount="combattracker.list.mount"}
            end}
            local preset=tr.mountedCombat(def.id,def.owner,def.link)
            preset.enabled=true
            return register(preset)
        end
        PF1MapGeometry=nil
        return register(def)
    end
end
dofile("tests/reaction_links.lua")
assert(used)
print("Preset Ride 28, 24 and 19 against 24 passed")
