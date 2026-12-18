local dir = "extensions/PF1-Map-Geometry-Manager/src/scripts/"
local function load(name,file)
    local env = setmetatable({}, {__index=_G})
    _G[name] = env
    setfenv(assert(loadfile(dir..file..".lua")),env)()
    return env
end
load("MGTravel","travel")
load("MGPlans","plans")
local G,R = load("MGGrid","grid"),load("MGRegistry","registry")
local Cover = load("MGCover","cover")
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
R.flush(4)
assert(b.status=="valid" and a.status=="pending")
R.flush(5)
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
do
    -- A nested object's ID, scale or empty matrix must not stand in for
    -- the layer's own transform, even if it precedes the layer fields.
    local function layers(parent,child)
        return parse("<layers><layer><id>1</id>"..parent.."</layer>"
            .."<layer><id>2</id><parentid>1</parentid>"..child
            .."<occluders><occluder><points>5,-2,6,-3</points></occluder></occluders></layer></layers>")
    end
    local nested="<stamps><stamp><id>99</id><position>70,-13</position><scale>2</scale></stamp></stamps>"
    local first=assert(layers(nested,"")).segments[1]
    assert(first.ax==5 and first.ay==2)
    local affine="<matrix>1,0,0,0,0,1,0,0,0,0,1,0,50,-100,0,1</matrix>"
    local noise="<effect><matrix/><disablewalls/></effect>"
    local transformed=assert(layers(noise..affine,"<transform><matrix>2,0,0,0,0,2,0,0,0,0,1,0,0,0,0,1</matrix></transform>"))
    first=transformed.segments[1]
    assert(first.ax==60 and first.ay==104 and first.bx==62 and first.by==106)
    assert(#assert(layers("<disablewalls/>","<matrix>invalid</matrix>")).segments==0)
    local rejected,err=layers("<matrix>1,2,3</matrix>","")
    assert(not rejected and err:find("layer 1") and err:find("matrix") and err:find("1,2,3"))
    assert(not layers("","<matrix>1,0,0,1,0,1,0,0,0,0,1,0,0,0,0,1</matrix>"))
    assert(not layers("","<matrix>broken</matrix>"))
    local cave='<root version="5.1"><image type="image"><layers><layer><id>7</id>'
        ..'<matrix>1,0,0,0,0,1,0,0,0,0,1,0,600,-600,0,1</matrix>'
        ..'<occluders>'..string.rep('<occluder><points>-100,40,-10,-60</points></occluder>',714)
        ..'</occluders></layer></layers></image></root>'
    local parsed=assert(W.parse(cave))
    assert(#parsed.segments==714 and parsed.transformed==1)
    local last=parsed.segments[714]
    assert(last.ax==500 and last.ay==560 and last.bx==590 and last.by==660)
    local pre=assert(W.parse('<root version="4.5"><image type="image">'..xml..'</image></root>'))
    assert(pre.segments[1].ax==0 and pre.segments[1].ay==0)
end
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

-- PF1 cover, directed from the attacker. Do not combine sight lines from
-- different origins. A covered target remains attackable but cannot provoke.
m=map("corner",12,12)
local attacker=put(m,"reach",1,1,1,"friend",20)
local victim=put(m,"victim",4,1)
assert(API.registerReaction("reach","guard"))
local function cover(opt) return assert(API.cover(m.id,"reach","victim",opt)) end
local function threatened()
    local found=API.threats(m.id,victim.cells,true)
    local marked=false
    for _,cell in ipairs(API.reach("reach","active").cells) do
        if cell.x==4 and cell.y==1 then marked=true end
    end
    assert(marked==(found.reach~=nil))
    return marked
end
local function departure()
    return API.traceMovement("victim",{p(4,1),p(5,1)}).exposure.reach
end
assert(cover().kind=="none" and threatened() and departure())
R.geometry(m,{wall(3,0,3,1.4)})
local shot=cover()
assert(shot.kind=="none" and shot.visible==4 and shot.origin.x==2 and shot.origin.y==2 and threatened())
R.geometry(m,{wall(3,0,3,1.55)})
shot=cover()
assert(shot.kind=="partial" and shot.visible==3 and shot.ac==2 and shot.reflex==1)
assert(not threatened() and not departure())
assert(not G.clear(m,attacker,victim,"effect") and API.measure(m.id,"reach","victim","effect"))
local hit=C.evaluate(m,attacker,options(0,0,20,20,1),{victim}).targets.victim
assert(hit[1].available and hit[1].cover.kind=="partial" and hit[3].cover.kind=="partial")
R.geometry(m,{wall(3,0,3,1.8)})
shot=cover()
assert(shot.visible==2 and shot.kind=="cover" and shot.ac==4 and shot.reflex==2 and not threatened())
-- Two incomplete origins whose union could see all corners.
R.geometry(m,{wall(3,1.46,3,1.54)})
assert(cover().kind=="partial" and not threatened())
R.geometry(m,{wall(3,0,3,3)})
assert(cover().kind=="total" and not API.measure(m.id,"reach","victim","effect"))
assert(not threatened() and not departure())
assert(not C.evaluate(m,attacker,options(0,0,20,20,1),{victim}).targets.victim[3].available)
-- An off-center slit between two segments exposes no corner, yet still
-- permits a normal attack. Closing it must invalidate the ray cache.
for _,horizontal in ipairs({false,true}) do
    local function slit(x,y,u,v)
        if horizontal then return wall(y,x,v,u) end
        return wall(x,y,u,v)
    end
    local destination=horizontal and p(1,4) or p(4,1)
    R.geometry(m,{slit(3,0,3,1.135),slit(3,1.14,3,3)})
    local slitShot=API.cover(m.id,"reach",destination)
    assert(slitShot.kind=="cover" and slitShot.visible==0 and API.measure(m.id,"reach",destination,"effect"))
    assert(not API.threats(m.id,{destination},true).reach)
    R.geometry(m,{slit(3,0,3,1.14),slit(3,1.14,3,3)})
    assert(not API.measure(m.id,"reach",destination,"effect"))
end
-- Shared edge, parallel edge, then a short wall clipping adjacent lines.
R.geometry(m,{wall(2,0,2,3)})
assert(Cover.test(m,attacker,p(2,1)).kind=="total")
R.geometry(m,{wall(1,2,3,2)})
assert(Cover.test(m,attacker,p(2,1)).kind=="none")
R.geometry(m,{wall(2,1.5,2,2)})
local adjacent=Cover.test(m,attacker,p(2,1))
assert(adjacent.adjacent and adjacent.rays>4 and adjacent.kind=="cover")
assert(Cover.test(m,attacker,p(2,1),{ranged=true}).kind=="partial")
assert(not API.threats(m.id,{p(2,1)},true).reach)

-- Allies, enemies, neutral bodies, and a target's own occupied squares.
R.geometry(m,{})
local screen=put(m,"screen",2,1,1,"friend")
shot=cover()
assert(shot.kind=="cover" and shot.softAlly and not shot.softOther and shot.hard=="none")
assert(shot.ac==4 and shot.reflex==0 and not threatened() and not departure())
assert(cover({ignoreAllies=true}).kind=="none")
attacker=put(m,"reach",1,1,1,"friend",20,{enabled=true,active=1,ignoreAllies=true})
assert(cover().softAlly and cover().kind=="none" and threatened() and departure())
put(m,"foeScreen",3,1)
assert(cover().softAlly and cover().softOther and cover().kind=="cover" and not threatened())
local buildsBefore=G.measurements().reachBuilds
put(m,"foeScreen",6,6)
assert(threatened() and G.measurements().reachBuilds==buildsBefore)
put(m,"foeScreen",3,1,1,"neutral")
assert(cover().softOther and not threatened())
R.remove("foeScreen")
assert(threatened())
R.geometry(m,{wall(3,0,3,1.55)})
assert(cover().hard=="partial" and not threatened())
R.remove("screen")
R.geometry(m,{})
-- A large creature may choose a clear occupied square. A rear corner
-- shooting through its own body must never be the winning origin.
local big=put(m,"big",5,5,2,"friend",20)
local largeTarget=put(m,"largeTarget",9,5,2,"foe")
R.geometry(m,{wall(8,0,8,6.4)})
shot=API.cover(m.id,"big","largeTarget",{limit=20})
assert(shot.kind=="none" and shot.target.y==6 and shot.origin.x==7)
assert(API.threats(m.id,largeTarget.cells,false).big)
assert(not API.cover(m.id,"big","largeTarget",{limit=-1}))
assert(select(2,API.cover(m.id,"big","largeTarget",{limit=5}))=="out of range")
R.geometry(m,{wall(7,0,7,12)})
assert(API.cover(m.id,"big","largeTarget").kind=="total")
assert(not API.threats(m.id,largeTarget.cells,false).big)
Session.IsHost=false
assert(not API.cover(m.id,"big","largeTarget"))
Session.IsHost=true
print("Passed corner choice, partial, total, adjacent, large, ally and enemy cover checks")
