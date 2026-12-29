local add,ct,events,m=dofile("extensions/PF1-Map-Geometry-Manager/tests/token_fixture.lua")
local A,R,G=PF1MapGeometry,MGRegistry,MGGrid
local point=G.point
DB.getParent=function(field) return field.parent end
DB.getOwner=function(n) return n.owner end
DB.setValue=function(n,k,_,v)
    if n[k]==v then return end
    n[k]=v
    if events[k] then events[k]({parent=n}) end
end
DB.getChildren=function(n,k) return n[k] or {} end
CombatManager.getCombatantNodes=function() return ct end
ActorManager.getRecordType=function(c) return c.sheet and "charsheet" or "npc" end
ActorManager.getCreatureNode=function(c) return c.sheet or c end
local function actor(id,x,y,n,pc,speed)
    add(id,x,y,n)
    local c=ct[id]
    if pc then c.sheet={path="charsheet."..id,owner="Alice",["speed.final"]=speed,["speed.special"]="swim 15 ft."}
    else c.speed=speed.." ft., fly 70 ft. (good)" end
    c.name="Same name"
    c.reach=n*5
    events.onAdd(c.token)
    return R.actors[id]
end
local function drag(a,x,y)
    local n=a.size
    a.instance.setPosition(m.ox+(x+n/2)*m.grid,m.oy+(y+n/2)*m.grid)
end
local r,h
for i=0,3 do
    local y=1+5*i
    r=actor("r"..i,3,y,1,i%2==1,20)
    h=actor("h"..i,2,y,2,i>=2,40)
    ct[r.id].initresult=15
    assert(not A.setMount(r,"on",r))
    assert(A.setMount(r,"select",h).selected==h.id)
    assert(A.setMount(r,"on").mounted and A.shareMount(r,h))
    assert(not A.setMount(h,"on",r) and not A.setMount(h,"select",r))
    assert(A.mountedTurn(h).initiative==15 and ct[h.id].initresult==15 and not A.mountedTurn(r).sharedTurn)
    assert(A.mountedMovement(r).speed==40 and A.mountedMovement(h).id==h.id)
    assert(A.mountedMovement(r).modes[i>=2 and "swim" or "fly"]==(i>=2 and 15 or 70))
    assert(ct[r.id].space==10 and ct[r.id].reach==5 and r.px==h.px and r.py==h.py)
    assert(A.mountedStatus(r).native.size==2 and A.mountedStatus(r).effective.size==2)
    assert(#A.squares(m.id,r)==4 and #A.reach(r,"raw").cells<#A.reach(h,"raw").cells)
    local projected=assert(A.hypothetical(r,{x=6,y=y,elevation=15},{}))
    local body=projected.occupied[MGGrid.key(6,y)][h.id]
    assert(body.x==6 and MGGrid.bottom(m,body)==15+MGGrid.bottom(m,h)-MGGrid.bottom(m,r) and h.x==2,
        "projected mount must follow the rider without moving the live body")
    local p=point(2,y+1)
    assert(A.occupants(m.id,p)[r.id] and A.occupants(m.id,p)[h.id])
    assert(m.occupied[G.key(2,y)][h.id] and not m.occupied[G.key(2,y)][r.id])
    assert(A.nativeOverlaps(r)[h.id] and A.nativeOverlaps(h)[r.id])
    assert(A.setMount(r,"off").selected==h.id and r.size==1 and r.x==3)
    assert(A.setMount(r,"on").mounted)
end
DB.setValue(ct[h.id],"space","number",15)
assert(r.size==3 and h.size==3 and #A.squares(m.id,r)==9 and r.px==h.px)
DB.setValue(ct[r.id],"space","number",10)
assert(ct[r.id].space==15 and ct[r.id].mg_saved_space==10)
assert(A.setMount(r,"off") and r.size==2 and ct[r.id].space==10)
DB.setValue(ct[h.id],"space","number",10)
DB.setValue(ct[r.id],"space","number",5)
r,h=R.actors[r.id],R.actors[h.id]
assert(A.setMount(r,"on"))
assert(#A.overlappingPairs(m.id)==4 and #A.overlappingPairs(m.id,true)==1)
assert(not A.setMount("r0","on",h))
local spare=actor("spare",15,16,1,false,60)
assert(not A.setMount(r,"on",spare) and A.shareMount(r,h))
assert(A.measure(m.id,r,spare,"distance")==60)
local src=actor("src",0,16,1,false,30)
local function shot(a,b) return assert(A.cover(m.id,a,b,{ranged=true})) end
assert(shot(r,spare).kind=="none" and shot(src,r).kind=="none")
assert(shot(src,spare).softAlly)
R.geometry(m,{{ax=7,ay=10,bx=7,by=23,move=true,effect=true}})
assert(shot(r,spare).kind=="total")
R.geometry(m,{})
local count,before=0,0
A.subscribe("pair",function(e)
    count=count+1
    assert(e.members[r.id] and e.members[h.id] and r.x==h.x)
end)
A.beforeMovement("pair",function(e)
    before=before+1
    assert(e.members[r.id] and e.members[h.id])
    assert(not A.setMount(h,"off") and not A.setMount(r,"off"))
end)
local old=assert(A.reachable(r,30))
drag(r,3,16)
assert(not A.isCurrent(old) and count==1 and h.x==3 and r.x==3)
drag(h,4,16)
assert(count==2 and A.mountedStatus(r).native.x==4 and A.mountedMovement(h).spent==10)
events.onMove(r.instance)
assert(count==2)
local path=assert(A.path(r,point(6,16),30))
local _,result=A.executeMovement(r,path.path,{delayMs=0})
assert(result.status=="completed",result.reason)
assert(count==4 and before==2 and h.x==6 and A.mountedMovement(r).remaining==20)
assert(not A.path(h,point(11,16),50))
assert(A.resetMountedMovement(h,nil,"swim").remaining==15)
DB.setValue(ct[r.id],"active","number",1)
DB.setValue(ct[r.id],"initresult","number",18)
assert(ct[h.id].initresult==18)
h.instance.fail=true
drag(r,8,16)
assert(h.x==6 and A.mountedStatus(r).native.x==6 and count==4)
h.instance.fail=false
print("Four PC/NPC combinations, independent reach, occupancy, cover, linked movement and shared budget passed")

local function teleport(ids,x,y)
    return assert(A.executeTeleport({anchor=ids[1],tokens=ids,position={x=x,y=y}}))
end
local joint=teleport({h,r},8,16)
assert(joint.status=="completed" and A.shareMount(r,h) and joint.tokens[2].actual.x==8)
assert(teleport({h},9,16).status=="invalid" and A.shareMount(r,h))
r.instance.fail=true
assert(teleport({h,r},11,16).status=="failed" and A.shareMount(r,h) and h.x==8)
r.instance.fail=false
assert(teleport({r},12,16).status=="completed" and not A.shareMount(r,h) and h.x==8 and r.x==12)
assert(count==4 and before==2 and r.size==1)
assert(teleport({h},11,16).status=="invalid")
drag(h,11,16)
assert(A.setMount(r,"on").mounted)
local split=A.executeTeleport({anchor=h,tokens={h,r},destinations={[h]={x=8,y=16},[r]={x=13,y=16}}})
assert(split.status=="completed" and not A.shareMount(r,h) and r.x==13 and h.x==8)
assert(A.setMount(r,"select",spare))
drag(r,15,16)
assert(A.setMount(r,"on").mounted and A.shareMount(r,spare))
assert(A.setMount(r,"remove") and not A.mountedStatus(r).selected)
print("Joint, rejected, rollback, independent and split teleportation passed")

-- Optional path to an independent Initiative Nanny checkout. Test the
-- actual callbacks when provided, without redistributing external code.
local starts,ends={},{}
CombatManager.getCustomSort=function() end
CombatManager.CT_COMBATANT_PATH="combattracker.list.*"
CombatManager.getSortedCombatantList=function() return {ct[h.id],ct[r.id]} end
CombatManager.isActorToSkipTurn=function() return false end
CombatManager.onTurnStartEvent=function(n) starts[#starts+1]=n end
CombatManager.onTurnEndEvent=function(n) ends[#ends+1]=n end
StringManager={split=function(s) return {s} end,contains=function(t,v)
    for _,w in ipairs(t) do if v==w then return true end end
end}
EffectManager={getEffectTargets=function() return {} end,parseEffect=function(s) return {s} end,
    hasEffect=function(n,key) return CombatManagerTF.getEffect(n,{key})~=nil end,
    addEffectByTable=function(n,e)
        local effect={parent=n,label=e.sName,source_name=e.sSource,isactive=1}
        n.effects=n.effects or {}
        n.effects.share=effect
        return effect
    end}
DB.deleteNode=function(e) assert(e.mg_share==r.id); e.parent.effects.share=nil end
if arg[1] then
    CombatManagerTF=setmetatable({},{__index=_G})
    setfenv(assert(loadfile(arg[1].."/scripts/manager_combat_tf.lua")),CombatManagerTF)()
    CombatManagerTF.onInit()
end
A.subscribe("pair",nil)
A.beforeMovement("pair",nil)
drag(r,9,16)
assert(A.setMount(r,"on",h))
if arg[1] then
    assert(A.mountedTurn(r).sharedTurn)
    assert(CombatManagerTF.calculateInit(ct[h.id])==18)
    assert(CombatManager.isActorToSkipTurn(ct[h.id]) and not CombatManager.isActorToSkipTurn(ct[r.id]))
    assert(#starts==1 and starts[1]==ct[h.id])
    CombatManager.onTurnEndEvent(ct[r.id])
    assert(#ends==2 and ends[1]==ct[h.id] and ends[2]==ct[r.id])
    print("Initiative Nanny source, linked override, skip, start and both end callbacks passed")
end
R.drop(m.id)
m=R.register({id=m.id,grid=50,ox=7,oy=11,bounds=m.bounds})
events.onAdd(h.instance)
events.onAdd(r.instance)
r,h=R.actors[r.id],R.actors[h.id]
assert(A.shareMount(r,h) and #A.squares(m.id,r)==4)
events.onDelete(h.instance)
assert(not A.mountedStatus(r).mounted and r.size==1 and ct[h.id].initresult==18)
if arg[1] then
    assert(not ct[h.id].effects.share)
    local external=EffectManager.addEffectByTable(ct[h.id],{sName="SHARETURN",sSource=r.id})
    events.onAdd(h.instance)
    h=R.actors[h.id]
    assert(A.setMount(r,"on") and A.mountedTurn(r).sharedTurn)
    assert(A.setMount(r,"off") and ct[h.id].effects.share==external)
end
events.onAdd(h.instance)
h=R.actors[h.id]
local declined=0
Comm.deliverChatMessage=function(_,owner) assert(owner=="Alice"); declined=declined+1 end
local function send(sheet,body)
    sheet.mg_mount_request=body
    MGRide.request({parent=sheet})
end
local sheet=r.record
send(sheet,h.id.."|on|")
send(sheet,r.id.."|select|spare")
assert(declined==2 and not A.shareMount(r,h))
send(sheet,r.id.."|select|"..h.id)
send(sheet,r.id.."|on|")
assert(A.shareMount(r,h))
send(sheet,r.id.."|off|")
assert(not A.shareMount(r,h))
Session.IsHost=false
assert(not A.setMount(r,"on") and not A.mountedStatus(r))
print("Reload, removal, player permissions and retained selection passed")
Session.IsHost=true
local other=actor("different",9,17,1,false,30)
ct[other.id].friendfoe="foe"
events.onAdd(other.instance)
other=R.actors[other.id]
assert(A.setMount(r,"on",h))
assert(A.setMount(r,"on",other) and A.shareMount(r,other) and not A.shareMount(r,h))
assert(#A.reach(other,"raw").cells==8)
assert(A.registerReaction(other,"mount") and A.registerReaction(r,"rider"))
local threat=A.threats(m.id,{point(10,16)},true)
assert(threat[other.id].mount and threat[r.id].rider)
assert(A.resetMountedMovement(other,45))
assert(A.setMountedMode(r,"fly").limit==45)
assert(not A.setMountedMode(r,"dig"))
assert(A.setMount(r,"off"))
assert(A.setMount(r,"on",h))
events.onDelete(other.instance)
local guard=actor("guard",7,16,1,false,30)
ct.guard.friendfoe="foe"
events.onAdd(guard.instance)
assert(A.registerReaction("guard","leave",true,{index=true}))
A.resetMountedMovement(r,40,"land")
local route={point(8,16,2),point(9,16,2)}
local v=assert(A.validatePath(h,route))
assert(v.valid and v.transitions[1].members[r.id].movementExposure.guard and v.transitions[1].members[h.id].movementExposure.guard)
-- Tracing either member must predict the same pair as actual execution.
local lease=assert(A.suppressThreat(m.id,{mover=h.id,source="guard",execution="ride"}))
for _,leader in ipairs({h,r}) do
    local opts={execution="ride"}
    local trace=assert(A.traceMovement(leader,route,opts))
    local expected=assert(A.validatePath(leader,route,opts)).transitions[1]
    assert(trace.members and trace.transitions[1].members==trace.members,"trace dropped mounted pair")
    for _,event in ipairs({trace,expected}) do
        assert(event.movementExposure.guard.leave and event.members[r.id].movementExposure.guard.leave)
        assert(not event.members[h.id].movementExposure.guard)
    end
end
assert(A.releaseSuppression(lease))
local pending
local id,s=A.executeMovement(h,route,{delayMs=0,before=function(e,resume)
    assert(e.members[r.id] and e.members[h.id])
    pending=resume
    return "suspend"
end})
assert(id and s.status=="suspended" and not A.executeMovement(r,route,{}))
assert(pending(true) and s.status=="completed" and not pending(true))
assert(A.mountedMovement(h).spent==5 and A.mountedMovement(r).spent==5)
assert(A.setMountedMode(h,"swim").remaining==35)
for _,t in ipairs({r.instance,h.instance}) do
    t.setHeight=function(z) t.height=z; events.onMove(t) end
end
local prior=h.z
r.instance.setHeight(r.z+50)
assert(h.z==prior+50 and A.mountedMovement(r).spent==5)
local movedMap={path="image.second.image"}
R.register({id=movedMap.path,grid=50,ox=7,oy=11,bounds=m.bounds})
h.instance.getContainerNode=function() return movedMap end
ct[h.id].tokenrefnode=movedMap.path
events.onContainerChanged(h.instance,{path=m.id},h.id)
assert(not A.shareMount(r,h) and not A.setMount(r,"on",h))
MGMounted.removed(h.id,true)
assert(not A.mountedStatus(r).selected)
print("Changing mounts, faction independence, separate AoO exposures, suspended movement, height, map transfer and CT cleanup passed")
