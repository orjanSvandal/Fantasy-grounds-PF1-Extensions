-- Standalone v1 plus planning suite, shared by CI and development.
local dir="extensions/PF1-Map-Geometry-Manager/src/"
local manifest=assert(io.open(dir.."extension.xml")):read("*a")
for name,file in manifest:gmatch('<script name="(.-)" file="(.-)"') do
    local env=setmetatable({}, {__index=_G})
    _G[name]=env
    setfenv(assert(loadfile(dir..file)),env)()
end
Session={IsHost=true}
local G,R,A=MGGrid,MGRegistry,PF1MapGeometry
local p,key=G.point,G.key
local id="plans"
local m=R.register({id=id,bounds={left=0,top=0,right=18,bottom=14}})
local function put(name,x,y,n,f,r)
    return R.put({map=id,id=name,token=name,x=x,y=y,size=n or 1,base=r or 5,faction=f or "foe"},0,nil,true)
end
local function wall(x,y,y2,open)
    R.geometry(m,{{ax=x,ay=y,bx=x,by=y2,open=open}})
end
local a=put("npc",2,4)
local t=put("target",8,4,1,"friend")
local b=put("partner",9,4)
local o={speed=30,targets={"target"},profiles={
    {id="a",type="melee",max=5},{id="b",type="melee",min=10,max=10},
    {id="r",type="ranged",increment=10,increments=4},
    {id="s",type="ranged",increment=20,increments=3,maxRange=30,requireSight=true}},
    combinations={{id="mix",components={"a","b","r","s"}}},steps=true,charges=true}
local function evaluate()
    local report,err=A.evaluateProfiles(a.id,o)
    assert(report,err)
    return report
end
local function at(list,x,y,mode)
    for _,r in ipairs(list) do
        if r.destination.x==x and r.destination.y==y and (not mode or r.mode==mode) then return r end
    end
end
local function firstCharge()
    return assert(A.chargeOptions(a.id,o)).charges[1]
end
G.reset()
local r=evaluate()
assert(G.measurements().searches==2 and A.isCurrent(r))
local row=r.stationary.targets.target
assert(row.distance==30 and #row.valid==2 and not row.combinations.mix.all)
assert(row.profiles.r.increment==3 and row.profiles.r.penalty==-4 and row.profiles.s.penalty==-2)
assert(#r.steps==8 and at(r.steps,1,3).cost==5 and at(r.steps,3,4).targets.target.profiles.r.valid)
assert(not at(r.steps,1,4).targets.target.profiles.s.valid)
assert(r.charges[1].available and r.charges[1].destination.x==7 and r.charges[2].destination.x==6)
assert(r.charges[1].cost==25 and r.charges[1].targets.target.profiles.a.flanking.partners.partner)
local close=assert(at(r.positions,7,4,"normal"))
local reach=assert(at(r.positions,6,4,"safe"))
assert(close.targets.target.profiles.a.valid and not close.targets.target.profiles.b.valid)
assert(not reach.targets.target.profiles.a.valid and reach.targets.target.profiles.b.valid)
assert(#A.candidatePath(r,reach)==5)
assert(A.flanking("npc","target",{position=p(7,4)}).flanking)
assert(not A.flanking("npc","target",{position=p(7,4),min=10,max=10}).flanking)
assert(not A.flanking("npc","target",{position=p(7,4),partners={}}).flanking)
assert(not A.flanking("npc","target",{position=p(7,4),partnerRanges={partner={min=10,max=10}}}).flanking)
assert(not m.allies.partner and not m.allies.npc)
local h=A.hypothetical("npc",p(1,4),o)
assert(h.actor.id==a.id and h.actor.faction=="foe" and h.actor.size==1)
assert(not h.occupied[key(2,4)].npc and h.occupied[key(1,4)].npc and m.occupied[key(2,4)].npc)
assert(A.measure(id,h.actor,"target","distance")==35 and A.cover(id,h.actor,"target").kind=="none")
assert(h.targets.target.profiles.r.cover.kind=="none" and #h.reach.raw>0)
assert(not A.hypothetical("npc",p(8,4),o))
o.searches=r.searches
o.maxCandidates=2
local again=assert(A.attackPositions("npc",o))
assert(#again.positions==4 and G.measurements().searches==2)
assert(A.registerReaction("target","opp"))
assert(not A.isCurrent(r) and not A.attackPositions("npc",o) and not A.candidatePath(r,reach))
assert(not A.reconstruct(r.searches.normal,p(4,4)))
o.searches,o.maxCandidates=nil,nil
o.profiles[5]=o.profiles[1]
assert(not A.evaluateProfiles("npc",o))
o.profiles[5]=nil
-- Elevation is independent of planar distance. Two spaced guards at
-- different heights can control the same ground cell but only one can react.
do
    m.grid=50
    local function place(id,x,y,faction,feet)
        return R.put({id=id,map=m.id,token=id,x=x,y=y,size=1,faction=faction,base=10,z=feet*10},0,nil,true)
    end
    place("low",2,2,"friend",-5)
    place("high",2,6,"friend",20)
    A.registerReaction("low","leave")
    A.registerReaction("high","leave")
    local route={p(2,4),p(3,4)}
    for _,z in ipairs({-20,-15,0,5,10,20,30,35,60}) do
        a=place("npc",2,4,"foe",z)
        local v=assert(A.validatePath("npc",route))
        local low,high=math.abs(z+5)<=10,math.abs(z-20)<=10
        assert(v.valid and v.exposure.low and v.exposure.high)
        assert((v.movementExposure.low~=nil)==low and (v.movementExposure.high~=nil)==high)
        assert(v.transitions[1].fromHeight==z)
        local traced=assert(A.traceMovement("npc",route))
        assert((traced.movementExposure.low~=nil)==low and (traced.transitions[1].movementExposure.high~=nil)==high)
        assert(A.validatePath("npc",route,{safe=true}).valid==(not low and not high))
        local path=assert(A.path("npc",route[2],5))
        assert(path.exposure.low and (path.movementExposure.low~=nil)==low)
        assert((A.path("npc",route[2],5,{safe=true})~=nil)==(not low and not high))
        assert(not next(A.validatePath("npc",route,{type="step"}).movementExposure))
        assert(not next(A.validatePath("npc",route,{type="teleport"}).movementExposure))
    end
    local high=evaluate()
    local projected=assert(A.hypothetical("npc",{x=3,y=4,elevation=0},o))
    assert(projected.targets.target.profiles.r.distance==25 and projected.targets.target.profiles.r.valid)
    assert(high.stationary.targets.target.profiles.r.distance==75 and high.stationary.targets.target.distance==30)
    assert(high.stationary.targets.target.profiles.r.reason=="range")
    assert(not at(high.positions,3,4,"safe"))
    -- Use a longer range to isolate the movement exposure check at 60 ft.
    o.profiles[3].increments=10
    local report=evaluate()
    o.profiles[3].increments=4
    local row=assert(at(report.positions,3,4,"safe"))
    assert(row.exposure.high and not next(row.movementExposure) and not row.attackExposure.high)
    assert(A.threats(id,{p(2,4)},true).low)
    assert(not report.charges[1].available and report.charges[1].reason=="no direct attack position")
    local seen
    A.subscribe("height",function(e) seen=e end)
    place("npc",3,4,"foe",0)
    assert(seen.fromHeight==60 and seen.toHeight==0 and not next(seen.movementExposure))
    local continuation
    local function suspend(e,resume)
        assert(e.fromHeight==60 and not next(e.movementExposure))
        continuation=resume
        return "suspend"
    end
    a=place("npc",2,4,"foe",60)
    local _,job=A.executeMovement("npc",route,{safe=true,before=suspend})
    assert(job.status=="suspended")
    place("high",2,6,"friend",55)
    assert(continuation(true) and job.status=="interrupted" and job.reason=="threatened or pending")
    local previousCommit=MGNative.commitStep
    MGNative.commitStep=function(old,q)
        place("npc",q.x,q.y,"foe",60)
        return true
    end
    local _,done=A.executeMovement("npc",route,{before=function(e)
        assert(e.movementExposure.high and not e.movementExposure.low)
    end})
    assert(done.status=="completed" and seen.movementExposure.high and not seen.movementExposure.low)
    assert(seen.transitions[1].fromHeight==60 and seen.exposure.low)
    MGNative.commitStep=previousCommit
    A.subscribe("height",nil)
    a=place("npc",2,4,"foe",0)
    R.remove("low")
    R.remove("high")
    print("Passed elevation bands, departure height, safe paths and independent attack exposure")
end
-- A pending guard must withhold every safe result until its index is ready.
put("guard",4,2,1,"friend",5)
A.registerReaction("guard","leave")
local guard=R.put({id="guard",token="guard",map=id,x=4,y=3,size=1,faction="friend",base=5},5)
local waiting=evaluate()
assert(waiting.freshness=="pending" and waiting.safeUnavailable=="pending threats")
assert(not waiting.searches.safe and waiting.searches.normal)
assert(not A.reachable("npc",30,{safe=true}) and not A.path("npc",p(7,4),30,{safe=true}))
local original=A.evaluate("npc",{speed=30,meleeMax=5,targets={"target"}})
assert(#original.targets.target==12 and original.targets.target[2].reason=="pending threats")
R.complete(guard)
assert(not A.isCurrent(waiting))
local exposed=evaluate()
assert(exposed.charges[1].movementExposure.guard.leave)
assert(at(exposed.positions,7,4,"normal").movementExposure.guard.leave)
for _,r in ipairs(exposed.positions) do
    if r.mode=="safe" then assert(not next(r.movementExposure)) end
end
local wide=A.attackPositions("npc",{double=true,speed=30,profiles=o.profiles,targets=o.targets})
local detour=assert(at(wide.positions,7,4,"safe"))
assert(detour.kind=="double" and detour.cost>25 and detour.targets.target.profiles.a.flanking.flanking)
assert(A.validatePath("npc",A.candidatePath(wide,detour),detour.options).valid)
R.remove("guard")
-- A friendly screen changes the cover and range penalty by firing position.
put("screen",5,4)
local shots=evaluate()
assert(shots.stationary.targets.target.profiles.r.cover.softAlly)
local clearShot=assert(at(shots.positions,6,4,"normal")).targets.target.profiles.r
assert(clearShot.cover.kind=="none" and clearShot.penalty==0)
R.remove("screen")
local function checkStep()
    return assert(A.fiveFootSteps("npc",o))
end
a=put("npc",7,4)
local step=checkStep()
assert(not at(step.steps,8,4))
local leaving=at(step.steps,6,4)
assert(leaving.exposure.target.opp and not next(leaving.movementExposure))
assert(step.stationary.targets.target.profiles.r.attackExposure.target.opp)
assert(not next(step.stationary.targets.target.profiles.a.attackExposure))
assert(not firstCharge().available)
a=put("npc",6,4)
assert(firstCharge().reason=="charge too short")
a=put("npc",2,4)
o.maximum=20
assert(firstCharge().reason=="movement budget exceeded")
o.maximum=nil
put("body",4,4)
assert(not firstCharge().available and A.path("npc",p(7,4),30))
R.remove("body")
wall(4,3,6)
assert(not firstCharge().available and A.path("npc",p(7,4),60))
assert(not A.validatePath("npc",{p(2,4),p(3,4),p(3,5)},{type="charge"}).valid)
wall(3,2,7)
assert(not at(checkStep().steps,3,4))
wall(3,2,7,true)
assert(at(checkStep().steps,3,4) and firstCharge().available)
assert(A.setTerrainProvider(id,function(_,x,y) return x==3 and y==4 and 2 or 1 end))
assert(not firstCharge().available and not at(checkStep().steps,3,4))
local weighted=A.path("npc",p(3,4),10)
assert(weighted.cost==10 and weighted.terrainStatus=="known" and A.isCurrent(weighted))
assert(A.validatePath("npc",{p(2,4),p(3,4)},{requireTerrain=true}).cost==10)
A.setTerrainProvider(id,function() error("offline") end)
assert(not A.isCurrent(weighted) and A.path("npc",p(3,4),10).terrainStatus=="unavailable")
A.setTerrainProvider(id,nil)
assert(A.path("npc",p(3,4),10).terrainStatus=="assumed")
o.requireTerrain=true
assert(#checkStep().steps==0 and not firstCharge().available)
assert(not A.path("npc",p(3,4),10,{requireTerrain=true}))
o.requireTerrain=nil
a=put("npc",2,4,2)
put("block",4,5)
assert(not at(checkStep().steps,3,4) and not firstCharge().available)
R.remove("block")
assert(firstCharge().destination.x==6)
b=put("partner",10,4,2)
t=put("target",8,4,2,"friend")
assert(A.flanking("npc","target",{position=p(6,4)}).flanking)
wall(10,0,13)
assert(not A.flanking("npc","target",{position=p(6,4)}).flanking)
R.geometry(m,{})
local path={p(2,4,2),p(3,4,2),p(4,4,2),p(5,4,2)}
assert(A.validatePath(a.id,path,{}).cost==15)
assert(not A.validatePath(a.id,path,{budget=10}).valid)
assert(A.validatePath(a.id,path,{nextOnly=true}).cost==5)
assert(not A.validatePath(a.id,{p(2,4,2),p(5,4,2)}).valid)
assert(A.validatePath(a.id,{p(2,4,2),p(5,4,2)},{type="teleport"}).valid)
-- A deterministic adapter exercises the real registry and continuations.
MGNative.commitStep=function(old,q)
    a=put(old.id,q.x,q.y,old.size)
    return true
end
local ev,completed,phases={},{},{}
A.subscribe("exact",function(e) ev[#ev+1]=e end)
A.subscribeMovement("stages",function(stage,mid) phases[#phases+1]=stage end)
local function finish(s) completed[#completed+1]=s.status end
local resume
local function pause(e,go)
    if e.index==2 then resume=go; return "suspend" end
end
local mid,status=A.executeMovement("npc",path,{budget=20,delayMs=0,before=pause,context={test=1}},finish)
assert(status.status=="suspended" and #ev==1 and a.x==3 and #ev[1].departed==2)
assert(ev[1].exact and ev[1].type=="normal" and ev[1].movementID==mid and ev[1].context.test==1)
assert(A.validatePath("npc",path,{start=2}).cost==10)
assert(not A.executeMovement("npc",{p(3,4,2),p(4,4,2)}))
assert(resume(true) and not resume(true))
assert(#ev==3 and ev[2].transitionID~=ev[3].transitionID and status.cost==15 and status.remaining==5)
assert(#status.completedPath==4 and #completed==1 and status.status=="completed")
assert(phases[1]=="planned" and phases[#phases]=="completed")
local function wait(e,go) resume=go; return "suspend" end
local function start()
    local mid,s=A.executeMovement("npc",{p(5,4,2),p(6,4,2)},{before=wait,type="step"},finish)
    assert(mid and s.status=="suspended")
    return mid,s
end
mid,status=start()
assert(A.cancelMovement(mid) and status.status=="cancelled" and not resume(true) and a.x==5)
mid,status=start()
wall(7,0,12)
resume(true)
assert(status.status=="interrupted" and a.x==5)
R.geometry(m,{})
mid,status=start()
put("occupant",7,5)
resume(true)
assert(status.status=="interrupted" and a.x==5)
R.remove("occupant")
local alive=true
mid,status=A.executeMovement("npc",{p(5,4,2),p(6,4,2)},{allowed=function() return alive end,before=wait})
alive=false
resume(true)
assert(status.status=="interrupted")
mid,status=A.executeMovement("npc",{p(5,4,2),p(6,4,2)},{type="step"})
assert(status.status=="completed" and ev[#ev].type=="step" and not next(ev[#ev].movementExposure))
a=put("npc",5,4,2)
mid,status=start()
R.remove("npc")
assert(status.status=="interrupted" and not resume(true))
R.geometry(m,{},"unavailable")
assert(not A.evaluateProfiles("partner",o) and not A.validatePath("partner",{p(10,4)}))
Session.IsHost=false
assert(not A.cancelMovement(mid) and not A.fiveFootSteps("partner",o))
Session.IsHost=true
print("Passed profiles, reuse, candidate routes, large flanks, steps, charge, terrain and continuations")
