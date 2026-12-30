-- Columns: mixed, run, direct ms, tactical ms, searches, states, cover calls, uncached area samples, flank checks.
local dir="extensions/PF1-Map-Geometry-Manager/src/"
for name,file in assert(io.open(dir.."extension.xml")):read("*a"):gmatch('<script name="(.-)" file="(.-)"') do
 local env=setmetatable({},{__index=_G}); _G[name]=env; setfenv(assert(loadfile(dir..file)),env)()
end
Session={IsHost=true,RulesetName=arg[1]=="3.5E" and "3.5E" or "PFRPG"}
DataCommon={isPFRPG=function() return Session.RulesetName=="PFRPG" end}
local G,R,A=MGGrid,MGRegistry,PF1MapGeometry
local weapon=DataCommon.isPFRPG() and "Longbow" or {name="Longbow",increment=100,kind="projectile"}
local profiles={{id="blade",type="melee",max=10},{id="bow",type="ranged",increment=30,increments=5}}
for _,mixed in ipairs({false,true}) do
 local m=R.register({id=tostring(mixed),grid=50,units=5,bounds={left=0,top=0,right=24,bottom=24}})
 local function actor(id,x,y,z,side)
    R.put({map=m.id,id=id,token=id,x=x,y=y,z=mixed and z*10 or 0,base=10,size=1,faction=side or "friend"},0,nil,true)
 end
 actor("a",5,5,0); actor("b",6,5,5,"foe"); actor("c",7,5,15); actor("d",13,6,20,"foe"); actor("screen",9,6,0)
 A.registerReaction("b","leave",true,{index=true})
 local path={G.point(5,5),G.point(5,6),G.point(5,7)}
 local opts={speed=20,targets={"b","d"},profiles=profiles,objectives={}}
 for _,target in ipairs(opts.targets) do for _,p in ipairs(profiles) do
  for _,policy in ipairs({"normal","safe"}) do
   table.insert(opts.objectives,{id=target..p.id..policy,target=target,profile=p.id,movement="normal",threatPolicy=policy})
  end
 end end
 for run=0,5 do
    collectgarbage("collect"); G.reset()
    local start=G.clock()
    for i=1,200 do
        assert(A.attackEligibility("a","b",{type="melee"}))
        assert(A.attackEligibility("a","d",{type="ranged",position={x=4+i%3,y=5}}))
        assert(A.rangedAttack("a","d",weapon))
        assert(A.threats(m.id,path,true,{mover="a"}))
        assert(A.validatePath("a",path).valid)
    end
    local middle=G.clock()
    for i=1,10 do assert(A.tacticalSearch("a",opts).status=="feasible") end
    local t=G.measurements()
    if run>0 then print(m.id,run,string.format("%.2f %.2f",middle-start,G.clock()-middle),t.searches,t.states,t.coverEvaluations,t.areaSamples or 0,t.flankChecks) end
 end
end
