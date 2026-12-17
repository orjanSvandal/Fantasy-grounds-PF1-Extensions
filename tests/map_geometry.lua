local dir = "extensions/PF1-Map-Geometry-Manager/src/scripts/"
local function load(name,file)
    local env = setmetatable({}, {__index=_G})
    _G[name] = env
    setfenv(assert(loadfile(dir..file..".lua")),env)()
    return env
end
local G,R = load("MGGrid","grid"),load("MGRegistry","registry")
local p,k = G.point,G.key
local function map(id,w,h)
    return R.register({id=id,bounds={left=0,top=0,right=w or 50,bottom=h or 50}})
end
local function wall(x,y,u,v,open)
    return {ax=x,ay=y,bx=u,by=v,door=open~=nil,open=open}
end
local function put(m,id,x,y,n,f,base,c,now,steps)
    return assert(R.put({map=m.id,id=id,token=id,x=x,y=y,size=n or 1,
        faction=f or "foe",base=base or 5,config=c},now or 0,steps))
end
local function len(t) local n=0; for _ in pairs(t) do n=n+1 end; return n end
local m,m2 = map("floor"),map("tower")
for _,n in ipairs({1,2,3,4,6}) do
    local a = put(m,"body",2,2,n)
    assert(#a.cells==n*n and len(m.occupied)==n*n)
    assert(G.distance(m,a,p(9,2,2))==(8-n)*5)
    assert(not select(2,G.placement(m,{size=1},2,2)))
    assert(not next(m2.occupied))
end
local a = put(m,"body",2,2,2)
local window = wall(4,1,4,6)
window.sight=false
R.geometry(m,{window})
assert(G.clear(m,a,p(5,2),"sight") and not G.clear(m,a,p(5,2),"effect"))
assert(not G.placement(m,a,3,2) and G.placement(m,a,2,2))
assert(G.blocked(m,2,2,3,3,"move",2))
assert(not G.blocked(m,2,2,1,3,"move",2))
assert(G.clear(m2,a,p(5,2),"effect"))
R.geometry(m,{wall(4,3,4,4)})
assert(G.clear(m,a,p(5,2),"effect"))
R.remove(a.id)
local cfg = {enabled=true,active=1,{mode="add",value=5,minimum=10},{mode="static",value=15}}
local function ally(x,y,now) return put(m,"pc",x,y,1,"friend",5,cfg,now) end
R.geometry(m,{wall(5,0,5,20,false)})
a=ally(4,4)
assert(a.minimum==10 and a.effective==10 and #a.raw==16 and #a.geometric<#a.raw)
local far=put(m,"far",30,30,1,"friend")
assert(#far.geometric==8)
local builds=G.measurements().reachBuilds
R.geometry(m,{wall(5,0,5,20,true)})
assert(#a.geometric==16 and G.measurements().reachBuilds==builds+1)
R.geometry(m,{wall(5,0,5,20,false)})
R.geometry(m,{wall(12,0,12,20,false)})
assert(#a.geometric==16 and G.measurements().reachBuilds==builds+3)
cfg.active=2
a=ally(4,4)
assert(a.effective==15)
local b=put(m,"pc2",5,4,1,"friend")
assert(len(R.lookup(m,{p(5,5)}))==2)
a=ally(5,5,1)
b=put(m,"pc2",5,3,1,"friend",5,nil,2)
a=ally(6,5,4)
assert(a.status=="pending" and not a.geometric and #a.raw>0)
R.flush(7)
assert(b.status=="valid" and a.status=="pending")
R.flush(9)
assert(a.status=="valid")
local disabled=put(m,"off",11,11,1,"friend",5,{enabled=false,active=1})
assert(disabled.status=="disabled" and #disabled.raw==0 and m.occupied[k(11,11)].off)
print("Passed footprint, wall, map, profile, reach index and debounce checks")
local P=load("MGPath","path")
m=map("path",10,10)
a=put(m,"walker",1,1)
local function path(x,y,budget,safe)
    return P.find(m,a,p(x,y),budget or 200,{safe=safe})
end
assert(path(2,2).cost==5 and path(3,3).cost==15 and path(4,4).cost==20)
assert(not path(3,3,10))
m.terrain[k(2,1)]=2
assert(path(2,1).cost==10 and path(2,1).distance==5)
m.terrain={}
R.geometry(m,{wall(3,0,3,10,false)})
assert(not path(4,1) and not P.spread(m,a,p(4,1),100))
R.geometry(m,{wall(3,0,3,10,true)})
assert(path(4,1).cost==15)
R.geometry(m,{wall(3,0,3,3),wall(3,4,3,10)})
assert(P.spread(m,a,p(4,1),100)>15 and path(4,1).cost>15)
a=put(m,"walker",0,1,2)
assert(not path(4,1))
R.geometry(m,{wall(3,0,3,3),wall(3,5,3,10)})
assert(path(4,1))
m=map("lane",9,1)
a=put(m,"walker",0,0)
put(m,"pal",2,0)
assert(path(4,0) and not path(2,0))
put(m,"enemy",5,0,1,"friend")
assert(not path(6,0))
m=map("threat",12,8)
a=put(m,"walker",1,2)
local guard=put(m,"guard",4,3,1,"friend")
guard.registrations.hit=true
assert(path(3,2,10,true))
assert(path(7,2,30).exposure.guard.hit)
assert(not path(7,2,30,true) and not next(path(7,2,50,true).exposure))
local event
R.listeners.test=function(e) event=e end
local oldBuilds=G.measurements().reachBuilds
a=put(m,"walker",7,2,1,nil,nil,nil,0,{p(2,2),p(3,2),p(4,2),p(5,2),p(6,2)})
assert(event.exact and #event.path==7 and event.exposure.guard.hit)
a=put(m,"walker",1,2)
assert(not event.exact and not next(event.exposure))
a=put(m,"walker",2,1,2)
a=put(m,"walker",3,1,2)
assert(#event.departed==2 and #event.entered==2 and not next(event.exposure))
a=put(m,"walker",4,1,2)
assert(event.exposure.guard.hit and G.measurements().reachBuilds==oldBuilds)
R.listeners.test=nil
print("Passed movement, exposure, navigation, terrain and spread checks")
local C=load("MGCombat","combat")
m=map("combat",15,12)
a=put(m,"npc",3,3)
local target=put(m,"target",8,3,1,"friend")
local t2=put(m,"other",9,8,1,"friend")
local function options(speed,lo,hi,inc,n)
    return {speed=speed,meleeMin=lo,meleeMax=hi,increment=inc,increments=n}
end
local function combat(opt)
    local report=assert(C.evaluate(m,a,opt,{target,t2}))
    assert(#report.targets.other==12)
    return report.targets.target
end
local o=combat(options(20,0,5,10,4))
for i=1,12 do
    assert(o[i].available and #o[i].path>=1 and o[i].remaining>=0,i)
end
assert(o[1].cost==20 and o[3].cost==0 and o[3].increment==3 and o[3].penalty==-4)
assert(o[5].targetDistance==5 and o[7].targetDistance==40)
assert(o[9].targetDistance==5 and o[11].targetDistance>o[7].targetDistance)
o=combat(options(10,10,10,0,0))
assert(o[1].reason=="needs more movement" and o[3].reason=="disabled")
o=combat(options(20,10,10,5,1))
assert(o[1].targetDistance>=10 and o[1].cost==15 and o[3].targetDistance==5)
a=put(m,"npc",7,3)
target.registrations.aoo=true
o=combat(options(5,0,0,10,1))
assert(o[1].reason=="disabled" and o[4].attackExposure.target.aoo and not next(o[4].exposure))
assert(o[4].cost==0 and o[8].cost==0 and o[7].cost==5)
a=put(m,"npc",3,3)
R.geometry(m,{wall(5,0,5,7)})
o=combat(options(10,0,5,50,2))
assert(not o[3].available and o[9].available and o[9].destination.y>3)
R.geometry(m,{wall(5,0,5,12)})
o=combat(options(30,0,5,50,2))
assert(o[1].reason=="unreachable" and o[3].reason=="unreachable" and not o[9].available)
print("Passed all twelve combat objectives, detours and attack exposure checks")
Session={IsHost=true}
local API=load("PF1MapGeometry","api")
local W=load("MGWalls","walls")
local function parse(content)
    return W.parse('<root version="4.6"><image type="image">'..content..'</image></root>')
end
local xml='<layers><layer><id>7</id><matrix>1,0,0,0,0,1,0,0,0,0,1,0,50,-100,0,1</matrix><occluders><occluder><points>0,0,0,-100</points><allow_vision/><window/></occluder><occluder><points>0,-100,0,-150</points><door/><open/></occluder><occluder><points>0,-150,100,-150</points><allow_move/></occluder></occluders></layer></layers>'
local data=assert(parse(xml))
local s=data.segments
assert(#s==3 and s[1].ax==50 and s[1].ay==100 and s[1].by==200)
assert(not s[1].sight and s[1].move and s[1].effect and s[2].open and s[2].door)
assert(s[3].sight and not s[3].effect and not s[3].move)
assert(not parse("<occluders><unknown/></occluders>"))
assert(#parse("<uselos>off</uselos>").segments==0)
assert(#parse("<layers/>").segments==0)
assert(not parse(xml:gsub("1,0,0,0","invalid")))
assert(not API.getActor("absent") and not API.measure(m.id,a.id,disabled.id))
assert(API.nearby(m.id,a.id,30).target==25 and API.occupants(m.id,p(8,3)).target)
assert(#API.intersections(m.id,a,target,"effect")==1)
local rows=API.batch(m.id,a.id,{target.id,p(3,4),"unknown"})
assert(rows[1].distance==25 and not rows[1].effect and rows[2].sight and rows[3].error)
R.geometry(m,{})
local stats=G.measurements().reachBuilds
assert(API.registerReaction(target.id,"second",{foo=123}))
assert(API.unregisterReaction(target.id,"aoo"))
assert(API.threats(m.id,{p(7,3)},true).target.second.foo==123)
assert(#API.reach(target.id,"active").cells>0)
assert(API.unregisterReaction(target.id,"second"))
assert(#API.reach(target.id,"active").cells==0 and G.measurements().reachBuilds==stats)
assert(API.evaluate(a.id,{speed=10,targets={target.id},increment=50,increments=2,maxRange=0}).targets.target[3].reason=="disabled")
local destinations=API.reachable(a.id,10,{minimum=5})
assert(not API.reconstruct(destinations,a) and API.reconstruct(destinations,p(4,3)).cost==5)
R.geometry(m,{},"export failed")
assert(not API.path(a.id,p(4,3),10) and API.measure(m.id,a,target,"effect")==nil)
assert(API.reach(target.id).status=="unavailable")
Session.IsHost=false
assert(not API.getMap(m.id) and not API.reach(a.id) and not API.subscribe("x",print))
Session.IsHost=true
print("Passed exported occluder, API, registration and authority checks")
R.geometry(m,{})
assert(API.registerReaction("target","swing"))
local samples={}
for x=5,11 do samples[#samples+1]=p(x,2) end
local traced=assert(API.traceMovement("npc",samples))
assert(traced.exposure.target.swing and #traced.transitions==6 and traced.exact)
assert(not API.traceMovement("npc",{p(5,2),p(11,2)}))
assert(not API.measure(m.id,a.id,target.id,"native"))
local from=put(m,"transfer",1,2,2,"friend")
local dest=put(m2,"transfer",2,1,2,"friend")
assert(not m.actors.transfer and m2.actors.transfer==dest and not m.occupied[k(1,2)])
R.remove("transfer")
assert(not R.actors.transfer)
