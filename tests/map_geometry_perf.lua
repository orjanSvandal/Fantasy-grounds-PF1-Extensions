-- Deterministic workload, no platform-specific time threshold.
local function module(name,file)
    local env=setmetatable({},{__index=_G})
    _G[name]=env
    setfenv(assert(loadfile("extensions/PF1-Map-Geometry-Manager/src/scripts/"..file..".lua")),env)()
    return env
end
Session={IsHost=true}
module("MGTravel","travel")
module("MGPlans","plans")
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

-- Compare equally bounded searches on this host. Integrated
-- position reports include the stationary option, steps and charges.
local profiles={{id="close",type="melee",max=5},{id="pole",type="melee",min=10,max=10},
    {id="short",type="ranged",increment=30,increments=5},
    {id="long",type="ranged",increment=100,increments=10}}
for _,limit in ipairs({8,0}) do
    local durations={}
    for i=1,5 do
        G.reset()
        local begin=G.clock()
        local report=assert(A.evaluateProfiles("npc",{speed=30,profiles=profiles,steps=true,charges=true,
            maxCandidates=limit>0 and limit or nil,combinations={{id="pair",components={"close","pole"}}}}))
        durations[i]=G.clock()-begin
        assert(#report.targets==5 and G.measurements().searches==2)
        if i==5 then
            table.sort(durations)
            local v=G.measurements()
            print(string.format("profiles cap %d | %d positions | median %.2f ms | final run %.2f ms | search %.2f ms | inspection %.2f ms | flank %.2f ms",
                limit,#report.positions,durations[3],v.profilesMs,v.pathMs,v.attackPositionsMs,v.flankMs or 0))
            for _,k in ipairs({"searches","states","distances","lineQueries","coverChecks","flankChecks","candidateHits","locationHits","hits"}) do
                print(k,v[k] or 0)
            end
        end
    end
end
local bench=R.register({id="demo",bounds=m.bounds})
local segments={}
for i=1,714 do
    local x,y=i%28*2.8,math.floor(i/28)*3
    segments[i]={ax=x,ay=y,bx=x+.9,by=y+.5}
end
R.geometry(bench,segments)
local function place(x,n,max)
    return R.put({map="demo",id="move",x=x,y=40,size=n,token="move",faction="friend",base=max},0,nil,true)
end
for _,v in ipairs({{1,5},{1,20},{2,20},{2,40}}) do
    local samples={}
    for i=1,51 do
        local stamp=G.clock()
        place(40+i%2,v[1],v[2])
        samples[i]=G.clock()-stamp
    end
    table.sort(samples)
    print(string.format("714 segments | size %d | reach %d | update median %.3f ms p95 %.3f ms",v[1],v[2],samples[26],samples[49]))
end
-- Exact host dispatcher, replacing only the native token adapter.
MGNative={commitStep=function(actor,q)
    R.put({map=actor.map,id=actor.id,x=q.x,y=q.y,size=actor.size,token=actor.token,faction="foe",base=10},0,nil,true)
    return true
end}
G.reset()
local stamp=G.clock()
for i=1,100 do
    local a=A.getActor("npc")
    local endX=a.x==40 and 42 or 40
    local _,s=A.executeMovement("npc",{G.point(a.x,40),G.point(41,40),G.point(endX,40)},{budget=10,delayMs=0})
    assert(s.status=="completed")
end
print(string.format("200 validated transitions incl registry and callbacks %.3f ms, %.3f ms each",(G.clock()-stamp),(G.clock()-stamp)/200))

module("MGTactical","tactical")
local objectives={}
for _,policy in ipairs({"normal","safe"}) do
    for i=1,5 do
        for _,f in ipairs(profiles) do
            for _,cover in ipairs({"none","any"}) do
                objectives[#objectives+1]={id=tostring(#objectives+1),target="pc"..i,profile=f.id,
                    threatPolicy=policy,cover=cover,goal=f.type=="ranged" and "closest" or "minimum"}
            end
        end
    end
end
for _,cap in ipairs({1,5,0}) do
    local times={}
    for i=1,5 do
        G.reset()
        local begin=G.clock()
        local report=assert(A.tacticalSearch("npc",{speed=30,profiles=profiles,objectives=objectives,maxUniqueResults=cap>0 and cap or nil}))
        times[i]=G.clock()-begin
        assert(report.status=="feasible",report.reason)
        if i==5 then
            table.sort(times)
            local v=G.measurements()
            assert(v.searches<=2)
            print(string.format("5 targets x 4 profiles | limit %d | objectives %d | actions %d | searches %d | states %d | cover %d | all cover calls %d | flank %d | median %.2f ms",cap,#report.objectives,#report.results,v.searches,v.states,v.coverChecks or 0,v.coverEvaluations or 0,v.flankChecks or 0,times[3]))
        end
    end
end
