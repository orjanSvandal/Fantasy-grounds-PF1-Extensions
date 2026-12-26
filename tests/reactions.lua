-- Standalone Lua 5.1. No ruleset files are required in CI.
local function load(name,file)
    local scope=setmetatable({},{__index=_G})
    _G[name]=scope
    setfenv(assert(loadfile("extensions/PF1-Trigger-Reaction-Manager/src/scripts/"..file..".lua")),scope)()
end
for name,file in pairs({TRRegistry="registry",PF1TR="engine",TRSpace="space",TRRecords="records",
    TRState="state",TRStateDB="state_db",TRManager="manager",TRPrompt="prompt",TRNative="native"}) do load(name,file) end
local saved,counts,errors,offers,runs={},{},{},{},{}
local aoo,reads=0,0
local env={
    count=function(pool,k,s) reads=reads+1; return counts[pool..k..(k=="once" and s or "")] or 0 end,
    spend=function(pool,k,s)
        local key=pool..k..(k=="once" and s or "")
        counts[key]=(counts[key] or 0)+1
    end,
    reset=function(pool,k)
        for id in pairs(counts) do if id:sub(1,#pool+#k)==pool..k then counts[id]=nil end end
    end,
    aoo=function() return aoo,1 end,useAoO=function() aoo=aoo+1 end,
    error=function(err) errors[#errors+1]=err end,
    live=function(owner) return owner~="gone" end,
    relation=function(owner,path) return path==owner and "self" or path=="enemy" and "enemy" or "ally" end,
    user=function(r) return r.player or "Ada" end,
    save=function(r,user,yes) saved[user..r.id]=yes end,
    prompt=function(e,p) offers[#offers+1]=p end,
    execute=function(r,e,job,begin,done)
        if r.failStart then return "missing action" end
        assert(begin() and not begin())
        runs[#runs+1]=r.id
        if r.launch then r.launch(e,done) else done(r.verdict); assert(not done("miss")) end
    end
}
local function engine()
    local a=PF1TR.new(env)
    TRNative.catalog(a)
    TRRecords.conditions(a)
    return a
end
local a=engine()
local function reaction(id,opts)
    local r={id=id,name=id,owner="rider",event="attack",phase="preliminary",enabled=true}
    for k,v in pairs(opts or {}) do r[k]=v end
    return a.register(r)
end
local function event(id)
    return {id=id,event="attack",phase="preliminary",source="enemy",target="mount",attack="melee",
        total=24,defense=20,result="hit",validate=function() return true end}
end
local final,finished=nil,0
local function finish(e) final=e; finished=finished+1 end
local function answer(e,choices,save)
    local p=assert(offers[#offers])
    assert(not a.answer(e.id,p.key,"Other",choices))
    assert(a.answer(e.id,p.key,p.user,choices,save))
    if not save then assert(not a.answer(e.id,p.key,p.user,choices)) end
end
assert(not a.has("attack","preliminary"))
local idle=event("empty")
a.publish(idle,finish)
assert(finished==1 and final.result=="hit" and reads==0)
assert(not a.publish(event("empty"),finish) and finished==1)
local ride=reaction("ride",{source="enemy",target="ally",outcome="hit",costs={round=1},priority=5,
    conditions={{kind="attack",value="melee"},{kind="result",value="hit"}},
    mode="conditional",pass="miss",fail="unchanged",verdict="success"})
local counter=reaction("counter",{outcome="hit",verdict="miss"})
reaction("disabled",{enabled=false})
reaction("removed",{owner="gone"})
reaction("wrong",{source="self"})
local e=event()
assert(#a.query(e)==2)
e.target=nil
assert(#a.query(e)==1)
e.target="mount"
a.publish(e,finish)
assert(#offers==1 and #offers[1].rows==2 and offers[1].rows[1]==ride)
answer(e,{ride=true},true)
assert(saved.Adaride and saved.Adacounter==false and finished==1 and #runs==0)
answer(e,{})
assert(ride.ready and finished==2)
local onMiss=reaction("onMiss",{outcome="miss",auto=true})
e=event()
a.publish(e,finish)
answer(e,{ride=true,counter=true})
assert(finished==3 and final.originalTotal==24 and final.originalDefense==20)
assert(final.originalResult=="hit" and final.finalResult=="miss" and not ride.ready)
assert(table.concat(runs,",")=="ride,onMiss" and e.seen.counter=="skipped")
a.reset("round")
ride.verdict="failure"
e=event()
a.publish(e,finish)
answer(e,{ride=true,counter=true})
assert(final.result=="hit" and runs[#runs]=="counter")
assert(not a.modify(e.id,"hit"))
a.reset("round")
ride.mode="replace"
ride.verdict="success"
e=event()
a.publish(e,finish)
answer(e,{ride=true})
assert(final.result=="hit" and errors[#errors]:find("Unsupported"))
a.reset("round")
ride.verdict="miss"
e=event()
a.publish(e,finish)
answer(e,{ride=true})
assert(final.result=="miss")
a=engine()
local cost={day=3,turn=1,round=1,once=1,aoo=1}
local x=reaction("one",{costs=cost,pool="guard"})
local y=reaction("two",{costs=cost,pool="guard"})
local token=a.reserve(x,event())
assert(not y.ready and not a.reserve(y,event()) and not a.has("attack","preliminary"))
assert(a.release(token) and not a.consume(token) and y.ready)
token=a.reserve(y,event())
assert(a.consume(token) and not a.consume(token) and aoo==1)
aoo=0
a.refreshOwner("rider")
a.reset("turn","rider")
assert(not x.ready)
a.reset("round")
assert(x.ready and not a.usage(x,event()))
local other=event()
other.source="enemy2"
assert(a.usage(y,other))
for i=1,2 do
    a.reset("once")
    assert(a.consume(a.reserve(x,event())))
    aoo=0
    a.reset("round")
    a.reset("turn")
end
assert(not y.ready)
a.reset("day")
assert(y.ready)
a=engine()
local broken=reaction("broken",{auto=true,failStart=true,costs={day=1}})
e=event()
a.publish(e,finish)
assert(e.finished and broken.ready)
a.enable("broken",false)
local p1=reaction("p1",{player="a"})
local p2=reaction("p2",{player="b"})
e=event()
a.publish(e,finish)
local first,second=offers[#offers-1],offers[#offers]
assert(first.user~=second.user)
p1.player=""
local dropped=first.user=="a" and first or second
assert(not a.answer(e.id,dropped.key,"a",{p1=true}))
assert(a.answer(e.id,dropped.key,"",{p1=true},false,true))
assert(not e.finished)
a.remove("p1")
a.resume(e.id,"decline")
assert(e.finished and e.seen.p1=="skipped")
a=engine()
local child,complete
reaction("parent",{auto=true,launch=function(parent,done)
    child=event()
    child.parent=parent.id
    child.event="skill"
    child.phase="rolled"
    a.publish(child,function() end)
    assert(a.parent(child.id).originalTotal==24)
    complete=done
    done("miss")
end})
reaction("child",{event="skill",phase="rolled"})
e=event()
a.publish(e,finish)
assert(not e.finished and not complete("hit"))
answer(child,{child=true})
assert(child.finished and e.finished and final.result=="hit")
local bad=event()
bad.parent="missing"
a.publish(bad,finish)
assert(bad.finished and not next(a.pending()))
a=engine()
reaction("loop",{auto=true,launch=function(parent,done)
    local nested=event()
    nested.parent=parent.id
    a.publish(nested,function() done() end)
end})
a.publish(event(),finish)
assert(not next(a.pending()) and a.stats.executed==1)
a=engine()
reaction("pending",{auto=true,launch=function() end})
e=event()
a.publish(e,finish)
assert(not e.finished and not a.resume(e.id,"cancel"))
assert(a.resume(e.id,"abort") and e.finished and not a.resume(e.id))
print("Registry, usage, prompts, revalidation, nesting, result contracts and recovery passed")
-- Footprints stay with the service. Only exact transitions may trigger
-- threatened-square events. A single path can include several departures.
local map={map="arena",status="valid",size=2,registrations={unrelated=true}}
local freshness="valid"
local distances,visible,clear=0,true,true
ActorManager={getCTNodeName=function(id) return id end}
DB={findNode=function(id) return id end,getValue=function(_,k)
    return ({level=7,["spellset.id-00002.cl"]=6,["attackbonus.base"]=4})[k] end}
PF1MapGeometry={version=1,
    getActor=function() return map end,
    registerReaction=function(_,key,value) map.registrations[key]=value; return true end,
    unregisterReaction=function(_,key) map.registrations[key]=nil end,
    subscribe=function(_,fn) assert(fn) end,
    freshness=function() return freshness end,
    measure=function(id,from,to,kind)
        assert(id=="arena" and from=="rider" and (to=="enemy" or to.size==2))
        if kind=="sight" then return visible end
        if kind=="effect" then return clear end
        distances=distances+1
        return 10
    end,
    squares=function() return {{x=1,y=0}} end,
    threats=function(_,cells)
        return cells[1] and cells[1].x==1 and {rider=map.registrations} or {},freshness
    end}
TRSpace.sync()
env.geometry,env.reach=TRSpace.geometry,TRSpace.reach
a=engine()
PF1TR.api=a
local guard=reaction("guard",{range="level",base=0,rate="1.5",sight=true,effect=true,source="self"})
assert(#a.query(event())==0 and distances==0)
guard.source="enemy"
assert(#a.query(event())==1 and distances==1)
guard.range="caster"
guard.stat="spellset.id-00002"
assert(#a.query(event())==0)
guard.base=1
assert(#a.query(event())==1)
guard.range="bab"
assert(#a.query(event())==0)
guard.range="static"
guard.base=10
guard.minimum=11
assert(#a.query(event())==0)
guard.minimum=5
visible=false
assert(#a.query(event())==0)
visible,clear=true,false
assert(#a.query(event())==0)
clear=true
freshness="pending"
assert(#a.query(event())==0)
freshness="valid"
guard.endpoint="location"
e=event()
e.location={x=1,y=1,size=2}
e.map="arena"
assert(#a.query(e)==1)
a.remove("guard")
local function movement(id,phase)
    return reaction(id,{auto=true,event="movement",phase=phase})
end
local enter=movement("enter","enter")
local leave=movement("leave","leave")
local through=movement("through","through")
assert(map.registrations["pf1tr.leave"] and map.registrations["pf1tr.through"])
local m={id="enemy",map="arena",size=2,exact=true,freshness="valid",transitions={
    {entered={{x=1}},departed={{x=0}}},{entered={{x=2}},departed={{x=1}}},
    {entered={{x=2}},departed={{x=1}}}}}
local n=#runs
TRSpace.movement(m)
assert(#runs==n+3 and runs[n+1]=="enter" and runs[n+2]=="leave" and runs[n+3]=="through")
a.enable("leave",false)
assert(not map.registrations["pf1tr.leave"] and map.registrations["pf1tr.enter"] and map.registrations.unrelated)
m.exact=false
TRSpace.movement(m)
assert(#runs==n+3)
local provider=PF1MapGeometry
PF1MapGeometry=nil
assert(not TRSpace.geometry(guard,e))
PF1MapGeometry=provider
a.remove("through")
a.remove("enter")
assert(map.registrations.unrelated)
print("Spatial restrictions, freshness, registration and transition tests passed")

-- A 105-actor encounter. Time the hook's empty check separately from full
-- publication. Track provider reads so an empty path regression fails CI.
do
    a=engine()
    local before,prior=aoo,#runs
    local ended=0
    local function resume() ended=ended+1 end
    reaction("a",{player="Ada",costs={round=1}})
    reaction("b",{player="Ben",costs={day=1}})
    reaction("gm",{player=""})
    local x,y=event(),event()
    a.publish(x,resume)
    a.publish(y,resume)
    assert(a.declinePlayers("Ada")==2 and ended==0)
    assert(a.declinePlayers()==2 and ended==0)
    assert(a.declinePlayers()==0 and not x.finished and not y.finished)
    a.resume(x.id,"decline")
    a.resume(y.id,"decline")
    assert(ended==2 and #runs==prior and aoo==before and a.saved.a.ready and a.saved.b.ready)
    a.remove("gm")
    a.remove("b")
    local child=event()
    reaction("parent",{event="manual",phase="test",auto=true,launch=function(parent,done)
        child.parent=parent.id
        a.publish(child,resume)
        done("success")
    end})
    local parent={event="manual",phase="test"}
    a.publish(parent,resume)
    assert(not parent.finished and not child.finished)
    assert(a.declinePlayers()==1 and child.finished and parent.finished and ended==4)
    assert(a.setAway("Ada",true))
    a.publish(event(),resume)
    assert(ended==5 and a.saved.a.ready and #runs==prior+1)
    print("GM multi-player, nested continuation and resource preservation passed")
end
local function bench(label,n,fn)
    collectgarbage()
    local started=os.clock()
    for i=1,n do fn(i) end
    print(string.format("%-30s %7d x %8.3f us",label,n,1e6*(os.clock()-started)/n))
end
local function fast(label)
    local before=reads
    bench(label,100000,function() assert(not a.has("attack","preliminary")) end)
    assert(before==reads)
end
env.geometry,env.reach=nil,nil
a=engine()
fast("empty")
local actors={}
for i=1,105 do actors[i]=(i<=5 and "friend" or "foe")..i end
bench("index disabled",105,function(i) reaction("r"..i,{owner=actors[i],enabled=false}) end)
fast("105 disabled")
for i,id in ipairs(actors) do
    counts[id.."/r"..i.."day"]=1
    reaction("r"..i,{owner=id,costs={day=1}})
end
fast("105 exhausted")
for i,id in ipairs(actors) do reaction("r"..i,{owner=id,event="save"}) end
fast("105 unrelated")
bench("local update",1000,function() reaction("r1",{owner=actors[1],event="save"}) end)
for i=1,5 do reaction("p"..i,{owner=actors[i],auto=true}) end
bench("5 eligible, 105 unrelated",1000,function() a.publish(event(),finish) end)
local move=movement("patrol","move")
PF1TR.api=a
bench("movement notifications",2000,function() TRSpace.movement(m) end)
a=engine()
reaction("ping",{auto=true,launch=function(parent,done)
    a.publish({event="skill",phase="rolled",parent=parent.id},function() done() end)
end})
reaction("pong",{event="skill",phase="rolled",auto=true})
bench("nested reaction",1000,function() a.publish(event(),finish) end)
assert(not next(a.pending()) and a.stats.executed==2000)
PF1MapGeometry=nil
dofile("tests/reaction_prompts.lua")
dofile("tests/reaction_records.lua")
load("TRRecords","records")
dofile("tests/reaction_links.lua")
