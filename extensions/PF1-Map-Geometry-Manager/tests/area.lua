-- Run from the repository root with Lua 5.1. Pass bench for performance measurements.
local src="extensions/PF1-Map-Geometry-Manager/src/"
local function loadScript(path)
    local env=setmetatable({},{__index=_G})
    setfenv(assert(loadfile(path)),env)()
    return env
end
for name,file in assert(io.open(src.."extension.xml")):read("*a"):gmatch('<script name="(.-)" file="(.-)"') do
    _G[name]=loadScript(src..file)
end
Session={IsHost=true}
local R,A,G=MGRegistry,PF1MapGeometry,MGGrid
local m=R.register({id="screens",bounds={left=0,top=0,right=30,bottom=120}})
local function put(id,x,y,f,size)
    return R.put({id=id,token=id,map=m.id,x=x,y=y,faction=f,size=size or 1,base=5},0,nil,true)
end
local a=put("a",1,1,"friend")
local b=put("b",5,2,"foe")
local function wall(x,y,z)
    R.geometry(m,{{ax=x,ay=y,bx=x,by=z}})
end
local function shot(opt) return assert(A.cover(m.id,a,b,opt or {ranged=true})) end
if arg[1]=="bench" then
    b=put("b",14,6,"foe")
    put("friend",8,5,"friend")
    put("enemy",11,7,"foe")
    wall(12,5.8,6.4)
    local opt={ranged=true}
    for _,n in ipairs({1,100,1000}) do
        local times={}
        for k=1,5 do
            collectgarbage()
            m.areaCache=nil -- cold start for each run
            G.reset()
            local start=os.clock()
            for i=0,999 do
                local j=i%n
                local q={x=j%10,y=math.floor(j/10),size=1,id=a.id,faction=a.faction}
                assert(MGCover.test(m,q,b,opt))
            end
            times[k]=(os.clock()-start)*1000
        end
        table.sort(times)
        local stats=G.measurements()
        print(n,"positions",times[3],"ms",stats.areaHits or 0,"hits",stats.indexQueries or 0,"wall checks")
    end
    return
end
-- A single screen moves one cell, leaving the same two corners clear.
b=put("b",7,3,"foe")
put("screen",5,2,"friend")
local heavy=shot()
put("screen",6,2,"friend")
local thin=shot()
assert(heavy.combinedVisible==2 and thin.combinedVisible==2)
assert(heavy.kind=="cover" and thin.kind=="partial" and thin.exposed==10 and thin.samples==16)
assert(thin.reflex==0 and shot({ranged=true,ignoreAllies=true}).kind=="none")
R.remove("screen")
-- Two blocked corners in both layouts. Quarter centres tie, so sample 4x4.
b=put("b",6,1,"foe")
wall(5.99,0,1.25)
local light=shot()
assert(light.kind=="partial" and light.ac==2 and light.reflex==1)
assert(light.visible==2 and light.exposed==12 and light.samples==16)
wall(5.99,0,1.5)
local half=shot()
assert(half.kind=="cover" and half.ac==4 and half.reflex==2)
assert(half.visible==light.visible and half.exposed==8 and half.samples==16)
assert(half.origin.y~=light.origin.y)
G.reset()
for i=1,100 do assert(shot().kind=="cover") end
assert(G.measurements().areaHits==100 and not G.measurements().areaSamples)
local hard=m.areaCache.hard
put("screen",3,1,"friend")
local mixed=shot()
assert(m.areaCache.hard==hard and mixed.softAlly and mixed.exposed<=mixed.hardExposed)
assert(mixed.exposed<=mixed.softExposed and mixed.reflex==2)
assert(shot({ranged=true,ignoreAllies=true}).exposed==half.exposed)
assert(shot({ranged=true,ignoreSoft=true}).kind==half.kind)
wall(5.99,0,3)
assert(shot().kind=="total" and m.areaCache.hard~=hard)
assert(not A.measure(m.id,a,b,"effect"))
R.geometry(m,{})
assert(shot().kind=="cover" and shot().reflex==0 and A.measure(m.id,a,b,"effect"))
put("screen",9,9,"friend")
assert(shot().kind=="none")
-- Identical queries at a hypothetical position share a result, not the
-- real actor's result. Old source and target footprints cannot screen it.
local opt={type="ranged",position={x=1,y=9},targetPosition={x=14,y=9}}
G.reset()
local preview=A.attackEligibility(a,b,opt)
assert(preview.geometry.cover.kind=="cover" and preview.geometry.cover.softAlly)
assert(A.attackEligibility(a,b,opt).geometry.cover.kind=="cover" and G.measurements().areaHits==1)
assert(shot().kind=="none" and a.y==1 and b.y==1)
R.remove("screen")
assert(A.attackEligibility(a,b,opt).geometry.cover.kind=="none")
-- Every centre clear, but the top edge remains screened.
b=put("b",6,1,"foe",2)
wall(5.99,0,1.25)
local edge=shot()
assert(edge.kind=="partial" and edge.exposed==4 and edge.samples==4 and edge.visible<16)
wall(5.99,0,2)
local large=shot()
assert(large.kind=="cover" and large.rays==16 and large.exposed*2==large.samples)
b=put("b",6,1,"foe",3)
local huge=shot()
assert(huge.kind=="partial" and huge.exposed==6 and huge.samples==9 and huge.rays==36)
assert(shot({ranged=true,limit=25}).rays==36)
assert(not A.cover(m.id,a,b,{ranged=true,limit=15}))
R.geometry(m,{})
put("screen",5,2,"foe")
local screened=shot()
assert(screened.kind=="cover" and screened.softOther and screened.reflex==0)
assert(shot({ranged=true,ignoreAllies=true}).kind=="cover")
-- Fresh view excludes the hidden screen even if a host cache was copied.
local view={}
for k,v in pairs(m) do view[k]=v end
view.occupied={}
assert(MGCover.test(view,a,b,{ranged=true}).kind=="none" and shot().kind=="cover")
G.reset()
assert(MGCover.test(m,a,b,{ranged=true,any=true}))
assert(A.measure(m.id,a,b,"effect"))
assert(shot({}).kind=="none") -- reach may select one clear cell
assert(not G.measurements().areaSamples and not G.measurements().areaHits)
R.remove("screen")
b=put("b",4,1,"foe")
R.geometry(m,{{ax=3,ay=0,bx=3,by=1.135},{ax=3,ay=1.14,bx=3,by=3}})
assert(shot().kind=="cover" and shot().visible==0 and A.measure(m.id,a,b,"effect"))
print("Ranged area, origins, footprints, filters, sparse views, caches, gap and boolean queries passed")
