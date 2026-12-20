local dir="extensions/PF1-Map-Geometry-Manager/src/"
local manifest=assert(io.open(dir.."extension.xml")):read("*a")
for name,file in manifest:gmatch('<script name="(.-)" file="(.-)"') do
    local env=setmetatable({}, {__index=_G})
    _G[name]=env
    setfenv(assert(loadfile(dir..file)),env)()
end
Session={IsHost=true}
local G,R,A=MGGrid,MGRegistry,PF1MapGeometry
local m=R.register({id="test",bounds={left=0,right=24,top=0,bottom=20}})
local function put(id,x,y,side)
    return R.put({map=m.id,id=id,token=id,x=x,y=y,size=1,base=5,faction=side or "foe"},0,nil,true)
end
local a=put("a",3,5)
local t=put("t",5,5,"friend")
local ally=put("ally",6,5)
local other=put("other",9,8,"friend")
local profiles={{id="sword",type="melee",max=5},{id="bow",type="ranged",increment=10,increments=10},
    {id="axe",type="melee",max=5},{id="sling",type="ranged",increment=15,increments=6}}
local function search(list,limit,states)
    return assert(A.tacticalSearch("a",{speed=30,profiles=profiles,objectives=list,maxUniqueResults=limit,maxStates=states}))
end
local matrix={}
local function add(movement,policy,profile,cover,flank,goal,target)
    matrix[#matrix+1]={id="o"..(#matrix+1),movement=movement,threatPolicy=policy,profile=profile,
        cover=cover,flanking=flank,goal=goal,target=target or "t"}
end
for _,cover in ipairs({"none","partial","any"}) do
    for _,mode in ipairs({"step","normal","double"}) do
        for _,policy in ipairs(mode=="step" and {"normal"} or {"normal","safe"}) do
            for _,flank in ipairs({false,true}) do add(mode,policy,"sword",cover,flank) end
            if mode~="double" then
                for _,goal in ipairs({"minimum","closest","furthest"}) do add(mode,policy,"bow",cover,false,goal) end
            end
        end
    end
end
assert(#matrix==57)
G.reset()
local report=search(matrix)
assert(report.complete and #report.objectives==57 and G.measurements().searches==2)
for i,o in ipairs(report.objectives) do assert(o.status=="feasible",o.id) end
local function single(mode,profile,target,goal)
    return {id=mode,movement=mode,target=target or "t",profile=profile,goal=goal}
end
local step=single("step","sword")
local still=single("stationary","bow")
local move=single("normal","sword")
local duplicate=single("normal","sword");duplicate.id="again"
local branch=single("normal","axe");branch.id="axe"
local order={still,step,move,duplicate,branch}
G.reset()
local one=search(order,1)
assert(#one.results==1 and #one.objectives==1 and not G.measurements().searches)
assert(A.continueTactical(one.context,2).results[2].kind=="step" and not G.measurements().searches)
local full=A.continueTactical(one.context)
assert(#full.results==4 and #full.results[3].objectiveIDs==2)
assert(full.results[3].cost==5 and full.results[3].destination.x==4)
assert(#A.candidatePath(full,full.results[3])==2)
local all=search(order)
assert(all.results[1].id==one.results[1].id and all.results[1].destination.x==one.results[1].destination.x)
local farAttack=single("double","sword","other")
local incremental=search({move,farAttack},1)
local firstCost=incremental.results[1].cost
local explored=incremental.context.trees[1].explored
assert(explored<10)
local extended=A.continueTactical(incremental.context)
assert(#extended.context.trees==1 and extended.context.trees[1].explored>explored)
local fresh=search({move,farAttack})
assert(fresh.results[1].destination.x==extended.results[1].destination.x and firstCost==fresh.results[1].cost)
assert(fresh.results[2].cost==extended.results[2].cost and fresh.results[2].target=="other")
local limited=search({move,still},nil,1)
assert(limited.status=="inconclusive" and limited.reason=="search limit" and not next(limited.results))
move.allOptimal=true
local ties=search({move})
assert(#ties.results==3)
local flank=single("normal","sword")
flank.flanking=true
local f=search({flank}).results[1]
assert(f.partners.ally and f.cover.kind=="none")
local approach=single("double","sword","other","approach")
approach.budget,approach.lookahead=10,40
local future=search({approach}).results[1]
assert(future.future and not future.cover and future.cost<=10 and future.future.cost>10)
local away=single("double",nil,"t","away")
away.targets={"t","other"}
assert(search({away}).results[1].targetDistance>10)
local chargeTarget=put("chargerTarget",3,10,"friend")
local charge=search({single("charge","sword",chargeTarget.id)})
assert(charge.complete and charge.results[1].cost==20 and charge.results[1].kind=="charge")
assert(A.validatePath("a",charge.results[1].path,charge.results[1].options).valid)
R.remove(chargeTarget.id)
local closest=single("normal","bow","t","closest")
local far=single("normal","bow","t","furthest")
far.maxDistance=25
assert(search({closest}).results[1].targetDistance==5 and search({far}).results[1].targetDistance==25)
local impossible=single("stationary","sword")
assert(search({impossible}).status=="impossible")
-- A restricted attack angle should pass partial but fail no-cover.
R.geometry(m,{{ax=4.5,ay=5,bx=4.5,by=5.55}})
local partial=single("stationary","bow")
local checkShot=search({partial}).results[1]
assert(checkShot and checkShot.cover.kind~="none")
partial.cover="none"
assert(search({partial}).status=="impossible")
partial.cover="partial"
assert((search({partial}).status=="feasible")==(checkShot.cover.kind=="partial"))
R.geometry(m,{})
local guard=put("guard",3,4,"friend")
assert(A.registerReaction("guard","hit"))
assert(A.registerReaction("guard","other"))
assert(A.registerReaction("ally","flank"))
local function suppress(o) return assert(A.suppressThreat(m.id,o)) end
local rev=m.revision
local first=suppress({source="guard"})
local second=suppress({source="guard",registration="hit"})
assert(not A.isCurrent(full) and not A.continueTactical(one.context))
assert(not A.executeMovement("a",f.path,f.options))
assert(#A.reach("guard","active").cells==0 and #A.reach("guard").cells>0)
local third=suppress({source="ally"})
assert(search({flank}).results[1].partners.ally)
assert(A.releaseSuppression(first) and not A.releaseSuppression(first))
local path={G.point(3,5),G.point(4,5),G.point(5,6)}
local function check(opt) return assert(A.validatePath("a",path,opt)) end
local v=check({})
assert(v.movementExposure.guard.other and not v.movementExposure.guard.hit)
local skip=suppress({source="guard",initial=true,mover="a"})
v=check({})
assert(not next(v.transitions[1].movementExposure) and v.transitions[2].movementExposure.guard)
assert(not check({safe=true}).valid)
local later=suppress({source="guard",execution="walk",transitions={2}})
assert(check({safe=true,execution="walk"}).valid and not check({safe=true,execution="run"}).valid)
assert(A.path("a",path[3],10,{safe=true,execution="walk"}))
assert(A.releaseSuppression(later) and A.releaseSuppression(skip))
assert(A.releaseSuppression(second) and A.releaseSuppression(third) and rev==m.revision)
local conditional=function(_,g) return g.id=="guard" end
v=check({safe=true,conditional=conditional})
assert(v.valid and v.conditionalExposure.guard.hit and not next(v.movementExposure))
local safe=single("normal","sword");safe.threatPolicy="safe"
assert(search({safe}).status=="impossible")
safe.threatPolicy=conditional
assert(search({safe}).results[1].conditionalExposure.guard.hit)
for _,mode in ipairs({"teleport","step"}) do
    local e=A.validatePath("a",{path[1],path[2]},{safe=true,type=mode,conditional=conditional})
    assert(e.valid and not next(e.conditionalExposure) and not next(e.movementExposure))
end
local during=suppress({source="guard",execution="walk"})
local commits=0
MGNative.commitStep=function(who,p)
    commits=commits+1
    a=put("a",p.x,p.y)
    return true
end
local _,job=A.executeMovement("a",path,{execution="walk",delayMs=0,safe=true,before=function(e)
    assert(not next(e.movementExposure))
end})
assert(job.status=="completed" and commits==2)
A.releaseSuppression(during)
print("Passed 57 tactical criteria, continuation, priority, suppression scopes, conditional safety and execution")
-- Actual adjacent calculation, including a wall entirely inside the target.
local source,target=G.point(1,1),G.point(2,1)
local function rays(label,walls)
    R.geometry(m,walls)
    local trace={}
    local r=MGCover.test(m,source,target,{trace=trace})
    local plain=MGCover.test(m,source,target)
    assert(#trace==16 and r.kind==plain.kind and r.visible==plain.visible and r.rays==plain.rays)
    local rejected,inward,direct=0,0,0
    for _,ray in ipairs(trace) do
        if ray.reason=="origin blocked" and ray.direct then rejected=rejected+1 end
        if not ray.eligible then inward=inward+1 end
        if ray.reason=="wall" then direct=direct+1 end
    end
    print(label,r.kind,r.visible.."/"..r.rays,"inward",inward,"direct",direct,"origin-only",rejected)
    return r,rejected,trace
end
assert(rays("clear",{}).kind=="none")
local hit,denied=rays("target cut",{{ax=2.6,ay=1,bx=2.6,by=1.45}})
assert(hit.kind~="none" and denied==0)
local _,blocked=rays("origin cut",{{ax=1.8,ay=1,bx=1.8,by=1.45}})
assert(blocked>0)
assert(rays("shared boundary",{{ax=2,ay=1,bx=2,by=2}}).kind=="total")
local slit,_,trace=rays("narrow gap",{{ax=2,ay=0,bx=2,by=1.135},{ax=2,ay=1.14,bx=2,by=3}})
assert(slit.kind=="cover" and slit.rays==4 and trace.gap and trace.total==12 and trace.seen==0)
R.geometry(m,{})
local marker=put("marker",1,1,"friend")
local blocker=put("blocker",2,1,"foe")
assert(MGCover.test(m,source,target).kind=="none")
-- Geometry failure and pending actors must stop priority processing.
marker.due=1
local waiting=search(order)
assert(waiting.status=="inconclusive" and waiting.reason=="pending threats" and #waiting.objectives==1)
marker.due=nil
R.geometry(m,{},"unavailable")
assert(search(order).status=="inconclusive")
R.geometry(m,{})
-- Explicit hostile registrations work independently of the default friendly index.
A.registerReaction("blocker","hostile",true,{index=true})
assert(A.threats("test",{source},true).blocker.hostile)
local ctx=A.suppressThreat("test",{mover="marker",initial=true})
assert(not A.threats("test",{source},true,{mover="marker",index=1}).blocker)
assert(A.threats("test",{source},true,{mover="marker",index=2}).blocker)
assert(A.threats("test",{source},true).blocker)
A.releaseSuppression(ctx)
A.unregisterReaction("blocker","hostile")
-- Exercise the GM-only debug renderer and ensure cleanup cannot leave dots.
local widgets={}
marker.instance={addBitmapWidget=function()
    local w={}
    function w.setBitmap() end
    function w.setPosition() end
    function w.setSize() end
    function w.setVisible() end
    function w.setColor(v) w.color=v end
    function w.destroy() w.dead=true end
    widgets[#widgets+1]=w
    return w
end}
local function say() end
assert(not MGRays.enabled and MGRays.configure("on"))
MGRays.draw(marker,trace,slit,say)
assert(#widgets>=16 and MGRays.configure("off"))
for _,w in ipairs(widgets) do assert(w.dead) end
print("Passed pending and unavailable priority stops, scoped active lookups and ray cleanup")

-- A tactical continuation expires even on an unchanged wall layout after
-- a manual refresh. The generic epoch test also covers terrain changes.
local previous=search({single("normal","sword")})
assert(A.setTerrainProvider("test",function() return 1 end))
assert(not A.continueTactical(previous.context))
