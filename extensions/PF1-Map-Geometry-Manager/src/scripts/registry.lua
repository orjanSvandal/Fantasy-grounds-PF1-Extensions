-- Session-local host state. No CT or campaign writes from geometry code.
maps, actors, listeners = {}, {}, {}
local templates, templateCount = {},0

function touch(m)
    m.epoch=(m.epoch or 0)+1
end

function register(info)
    info.epoch=0
    maps[info.id] = MGGrid.new(info)
    return info
end

function profile(config,base,index)
    local p = config[index or config.active] or {}
    local value = p.value or 0
    if p.mode == "add" then base = base+value elseif p.mode == "static" then base = value end
    return math.max(0,base), math.max(0,p.minimum or 0)
end

local function template(m,a)
    local key = table.concat({m.units,m.diagonal,a.size,a.minimum,a.effective},"/")
    if m.portable then key="spatial/"..key end
    if templates[key] then MGGrid.count("templateHits"); return templates[key] end
    local offsets, body = {}, MGGrid.point(0,0,a.size)
    local n = math.floor(a.effective/m.units)
    for y=-n,n+a.size-1 do
        for x=-n,n+a.size-1 do
            local p = MGGrid.point(x,y)
            if not MGGrid.covers(body,x,y) and MGGrid.inRange(m,body,p,a.minimum,a.effective) then
                offsets[#offsets+1] = p
            end
        end
    end
    if templateCount>=64 then templates,templateCount = {},0 end
    templates[key],templateCount = offsets,templateCount+1
    return offsets
end

local function invalidate(m,a)
    a.layer=nil
    if a.candidates then MGGrid.index(m.reverse,a.candidates,a.id,nil) end
    a.geometric,a.candidates,a.lanes,a.uncovered,a.covered,a.wallCover = nil,nil,nil,nil,nil,nil
end

local function origins(m,a)
    local candidates,lanes,wallCover={},{},{}
    -- Keep the raw planar template intact. An elevated target can clear
    -- a minimum-reach hole, including directly above the attacker.
    local points=a.raw
    a.verticalOnly={}
    if a.minimum>m.units then
        points={}
        for _,off in ipairs(template(m,{size=a.size,minimum=0,effective=a.effective})) do
            local p=MGGrid.point(a.x+off.x,a.y+off.y)
            if MGGrid.inside(m,p.x,p.y,1) then
                points[#points+1]=p
                if MGGrid.distance(m,a,p)<a.minimum then a.verticalOnly[MGGrid.key(p.x,p.y)]=true end
            end
        end
    end
    if a.effective>0 then
        for _,p in ipairs(a.cells or MGGrid.cells(a)) do
            local k=MGGrid.key(p.x,p.y)
            a.verticalOnly[k],lanes[k]=true,true
            candidates[#candidates+1]=p
        end
    end
    for _,p in ipairs(points) do
        local rays
        if m.portable then
            -- Spatial reach needs an opening, not d20's four clear threat rays.
            rays=MGCover.test(m,a,p,{any=true})
        else rays=MGCover.lanesFor(m,a,p) end
        if rays then
            candidates[#candidates+1]=p
            lanes[MGGrid.key(p.x,p.y)]=rays
        elseif not m.portable and (not a.verticalOnly[MGGrid.key(p.x,p.y)] or m.raised) and MGCover.test(m,a,p,{any=true,limit=a.effective}) then
            wallCover[#wallCover+1]=p
        end
    end
    return candidates,lanes,wallCover
end

local function visible(m,a,p,key,lanes)
    local row=(m.raised or a.elevation or (a.z or 0)~=0) and m.occupied[key]
    if row then
        local occupied,covered=false,false
        for _,b in pairs(row) do
            if b.id~=a.id and b.id~=a.mountID and b.id~=a.riderID then
                occupied=true
                if MGGrid.meleeRange(m,a,b,a.minimum,a.effective,a,p) and
                    (not a.verticalOnly[key] or MGGrid.meleeDistance(m,a,b,a,p)>0) then
                    if lanes and MGCover.uncovered(m,a,p,lanes,b) then return true end
                    covered=true
                end
            end
        end
        if occupied then return false,covered end
    end
    if a.verticalOnly[key] then return false,false end
    if m.raised and lanes and lanes~=true then
        return MGCover.uncovered(m,a,p,lanes,{elevation=MGGrid.bottom(m,a),size=1}),true
    end
    return lanes and MGCover.uncovered(m,a,p,lanes),true
end
local function filter(m,a,candidates,lanes,wallCover)
    local cells,uncovered,covered={},{},{}
    for _,p in ipairs(wallCover) do
        if not m.raised and not a.elevation then covered[#covered+1]=p
        else
            local _,shade=visible(m,a,p,MGGrid.key(p.x,p.y))
            if shade then covered[#covered+1]=p end
        end
    end
    for _,p in ipairs(candidates) do
        local key=MGGrid.key(p.x,p.y)
        local clear,shade=visible(m,a,p,key,lanes[key])
        if clear then
            cells[#cells+1]=p
            uncovered[key]=true
        elseif shade then covered[#covered+1]=p end
    end
    return cells,uncovered,covered
end

function filterReach(m,a)
    return filter(m,a,origins(m,a))
end

-- Recheck nearby soft cover after placement changes. Keep the expensive
-- wall-only origins intact, including lanes temporarily screened by a token.
local function screens(m,before,after,batch)
    for id,a in pairs(m.allies or {}) do
        if a.candidates and a~=after and (m.raised or a.effective>m.units) and not (batch and batch[id]) then
            local function near(p)
                return p and MGGrid.distance(m,a,p)<=a.effective+m.units
            end
            local affected=near(before) or near(after)
            if batch then
                for _,body in pairs(batch) do
                    if near(body.previous) or near(body) then affected=true; break end
                end
            end
            if affected then
                a.geometric,a.uncovered,a.covered=filter(m,a,a.candidates,a.lanes,a.wallCover)
                MGGrid.count("screenUpdates")
            end
        end
    end
end

function raise(m,a,z)
    a.z=z
    if (z or 0)~=0 then m.raised=true end
    touch(m)
    if a.candidates then a.geometric,a.uncovered,a.covered=filter(m,a,a.candidates,a.lanes,a.wallCover) end
    screens(m,nil,a)
end

local function finish(m,a)
    invalidate(m,a)
    a.due = nil
    if m.problem then a.status = "unavailable"; return end
    local start = MGGrid.clock()
    a.candidates,a.lanes,a.wallCover=origins(m,a)
    a.geometric,a.uncovered,a.covered=filter(m,a,a.candidates,a.lanes,a.wallCover)
    MGGrid.index(m.reverse,a.candidates,a.id,a)
    a.status = "valid"
    touch(m)
    MGGrid.count("reachBuilds")
    MGGrid.timed("reach",start)
end

function complete(a)
    if a.due and actors[a.id]==a then finish(maps[a.map],a) end
end

function flush(now)
    for _,m in pairs(maps) do
        for _,a in pairs(m.allies or {}) do
            if a.due and not a.scheduled and a.due<=now then
                finish(m,a)
                if MGOverlay then MGOverlay.changed(m.id) end
            end
        end
    end
end

local function rawCells(m,a)
    local raw={}
    for _,offset in ipairs(template(m,a)) do
        local p = MGGrid.point(a.x+offset.x,a.y+offset.y)
        if MGGrid.inside(m,p.x,p.y,1) then raw[#raw+1]=p end
    end
    return raw
end

-- For inspection and hypothetical attacks only. No registration or index writes.
function reachAt(m,a,limit,minimum)
    local q={z=a.z,elevation=a.elevation,bodyHeight=MGGrid.body(m,a),mountID=a.mountID,riderID=a.riderID,id=a.id,x=a.x,y=a.y,size=a.size,faction=a.faction,config=a.config,
        effective=limit or a.effective,minimum=minimum or a.minimum}
    if q.effective>64*m.units then return nil,"unsupported reach" end
    q.raw=rawCells(m,q)
    if not m.problem then q.geometric,q.uncovered,q.covered=filterReach(m,q) end
    return q
end

local function rebuild(m,a,moving,now)
    invalidate(m,a)
    a.due,a.raw = nil,{}
    m.allies = m.allies or {}
    m.allies[a.id] = nil
    if not a.config.enabled then a.status = "disabled"; return end
    a.spatialOnly=not m.portable and a.faction~="friend" and not a.riderID and not a.mountID and not next(a.indexed or {})
    if a.spatialOnly and not m.stateReach then a.status = "untracked"; return end
    if a.effective/m.units>64 or a.size>32 then a.status = "unsupported"; return end
    m.allies[a.id] = a
    a.raw=rawCells(m,a)
    if moving and not m.portable and not m.stateReach then
        a.status,a.due = "pending",now+1
    else finish(m,a) end
end

-- Publish all occupied bodies first. Reach must never see a half-moved group.
-- Preserve the actor records and registration tables. No movement listeners.
function relocate(m,updates)
    local changed={}
    for id,p in pairs(updates) do
        local a=m.actors[id]
        local raised=(p.z or 0)~=(a.z or 0)
        if raised then m.raised=true end
        a.px,a.py,a.z=p.px,p.py,p.z
        if raised or p.force or a.x~=p.x or a.y~=p.y then
            changed[id]=a
            invalidate(m,a)
            MGGrid.index(m.occupied,a.cells,id,nil)
            a.previous=MGGrid.point(a.x,a.y,a.size)
            a.x,a.y,a.size=p.x,p.y,p.size or a.size
            a.cells=MGGrid.cells(a)
            if not a.mountID then MGGrid.index(m.occupied,a.cells,id,a) end
        end
    end
    if not next(changed) then return end
    touch(m)
    for _,a in pairs(changed) do rebuild(m,a,false,0) end
    screens(m,nil,nil,changed)
end

-- A non-friendly actor normally has no persistent index. An explicit
-- index request opts it in until the final such registration is removed.
function registrationChanged(m,a)
    if a.faction~="friend" and (a.spatialOnly or a.status=="untracked" or not next(a.indexed or {})) then
        rebuild(m,a,false,0)
    end
    touch(m)
end

function geometry(m,segments,problem,boundsChanged)
    local changed,all = MGGrid.replace(m,segments,problem,boundsChanged)
    if not all and #changed==0 then return false end
    touch(m)
    for _,a in pairs(m.allies or {}) do
        local radius = a.effective/m.units
        local affected = all
        for _,s in ipairs(changed) do
            if math.max(s.ax,s.bx)>=a.x-radius and math.min(s.ax,s.bx)<=a.x+a.size+radius
                and math.max(s.ay,s.by)>=a.y-radius and math.min(s.ay,s.by)<=a.y+a.size+radius then
                affected = true
                break
            end
        end
        if boundsChanged then a.raw=rawCells(m,a) end
        if affected and not a.due then finish(m,a) end
    end
    return true
end

function remove(id,replacing)
    local a = actors[id]
    if not a then return end
    if not replacing and (a.mountID or a.riderID) then
        if MGTravel then MGTravel.detach(id) end
        if MGState then MGState.restore(function() MGMounted.detach(a) end)
        else MGMounted.detach(a) end
    end
    local m = maps[a.map]
    touch(m)
    invalidate(m,a)
    MGGrid.index(m.occupied,a.cells,id,nil)
    m.actors[id], actors[id] = nil,nil
    if m.allies then m.allies[id] = nil end
    if not replacing then screens(m,a); if MGTravel then MGTravel.detach(id) end end
end

function drop(map)
    local m = maps[map]
    if m then
        for id in pairs(m.actors) do remove(id,true); if MGTravel then MGTravel.detach(id) end end
        maps[map] = nil
    end
end

-- Joining registrations at read time keeps activation O(1).
-- Session leases belong to callers, independently of token and CT churn.
local leases,serial={},0
local function changed(id)
    local m=maps[id]
    if m then
        touch(m)
        if MGOverlay then MGOverlay.reactions(id) end
    end
end
function suppress(map,o)
    local m=maps[map]
    if not m or type(o)~="table" or not (o.source or o.registration or o.mover or o.execution) then return nil,"missing suppression scope" end
    if (o.source and not m.actors[o.source]) or (o.mover and not m.actors[o.mover]) then return nil,"unknown actor" end
    for _,k in ipairs({"source","registration","mover","execution"}) do
        if o[k]~=nil and (type(o[k])~="string" or o[k]=="") then return nil,"invalid "..k end
    end
    local r={map=map,source=o.source,registration=o.registration,mover=o.mover,execution=o.execution}
    if o.initial then r.steps={[1]=true}; r.last=1 end
    if o.transitions then
        if r.steps or type(o.transitions)~="table" or #o.transitions==0 then return nil,"invalid transitions" end
        r.steps,r.last={},0
        for _,i in ipairs(o.transitions) do
            if type(i)~="number" or i<1 or i%1~=0 then return nil,"invalid transition" end
            r.steps[i],r.last=true,math.max(i,r.last)
        end
    end
    serial=serial+1
    local id="suppression/"..serial
    leases[id]=r
    changed(map)
    return id
end
function release(id)
    local r=leases[id]
    if not r then return false end
    leases[id]=nil
    changed(r.map)
    return true
end
local function matches(r,m,a,execution)
    return r.map==m.id and (not r.mover or (a and r.mover==a.id))
        and (not r.execution or r.execution==execution)
end
function horizon(m,a,execution)
    local n=0
    local b=a and (a.mountID or a.riderID) and m.actors[a.mountID or a.riderID]
    for _,r in pairs(leases) do
        if r.last and (matches(r,m,a,execution) or (b and matches(r,m,b,execution))) then n=math.max(n,r.last) end
    end
    return n
end
function eligible(m,id,name,a,execution,index)
    for _,r in pairs(leases) do
        if matches(r,m,a,execution) and (not r.source or r.source==id)
            and (not r.registration or r.registration==name) and (not r.steps or r.steps[index]) then return false end
    end
    return true
end
function active(m,a)
    for name in pairs(a.registrations) do if eligible(m,a.id,name) then return true end end
    return false
end

-- The reverse index is planar. Resolve the particular departure layer
-- here, before applying registration policies. Bare XY queries stay planar.
local function threatens(m,a,p,key,mover,body)
    if body and (m.raised or body.elevation or (body.z or 0)~=0) then
        -- The shaded cell already tested this exact single occupant.
        local row=m.occupied[key]
        if row and body.id and row[body.id]==body and not body.riderID
            and next(row)==body.id and not next(row,body.id) then return a.uncovered[key] end
        -- A path can leave the same square along eight edges and in
        -- several searches. Cache just one mover layer per reactor,
        -- bounded by its indexed cells. Never memoize reaction policy.
        local layer
        if body.id and m==maps[m.id] then
            layer=a.layer
            if layer and layer.epoch==m.epoch and layer.id==body.id and layer.z==body.z
                and layer.elevation==body.elevation and layer.height==body.bodyHeight
                and layer.size==body.size and layer.noHeight==body.noHeight then
                if layer[key]~=nil then return layer[key] end
            else
                layer={epoch=m.epoch,id=body.id,z=body.z,elevation=body.elevation,
                    height=body.bodyHeight,size=body.size,noHeight=body.noHeight}
                a.layer=layer
            end
        end
        local inBand=not a.verticalOnly[key]
        if body.z~=a.z or body.elevation~=a.elevation then
            local d,longest=MGGrid.meleeDistance(m,a,body,a,p)
            inBand=d>0 and MGGrid.meleeBand(m,d,longest,a.minimum,a.effective)
        end
        local clear=inBand and MGCover.uncovered(m,a,p,a.lanes[key],body)
        if layer then layer[key]=clear end
        return clear
    end
    if a.verticalOnly[key] then return false end
    if not mover and m.raised then return MGCover.uncovered(m,a,p,a.lanes[key]) end
    return a.uncovered[key] or (mover and MGCover.uncovered(m,a,p,a.lanes[key],mover))
end

function lookup(m,points,active,mover,predicate,execution,index,departureHeight)
    local out,risk = {},nil
    local body=mover
    if departureHeight and m.raised and departureHeight~=MGGrid.bottom(m,mover) then
        body={id=mover.id,elevation=departureHeight,bodyHeight=MGGrid.body(m,mover)}
    end
    for _,p in ipairs(points) do
        local key=MGGrid.key(p.x,p.y)
        local row = m.reverse[key]
        if row then
            for id,other in pairs(row) do
                local relevant=not mover or (id~=mover.id and id~=mover.mountID and id~=mover.riderID and (predicate or other.faction~=mover.faction))
                local target=(not departureHeight and (p.elevation or p.z) and p) or body
                local exact=relevant and not (active and other.spatialOnly) and threatens(m,other,p,key,mover,target)
                local planar=not exact and m.raised and departureHeight and not m.portable and relevant and not other.spatialOnly
                    and not other.verticalOnly[key] and (other.uncovered[key] or MGCover.uncovered(m,other,p,other.lanes[key]))
                if exact or planar then
                    if departureHeight and not exact and not risk and not out[id] then
                        risk={}
                        for k,v in pairs(out) do risk[k]=v end
                    end
                    if not active then out[id] = true
                    else
                        for name,data in pairs(other.registrations) do
                            if eligible(m,id,name,mover,execution,index) and (not predicate or predicate(mover,other,name,data)) then
                                out[id] = out[id] or {}
                                out[id][name] = data
                                if exact and risk then risk[id]=out[id] end
                            end
                        end
                    end
                end
            end
        end
    end
    return out,risk or out
end
-- getHeight returns image units, while CT reach uses map distance.
function elevation(m,a)
    return MGGrid.bottom(m,a)
end

local function individual(m,left,a,predicate,height,opt,index,from,to)
    local exposure,risk
    if m.portable then
        -- Only explicit registrations can report an exit. Test the whole
        -- footprint on both sides, including the cells that did not move.
        if not from or not to or (opt and opt.type=="teleport") then return {},{},{} end
        local execution=opt and opt.execution
        local before=lookup(m,MGGrid.cells(from),true,a,predicate,execution,index,height)
        if not next(before) then return {},{},{} end
        -- Compare geometry alone at the destination. A registration or
        -- external predicate can filter a departure once, never create one.
        local after=lookup(m,MGGrid.cells(to),false,a,predicate,execution,index,to.elevation or height)
        for id in pairs(after) do before[id]=nil end
        exposure,risk=before,before
        if opt and (opt.disengage or opt.type=="forced") then return exposure,{},{} end
    else exposure,risk=lookup(m,left,true,a,predicate,opt and opt.execution,index,height) end
    if opt and (opt.type=="step" or opt.type=="teleport") then return exposure,{},{} end
    if opt and opt.conditional and next(risk) then
        local pending,remaining={},{}
        for id,regs in pairs(risk) do
            for name,data in pairs(regs) do
                local bucket=opt.conditional(a,m.actors[id],name,data) and pending or remaining
                bucket[id]=bucket[id] or {}
                bucket[id][name]=data
            end
        end
        return exposure,remaining,pending
    end
    return exposure,risk,{}
end

function merge(to,from)
    for id,regs in pairs(from) do
        to[id] = to[id] or {}
        for name,data in pairs(regs) do to[id][name] = data end
    end
end

-- Merge for route safety. Preserve each actor's eligibility for reactions.
function departure(m,left,a,predicate,height,opt,index,from,to)
    local all,risk,pending=individual(m,left,a,predicate,height,opt,index,from,to)
    local b=(a.mountID or a.riderID) and m.actors[a.mountID or a.riderID]
    if not b then return all,risk,pending end
    local other,danger,conditional=individual(m,left,b,predicate,elevation(m,b),opt,index)
    local function union(x,y)
        local out={}
        merge(out,x)
        merge(out,y)
        return out
    end
    return union(all,other),union(risk,danger),union(pending,conditional),
        {[a.id]={exposure=all,movementExposure=risk,conditionalExposure=pending},
         [b.id]={exposure=other,movementExposure=danger,conditionalExposure=conditional}}
end

-- Pure incoming spatial edges for committed/explicit traces only. No
-- faction, reaction registration, suppression or action-economy decision.
local function anySide() return true end
local function crossings(m,a,t)
    local before=lookup(m,MGGrid.cells(t.from),false,a,anySide,nil,nil,t.fromHeight)
    local after=lookup(m,MGGrid.cells(t.to),false,a,anySide,nil,nil,t.toHeight)
    for id in pairs(before) do
        if after[id] then before[id],after[id]=nil,nil end
    end
    t.reachExited,t.reachEntered=before,after
end

function movement(m,a,old,steps,opt)
    local event = {id=a.id, token=a.token, map=m.id, size=a.size, before=old.cells,
        after=a.cells, previous=a.previous, position=MGGrid.point(a.x,a.y,a.size),
        path={a.previous}, departed={}, entered={}, exposure={}, movementExposure={},conditionalExposure={}, transitions={},
        fromHeight=elevation(m,old),toHeight=elevation(m,a),
        exact=steps~=nil or math.max(math.abs(old.x-a.x),math.abs(old.y-a.y))<=1}
    event.freshness = freshness(m)
    local prev = a.previous
    local function advance(p)
        if p.x==prev.x and p.y==prev.y then return end
        local q = MGGrid.point(p.x,p.y,a.size)
        local left,joined = MGGrid.difference(prev,q),MGGrid.difference(q,prev)
        if m.portable then q.elevation=event.toHeight end
        local exposure,risk,conditional,members = departure(m,left,a,opt and opt.relevant,event.fromHeight,opt,#event.transitions+1,prev,q)
        event.members=members
        merge(event.conditionalExposure,conditional)
        merge(event.exposure,exposure)
        merge(event.movementExposure,risk)
        for _,v in ipairs(left) do event.departed[#event.departed+1] = v end
        for _,v in ipairs(joined) do event.entered[#event.entered+1] = v end
        prev.elevation,q.elevation=event.fromHeight,event.toHeight
        event.transitions[#event.transitions+1] = {from=prev,to=q,members=members,departed=left,entered=joined,
            exposure=exposure,movementExposure=risk,conditionalExposure=conditional,fromHeight=event.fromHeight,toHeight=event.toHeight}
        if m.portable and event.exact and event.freshness=="valid" then
            crossings(m,a,event.transitions[#event.transitions])
        end
        event.path[#event.path+1],prev = q,q
    end
    for _,p in ipairs(steps or {}) do advance(p) end
    advance(a)
    return event
end

function notifyMovement(event)
    if MGTravel then MGTravel.decorate(event) end
    for _,fn in pairs(listeners) do
        if not pcall(fn,event) then MGGrid.count("listenerErrors") end
    end
end

function put(a,now,steps,immediate)
    local m = maps[a.map]
    if not m then return nil,"unknown map" end
    local old = actors[a.id]
    local same = old and old.map==a.map and old.token==a.token
    local moved = same and old.size==a.size and (old.x~=a.x or old.y~=a.y)
    a.registrations = old and old.registrations or {}
    a.indexed = old and old.indexed or {}
    a.config = a.config or {enabled=true,active=1,{},{}}
    a.effective,a.minimum = profile(a.config,a.base or m.units)
    a.previous = moved and MGGrid.point(old.x,old.y,old.size) or (same and old.previous or nil)
    if (a.z or 0)~=0 or a.elevation then m.raised=true end
    local unchanged = same and old.bodyHeight==a.bodyHeight and old.space==a.space and old.elevation==a.elevation and not moved and old.size==a.size and old.faction==a.faction
        and old.effective==a.effective and old.minimum==a.minimum and old.config.enabled==a.config.enabled
        and old.config.active==a.config.active and old.config.ignoreAllies==a.config.ignoreAllies
    if unchanged then
        if (old.z or 0)~=(a.z or 0) then raise(m,old,a.z) end
        for k,v in pairs(a) do old[k] = v end
        return old
    end
    if old then remove(a.id,old.map==a.map) end
    touch(m)
    a.cells = MGGrid.cells(a)
    actors[a.id],m.actors[a.id] = a,a
    if not a.mountID then MGGrid.index(m.occupied,a.cells,a.id,a) end
    rebuild(m,a,moved and not immediate and not m.problem,now or os.time())
    screens(m,old and old.map==a.map and old or nil,a)
    if moved then
        local event = movement(m,a,old,steps)
        notifyMovement(event)
        return a,event
    end
    return a
end

function freshness(m)
    if m.estimated then return "estimated" end
    if m.problem then return "unavailable" end
    for _,a in pairs(m.allies or {}) do
        if a.due then return "pending" end
    end
    return "valid"
end

-- Reuse the normal reverse index for otherwise untracked NPCs while reach
-- observations are requested. No reaction registrations or synthetic leases.
function watchReach(m,on)
    if (m.stateReach or false)==on then return end
    m.stateReach=on
    for _,a in pairs(m.actors) do
        if (on and (a.status=="untracked" or a.due)) or (not on and a.spatialOnly) then
            rebuild(m,a,false,0)
        end
    end
end

-- Directed relations incident to changed members, regardless of faction or
-- AoO readiness. Reverse queries handle multiple occupied squares as one hit.
function relations(m,ids)
    if m.problem or m.estimated then return end
    local targets,changed,out={},{},{}
    for i=1,#ids do
        local id=ids[i]
        local a=m.actors[id]
        if not a or a.status=="unsupported" or a.status=="pending" then return end
        changed[id],targets[id]=true,a
        for j=1,#(a.candidates or {}) do
            local p=a.candidates[j]
            for key,other in pairs(m.occupied[MGGrid.key(p.x,p.y)] or {}) do
                targets[key]=other
                if other.riderID then targets[other.riderID]=m.actors[other.riderID] end
            end
        end
    end
    for id,a in pairs(targets) do
        for key in pairs(lookup(m,a.cells,false,a,true)) do
            if changed[id] or changed[key] then
                out[key.."/"..id]={owner=key,target=id}
            end
        end
    end
    return out
end
