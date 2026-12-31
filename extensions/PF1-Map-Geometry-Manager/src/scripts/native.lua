-- Only the host populates spatial state. The sheet uses native ownership
-- and ordinary character fields instead of an OOB write channel.
fields={"size","type","mg_ignore_allies","mg_disabled","mg_profile","mg_mode1","mg_mode2","mg_value1","mg_value2","mg_min1","mg_min2"}
local images,byToken,dirty,errors = {},{},{},{}
local relocating={} -- Only CT actors currently being written by the teleport batch.
function relocatingActor(id) return relocating[id] end
local busy,timerFailed=false,false
local probe
function config(node) return MGActorData.config(node) end
function problems() return errors end
function controls() return images end
function actorForToken(key) return MGRegistry.actors[byToken[key]] end
function resolve(ref)
    if type(ref)=="table" and ref.id then return ref.id end
    local ok,node=pcall(ActorManager.getCTNode,ref)
    if ok and node then return DB.getPath(node) end
end
function hasTimer()
    if timerFailed then return false,timerFailed end
    if not Timer or type(Timer.start)~="function" then return false,"Timer.start unavailable" end
    return true
end
-- A synchronous callback cannot pace steps. Ignore stale callbacks.
function later(seconds,fn)
    local available,why=hasTimer()
    if not available then return false,why end
    local arming,inline,live=true,false,true
    local ok,value=pcall(Timer.start,seconds,function()
        if not live then return end
        live=false
        if arming then inline=true else fn() end
    end)
    arming=false
    if ok and value~=false and not inline then return true end
    live=false
    timerFailed=inline and "Timer.start called inline" or (ok and "Timer.start declined" or "Timer.start failed")
    return false,timerFailed
end
local function invalidate(map)
    MGDebug.invalidate(map)
    MGOverlay.invalidate(map)
end
local function forget(id)
    local a=MGRegistry.actors[id]
    if a then
        byToken[a.token]=nil
        MGOverlay.forgetToken(a.map,a.token,a.instance)
        MGRegistry.remove(id)
        MGTeleportRequest.removed(id)
        invalidate(a.map)
    end
end
local function tokenKey(t)
    local node=t and t.getContainerNode()
    if node then return DB.getPath(node).."#"..tostring(t.getId()),DB.getPath(node) end
end
local function locate(m,t,size)
    local x,y=t.getPosition()
    return MGGrid.snap((x-m.ox)/m.grid-size/2),MGGrid.snap((y-m.oy)/m.grid-size/2),
        t.getHeight and t.getHeight() or 0,x,y
end
local function commit(a)
    local prior=MGRegistry.actors[a.id]
    local moved=prior and (prior.x~=a.x or prior.y~=a.y or prior.size~=a.size)
    local heightChanged=prior and (prior.z~=a.z or prior.bodyHeight~=a.bodyHeight)
    local immediate=not hasTimer() or MGTravel.committing(a.id) or
        (a.size==1 and MGRegistry.profile(a.config,a.base)<=MGRegistry.maps[a.map].units)
    local current,event=MGRegistry.put(a,os.time(),nil,immediate)
    byToken[current.token]=current.id
    if current.due and not current.scheduled then
        local function expire()
            if MGRegistry.actors[current.id]~=current or not current.due then return end
            MGRegistry.complete(current)
            if current.faction=="friend" then MGOverlay.changed(current.map) end
        end
        current.scheduled=later(1,expire)
        if not current.scheduled then MGRegistry.complete(current) end
    end
    if moved or heightChanged or not prior or prior.faction~=current.faction or prior.config.ignoreAllies~=current.config.ignoreAllies then invalidate(current.map)
    elseif MGRegistry.maps[current.map].portable or current.faction=="friend" or (prior and prior.faction=="friend") then MGOverlay.changed(current.map) end
    return event
end
local function sync(ct)
    if not ct then return end
    local id=DB.getPath(ct)
    if relocating[id] then return end
    local t=CombatManager.getTokenFromCT(ct)
    local token,map=tokenKey(t)
    local m=MGRegistry.maps[map]
    if MGMounted and not MGStartup.portable() then MGMounted.checkMap(ct,id,map) end
    if not m or MGActorData.excluded(ct) then
        forget(id)
        return
    end
    local old=MGRegistry.actors[id]
    if old and old.token~=token then
        byToken[old.token]=nil
        MGOverlay.forgetToken(old.map,old.token,old.instance)
        MGOverlay.changed(old.map)
        MGTeleportRequest.removed(id)
    end
    local a=MGActorData.read(m,ct)
    if not a then forget(id); return end
    a.id,a.token,a.instance,a.map=id,token,t,map
    a.noHeight=not t.getHeight
    a.x,a.y,a.z,a.px,a.py=locate(m,t,a.size)
    if old and (old.mountID or old.riderID) then
        if old.map~=map or old.token~=token then
            MGTravel.detach(old.id)
            MGMounted.detach(old)
            a.space,a.size=MGActorData.tokenSize(m,ct)
            a.bodyHeight=MGActorData.creatureHeight(ct,a.space,a.record)
            a.x,a.y=locate(m,t,a.size)
        else
            a.mountID,a.riderID=old.mountID,old.riderID
        end
    end
    commit(a)
    if MGMounted and not m.portable and not old then
        local function restore() MGMounted.restore(MGRegistry.actors[id]) end
        if MGState and (DB.getValue(ct,"mg_mounted",0)==1 or DB.getValue(ct,"mg_rider","")~="") then
            MGState.restore(restore)
        else restore() end
    end
    if not m.portable and TokenManager.updateSizeHelper and (not old or old.token~=token or old.config.enabled~=a.config.enabled) then
        pcall(TokenManager.updateSizeHelper,t,ct)
    end
end

local function sample(m,a,size)
    if MGRegistry.maps[m.id]~=m or m.actors[a.id]~=a or tokenKey(a.instance)~=a.token then return end
    size=size or a.size
    local x,y,z,px,py=locate(m,a.instance,size)
    return {x=x,y=y,z=z,px=px,py=py,size=size}
end

-- Resize via CoreRPG's CT field handler and sample the actual token centres.
-- Guard both size callbacks and onMove. Never publish mounting as a move.
function align(r,h,apply,linked,destination)
    local m=MGRegistry.maps[h.map]
    relocating[r.id],relocating[h.id]=true,true
    local ok=pcall(function()
        local t=r.instance
        local scaled,scale=pcall(function() return t.getScale() end)
        apply()
        if scaled and scale and t.setScale then pcall(t.setScale,scale) end
        if linked then
            local x,y=h.instance.getPosition()
            local u,v=r.instance.getPosition()
            if u~=x or v~=y then r.instance.setPosition(x,y) end
            u,v=r.instance.getPosition()
            if u~=x or v~=y then error("alignment refused") end
        elseif destination then
            -- Preserve the requested top-left cell across odd/even grid sizes.
            local _,n=MGActorData.tokenSize(m,DB.findNode(r.id))
            if n~=r.size then
                t.setPosition(m.ox+(destination.x+n/2)*m.grid,m.oy+(destination.y+n/2)*m.grid)
            end
        end
        local updates={}
        for _,a in ipairs({r,h}) do
            local ct=DB.findNode(a.id)
            local size=a.size
            if ct then
                a.space,size=MGActorData.tokenSize(m,ct)
                a.bodyHeight=MGActorData.creatureHeight(ct,a.space,a.record)
            end
            local valid,p=pcall(sample,m,a,size)
            if valid and p then
                p.force=true
                updates[a.id]=p
            elseif linked then error("token lost") end
        end
        MGRegistry.relocate(m,updates)
        if destination and (r.x~=destination.x or r.y~=destination.y) then error("placement refused") end
    end)
    relocating[r.id],relocating[h.id]=nil,nil
    return ok
end

local function linked(m,a,x,y,z,px,py)
    local b=m.actors[MGMounted.partner(a)]
    local dx,dy,dz=x-a.x,y-a.y,z-a.z
    if dx==0 and dy==0 and dz==0 and px==b.px and py==b.py then a.px,a.py=px,py; return end
    local old={cells=a.cells,x=a.x,y=a.y,z=a.z}
    local function follow()
        if tokenKey(b.instance)~=b.token then return end
        if not MGGrid.inside(m,x,y,b.size) then return end
        if px~=b.px or py~=b.py then b.instance.setPosition(px,py) end
        if dz~=0 then b.instance.setHeight(b.z+dz) end
        local p,q=sample(m,a),sample(m,b)
        if p.x==x and p.y==y and q.px==px and q.py==py and q.z==b.z+dz then return {[a.id]=p,[b.id]=q} end
    end
    relocating[a.id],relocating[b.id]=true,true
    local ok,updates=pcall(follow)
    if not ok or not updates then
        for _,c in ipairs({a,b}) do
            pcall(c.instance.setPosition,c.px,c.py)
            if dz~=0 then pcall(c.instance.setHeight,c.z) end
        end
        relocating[a.id],relocating[b.id]=nil,nil
        local function restored(c)
            local q=sample(m,c)
            return q.x==c.x and q.y==c.y and q.z==c.z
        end
        local valid,restoredBoth=pcall(function() return restored(a) and restored(b) end)
        if not valid or not restoredBoth then
            MGMounted.detach(a)
            sync(DB.findNode(a.id)); sync(DB.findNode(b.id))
        end
        return
    end
    relocating[a.id],relocating[b.id]=nil,nil
    MGRegistry.relocate(m,updates)
    if dx~=0 or dy~=0 then
        local e=MGRegistry.movement(m,a,old)
        MGMounted.spend(a,MGTravel.committedCost(a.id) or MGGrid.distance(m,old,a))
        MGRegistry.notifyMovement(e)
        invalidate(m.id)
        return e
    else MGRegistry.touch(m) end
    invalidate(m.id)
end

-- Avoid CoreRPG's linear CT reverse scan on the common movement path.
local function moved(t)
    local token,map=tokenKey(t)
    if relocating[byToken[token]] then return end
    if not hasTimer() then pump() end
    if probe and probe.id==map then probe.moves=probe.moves+1 end
    local a=MGRegistry.actors[byToken[token]]
    if not a then sync(CombatManager.getCTFromToken(t)); return end
    local x,y,z,px,py=locate(MGRegistry.maps[map],t,a.size)
    local observation,event
    if MGState and not MGTravel.committing(a.id) and (x~=a.x or y~=a.y or z~=a.z) then
        observation=MGState.capture(a,"manual")
    end
    if a.mountID or a.riderID then
        event=linked(MGRegistry.maps[map],a,x,y,z,px,py)
    elseif x==a.x and y==a.y then
        a.px,a.py=px,py
        if z~=a.z then
            MGRegistry.raise(MGRegistry.maps[map],a,z)
            invalidate(map)
        end
    else
        event=commit({id=a.id,token=token,instance=t,noHeight=a.noHeight,map=map,x=x,y=y,z=z,px=px,py=py,space=a.space,size=a.size,bodyHeight=a.bodyHeight,
            pc=a.pc,speed=a.speed,record=a.record,name=a.name,owner=a.owner,faction=a.faction,base=a.base,config=a.config})
    end
    if observation then MGState.deliver(observation,event) end
end
local function writePosition(m,a,p)
    local x,y=m.ox+(p.x+a.size/2)*m.grid,m.oy+(p.y+a.size/2)*m.grid
    if MGState then return pcall(MGState.writePosition,a,x,y) end
    return pcall(a.instance.setPosition,x,y)
end
function canContinue(id) return MGActorData.canContinue(id) end
function commitStep(a,p)
    local m=MGRegistry.maps[a.map]
    local t=a.instance
    if not t or not t.setPosition or tokenKey(t)~=a.token then return nil,"token unavailable" end
    local x,y=locate(m,t,a.size)
    if x~=a.x or y~=a.y then return nil,"token moved externally" end
    local ok,err=writePosition(m,a,p)
    if not ok then return nil,tostring(err) end
    -- Engines may deliver onMove inline, later or not at all. Same-cell
    -- updates are idempotent and never publish another transition.
    moved(t)
    local current=MGRegistry.actors[a.id]
    if not current or current.x~=p.x or current.y~=p.y then return nil,"engine did not confirm step" end
    return true
end
local function at(p,q) return p and p.x==q.x and p.y==q.y end

-- One synchronous transaction. Restore exact pixel centres in reverse order
-- on failure, then reconcile observed positions even after failed rollback.
function teleportBatch(m,rows,nearest,movementID)
    if not Session.IsHost then return nil,"host only" end
    local batch={}
    for i,row in ipairs(rows) do
        local a=m.actors[row.id]
        if not a or relocating[row.id] or (not movementID and MGTravel.busy(row.id))
            or not a.instance or not a.instance.setPosition then return nil,"token unavailable or moving" end
        local ok,p=pcall(sample,m,a)
        if not ok or not at(p,row.original) or p.size~=row.original.size then return nil,"token changed" end
        batch[i]={a=a,from=p,to=nearest and row.alternative or row.requested}
    end
    local observation=MGState and not movementID and batch[1] and MGState.capture(batch[1].a,"teleport",nil,rows)
    local last=0
    local function apply()
        for i,b in ipairs(batch) do
            if not at(sample(m,b.a),b.from) then return "token changed during batch" end
            last=i
            if not at(b.from,b.to) then
                local ok,value=writePosition(m,b.a,b.to)
                if not ok or value==false then return "position write failed" end
            end
            if not at(sample(m,b.a),b.to) then return "engine did not confirm placement" end
        end
        for _,b in ipairs(batch) do
            if not at(sample(m,b.a),b.to) then return "formation changed during batch" end
        end
    end
    for _,b in ipairs(batch) do relocating[b.a.id]=true end
    local ok,err=pcall(apply)
    if not ok or err then
        err=err or "position write failed"
        for i=last,1,-1 do
            local b=batch[i]
            pcall(function()
                local p=sample(m,b.a)
                if p and (p.px~=b.from.px or p.py~=b.from.py) then
                    b.a.instance.setPosition(b.from.px,b.from.py)
                end
            end)
        end
    end
    local updates,missing,partial={},{},false
    for _,b in ipairs(batch) do
        local read,p=pcall(sample,m,b.a)
        relocating[b.a.id]=nil
        if read and p then
            updates[b.a.id]=p
            if err and not at(p,b.from) then partial=true end
        else
            missing[#missing+1]=b.a
            err,partial="token lost during placement",true
        end
    end
    for _,a in ipairs(missing) do if MGRegistry.actors[a.id]==a then forget(a.id) end end
    if MGRegistry.maps[m.id]==m then
        if not pcall(not m.portable and MGMounted and MGMounted.reconcile or MGRegistry.relocate,m,updates,not err or (partial and "partial")) then
            err,partial="position index update failed",true
            MGRegistry.geometry(m,{},"refresh required")
        end
        if not pcall(invalidate,m.id) then MGGrid.count("listenerErrors") end
    end
    if observation and #missing==0 and MGRegistry.maps[m.id]==m then MGState.deliver(observation) end
    return not err,err,partial
end
local function deleted(t)
    local token=tokenKey(t)
    if token and byToken[token] then forget(byToken[token]) end
end
local function transferred(t,old,id)
    local actor=old and byToken[DB.getPath(old).."#"..tostring(id)]
    if actor then sync(DB.findNode(actor)) else moved(t) end
end
local function observeField(ct,space)
    local id=DB.getPath(ct)
    local a=MGRegistry.actors[id]
    local b=MGState and a and not relocating[id] and DB.getValue(ct,"tokenrefnode","")==a.map
        and tokenKey(CombatManager.getTokenFromCT(ct))==a.token and MGState.capture(a,"resize")
    if not space or MGStartup.portable() or not MGMounted or not MGMounted.spaceChanged(ct) then sync(ct) end
    if b then MGState.deliver(b) end
end
local function fieldChanged(field)
    observeField(DB.getParent(field))
end
local function sheetChanged(field)
    local node=DB.getParent(field)
    local ct=ActorManager.getCTNode(node)
    if ct then observeField(ct) end
end

local function convert(m,data)
    local segments={}
    if data then
        for _,s in ipairs(data.segments) do
            s.ax,s.bx=(s.ax-m.ox)/m.grid,(s.bx-m.ox)/m.grid
            s.ay,s.by=(s.ay-m.oy)/m.grid,(s.by-m.oy)/m.grid
            if math.max(math.abs(s.ax-s.bx),math.abs(s.ay-s.by))>4096 then
                return {},"unsupported segment length"
            end
            segments[#segments+1]=s
        end
    end
    return segments
end

-- Saved walls live in a separate GM-only map with its own ray cache.
-- Read once per snapshot, never per token, redraw or combat candidate.
local estimates={}
local function estimateMap(m)
    local map=MGGrid.new({id=m.id,units=m.units,bounds=m.bounds,diagonal=m.diagonal,terrain=m.terrain,
        estimated=true})
    map.occupied=m.occupied
    return map
end
local function updateEstimate(m,problem)
    local old=estimates[m.id]
    if problem then
        local ok,data=pcall(MGWalls.saved,m.node)
        if ok and data then
            local segments=convert(m,data)
            if #segments>0 then
                local map=old or estimateMap(m)
                map.bounds=m.bounds
                local changed=MGGrid.replace(map,segments)
                estimates[m.id]=map
                return #changed>0
            end
        end
    end
    estimates[m.id]=nil
    return old~=nil
end
function savedMap(m)
    if m.problem then return estimates[m.id] end
end
function previewMap(m)
    if not m.problem then return m end
    local map=savedMap(m)
    if map then return map,"Estimate using saved walls. Doors may have changed." end
    return estimateMap(m),"Grid estimate only. Walls and doors ignored."
end

-- The grid origin stays in native token space. Only clipping moves.
-- Never substitute viewport, token or occluder extents for the map.
local function resolveBounds(m,data)
    local quad,source,layout=MGWalls.imageQuad(data,m.width,m.height)
    local bounds,key,warning
    if quad then bounds,key=MGGrid.imageBounds(m,quad) end
    if bounds and layout then key=key.."|"..layout end
    if not bounds then
        warning=quad and "invalid or oversized transform" or source
        bounds,key=m.defaultBounds,"default"
        source="zero-origin estimate"
        if m.boundsWarning~=warning and Comm and Comm.addChatMessage then
            Comm.addChatMessage({font="systemfont",text="[MG] Estimated map bounds from (0,0) for "..m.id..
                " ("..warning.."). Check /mgstatus before movement."})
        end
    end
    local changed=m.boundsKey~=nil and m.boundsKey~=key
    m.bounds,m.boundsKey,m.boundsSource,m.boundsWarning=bounds,key,source,warning
    return changed
end

local function snapshot(m)
    local stamp=MGGrid.clock()
    local data,problem,trace,layout=MGWalls.capture(m.node)
    local boundsChanged=resolveBounds(m,data or layout)
    local segments,invalid=convert(m,data)
    problem=problem or invalid
    m.trace=trace
    m.toggles=data and data.toggles
    m.openToggles=data and data.open
    m.source=data and (data.disabled and "LoS off" or (data.empty and "no occluders" or "live")) or "failed"
    m.checked=os.time()
    local changed=updateEstimate(m,problem)
    if MGRegistry.geometry(m,segments,problem,boundsChanged) or changed then invalidate(m.id) end
    MGGrid.count("exports")
    MGGrid.timed("export",stamp)
end
-- Temporary GM diagnostic. The image state signal is generic and may be
-- absent or read-only. Never consume a click or export from a notification.
function stopProbe()
    local p=probe
    probe=nil
    if p and p.wrapper then
        pcall(function()
            if p.image.onStateChanged==p.wrapper then p.image.onStateChanged=p.original end
        end)
    end
    return p
end

local function discard(id)
    if probe and probe.id==id then stopProbe() end
    estimates[id]=nil
    local m=MGRegistry.maps[id]
    if m then
        for _,a in pairs(m.actors) do byToken[a.token]=nil end
        MGRegistry.drop(id)
        MGTeleportRequest.removed(nil,id)
    end
    MGDebug.invalidate(id)
    MGOverlay.clear(id)
end
local function gridInfo(id,image)
    local node=image.getDatabaseNode()
    local grid=image.getGridSize()
    local _,height=Image.getGridSize(node)
    local units=Image.getDistanceBaseUnits(node)
    local ox,oy=image.getGridOffset()
    ox,oy=ox or 0,oy or 0
    local w,h=Image.getSize(node)
    local diag=Interface.getDistanceDiagMult()
    diag=diag=="*" and "*" or tonumber(diag) or (MGStartup.portable() and 1 or 1.5)
    if MGStartup.portable() and diag~=1 and diag~=1.5 and diag~="*" then return end
    if image.getGridType()~="square" or not (grid and grid>0 and grid<math.huge) or (height and height~=grid)
        or not (units and units>0 and units<math.huge and w and h and w>0 and h>0 and w<math.huge and h<math.huge)
        or not (math.abs(ox)<math.huge and math.abs(oy)<math.huge) then
        return
    end
    local spec=table.concat({grid,units,ox,oy,w,h,diag},"/")
    local fallback=MGGrid.estimatedBounds(grid,ox,oy,w,h)
    return {id=id,node=node,grid=grid,gridType="square",units=units,
            suffix=Image.getDistanceSuffix(node),ox=ox,oy=oy,diagonal=diag,spec=spec,
            width=w,height=h,defaultBounds=fallback,bounds=fallback}
end

-- Clients only project tokens already rendered on their own open image.
-- No wall export, registry replication or occupancy query.
function visibleActor(id)
    local ct=DB.findNode(id)
    local t=ct and CombatManager.getTokenFromCT(ct)
    if not t or not t.isVisible then return end
    local visible,setting=t.isVisible()
    if not visible or setting==false then return end
    local token,map=tokenKey(t)
    for _,image in pairs(ImageManager.getActiveImages()) do
        if DB.getPath(image.getDatabaseNode())==map then
            local m=gridInfo(map,image)
            if not m then return end
            local _,size=MGActorData.tokenSize(m,ct)
            if size<1 or size>32 then return end
            local x,y=locate(m,t,size)
            return {id=id,token=token,map=map,x=x,y=y,size=size},m
        end
    end
end
local function readMap(id,full,force)
    local image=images[id]
    if not image then return end
    local info=gridInfo(id,image)
    if not info then
        discard(id)
        errors[id]="requires a bounded square grid with positive scale"
        return
    end
    local m=MGRegistry.maps[id]
    local spec=info.spec
    if not m or m.spec~=spec then
        discard(id)
        m=MGRegistry.register(info)
        full,force=true,true
    end
    errors[id]=nil
    if force then snapshot(m) end
    if full then
        local found={}
        for _,ct in pairs(CombatManager.getCombatantNodes()) do
            if DB.getValue(ct,"tokenrefnode","")==id then sync(ct); found[DB.getPath(ct)]=true end
        end
        for actor in pairs(m.actors) do if not found[actor] then forget(actor) end end
    end
end

local function refreshMap(id,full,force)
    dirty[id]=nil
    local ok,err=pcall(readMap,id,full,force)
    if not ok then
        estimates[id]=nil
        errors[id]=tostring(err)
        local m=MGRegistry.maps[id]
        if m then MGRegistry.geometry(m,{},"image read failed"); invalidate(id) end
    end
end
function refresh(only)
    if not Session.IsHost then return end
    for id in pairs(images) do
        if not only or id==only then
            refreshMap(id,true,true)
            local m=MGRegistry.maps[id]
            if m then
                m.lines,m.lineCount={},0
                MGRegistry.touch(m)
                invalidate(id)
            end
        end
    end
    MGOverlay.draw()
end
local function toggleSummary(m)
    if not m or m.problem or not m.toggles then return "unavailable" end
    return m.openToggles.."/"..m.toggles.." open"
end

function beginProbe(id)
    if not Session.IsHost or not images[id] then return "Choose an open map." end
    if watch then return "Use /mgwatch off before probing." end
    stopProbe()
    refreshMap(id,false,true)
    local m=MGRegistry.maps[id]
    if not m or m.problem then return "Probe needs live walls. See /mgstatus." end
    local p={id=id,image=images[id],map=m,revision=m.revision,doors=toggleSummary(m),
        updates=0,moves=0,states=0}
    local ok,attached=pcall(function()
        local original=p.image.onStateChanged
        if type(original)~="function" then return false end
        p.original=original
        p.wrapper=function(...)
            if probe==p then p.states=p.states+1 end
            return original(...)
        end
        p.image.onStateChanged=p.wrapper
        return p.image.onStateChanged==p.wrapper
    end)
    p.available=ok and attached
    probe=p
    return "Probe "..id.." | "..p.doors.." | State "..(p.available and "attached" or "unavailable")
        .." | Toggle one door, then /mgwatch check."
end

function checkProbe()
    local p=stopProbe()
    if not p then return "No active probe. Use /mgwatch probe." end
    -- Detach before the readback so its own notifications are excluded.
    refreshMap(p.id,false,true)
    local m=MGRegistry.maps[p.id]
    local result="unavailable"
    if m==p.map and not m.problem then
        result=m.revision==p.revision and "unchanged" or "changed"
    end
    return p.id.." | onUpdate "..p.updates.." | onStateChanged "..(p.available and p.states or "unavailable")
        .." | onMove "..p.moves.." | "..p.doors.." -> "..toggleSummary(m).." | Geometry "..result
end

local function dirtyImage(node)
    local id=DB.getPath(node)
    if probe and probe.id==id then probe.updates=probe.updates+1 end
    if dirty[id] then return end
    dirty[id]=true
    later(.4,function() if dirty[id] then refreshMap(id,false,watch) end end)
end
local function opened(image)
    local node=image.getDatabaseNode()
    if not node then return end
    local id=DB.getPath(node)
    if images[id]==image and MGRegistry.maps[id] then return end
    if probe and probe.id==id then stopProbe() end
    if not images[id] then DB.addHandler(id,"onUpdate",dirtyImage)
    elseif images[id]~=image then MGOverlay.clear(id) end
    images[id]=image
    refreshMap(id,true,false)
end
local function closed(image)
    local node=image.getDatabaseNode()
    if not node then return end
    local id=DB.getPath(node)
    if images[id]~=image then return end
    for _,other in ipairs(ImageManager.getActiveImages()) do
        if other~=image and other.getDatabaseNode()==node then opened(other); return end
    end
    DB.removeHandler(id,"onUpdate",dirtyImage)
    discard(id)
    images[id],dirty[id],errors[id]=nil,nil,nil
end

-- Generic image updates include token and view changes. Always check the
-- cheap grid signature, but only export on open, a changed grid, explicit
-- refresh or an opt-in editing session. No time-based exports.
watch=false
function pump()
    if busy or not ready then return end
    busy=true
    for id in pairs(dirty) do refreshMap(id,false,watch) end
    MGRegistry.flush(os.time())
    if not hasTimer() then MGOverlay.draw() end
    busy=false
end

-- Keep the original scale function for unmanaged tokens and other rulesets.
local originalReach
local function hoverRadius(ct)
    local a=MGRegistry.actors[DB.getPath(ct)]
    if a and a.config.enabled and MGOverlay.enabled() and a.status~="unsupported" then return 0 end
    return originalReach(ct)
end
function refreshUnderlays()
    if not originalReach or not TokenManager.updateSizeHelper then return end
    for id,a in pairs(MGRegistry.actors) do
        local ct=DB.findNode and DB.findNode(id)
        if ct then pcall(TokenManager.updateSizeHelper,a.instance,ct) end
    end
end
local selectionHandler
local function installMapHandlers()
    if not selectionHandler then
        selectionHandler=MGOverlay.selectionChanged
        Token.addEventHandler("onSelectionChanged",selectionHandler)
    end
    GameManager.addEventFunction("onImageInit",opened)
    GameManager.addEventFunction("onImageClose",closed)
    Token.addEventHandler("onMove",moved)
    Token.addEventHandler("onTargetUpdate",function()
        MGRays.clear()
        MGRanged.cancel()
        MGPlayerRange.invalidate()
        MGOverlay.draw()
    end)
    Token.addEventHandler("onHover",function(t,over)
        local key,id=tokenKey(t)
        MGOverlay.hover(id,key,over)
    end)
    Token.addEventHandler("onDelete",deleted)
    Token.addEventHandler("onContainerChanged",transferred)
    Token.addEventHandler("onAdd",function(t) sync(CombatManager.getCTFromToken(t)) end)
end
local function installTrackers(d20)
    CombatManager.addAllCombatantFieldChangeHandler("space","onUpdate",function(field)
        observeField(DB.getParent(field),true)
    end)
    local tracked={"reach","friendfoe","tokenrefnode","tokenrefid","name","link"}
    if d20 then
        tracked[#tracked+1]="pf1at_marker"
        tracked[#tracked+1]="pf1wd_wall"
    else tracked[#tracked+1]="mg_mapreach" end
    for _,field in ipairs(tracked) do
        CombatManager.addAllCombatantFieldChangeHandler(field,"onUpdate",fieldChanged)
    end
    for _,field in ipairs(d20 and fields or {}) do
        DB.addHandler("charsheet.*."..field,"onUpdate",sheetChanged)
        CombatManager.addAllCombatantFieldChangeHandler(field,"onUpdate",fieldChanged)
    end
    if Session.RulesetName=="5E" then
        DB.addHandler("charsheet.*.speed.total","onUpdate",function(field)
            local ct=ActorManager.getCTNode(DB.getParent(DB.getParent(field)))
            if ct then sync(ct) end
        end)
        CombatManager.addAllCombatantFieldChangeHandler("speed","onUpdate",fieldChanged)
    end
    DB.addHandler(CombatManager.getTrackerPath()..".*","onDelete",function(ct)
        local id=DB.getPath(ct)
        forget(id)
        if d20 then MGMounted.removed(id,true) end
    end)
    OptionsManager.registerCallback("HRDD",function() refresh() end)
end
function onTabletopInit()
    local d20=MGStartup.usesD20Bindings()
    if not d20 and not MGStartup.portable() then return end
    MGPlayerRange.install()
    if d20 then
        MGTeleportRequest.install()
    end
    if not Session.IsHost or ready then return end
    ready=true
    if d20 then
        if MGMounted then MGMounted.install() end
        originalReach=TokenManager.getReachUnderlayGridUnits
        if originalReach then TokenManager.getReachUnderlayGridUnits=hoverRadius end
    end
    installMapHandlers()
    installTrackers(d20)
    for _,image in ipairs(ImageManager.getActiveImages()) do opened(image) end
    MGDebug.install()
    MGTrial.install()
end
function onClose()
    stopProbe()
    ready=false
    if selectionHandler and Token.removeEventHandler then
        Token.removeEventHandler("onSelectionChanged",selectionHandler)
        selectionHandler=nil
    end
    for id in pairs(images) do MGOverlay.clear(id) end
    if originalReach and TokenManager.getReachUnderlayGridUnits==hoverRadius then
        TokenManager.getReachUnderlayGridUnits=originalReach
    end
end
