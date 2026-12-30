-- Host-only validation and resumable movement. No route selection here.
local active,byActor,history,queue,hooks,listeners={},{},{},{},{},{}
local serial=0
local types={normal=true,step=true,charge=true,double=true,withdraw=true,forced=true,teleport=true}
local function number(n) return type(n)=="number" and n>=0 and n<math.huge end
local function valid(p)
    return type(p)=="table" and type(p.x)=="number" and type(p.y)=="number"
        and p.x%1==0 and p.y%1==0 and math.abs(p.x)<1000000 and math.abs(p.y)<1000000
end
local function same(p,q) return p.x==q.x and p.y==q.y end
local function point(p) return MGGrid.point(p.x,p.y,p.size) end
local function delta(m,from,to,parity,mode)
    local d=m.units
    if mode=="teleport" then return MGGrid.distance(m,MGGrid.point(from.x,from.y),MGGrid.point(to.x,to.y)),parity end
    if from.x~=to.x and from.y~=to.y then
        if m.diagonal==1.5 then d,parity=d*(1+parity),1-parity
        elseif m.diagonal=="*" then d=d*math.sqrt(2) end
    end
    return d,parity
end

-- Integer samples of one straight segment (also used for non-45 degree charges).
function line(p,q)
    local dx,dy=q.x-p.x,q.y-p.y
    local count=math.max(math.abs(dx),math.abs(dy))
    local path={point(p)}
    for i=1,count do
        path[i+1]=MGGrid.point(math.floor(p.x+dx*i/count+.5),math.floor(p.y+dy*i/count+.5),p.size)
    end
    return path
end

local function transition(m,a,p,q,opt,parity,index,last)
    local mode=opt.type or "normal"
    if mode~="teleport" and math.max(math.abs(p.x-q.x),math.abs(p.y-q.y))~=1 then
        return nil,"nonadjacent transition"
    end
    if same(p,q) then return nil,"zero transition" end
    local pass,stop,cost,knowledge=MGGrid.placement(m,a,q.x,q.y)
    if not pass or (not stop and (last or mode=="charge" or mode=="step")) then
        return nil,"blocked or occupied destination"
    end
    if opt.requireTerrain and knowledge~="known" then return nil,"terrain unknown" end
    -- A diagonal charge sweeps through the two side cells as well as
    -- its landing footprint. Creatures in either corner obstruct the lane.
    if mode=="charge" and p.x~=q.x and p.y~=q.y then
        local n=a.size
        for _,side in ipairs({{p.x<q.x and p.x or p.x+n-1,q.y>p.y and q.y+n-1 or q.y},
                {q.x>p.x and q.x+n-1 or q.x,p.y<q.y and p.y or p.y+n-1}}) do
            local x,y=side[1],side[2]
            for id in pairs(m.occupied[MGGrid.key(x,y)] or {}) do
                if id~=a.id and id~=a.mountID then return nil,"creature obstructs charge" end
            end
            local mult,state=MGGrid.terrainAt(m,x,y)
            if opt.requireTerrain and state~="known" then return nil,"terrain unknown" end
            if mult>1 and not opt.allowDifficult then return nil,"difficult terrain" end
            if state~="known" then knowledge=state end
        end
    end
    if mode~="teleport" and MGGrid.blocked(m,p.x,p.y,q.x,q.y,"move",a.size,nil,index==(opt.start or 1)) then return nil,"wall" end
    if (mode=="step" or mode=="charge") and cost>1 and not opt.allowDifficult then return nil,"difficult terrain" end
    local distance,nextParity=delta(m,p,q,parity,mode)
    if mode=="step" and distance>5 then return nil,"step exceeds five feet" end
    local left=MGGrid.difference(p,q)
    local height=MGRegistry.elevation(m,a)
    local exposure,risk,conditional,members={},{},{}
    if mode~="teleport" then exposure,risk,conditional,members=MGRegistry.departure(m,left,a,opt.relevant,height,opt,index,p,q) end
    if opt.safe and mode~="step" and mode~="teleport" and (MGRegistry.freshness(m)~="valid" or next(risk)) then
        return nil,"threatened or pending"
    end
    local event={id=a.id,actor=a.id,members=members,map=m.id,from=point(p),to=point(q),departed=left,
        entered=MGGrid.difference(q,p),index=index,type=mode,context=opt.context,
        distance=distance,cost=mode=="teleport" and 0 or distance*cost,parity=nextParity,
        terrain=cost,terrainStatus=knowledge,exposure=exposure,freshness=MGRegistry.freshness(m)}
    event.movementExposure,event.conditionalExposure,event.execution=risk,conditional,opt.execution
    event.fromHeight,event.toHeight=height,height
    event.from.elevation,event.to.elevation=height,height
    if opt.allowed then
        local ok,allow,why=pcall(opt.allowed,a,event)
        if not ok or not allow then return nil,why or "movement restricted" end
    end
    return event
end

function validate(a,path,opt)
    opt=opt or {}
    local m=MGRegistry.maps[a.map]
    if not m or m.problem then return nil,m and m.problem or "unknown map" end
    if type(path)~="table" or #path<1 or type(opt)~="table" or not types[opt.type or "normal"]
        or (opt.budget~=nil and not number(opt.budget)) or (opt.minimum~=nil and not number(opt.minimum))
        or (opt.conditional and type(opt.conditional)~="function") or (opt.relevant and type(opt.relevant)~="function") then return nil,"invalid path options" end
    if m.portable and (opt.type=="step" or opt.type=="charge" or opt.type=="withdraw") then
        return nil,"unsupported movement type"
    end
    if opt.snapshot and not opt._internal and not PF1MapGeometry.isCurrent(opt.snapshot) then return nil,"stale recommendation" end
    if opt.type=="teleport" and (a.riderID or a.mountID) and valid(path[2]) then
        local b=m.actors[a.riderID or a.mountID]
        if b and MGMounted.overlaps(MGGrid.point(path[2].x,path[2].y,a.size),b) then
            return nil,"occupied by linked partner"
        end
    end
    local start=opt.start or 1
    if not number(start) or start%1~=0 or start<1 or start>#path then return nil,"invalid start index" end
    local r={valid=false,transitions={},cost=0,distance=0,terrainStatus="known",exposure={},movementExposure={},conditionalExposure={},
        freshness=MGRegistry.freshness(m),revision=m.revision,epoch=m.epoch}
    local function fail(i,why) r.firstInvalid=i; r.reason=why; return r end
    if opt.map and opt.map~=m.id then return fail(start,"map changed") end
    if (opt.type=="step" or opt.type=="teleport") and #path~=2 then return fail(start,"expected one transition") end
    local last=opt.nextOnly and math.min(start+1,#path) or #path
    for i=opt._internal and start or 1,last do
        local p=path[i]
        if not valid(p) or (p.size and p.size~=a.size) or (p.map and p.map~=m.id) then
            return fail(math.max(1,i-1),"invalid anchor or footprint")
        end
    end
    if not same(a,path[start]) then return fail(start,"actor moved") end
    local pass,stop,terrain,status=true,true,1,"known"
    if opt.type~="teleport" then pass,stop,terrain,status=MGGrid.placement(m,a,a.x,a.y,false,true) end
    if not pass or (start==#path and not stop) then return fail(start,"invalid origin") end
    r.terrainStatus=status
    if opt.requireTerrain and status~="known" then return fail(start,"terrain unknown") end
    if (opt.type=="step" or opt.type=="charge") and terrain>1 and not opt.allowDifficult then return fail(start,"difficult terrain") end
    if opt.type=="charge" then
        if not valid(path[#path]) or #path<2 or not MGGrid.inside(m,path[#path].x,path[#path].y,a.size) then return fail(start,"invalid charge") end
        if not opt.allowTurns then
            if math.max(math.abs(path[#path].x-path[1].x),math.abs(path[#path].y-path[1].y))~=#path-1 then
                return fail(start,"charge turns")
            end
            local straight=line(path[1],path[#path])
            for i=1,last do
                if not straight[i] or not same(path[i],straight[i]) then return fail(math.max(i-1,1),"charge turns") end
            end
            if #straight~=#path then return fail(start,"charge turns") end
            if MGGrid.blocked(m,a.x,a.y,path[#path].x,path[#path].y,"move",a.size,nil,true) then
                return fail(start,"charge crosses wall")
            end
        end
        if opt.chargeTarget then
            local t=m.actors[opt.chargeTarget]
            if not t or t.x~=opt.targetX or t.y~=opt.targetY or t.size~=opt.targetSize then
                return fail(start,"charge target changed")
            end
            if type(opt.chargeProfile)~="table" or not MGPlans.chargeValid(m,a,path,opt) then return fail(start,"charge position changed") end
        end
    end
    local shared=(a.mountID or a.riderID) and MGMounted.budget(a).remaining
    local parity,previous=opt._parity or 0,opt._distance or 0
    for i=1,opt._internal and 0 or start-1 do
        local d
        d,parity=delta(m,path[i],path[i+1],parity,opt.type)
        previous=previous+d
    end
    for i=start,last-1 do
        local p,q=path[i],path[i+1]
        local e,why=transition(m,a,MGGrid.point(p.x,p.y,a.size),MGGrid.point(q.x,q.y,a.size),opt,parity,i,i+1==#path)
        if not e then return fail(i,why) end
        if shared and r.cost+e.cost>shared then return fail(i,"mounted movement budget exceeded") end
        if opt.budget and r.cost+e.cost>opt.budget then return fail(i,"movement budget exceeded") end
        r.transitions[#r.transitions+1]=e
        r.distance,r.cost,parity=r.distance+e.distance,r.cost+e.cost,e.parity
        if e.terrainStatus=="unavailable" or r.terrainStatus=="known" then r.terrainStatus=e.terrainStatus end
        MGRegistry.merge(r.exposure,e.exposure)
        MGRegistry.merge(r.movementExposure,e.movementExposure)
        MGRegistry.merge(r.conditionalExposure,e.conditionalExposure)
    end
    if opt.type=="charge" and last==#path and previous+r.distance<(opt.minimum or 10) then
        return fail(last-1,"charge too short")
    end
    r.valid=true
    return r
end

function subscribe(key,fn,pre)
    if type(key)~="string" or key=="" or (fn~=nil and type(fn)~="function") then return nil,"invalid hook" end
    local bucket=pre and hooks or listeners
    bucket[key]=fn
    return true
end
local function publish(stage,j,event)
    for _,fn in pairs(listeners) do
        if not pcall(fn,stage,j.id,event or j.state) then MGGrid.count("listenerErrors") end
    end
end
function status(id)
    local j=active[id]
    return j and j.state or history[id]
end
function busy(actor) return byActor[actor]~=nil end
function stateParent(actor)
    local j=byActor[actor]
    return j and j.parent
end
function markState(actor,id,waiting)
    local j=byActor[actor]
    if j and j.id==id then
        j.stateWait=waiting
        if not waiting then j.recheck=true end
    end
end
function stateWaiting(actor,id)
    local j=byActor[actor]
    return j and (not id or j.id==id) and j.stateWait
end
function committing(actor)
    local j=byActor[actor]
    return j and j.writing
end
function committedCost(id)
    local j=byActor[id]
    if j and j.writing and j.event then return j.event.cost end
end
function decorate(e)
    local j=byActor[e.id]
    if not j or not j.writing or not j.event or not same(e.position,j.event.to) or not same(e.previous,j.event.from) then return end
    local v=j.event
    e.type,e.context,e.movementID,e.transitionID,e.index=v.type,v.context,j.id,v.transitionID,v.index
    e.phase,e.movementExposure,e.exact="committed",v.movementExposure,true
    e.exposure,e.fullPath=v.exposure,j.path
    e.conditionalExposure,e.execution=v.conditionalExposure,v.execution
    e.members=v.members
    if e.transitions[1].reachExited then
        v.reachExited,v.reachEntered=e.transitions[1].reachExited,e.transitions[1].reachEntered
    end
    e.transitions[1]=v
    j.committed=e
end
local function update(j)
    local s=j.state
    s.remainingPath={}
    for i=j.index,#j.path do s.remainingPath[#s.remainingPath+1]=point(j.path[i]) end
    if j.opt.budget then s.remaining=j.opt.budget-s.cost end
    local a=MGRegistry.actors[j.actor]
    s.position=a and point(a) or nil
end
local function finish(j,stage,why)
    if not active[j.id] then return end
    local s=j.state
    if j.stopClock then j.stopClock(); j.stopClock=nil end
    s.status,s.reason=stage,why
    s.transition,s.waitingFor=nil,nil
    update(j)
    if j.partner then byActor[j.partner]=nil end
    byActor[j.actor],active[j.id],history[j.id]=nil,nil,s
    queue[#queue+1]=j.id
    if #queue>64 then history[table.remove(queue,1)]=nil end
    publish(stage,j)
    if j.callback and not pcall(j.callback,s) then MGGrid.count("listenerErrors") end
end
function cancel(id,reason)
    local j=active[id]
    if not j then return nil,"movement not active" end
    if j.writing then j.cancelled=reason or "cancelled" else finish(j,"cancelled",reason or "cancelled") end
    return true
end
function detach(actor)
    local j=byActor[actor]
    if j and not j.writing then finish(j,"interrupted","actor removed") end
end
local function check(j)
    if MGNative and MGNative.ready then MGNative.pump() end
    local a=MGRegistry.actors[j.actor]
    if not a or (a.mountID or a.riderID)~=j.partner or a.token~=j.token or a.size~=j.size or MGRegistry.maps[a.map]~=j.map then
        return nil,"actor changed"
    end
    if j.recheck and MGNative and MGNative.canContinue and j.opt.type~="forced" then
        j.recheck=nil
        if not MGNative.canContinue(j.actor) or (j.partner and not MGNative.canContinue(j.partner)) then
            return nil,"Actor unavailable after reaction"
        end
    end
    local options={}
    for k,v in pairs(j.opt) do options[k]=v end
    options.execution=options.execution or j.id
    options.start,options.budget,options.nextOnly=j.index,j.state.remaining,true
    options._internal,options._distance,options._parity=true,j.state.distance,j.parity
    local r,err=validate(a,j.path,options)
    if not r or not r.valid then return nil,err or r.reason end
    local e=r.transitions[1]
    j.state.freshness=r.freshness
    e.movementID,e.transitionID,e.path=j.id,j.id.."/"..j.index,j.path
    return e,a
end
local drive

-- A paced job owns at most one pending step. Arm only after a confirmed
-- commit, and re-enter above validation and all hooks for the next step.
local function waitForStep(j)
    local s=j.state
    if s.timing=="instant" then return false end
    local function tick()
        if active[j.id]~=j or not j.stopClock then return end
        j.stopClock=nil
        drive(j)
    end
    local stop,why=MGMoveClock.after(s.delayMs,tick)
    if not stop then
        -- No timer. Continue this job iteratively, including all hooks,
        -- validation and events. Never synthesize a reaction suspension.
        s.timing,s.timingReason="instant",why
        return false
    end
    j.stopClock=stop
    s.waitingFor,s.timing="timer","timer"
    update(j)
    return true
end

-- Explicitly consume a pending timer early. Never bypass a reaction.
function advance(id)
    local j=active[id]
    if not j or j.state.waitingFor~="timer" then
        return nil,"no pending clock step"
    end
    if j.stopClock then j.stopClock(); j.stopClock=nil end
    drive(j)
    return true
end

-- Only the executor can hold the next step. A synchronous callback stays
-- inside the normal drive loop, a deferred one re-enters above validation.
local function barrier(j,b,event)
    if not b then return end
    local inline,used=true,false
    j.stateWait=true
    local function resume(ok,why)
        if used or active[j.id]~=j then return end
        used,j.stateWait,j.recheck=true,nil,true
        if j.cancelled then return finish(j,"cancelled",j.cancelled) end
        if not ok then return finish(j,"interrupted",why) end
        if inline then return end
        if j.index==#j.path then return finish(j,"completed") end
        j.state.waitingFor,j.state.status=nil,"running"
        if j.state.delayMs==0 or not waitForStep(j) then drive(j) end
    end
    local decision=MGState.deliver(b,event,resume)
    inline=false
    if not active[j.id] then return true end
    if decision=="suspend" and not used then
        j.state.status,j.state.waitingFor="suspended","reaction"
        update(j)
        publish("suspended",j,event)
        return true
    end
    j.stateWait=nil
end

local function run(j)
    local s=j.state
    s.status,s.waitingFor="running",nil
    while active[j.id] and j.index<#j.path do
        local e,a=check(j)
        if not e then return finish(j,"interrupted",a) end
        if not j.event then
            j.event,j.nextHook=e,1
            s.transition=e
            publish("before",j,e)
        end
        while active[j.id] and j.nextHook<=#j.hooks do
            if j.nextHook>1 then
                e,a=check(j)
                if not e then return finish(j,"interrupted",a) end
            end
            s.transition=e
            local fn=j.hooks[j.nextHook]
            j.nextHook=j.nextHook+1
            local used,inline=false,true
            local function resume(proceed,why)
                if used or not active[j.id] then return false end
                used=true
                if proceed==false then finish(j,"interrupted",why or "interrupted")
                elseif not inline then drive(j) end
                return true
            end
            local ok,decision,why=pcall(fn,e,resume)
            inline=false
            if not active[j.id] then return end
            if not ok then return finish(j,"failed",tostring(decision)) end
            if not used and decision=="suspend" then
                s.status,s.waitingFor="suspended","reaction"
                update(j)
                publish("suspended",j,e)
                return
            end
            used=true
            if decision==false then return finish(j,"interrupted",why or "interrupted") end
        end
        if not active[j.id] then return end
        e,a=check(j)
        if not e then return finish(j,"interrupted",a) end
        if not active[j.id] then return end
        local observation=MGState and MGState.capture(a,"guided",e,nil,j.parent)
        j.event,j.writing=e,true
        local ok,why=MGNative.commitStep(a,e.to)
        j.writing=false
        if not ok or not j.committed then return finish(j,"failed",why or "missing movement event") end
        s.cost,s.distance=s.cost+e.cost,s.distance+e.distance
        s.completedPath[#s.completedPath+1]=point(e.to)
        j.index,j.parity=j.index+1,e.parity
        s.position,s.transition=point(e.to),nil
        if j.opt.budget then s.remaining=j.opt.budget-s.cost end
        local committed=j.committed
        if observation then MGState.freeze(observation,committed) end
        publish("committed",j,committed)
        j.event,j.committed=nil,nil
        if barrier(j,observation,committed) then return end
        if j.cancelled then return finish(j,"cancelled",j.cancelled) end
        if active[j.id] and j.index<#j.path and s.delayMs>0 and waitForStep(j) then return end
    end
    finish(j,"completed")
end
drive=function(j)
    local stamp=MGGrid.clock()
    local ok,err=pcall(run,j)
    if not ok then j.writing=false; finish(j,"failed",tostring(err)) end
    MGGrid.timed("execution",stamp)
end
function execute(a,path,opt,callback)
    if byActor[a.id] or (MGNative and MGNative.relocatingActor and MGNative.relocatingActor(a.id)) then return nil,"actor already moving" end
    if type(opt)~="table" or (callback and type(callback)~="function") or (opt.before and type(opt.before)~="function") then
        return nil,"invalid movement options"
    end
    if opt._internal or opt._parity or opt._distance then return nil,"invalid movement options" end
    local delay=opt.delayMs
    if delay==nil then delay=100 end
    if not number(delay) or delay%1~=0 or delay>60000 then return nil,"invalid delayMs" end
    local r,why=validate(a,path,opt)
    if not r then return nil,why end
    if not r.valid then return nil,r.reason,r end
    if opt.start and opt.start~=1 or opt.nextOnly then return nil,"supply complete path" end
    serial=serial+1
    local id="mg/"..serial
    local j={id=id,actor=a.id,map=MGRegistry.maps[a.map],token=a.token,size=a.size,path={},index=1,
        opt={},callback=callback,hooks={},state={movementID=id,actor=a.id,map=a.map,type=opt.type or "normal",delayMs=delay,
        timing=delay==0 and "instant" or nil,context=opt.context,status="planned",completedPath={point(a)},distance=0,cost=0,freshness=r.freshness}}
    for k,v in pairs(opt) do j.opt[k]=v end
    for i,p in ipairs(path) do j.path[i]=MGGrid.point(p.x,p.y,a.size) end
    local keys={}
    for key in pairs(hooks) do
        if key~="pf1geo.state" or not MGState or MGState.wantsBefore() then keys[#keys+1]=key end
    end
    table.sort(keys)
    for _,key in ipairs(keys) do j.hooks[#j.hooks+1]=hooks[key] end
    if opt.before then j.hooks[#j.hooks+1]=opt.before end
    j.parent=MGState and MGState.parent(opt.context)
    j.partner=a.mountID or a.riderID
    if j.partner then byActor[j.partner]=j end
    active[id],byActor[a.id]=j,j
    update(j)
    if opt.type=="teleport" then
        -- Preserve the movement handle, final state and completion callback.
        -- A relocation has no physical departure, hook or step notification.
        local e=r.transitions[1]
        e.movementID,e.transitionID=id,id.."/1"
        local observation=MGState and MGState.capture(a,"teleport",e,nil,j.parent)
        j.writing=true
        local ok,done,err=pcall(MGNative.teleportBatch,j.map,{{id=a.id,original=point(a),requested=j.path[2]}},false,j.id)
        j.writing=false
        if ok and done then
            j.state.distance,j.state.completedPath[2],j.index=r.distance,j.path[2],2
            if not barrier(j,observation,e) then finish(j,"completed") end
        else finish(j,"failed",ok and err or tostring(done)) end
        return id,j.state
    end
    publish("planned",j)
    if active[id] then drive(j) end
    return id,j.state
end

function onClose()
    for _,j in pairs(active) do
        if j.stopClock then j.stopClock() end
    end
    active,byActor={},{}
end
