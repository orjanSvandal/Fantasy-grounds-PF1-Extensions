-- Real TR State + queue and Power Words. Only the FGU environment is simulated.
local add,ct,events,m=dofile("extensions/PF1-Map-Geometry-Manager/tests/token_fixture.lua")
local g,point=PF1MapGeometry,MGGrid.point
DB.getParent=function(n) return n.parent end
DB.setValue=function(n,k,_,v)
    if n[k]==v then return end
    n[k]=v
    if events[k] then events[k]({parent=n}) end
end
local function load(name,path)
    local env=setmetatable({},{__index=function(_,k)
        if k~="ipairs" and k~="select" and k~="unpack" and k~="setmetatable" and k~="os" then return _G[k] end
    end})
    _G[name]=env
    setfenv(assert(loadfile(path)),env)()
    return env
end
local prefix="extensions/PF1-"
local function loadAll(pkg)
    local dir=prefix..pkg.."/src/"
    for name,file in assert(io.open(dir.."extension.xml")):read("*a"):gmatch('<script name="(.-)" file="(.-)"') do
        load(name,dir..file)
    end
end
loadAll("Trigger-Reaction-Manager")
loadAll("Power-Words")
load("MGState",prefix.."Map-Geometry-Manager/src/scripts/state.lua")
Session.IsHost=false
MGState.onTabletopInit()
local choices={}
for _,v in pairs(TRState.options()) do choices[v.label]=true end
assert(choices["State / Before / Grid X"] and choices["State / After / Inside reach"] and not choices["State / Before / Elevation"])
Session.IsHost=true
MGState.onTabletopInit() -- publisher starts before TR's host API
local errors,seen={},{}
local env={live=function() return true end,error=function(e) errors[#errors+1]=e end}
local tr=PF1TR.new(env)
PF1TR.api=tr
local st=TRState.install(tr,env)
PF1StatHistory.register()
local function clean()
    assert(#errors==0,table.concat(errors,"\n"))
    assert(not next(tr.pending()))
end
local function register(id,category,phase,fn,property)
    return tr.register({id=id,owner="guard",enabled=true,auto=true,event="state",phase=phase,
        category=category,property=property,run=fn})
end
env.execute=function(r,e,job,begin,done)
    assert(begin())
    local h=assert(st.history(e.id,r.id))
    seen[#seen+1]=h
    if r.run then return r.run(h,done) end
    done()
end
local function move(id,x,y)
    local a=m.actors[id]
    ct[id].token.setPosition(m.ox+(x+a.size/2)*m.grid,m.oy+(y+a.size/2)*m.grid)
end
local function route(id,x,opt)
    local a=m.actors[id]
    local path={}
    for i=a.x,x do path[#path+1]=point(i,a.y,a.size) end
    opt=opt or {}
    opt.delayMs=0
    local job,s=g.executeMovement(id,path,opt)
    assert(job,s)
    return s
end
local function check(h,id,expr)
    local ok,why=PF1StatEffects.evaluateCondition(expr,{},h.id,id)
    assert(ok,expr.." "..tostring(why))
end
add("guard",5,1,1)
ct.guard.friendfoe="foe"
events.friendfoe({parent=ct.guard})
add("a",1,1,1)
add("b",1,9,1)
assert(route("a",2).status=="completed" and not m.stateReach and #seen==0)
local pre,post
register("pre","position","before",function(h,done)
    check(h,"pre","[PROPOSED.T.FIELD:x] > [BEFORE.T.FIELD:x]")
    pre=done
end)
register("post","position","after",function(h,done)
    check(h,"post","[AFTER.T.FIELD:x] > [BEFORE.T.FIELD:x]")
    post=done
end)
local s=route("a",4)
assert(s.status=="suspended" and pre and m.actors.a.x==2)
pre()
assert(s.status=="suspended" and post and s.cost==5 and m.actors.a.x==3)
assert(seen[1].key==seen[2].key and seen[1].context.token==m.actors.a.token)
local first=post
post()
assert(s.status=="suspended" and #seen==3)
first()
assert(#seen==3)
pre(); post()
assert(s.status=="completed" and #seen==4 and s.cost==10)
clean()
tr.remove("post")
local cancelled=route("b",2)
assert(tr.resume(seen[#seen].id,"cancel"))
assert(cancelled.status=="interrupted" and m.actors.b.x==1)
tr.remove("pre")
local publish=st.publish
register("reject","position","before")
st.publish=function() return nil,"test rejection" end
local failed=route("b",2)
assert(failed.status=="interrupted" and failed.reason=="test rejection" and m.actors.b.x==1)
st.publish=publish
tr.remove("reject")
register("block","position","after",function(h,done) post=done end)
local blocked=route("b",4)
assert(blocked.status=="suspended" and m.actors.b.x==2)
add("obstacle",3,9,1)
DB.setValue(ct.obstacle,"friendfoe","string","foe")
post()
assert(blocked.status=="interrupted" and blocked.cost==5)
tr.remove("block")
clean()
print("Restricted adapter startup, cold path, real queue, Before/After waits, stale route, cancellation and rejection passed")

seen={}
register("reach","reach","after",function(h,done)
    assert(h.target==h.context.reachTarget and not h.source)
    check(h,"reach","[AFTER.T.FIELD:inside] = "..(h.after.inside and "1" or "0"))
    if h.context.reachOwner=="guard" then check(h,"reach","[AFTER.SELF.FIELD:reachOwner] = 1") end
    done()
end,"inside")
move("a",3,1)
assert(#seen==2 and not seen[1].after.inside and seen[1].target~=seen[2].target)
move("a",4,1)
assert(#seen==4 and seen[4].after.inside)
move("a",4,2)
assert(#seen==4)
move("a",3,1)
DB.setValue(ct.guard,"reach","number",10)
assert(#seen==7 and seen[7].target=="a" and seen[7].after.inside)
DB.setValue(ct.guard,"reach","number",5)
assert(#seen==8 and not seen[8].after.inside)
DB.setValue(ct.a,"space","number",10)
assert(#seen==10 and seen[10].after.inside)
DB.setValue(ct.a,"space","number",5)
assert(#seen==12)
move("a",4,1)
register("height","position","after",function(h,done)
    check(h,"height","[AFTER.T.FIELD:elevation] > [BEFORE.T.FIELD:elevation]")
    done()
end,"elevation")
ct.a.token.height=110
events.onMove(ct.a.token)
assert(#seen==17 and seen[15].after.elevation==11 and not seen[17].after.inside)
tr.remove("height")
tr.remove("reach")
clean()
print("Indexed reciprocal reach, stationary target, footprint, reach edit, elevation and historical fields passed")

seen={}
register("pos","position","after")
st.suppress(function() move("b",5,9) end)
st.write("b","position",function() move("b",6,9) end)
PF1CombatRewind={isRestoring=function() return true end}
move("b",7,9)
PF1CombatRewind=nil
move("b",10,9)
events.onMove(ct.b.token)
assert(#seen==1 and seen[1].before.x==7 and not seen[1].context.exact)
local forced=route("b",11,{type="forced",context={stateSource="guard",untrusted=function() end}})
assert(forced.status=="completed" and #seen==2 and seen[2].source=="guard" and seen[2].mechanism=="forced")
assert(route("b",12,{type="teleport"}).status=="completed" and #seen==3)
assert(g.executeTeleport({anchor="b",tokens={"b"},position={x=13,y=9}}).status=="completed")
assert(#seen==4 and seen[4].mechanism=="teleport")
clean()
print("Manual endpoints, suppression, Rewind, forced and both teleport paths passed")
tr.remove("pos")
seen={}
add("r",2,13,1)
add("h",2,13,2)
register("mounted","mounted","after",function(h,done)
    if h.target=="r" then
        check(h,"mounted","[BEFORE.T.FIELD:mounted] = "..(h.before.mounted and "1" or "0"))
        check(h,"mounted","[AFTER.T.FIELD:mounted] = "..(h.after.mounted and "1" or "0"))
    end
    done()
end)
assert(g.setMount("r","select","h") and #seen==0)
assert(g.setMount("r","on") and #seen==2)
assert(seen[1].after.rider=="r" and seen[2].after.mount=="h" and seen[1].action==seen[2].action)
assert(seen[1].changed.hasRider and seen[1].changed.rider)
register("pair","position","after",function(h,done)
    if h.target=="h" then post=done else done() end
end)
local ride=route("r",4)
assert(ride.status=="suspended" and m.actors.r.x==3 and m.actors.h.x==3 and #seen==3)
assert(g.setMount("r","off"))
assert(#seen==6 and seen[6].before.mount=="h")
post()
assert(ride.status=="interrupted" and ride.cost==5 and not g.shareMount("r","h"))
assert(seen[3].action==seen[7].action and seen[7].context.partner=="h")
tr.remove("pair")
assert(g.setMount("r","on"))
local n=#seen
events.onDelete(ct.h.token)
assert(not g.mountedStatus("r").mounted and #seen==n)
tr.remove("mounted")
clean()
print("Pair commits, role history, dismount during After, retained identity and silent cleanup passed")

seen={}
add("outer",1,19,1)
add("child",1,21,1)
local child,outerId
register("outer","position","after",function(h,done)
    if h.target=="outer" and h.after.x==2 then
        outerId=h.id
        child=route("child",3)
    end
    done()
end)
register("child","position","after",function(h,done)
    if h.target=="child" then
        assert(h.parent==outerId)
        if h.after.x==2 then post=done; return end
    end
    done()
end)
local outer=route("outer",3)
assert(outer.status=="suspended" and child.status=="suspended")
post()
assert(outer.status=="completed" and child.status=="completed" and #seen==6)
tr.remove("outer"); tr.remove("child")
clean()
local prompt
env.user=function() return "" end
env.prompt=function(e,p) prompt=function() assert(tr.answer(e.id,p.key,"",{},false,true)) end end
tr.register({id="ask",owner="guard",event="state",category="position",phase="before",enabled=true,auto=false})
local ask=route("child",4)
assert(ask.status=="suspended")
prompt()
assert(ask.status=="completed")
tr.remove("ask")
clean()
print("Nested movements and GM decline passed")

seen={}
add("mover",6,1,1)
assert(g.registerReaction("guard","ordinary",true,{index=true}))
register("reach","reach","after")
local count=0
g.subscribe("exposure",function(e)
    if e.id=="mover" and e.movementExposure.guard then count=count+1 end
end)
for _,mode in ipairs({"step","withdraw","normal","normal"}) do
    local lease
    if mode=="withdraw" then lease=g.suppressThreat(m.id,{mover="mover",initial=true})
    elseif mode=="normal" and #seen==4 then lease=g.suppressThreat(m.id,{mover="mover",source="guard"}) end
    assert(route("mover",7,{type=mode}).status=="completed")
    if lease then assert(g.releaseSuppression(lease)) end
    st.suppress(function() move("mover",6,1) end)
end
assert(count==1 and #seen==8)
tr.remove("reach")
clean()
print("Five-foot step, Withdraw, Acrobatics suppression, ordinary exposure and independent reach passed")

-- Before may dismount an idle pair while its step is waiting. Do not
-- continue the proposal for a partner who has since been detached.
add("horse",3,13,2)
assert(g.setMount("r","on","horse"))
register("stop","position","before",function(h,done) pre=done end)
local halted=route("r",4)
assert(halted.status=="suspended" and g.setMount("r","off"))
pre()
assert(halted.status=="interrupted" and halted.cost==0)
local stopped=route("b",14)
assert(stopped.status=="suspended" and g.cancelMovement(stopped.movementID))
pre()
assert(stopped.status=="cancelled" and m.actors.b.x==13)
tr.remove("stop")
clean()
register("after","position","after")
st.publish=function() return nil,"after rejected" end
local rejected=route("b",15)
assert(rejected.status=="interrupted" and rejected.cost==5 and m.actors.b.x==14)
local saved
st.publish=function(_,done) saved=done; done("continue"); done("continue"); return "accepted" end
local twice=route("b",16)
saved("continue")
assert(twice.status=="completed" and twice.cost==10)
st.publish=publish
tr.remove("after")
local allowed=true
register("disable","position","after",function(h,done) allowed=false; done() end)
local restricted=route("b",18,{allowed=function() return allowed end})
assert(restricted.status=="interrupted" and restricted.cost==5)
tr.remove("disable")
clean()
print("Before dismount, stale callbacks, rejected After, duplicate callback and ability checks passed")

local original=MGRegistry.relations
MGRegistry.relations=function() error("unexpected reach query") end
local count=0
st.publish=function() count=count+1; error("cold publication") end
local function bench()
    local start=os.clock()
    for i=1,300 do move("b",17+i%2,9) end
    return (os.clock()-start)*1000
end
local cold=bench()
assert(count==0)
PF1TR=nil
local off=bench()
assert(route("b",18).status=="completed")
print(string.format("300 manual changes, absent %.2f ms, cold %.2f ms, zero publications and relation snapshots",off,cold))
