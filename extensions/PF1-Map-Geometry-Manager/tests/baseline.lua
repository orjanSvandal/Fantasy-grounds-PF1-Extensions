-- Geo 0.10.0, origin/main 251b42fd8317df9abbff6cc8f12c713871da0df7.
-- From repo root: lua5.1 extensions/PF1-Map-Geometry-Manager/tests/baseline.lua [reference-repo]
-- The optional reference is a second checkout of the monorepo, not a ruleset.
-- No snapshot-writing mode. Review changes to expected rows independently.
assert(_VERSION=="Lua 5.1")
local packageRoot="extensions/PF1-Map-Geometry-Manager/"
local function read(file)
    local f=assert(io.open(file,"r"))
    local data=f:read("*a")
    f:close()
    return data
end

-- Each replay gets private named-script tables, globals, DB, tokens, caches
-- and callbacks. Redirect even nested fixture loads to the chosen repository.
local function world(root,ruleset)
    -- token_fixture replaces Session before MGNative.onTabletopInit. Retain
    -- the selected ruleset during that callback as well as during queries.
    local session={RulesetName=ruleset,IsHost=true}
    local w=setmetatable({}, {
        __index=function(_,key)
            if key=="Session" then return session end
            return _G[key]
        end,
        __newindex=function(t,key,v)
            if key=="Session" then v.RulesetName=ruleset end
            rawset(t,key,v)
        end
    })
    w._G=w
    w.io={open=function(file,mode) return io.open(root.."/"..file,mode) end}
    w.loadfile=function(file)
        local chunk=assert(loadfile(root.."/"..file))
        return setfenv(chunk,w)
    end
    w.dofile=function(file) return w.loadfile(file)() end
    return w
end

local function signatures(root,api)
    -- Lua 5.1 has no portable parameter reflection. Check declarations and
    -- exported function names independently, ignoring declaration order.
    local source=read(root.."/"..packageRoot.."src/scripts/api.lua")
    local rows,declared={},{}
    for name,args in ("\n"..source):gmatch("\n%s*function%s+([%w_]+)%s*(%b())") do
        assert(type(api[name])=="function" and not declared[name],name)
        declared[name]=true
        rows[#rows+1]=name..args:gsub("%s","")
    end
    for name,value in pairs(api) do
        if type(value)=="function" then assert(declared[name],"undeclared export "..name) end
    end
    table.sort(rows)
    assert(#rows==62,"unexpected API size "..#rows)
    return table.concat(rows,"\n")
end

local function cell(p) return p.x..","..p.y end
local function route(points)
    local cells={}
    for i,p in ipairs(points) do cells[i]=cell(p) end
    return table.concat(cells," ")
end

-- Project scalar observations only. Preserve booleans, nil returns, multiplicity
-- and sequence. Round irrational distances to nine places for libm variance.
local function recorder()
    local rows={}
    local function record(label,...)
        local row={label}
        for i=1,select("#",...) do
            local v=select(i,...)
            assert(type(v)~="table" and type(v)~="function",label)
            if type(v)=="number" and v%1~=0 then v=string.format("%.9f",v) end
            row[#row+1]=tostring(v)
        end
        rows[#rows+1]=table.concat(row," ")
    end
    return record,rows
end

local function geometry(w,record)
    local A,R,G=w.PF1MapGeometry,w.MGRegistry,w.MGGrid
    local p=G.point
    local function map(id,metric)
        return R.register({id=id,diagonal=metric,bounds={left=0,top=0,right=24,bottom=24}})
    end
    local function put(m,id,x,y,faction,size,config,now)
        return assert(R.put({id=id,token=id,map=m.id,x=x,y=y,size=size or 1,
            faction=faction or "foe",base=5,config=config},now or 0,nil,not now))
    end
    record("versions",A.version,A.teleportVersion)
    record("missing",A.getActor("absent"))
    record("unknown",A.getMap("absent"))
    for i,d in ipairs({1,1.5,"*"}) do
        local m=map("floor"..i,d)
        local id="walker"..i
        put(m,id,1,1)
        local r=assert(A.path(id,p(4,3),30))
        if d==1.5 then
            local alt=A.validatePath(id,{p(1,1),p(2,2),p(3,2),p(4,3)})
            assert(alt.valid and alt.cost==r.cost,"route control must be an equal-cost legal path")
        end
        record("route-"..d,r.cost,route(r.path))
        local a,b=p(2,2,2),p(6,5,3)
        record("distance-"..d,A.measure(m.id,a,b),A.measure(m.id,a,b,"direct"))
        local v=assert(A.validatePath(id,{p(1,1),p(2,2),p(3,2),p(4,3),p(5,4)}))
        for _,t in ipairs(v.transitions) do record("edge",t.index,t.cost,t.parity) end
    end
    local m=map("terrain")
    put(m,"walker",1,1)
    record("budget",A.path("walker",p(3,3),10))
    record("query",A.measure(m.id,"walker",p(3,3),"invalid"))
    local old=assert(A.path("walker",p(2,1),5))
    record("current",A.isCurrent(old))
    assert(A.setTerrainProvider(m.id,function(_,x,y) return x==2 and y==1 and 2 or 1 end))
    local slow=assert(A.path("walker",p(2,1),10))
    record("terrain",A.isCurrent(old),slow.cost,slow.distance,slow.terrainStatus)
    put(m,"same",2,1)
    put(m,"opposing",2,2,"friend")
    for _,y in ipairs({1,2}) do
        local v=A.validatePath("walker",{p(1,1),p(2,y),p(3,1)})
        local stop=A.validatePath("walker",{p(1,1),p(2,y)})
        record("pass-stop",v.valid,v.cost,stop.valid,stop.reason)
    end

    -- The adjacent vertical barrier is transparent to sight but blocks effect.
    m=map("reach")
    local cfg={enabled=true,active=1,{mode="add",value=5,minimum=10},{mode="static",value=15}}
    local wall={ax=5,ay=0,bx=5,by=20,door=true,sight=false,effect=true,move=true}
    R.geometry(m,{wall})
    put(m,"pc",4,4,"friend",1,cfg)
    local function band()
        local reach=A.reach("pc")
        record("barrier",A.measure(m.id,"pc",p(7,4),"sight"),A.measure(m.id,"pc",p(7,4),"effect"),
            reach.effective,reach.minimum,#A.reach("pc","raw").cells,route(reach.cells))
    end
    band()
    R.geometry(m,{})
    band()
    put(m,"pc",4,5,"friend",1,cfg,10)
    record("pending",A.freshness(m.id))
    R.flush(12)
    record("ready",A.freshness(m.id))
    R.geometry(m,{},"offline")
    record("offline",A.freshness(m.id))
    record("offline-effect",A.measure(m.id,"pc",p(7,4),"effect"))

    -- Same two clear corners, different area and best origin (tests/area.lua).
    m=map("shots")
    put(m,"shooter",1,1,"friend")
    put(m,"mark",6,1)
    local function shot(label)
        local r=assert(A.cover(m.id,"shooter","mark",{ranged=true}))
        record(label,r.kind,r.hard,r.soft,r.ac,r.reflex,r.origin and cell(r.origin),
            r.visible,r.combinedVisible,r.rays,r.exposed,r.hardExposed,r.softExposed,r.samples)
    end
    for _,y in ipairs({1.25,1.5}) do
        R.geometry(m,{{ax=5.99,ay=0,bx=5.99,by=y}})
        shot("wall")
    end
    local samples=G.measurements().areaSamples
    for i=1,100 do assert(A.cover(m.id,"shooter","mark",{ranged=true})) end
    record("repeat",G.measurements().areaHits,G.measurements().areaSamples-samples)
    put(m,"screen",3,1,"friend")
    shot("combined")
    R.geometry(m,{})
    put(m,"mark",7,3)
    put(m,"screen",6,2,"friend")
    shot("soft")
    record("ignore",A.cover(m.id,"shooter","mark",{ranged=true,ignoreAllies=true}).kind)
    R.remove("screen")
    put(m,"mark",4,1)
    R.geometry(m,{{ax=3,ay=0,bx=3,by=1.135},{ax=3,ay=1.14,bx=3,by=3}})
    shot("slit")
    record("slit-effect",A.measure(m.id,"shooter","mark","effect"))
    R.geometry(m,{{ax=3,ay=0,bx=3,by=3}})
    shot("solid")
    record("solid-effect",A.measure(m.id,"shooter","mark","effect"))
end

local function tactics(w,record)
    local A,R,p=w.PF1MapGeometry,w.MGRegistry,w.MGGrid.point
    local m=R.register({id="tactics",bounds={left=0,top=0,right=24,bottom=20}})
    local function put(id,x,y,side)
        assert(R.put({map=m.id,id=id,token=id,x=x,y=y,size=1,base=5,faction=side or "foe"},0,nil,true))
    end
    put("a",3,5)
    put("t",5,5,"friend")
    put("ally",6,5)
    local move={id="move",movement="normal",target="t",profile="sword",allOptimal=true}
    local opts={speed=30,profiles={{id="sword",type="melee",max=5}},objectives={move,
        {id="again",movement="normal",target="t",profile="sword",allOptimal=true}},maxUniqueResults=1}
    local first=assert(A.tacticalSearch("a",opts))
    local function describe(label,r)
        record(label,r.id,table.concat(r.objectiveIDs,","),r.cost,cell(r.destination),
            r.flanking,r.partners.ally~=nil,r.cover.kind,route(r.path))
    end
    describe("first",first.results[1])
    local full=assert(A.continueTactical(first.context))
    opts.maxUniqueResults=nil
    local fresh=assert(A.tacticalSearch("a",opts))
    for _,r in ipairs(full.results) do describe("continued",r) end
    for _,r in ipairs(fresh.results) do describe("fresh",r) end
    record("flank",A.flanking("a","t",{position=p(4,5)}).flanking,
        A.flanking("a","t",{position=p(4,5),partners={}}).flanking)
    put("guard",3,4,"friend")
    assert(A.registerReaction("guard","hit"))
    record("stale",A.isCurrent(full),A.continueTactical(first.context))
    local path={p(3,5),p(4,5),p(5,6)}
    local function risks(label,opt)
        local result=assert(A.validatePath("a",path,opt))
        assert(result.valid)
        for i,e in ipairs(result.transitions) do
            record(label,i,e.exposure.guard~=nil,e.movementExposure.guard~=nil,e.conditionalExposure.guard~=nil)
        end
    end
    risks("ordinary",{})
    risks("conditional",{conditional=function() return true end})
    local step=A.validatePath("a",{path[1],path[2]},{type="step"})
    record("step",step.valid,step.exposure.guard~=nil,step.movementExposure.guard~=nil)
    local initial=assert(A.suppressThreat(m.id,{source="guard",mover="a",initial=true}))
    local lease=assert(A.suppressThreat(m.id,{source="guard",registration="hit",execution="acro"}))
    risks("withdraw",{type="withdraw"})
    risks("overlap",{execution="acro"})
    assert(A.releaseSuppression(lease))
    risks("one-left",{execution="acro"})
    assert(A.releaseSuppression(initial))
    risks("released",{})
end

-- Mirror state.lua's real Trigger Manager environment, observing the history
-- delivered to a reaction rather than fabricating producer notifications.
local function stateQueue(w,record)
    local dir="extensions/PF1-Trigger-Reaction-Manager/src/"
    local manifest=assert(w.io.open(dir.."extension.xml"))
    local xml=manifest:read("*a")
    manifest:close()
    for name,file in xml:gmatch('<script name="(.-)" file="(.-)"') do
        local env=setmetatable({},{__index=w})
        w[name]=env
        setfenv(w.loadfile(dir..file),env)()
    end
    w.MGState.onTabletopInit()
    local env={live=function() return true end,error=function(e) error(e) end}
    local tr=w.PF1TR.new(env)
    w.PF1TR.api=tr
    local st=w.TRState.install(tr,env)
    local pending
    env.execute=function(r,e,job,begin,done)
        assert(begin())
        local h=assert(st.history(e.id,r.id))
        local c=h.context
        if h.category=="reach" then
            record("inside",c.reachOwner,h.target,h.before.inside,h.after.inside)
        else
            local new=h.proposed or h.after
            record("state",h.phase,h.target,h.key,c.index,c.type,h.before.x,new.x,
                h.before.elevation,new.elevation)
        end
        if h.category=="position" and c.index==1 then
            assert(not pending)
            pending=done
        else done() end
    end
    for _,phase in ipairs({"before","after"}) do
        tr.register({id=phase,owner="sentry",enabled=true,auto=true,event="state",
            category="position",phase=phase})
    end
    tr.register({id="inside",owner="sentry",enabled=true,auto=true,event="state",
        category="reach",property="inside",phase="after"})
    return function()
        local done=assert(pending)
        pending=nil
        done()
        return done
    end,st,tr
end

local function movement(w,record,add,ct,events,m,calls,image)
    local A,p=w.PF1MapGeometry,w.MGGrid.point
    w.DB.getParent=function(field) return field.parent end
    w.DB.getChildren=function(n,k) return n[k] or {} end
    w.DB.setValue=function(n,k,_,v)
        if n[k]==v then return end
        n[k]=v
        if events[k] then events[k]({parent=n}) end
    end
    add("rider",3,12,1)
    add("horse",2,12,2)
    ct.horse.speed="40 ft."
    assert(A.setMount("rider","on","horse"))
    local r,h=A.getActor("rider"),A.getActor("horse")
    local function pair(label)
        local b=A.mountedMovement("rider")
        record(label,A.shareMount("rider","horse"),r.size,h.size,cell(r),cell(h),b.spent,b.remaining)
    end
    pair("mounted")
    local function finished(s) record("callback",s.actor,s.status,s.cost) end
    assert(A.subscribeMovement("baseline",function(stage,id,e)
        record("stage",stage,id,e.index)
    end))
    assert(A.executeMovement("rider",{p(2,12,2),p(3,12,2),p(4,12,2)},{delayMs=0},finished))
    pair("moved")
    record("writes",table.concat(calls,","))
    local function jump(q)
        local result=assert(A.executeTeleport(q))
        record("teleport",result.status,result.cost)
        for _,row in ipairs(result.tokens) do
            record("body",row.id,cell(row.original),cell(row.requested),cell(row.actual),row.displacement)
        end
    end
    jump({anchor="horse",tokens={"horse","rider"},distance=10,direction=90})
    pair("joint")
    jump({anchor="rider",tokens={"rider"},position=p(10,12)})
    pair("split")
    add("left",1,17,1)
    add("right",5,17,1)
    jump({anchor="left",tokens={"left","right"},destinations={left=p(5,17),right=p(1,17)}})
    local invalid=A.validateTeleport({anchor="left",tokens={"left"},position=p(1,17)})
    record("occupied",invalid.status,invalid.tokens[1].found,invalid.tokens[1].alternativeDistance)

    add("runner",1,1,1)
    add("sentry",4,1,1)
    -- Only one directed relation changes per boundary. Unordered map
    -- iteration between simultaneous reach owners is not a public contract.
    w.DB.setValue(ct.runner,"reach","number",0)
    local resume,st,tr=stateQueue(w,record)
    local job,s=A.executeMovement("runner",{p(1,1),p(2,1),p(3,1)},{budget=10,delayMs=0},finished)
    assert(job,s)
    record("wait-before",s.status,s.cost,A.getActor("runner").x)
    local again=resume()
    record("wait-after",s.status,s.cost,A.getActor("runner").x)
    again() -- stale answer cannot release a subsequent barrier
    record("duplicate-answer",s.status,s.cost,A.getActor("runner").x)
    resume()
    record("done",s.status,s.cost,A.getActor("runner").x)
    assert(not next(tr.pending()))
    local token=ct.runner.token
    token.height=110
    events.onMove(token)
    events.onMove(token)
    st.suppress(function() token.setPosition(m.ox+6.5*m.grid,token.py) end)
    token.setPosition(m.ox+7.5*m.grid,token.py)
    record("manual",A.getActor("runner").x)

    -- An After pause commits one edge but must not spend the second if an
    -- obstacle arrives. Replay the old answer to check completion is final.
    local nextJob,halt=A.executeMovement("runner",{p(7,1),p(8,1),p(9,1)},{budget=10,delayMs=0},finished)
    assert(nextJob,halt)
    resume()
    assert(halt.status=="suspended" and halt.cost==5)
    add("obstacle",9,1,1)
    local oldAnswer=resume()
    oldAnswer()
    record("interrupted",halt.status,halt.reason,halt.cost,halt.remaining,A.getActor("runner").x)
    assert(not next(tr.pending()))

    w.Session.IsHost=false
    record("client-map",A.getMap(m.id))
    record("client-move",A.executeMovement("runner",{}))
    local q={anchor="runner",tokens={"runner"},position=p(8,1)}
    record("client-validate",A.validateTeleport(q))
    w.Image={getGridSize=function() return 50,50 end,getDistanceBaseUnits=function() return 5 end,
        getDistanceSuffix=function() return "ft" end,getSize=function() return 1207,1211 end}
    w.Interface={getDistanceDiagMult=function() return 1.5 end}
    w.ImageManager.getActiveImages=function() return {{getDatabaseNode=function() return image end,
        getGridOffset=function() return 7,11 end,getGridType=function() return "square" end,
        getGridSize=function() return 50 end}} end
    token.isVisible=function() return true,true end
    record("client-visible",cell(assert(A.calculateTeleport(q)).destination))
    token.isVisible=function() return false,false end
    record("client-hidden",A.calculateTeleport(q))
end

local function capture(root,ruleset)
    local w=world(root,ruleset)
    -- Freeze the reach debounce clock. Only the measurement uses CPU time.
    w.os={time=function() return 10 end,clock=os.clock}
    w.DataCommon={isPFRPG=function() return w.Session.RulesetName=="PFRPG" end}
    w.print=function() end -- silence the nested startup test
    w.dofile("tests/map_geometry_startup.lua")
    local add,ct,events,m,calls,image=w.dofile(packageRoot.."tests/token_fixture.lua")
    assert(w.Session.RulesetName==ruleset)
    local api=w.PF1MapGeometry
    local sig=signatures(root,api)
    local start=os.clock()
    local record,rows=recorder()
    geometry(w,record)
    tactics(w,record)
    movement(w,record,add,ct,events,m,calls,image)
    local stats=w.MGGrid.measurements()
    for _,k in ipairs({"searches","states","coverEvaluations","areaSamples","flankChecks","reachBuilds","listenerErrors"}) do
        record("count",k,stats[k] or 0)
    end
    w.Session.IsHost=true
    -- Exercise real PF-only interpretation as well as the shared square rules.
    local weapon,why=api.rangedWeapon("Pistol")
    ct.runner.feats="Feat05 Far Shot Gratis"
    local shot,err=api.rangedAttack("runner","sentry",{name="Custom",increment=10})
    record("feat",shot and shot.band,shot and shot.penalty,err)
    record("ruleset",ruleset,weapon and weapon.increment,weapon and weapon.touchIncrements,why)
    return sig,rows,(os.clock()-start)*1000
end

-- Frozen from the clean 251b42f archive. Only signatures are sorted.
-- edge = index cost nextParity. Cover rows = effective hard soft AC Reflex
-- origin visible combinedVisible rays exposed hardExposed softExposed samples.
-- Exposure rows = step guard-present movement-risk conditional-risk.
local common=[[
advanceMovement(id)
attackEligibility(source,target,opt)
attackPositions(actor,opt)
batch(map,from,targets,kinds,limit)
beforeMovement(key,fn)
calculateTeleport(request)
cancelMovement(id,reason)
candidatePath(report,row)
chargeOptions(actor,opt)
continueTactical(context,maxUniqueResults)
cover(map,from,to,opt)
evaluate(actor,input)
evaluateProfiles(actor,opt)
executeMovement(actor,path,opt,callback)
executeTeleport(request)
fiveFootSteps(actor,opt)
flanking(actor,target,opt)
freshness(map)
getActor(ref)
getMap(id)
getMovementStatus(id)
hypothetical(actor,p,opt)
intersections(map,from,to,kind)
isCurrent(snapshot)
listMaps()
measure(map,from,to,kind,limit)
mountedMovement(ref)
mountedStatus(ref)
mountedTurn(ref)
nativeOverlaps(ref)
nearby(map,ref,radius)
occupants(map,p)
overlappingPairs(map,npcOnly)
path(actor,p,budget,opt)
placement(actor,p)
previewPath(actor,path,snapshot,kind)
rangedAttack(source,target,weapon,opt)
rangedWeapon(weapon,source)
reach(actor,level)
reachable(actor,budget,opt)
reconstruct(search,p)
registerAttackEligibility(key,fn,priority)
registerReaction(actor,name,data,opt)
releaseSuppression(id)
requestTeleport(request,callback)
resetMountedMovement(ref,limit,mode)
setMount(ref,action,mount)
setMountedMode(ref,mode)
setTerrainProvider(map,provider)
shareMount(first,second)
squares(map,ref)
subscribe(name,fn)
subscribeMovement(key,fn)
suppressThreat(map,opt)
switchProfile(actor,index)
tacticalSearch(actor,options)
threats(map,points,active,opt)
traceMovement(actor,anchors,opt)
unregisterAttackEligibility(key)
unregisterReaction(actor,name)
validatePath(actor,path,opt)
validateTeleport(request)
versions 1 2
missing nil unknown actor
unknown nil unknown map
route-1 15 1,1 2,1 3,2 4,3
distance-1 15 18.027756377
edge 1 5 0
edge 2 5 0
edge 3 5 0
edge 4 5 0
route-1.5 20 1,1 2,1 3,2 4,3
distance-1.5 20 18.027756377
edge 1 5 1
edge 2 5 1
edge 3 10 0
edge 4 5 1
route-* 19.142135624 1,1 2,1 3,2 4,3
distance-* 18.027756377 18.027756377
edge 1 7.071067812 0
edge 2 5 0
edge 3 7.071067812 0
edge 4 7.071067812 0
budget nil outside search budget
query nil unknown query
current true
terrain false 10 5 known
pass-stop true 15 false blocked or occupied destination
pass-stop false 0 false blocked or occupied destination
barrier true false 10 10 16 2,2 3,2 4,2 2,3 2,4 2,5 2,6 3,6 4,6
barrier true true 10 10 16 2,2 3,2 4,2 5,2 6,2 2,3 6,3 2,4 6,4 2,5 6,5 2,6 3,6 4,6 5,6 6,6
pending pending nil 2
ready valid nil 2
offline unavailable offline 3
offline-effect nil offline
wall partial partial none 2 1 2,1 2 2 4 12 12 16 16
wall cover cover none 4 2 2,2 2 2 4 8 8 16 16
repeat 100 0
combined cover cover cover 4 2 2,2 2 2 4 0 8 0 16
soft partial none partial 2 0 2,2 4 2 4 10 16 10 16
ignore none
slit cover cover none 4 2 2,1 0 0 4 nil nil nil nil
slit-effect true
solid total total none nil nil 2,1 0 0 4 nil nil nil nil
solid-effect false
first move move 5 4,4 false false none 3,5 4,4
continued move move,again 5 4,4 false false none 3,5 4,4
continued move move,again 5 4,5 true true none 3,5 4,5
continued move move,again 5 4,6 false false none 3,5 4,6
fresh move move,again 5 4,4 false false none 3,5 4,4
fresh move move,again 5 4,5 true true none 3,5 4,5
fresh move move,again 5 4,6 false false none 3,5 4,6
flank true false
stale false nil stale search
ordinary 1 true true false
ordinary 2 true true false
conditional 1 true false true
conditional 2 true false true
step true true false
withdraw 1 false false false
withdraw 2 true true false
overlap 1 false false false
overlap 2 false false false
one-left 1 false false false
one-left 2 true true false
released 1 true true false
released 2 true true false
mounted true 2 2 2,12 2,12 0 40
stage planned mg/1 nil
stage before mg/1 1
stage committed mg/1 1
stage before mg/1 2
stage committed mg/1 2
stage completed mg/1 nil
callback rider completed 10
moved true 2 2 4,12 4,12 10 30
writes rider,rider,horse,rider,horse
teleport completed 0
body horse 4,12 6,12 6,12 10
body rider 4,12 6,12 6,12 10
joint true 2 2 6,12 6,12 10 30
teleport completed 0
body rider 6,12 10,12 10,12 20
split false 1 2 10,12 6,12 0 nil
teleport completed 0
body left 1,17 5,17 5,17 20
body right 5,17 1,17 1,17 20
occupied invalid true 5
stage planned mg/2 nil
stage before mg/2 1
state before runner mg/2/mg/2/1/runner 1 normal 1 2 1 1
stage suspended mg/2 1
wait-before suspended 0 1
stage committed mg/2 1
state after runner mg/2/mg/2/1/runner 1 normal 1 2 1 1
stage suspended mg/2 1
wait-after suspended 5 2
duplicate-answer suspended 5 2
stage before mg/2 2
state before runner mg/2/mg/2/2/runner 2 normal 2 3 1 1
stage committed mg/2 2
state after runner mg/2/mg/2/2/runner 2 normal 2 3 1 1
inside sentry runner false true
stage completed mg/2 nil
callback runner completed 10
done completed 10 3
state after runner geo/5/commit/runner nil manual 3 3 1 11
inside sentry runner true false
state after runner geo/6/commit/runner nil manual 6 7 11 11
manual 7
stage planned mg/3 nil
stage before mg/3 1
state before runner mg/3/mg/3/1/runner 1 normal 7 8 11 11
stage suspended mg/3 1
stage committed mg/3 1
state after runner mg/3/mg/3/1/runner 1 normal 7 8 11 11
stage suspended mg/3 1
stage interrupted mg/3 nil
callback runner interrupted 5
interrupted interrupted blocked or occupied destination 5 5 8
client-map nil host only
client-move nil host only
client-validate nil host only
client-visible 8,1
client-hidden nil anchor unavailable
count searches 8
count states 149
count coverEvaluations 138
count areaSamples 130
count flankChecks 8
count reachBuilds 37
count listenerErrors 0
]]
local specific={
    ["PFRPG"]=[[feat 3 -2 nil
ruleset PFRPG 20 1 nil]],
    ["3.5E"]=[[feat nil nil unsupported Far Shot rules
ruleset 3.5E nil nil unknown range increment]],
}

local function lines(text)
    local out={}
    for line in text:gmatch("[^\r\n]+") do out[#out+1]=line end
    return out
end
local function difference(expected,actual)
    for i=1,math.max(#expected,#actual) do
        if expected[i]~=actual[i] then
            return string.format("row %d: expected <%s>, got <%s>",i,expected[i] or "end",actual[i] or "end")
        end
    end
end
local function compare(expected,actual,label)
    local why=difference(expected,actual)
    if why then error(label.." "..why) end
end

-- Negative controls edit only a copy of observations. Never edit live scripts.
local function controls(actual)
    local routeIndex,callback
    for i,row in ipairs(actual) do
        if row:match("^route%-1%.5 ") then routeIndex=i end
        if row=="callback runner completed 10" then callback=i end
    end
    local altered=lines(table.concat(actual,"\n"))
    altered[routeIndex]="route-1.5 20 1,1 2,2 3,2 4,3"
    print("Detected equal-cost reroute: "..assert(difference(actual,altered)))
    altered[routeIndex]=actual[routeIndex]
    table.insert(altered,callback+1,actual[callback])
    print("Detected duplicate callback: "..assert(difference(actual,altered)))
end

for _,ruleset in ipairs({"PFRPG","3.5E"}) do
    local expected=lines(common..specific[ruleset])
    local function replay(root)
        local sig,rows,elapsed=capture(root,ruleset)
        local actual=lines(sig.."\n"..table.concat(rows,"\n"))
        compare(expected,actual,ruleset.." "..root)
        return actual,elapsed
    end
    local reference=arg[1] and replay(arg[1]) or expected
    local times={}
    for i=1,5 do
        collectgarbage("collect")
        local actual,ms=replay(".")
        compare(reference,actual,ruleset.." differential")
        times[i]=string.format("%.3f",ms)
        if i==1 then
            if ruleset=="PFRPG" then controls(actual) end
            for _,row in ipairs(actual) do
                if row:match("^count ") then print(ruleset.." "..row) end
            end
        end
    end
    print(string.format("%s passed 62 signatures and %d ordered observations, 5 isolated runs (CPU ms): %s",
        ruleset,#expected-62,table.concat(times,", ")))
end
