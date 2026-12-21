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
local m=R.register({id="screens",bounds={left=0,top=0,right=30,bottom=30}})
local function put(id,x,y,f,size)
    return R.put({id=id,token=id,map=m.id,x=x,y=y,faction=f,size=size or 1,base=5},0,nil,true)
end
local a=put("a",1,1,"friend")
local b=put("b",5,2,"foe")
local function wall(x,y,z)
    R.geometry(m,{{ax=x,ay=y,bx=x,by=z}})
end
local function shot(opt) return assert(A.cover(m.id,a,b,opt or {ranged=true})) end
-- Pipe an earlier cover.lua into this test to compare wall-only behaviour.
if arg[1]=="compare" then
    local old=setmetatable({},{__index=_G})
    setfenv(assert(loadstring(io.read("*a"))),old)()
    R.remove("a")
    R.remove("b")
    local n=0
    for i=1,30 do
        local x=2+(i%5)*.6
        wall(x,i%4*.45,i%7*.52+1)
        for size=1,2 do
            local source=G.point(1,1,size)
            for y=0,5 do
                local target=G.point(3+i%4,y,3-size)
                for _,ranged in ipairs({true,false}) do
                    local opt={ranged=ranged}
                    local prior,current=old.test(m,source,target,opt),MGCover.test(m,source,target,opt)
                    if ranged then
                        assert((prior.kind=="total")==(current.kind=="total"))
                    else
                        for _,k in ipairs({"hard","kind","visible","rays","reflex","ac"}) do
                            assert(prior[k]==current[k],k)
                        end
                    end
                    n=n+1
                end
            end
        end
    end
    print(n,"wall-only comparisons passed")
    return
end
if arg[1]=="bench" then
    put("screen",3,2,"friend")
    wall(4,1.98,2.02)
    local times={}
    for k=1,5 do
        collectgarbage()
        G.reset()
        local start=os.clock()
        for i=1,1000 do
            assert(shot().kind=="partial")
            assert(shot({ranged=true,ignoreAllies=true}).kind=="partial")
            assert(A.measure(m.id,a,b,"effect"))
        end
        times[k]=(os.clock()-start)*1000
    end
    table.sort(times)
    print("2000 cover + 1000 effect, median ms",times[3],"index queries",G.measurements().indexQueries)
    return
end
local function check(hard,soft,kind,ac,reflex,melee)
    local r=shot()
    assert(r.hard==hard and r.soft==soft and r.kind==kind,table.concat({r.hard,r.soft,r.kind},"/"))
    assert(r.ac==ac and r.reflex==reflex and not r.trace)
    assert(A.measure(m.id,a,b,"effect")== (hard~="total"))
    assert(shot({}).kind==(melee or kind)) -- nonadjacent melee
    return r
end
local function flags(ally,other,hard,ignore,all)
    local r=shot({ranged=true,trace=true,ignoreAllies=ignore,ignoreSoft=all})
    for _,v in ipairs(r.trace) do
        if v.x==2 and v.y==1 and v.u==5 and v.v==3 then
            assert(v.eligible and v.hardBlocked==hard)
            assert(v.softAllyBlocked==ally and v.softOtherBlocked==other)
            assert(v.blocked==(hard or (not all and (other or (ally and not ignore)))))
            return r
        end
    end
    error("missing ray")
end
check("none","none","none",0,0)
wall(4,1.98,2.02)
check("partial","none","partial",2,1)
wall(4,0,2.4)
check("cover","none","cover",4,2)
wall(4,0,6)
check("total","none","total")
R.geometry(m,{})
put("ally",3,2,"friend")
local partial=check("none","partial","partial",2,0)
assert(partial.softVisible==3 and partial.softRays==4 and partial.combinedVisible==3)
assert(flags(true,false,false,true).kind=="none")
wall(4,2.3,2.4) -- creature before wall
local same=flags(true,false,true)
assert(same.combinedVisible==3 and same.visible==3 and same.softVisible==3)
check("partial","partial","partial",2,1)
wall(2.5,1.32,1.35) -- wall before creature
flags(true,false,true)
wall(4,1.98,2.02)
local split=check("partial","partial","partial",2,1,"cover")
assert(split.visible==3 and split.softVisible==3 and split.combinedVisible==2)
local wallsOnly=shot({ranged=true,ignoreSoft=true})
assert(wallsOnly.kind=="partial" and wallsOnly.soft=="partial" and wallsOnly.combinedVisible==3)
assert(A.attackEligibility(a,b,{type="ranged",ignoreSoft=true}).effective.cover=="partial")
put("other",4,2,"foe")
wall(2.5,1.32,1.35)
flags(true,true,true,true,true)
R.geometry(m,{})
assert(flags(true,true,false,true).kind~="none")
assert(flags(true,true,false,false,true).kind=="none")
R.remove("other")
wall(12,8,9)
assert(A.measure(m.id,a,b,"effect"))
local lines,epoch=m.lines,m.epoch
assert(lines["corners/1,1"]~=nil and shot().kind=="partial")
put("ally",9,9,"friend")
check("none","none","none",0,0)
assert(m.lines==lines and m.epoch~=epoch and lines["corners/1,1"]~=nil)
local hits=G.measurements().hits or 0
assert(A.measure(m.id,a,b,"effect") and G.measurements().hits==hits+1)
R.geometry(m,{})
put("ally",3,1,"friend",2)
check("none","cover","cover",4,0)
local shifted=assert(A.attackEligibility(a,b,{type="ranged",position={x=1,y=8},targetPosition={x=5,y=8}}))
assert(shifted.geometry.cover.kind=="none" and a.y==1 and b.y==2 and m.occupied["3,1"].ally)
R.remove("ally")
for x=2,4 do
    for y=1,2 do put("screen"..x..y,x,y,"foe") end
end
assert(check("none","cover","cover",4,0).exposed==0)
wall(4,2.3,5)
assert(check("partial","cover","cover",4,1).exposed==0)
wall(4,0,6)
check("total","cover","total")
R.geometry(m,{})
local adjacent=A.cover(m.id,a,"screen22",{trace=true})
assert(adjacent.adjacent and adjacent.soft=="none" and adjacent.kind=="none")
for _,v in ipairs(adjacent.trace) do
    if v.eligible then assert(not v.softAllyBlocked and not v.softOtherBlocked) end
end
a=put("a",10,10,"friend",2)
b=put("b",17,11,"foe",3)
check("none","none","none",0,0)
put("large",13,10,"foe",4)
check("none","cover","cover",4,0)
print("Unified cover, per-ray flags, filters, movement, hypothetical positions and footprints passed")
