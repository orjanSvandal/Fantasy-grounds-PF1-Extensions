-- Run with Lua 5.1 from the repository root.
local src="extensions/PF1-Map-Geometry-Manager/src/"
local function replay(system)
for name,file in assert(io.open(src.."extension.xml")):read("*a"):gmatch('<script name="(.-)" file="(.-)"') do
    local env=setmetatable({},{__index=_G})
    _G[name]=env
    setfenv(assert(loadfile(src..file)),env)()
end
-- 0.11.0 migration baseline supplement. Keep the original 251b42f replay separate.
Session={IsHost=true,RulesetName=system}
local G,R,A=MGGrid,MGRegistry,PF1MapGeometry
local m
local function map(id)
    m=R.register({id=id,grid=50,units=5,bounds={left=0,top=0,right=50,bottom=50}})
end
local function put(id,x,y,z,n,side,reach,min)
    return R.put({id=id,token=id,x=x,y=y,map=m.id,z=z*10,size=n or 1,base=reach or 5,
        config={active=1,enabled=true,{minimum=min}},faction=side or "friend"},0,nil,true)
end
local function raised(a,z) R.raise(m,a,z*10) end
local function cell(a,p)
    for _,v in ipairs(A.reach(a).cells) do if p.x==v.x and p.y==v.y then return true end end
    return false
end
local function melee(a,b,opt)
    opt=opt or {}
    opt.type="melee"
    return assert(A.attackEligibility(a.id,b.id,opt)).geometry
end
MGGrid.reset()
map("bodies")
for _,n in ipairs({1,2,3,4,6}) do
    local a=put("a",3,3,10,n)
    local t=put("t",3+n,3,10+5*n,1,"foe")
    assert(G.body(m,a)==n*5 and melee(a,t).inReach and melee(t,a).inReach)
    assert(cell(a,t) and A.threats(m.id,A.squares(m.id,t),false).a)
    assert(not melee(a,t,{targetPosition={x=t.x,y=t.y,elevation=15+5*n}}).inReach)
    local snapshot=A.reachable(t,5)
    raised(t,15+5*n)
    assert(not A.isCurrent(snapshot) and not melee(a,t).inReach and not cell(a,t))
    assert(not A.threats(m.id,A.squares(m.id,t),false).a)
    raised(t,10)
    assert(melee(a,t).inReach and cell(a,t))
    if n>1 then
        raised(t,15)
        assert(melee(a,t).distance==5)
    end
end
ActorManager={resolveActor=function(a) return a end}
DB={getValue=function(a,k,d) return a[k] or d end}
for category,h in pairs({f=.5,diminutive=1,Tiny=2.5,small=5,medium=5,L=10,Huge=15,Gargantuan=20,Colossal=30}) do
    assert(MGActorData.creatureHeight({size=category},5)==h)
end
assert(MGActorData.creatureHeight({size="Large"},12)==12)
assert(MGActorData.creatureHeight({type="Huge dragon (tiny)"},5)==15)
DB=nil
local a=put("a",5,5,0,1,"friend",10,10)
local t=put("t",6,5,0,1,"foe")
assert(not melee(a,t).inReach and not cell(a,t))
raised(t,10)
assert(melee(a,t).inReach and cell(a,t))
A.registerReaction(a.id,"leave",true)
local path={G.point(6,5),G.point(7,5)}
assert(A.validatePath(t.id,path).movementExposure.a)
assert(not A.validatePath(t.id,path,{safe=true}).valid)
assert(not A.validatePath(t.id,path,{type="step"}).movementExposure.a)
assert(R.relations(m,{"t"})["a/t"])
local lease=assert(A.suppressThreat(m.id,{source="a",mover="t",execution="acro"}))
assert(A.validatePath(t.id,path,{safe=true,execution="acro"}).valid)
assert(not A.validatePath(t.id,path,{safe=true}).valid)
assert(A.releaseSuppression(lease))
assert(A.traceMovement(t.id,path,{execution="acro"}).movementExposure.a)
raised(t,15)
assert(not R.relations(m,{"t"})["a/t"] and A.validatePath(t.id,path,{safe=true}).valid)
t=put("t",5,5,10,1,"foe")
assert(melee(a,t).cover.kind=="none" and A.cover(m.id,a,t,{ranged=true}).kind=="none")
assert(melee(a,t).inReach and A.threats(m.id,A.squares(m.id,t),true).a)
assert(melee(a,t,{targetPosition={x=7,y=7,elevation=10}}).inReach)
assert(not melee(a,t,{targetPosition={x=8,y=5,elevation=0}}).inReach)
map("flank")
local f=put("left",3,3,0,2)
local b=put("body",5,3,10,1,"foe")
local p=put("right",6,3,10)
assert(melee(f,b).flanking.flanking and A.flanking(f,b).flanking)
raised(p,20)
assert(not melee(f,b).flanking.flanking and not A.flanking(f,b).flanking)
raised(p,15)
assert(melee(f,b).flanking.flanking and not melee(f,b,{position={x=3,y=3,elevation=-5}}).flanking.flanking)
local options={profiles={{id="claw",type="melee",max=5}},targets={"body"}}
assert(A.hypothetical(f,{x=3,y=3,elevation=-5},options).targets.body.profiles.claw.reason=="range")
assert(A.hypothetical(f,{x=3,y=3,elevation=0},options).targets.body.profiles.claw.flanking.flanking)
map("screens")
a=put("archer",1,1,0)
b=put("mark",7,3,0,1,"foe")
local screen=put("screen",5,2,0)
local function shot(ignore) return A.cover(m.id,a,b,{ranged=true,ignoreAllies=ignore}) end
assert(shot().kind=="cover" and shot(true).kind=="none")
local rev=m.revision
raised(screen,10)
assert(shot().kind=="none" and m.revision==rev)
raised(screen,-10)
assert(shot().kind=="none")
raised(screen,0)
raised(a,15)
raised(b,15)
assert(shot().kind=="none")
screen=put("screen",4,1,0,4)
assert(shot().kind~="none")
R.remove(screen.id)
screen=put("screen",5,2,0)
raised(a,0)
assert(shot().kind=="none")
assert(A.attackEligibility(a.id,b.id,{type="ranged",targetPosition={x=b.x,y=b.y,elevation=0}}).geometry.cover.kind=="cover")
raised(b,4)
assert(shot().kind=="partial" and shot().reflex==0 and shot(true).kind=="none")
raised(b,15)
local other=put("second",4,2,5,1,"foe")
assert(shot(true).softOther)
R.geometry(m,{{ax=3,ay=0,bx=3,by=10}})
assert(shot().kind=="total" and not A.measure(m.id,a,b,"effect") and not A.measure(m.id,a,b,"sight"))
raised(a,40)
assert(shot().kind=="total" and not A.measure(m.id,a,b,"effect"))
print("Body dimensions, melee bands, projected flanks, threats, height changes, screens and infinite walls passed")

local counts=G.measurements()
assert(counts.coverEvaluations==70 and counts.areaSamples==82 and counts.flankChecks==29 and counts.reachBuilds==13)
print(system,counts.coverEvaluations,counts.areaSamples,counts.flankChecks,counts.reachBuilds)
end
for _,system in ipairs({"PFRPG","3.5E"}) do replay(system) end
