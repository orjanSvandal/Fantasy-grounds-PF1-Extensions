-- Deterministic workload, no platform-specific time threshold.
local function module(name,file)
    local env=setmetatable({},{__index=_G})
    _G[name]=env
    setfenv(assert(loadfile("extensions/PF1-Map-Geometry-Manager/src/scripts/"..file..".lua")),env)()
    return env
end
Session={IsHost=true}
local G,R=module("MGGrid","grid"),module("MGRegistry","registry")
module("MGCover","cover")
module("MGPath","path")
module("MGCombat","combat")
local A=module("PF1MapGeometry","api")
local m=R.register({id="arena",bounds={left=0,top=0,right=80,bottom=80}})
local walls={}
for i=0,99 do
    local x,y=3+i%10*8,2+math.floor(i/10)*8
    walls[#walls+1]={ax=x,ay=y,bx=x,by=y+3}
end
R.geometry(m,walls)
local function put(id,x,y,side)
    return R.put({id=id,map=m.id,x=x,y=y,size=1,token=id,faction=side or "foe",base=10},0)
end
local start=G.clock()
local ids={}
for i=1,99 do
    ids[i]="foe"..i
    put(ids[i],i%10*6,math.floor(i/10)*2)
end
put("npc",40,40)
ids[100]="npc"
for i=1,5 do
    put("pc"..i,32+i*3,45+i%2,"friend")
    A.registerReaction("pc"..i,"test")
end
local init=G.clock()-start
start=G.clock()
for i=1,1000 do put("foe1",6+i%2,0) end
local move=G.clock()-start
assert(G.measurements().reachBuilds==5)
start=G.clock()
for i=1,10 do assert(#A.batch(m.id,"pc1",ids)==100) end
local batch=G.clock()-start
local times={}
for i=1,9 do
    start=G.clock()
    local report=assert(A.evaluate("npc",{speed=30,meleeMax=5,increment=80,increments=10}))
    times[i]=G.clock()-start
    assert(#report.order==5 and #report.targets.pc1==12 and report.targets.pc1[3].available)
end
assert(G.measurements().searches==18)
table.sort(times)
print(string.format("105 actors, 100 walls | init %.2f ms | 1k moves %.2f ms | 1k triples %.2f ms | combat median %.2f ms max %.2f ms",init,move,batch,times[5],times[9]))
for k,v in pairs(G.measurements()) do print(k,v) end
