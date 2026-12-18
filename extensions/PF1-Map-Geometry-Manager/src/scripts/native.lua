-- Only the host populates spatial state. The sheet uses native ownership
-- and ordinary character fields instead of an OOB write channel.
fields={"mg_ignore_allies","mg_disabled","mg_profile","mg_mode1","mg_mode2","mg_value1","mg_value2","mg_min1","mg_min2"}
local images,byToken,dirty,errors = {},{},{},{}
local busy,timerFailed=false,false
local probe
function config(node)
    local cfg={ignoreAllies=DB.getValue(node,"mg_ignore_allies",0)==1,enabled=DB.getValue(node,"mg_disabled",0)==0,
        active=DB.getValue(node,"mg_profile","")=="2" and 2 or 1}
    for i=1,2 do
        cfg[i]={mode=DB.getValue(node,"mg_mode"..i,""),value=DB.getValue(node,"mg_value"..i,0),
            minimum=DB.getValue(node,"mg_min"..i,0)}
    end
    return cfg
end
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
-- Optional host capability. A synchronous callback cannot pace steps and
-- would also recurse into scheduled overlay redraws. Ignore stale callbacks.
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
        MGRegistry.remove(id)
        invalidate(a.map)
    end
end
local function tokenKey(t)
    local node=t and t.getContainerNode()
    if node then return DB.getPath(node).."#"..tostring(t.getId()),DB.getPath(node) end
end
local function locate(m,t,size)
    local x,y=t.getPosition()
    return math.floor((x-m.ox)/m.grid-size/2+.5),math.floor((y-m.oy)/m.grid-size/2+.5),
        t.getHeight and t.getHeight() or 0,x,y
end
local function commit(a)
    local prior=MGRegistry.actors[a.id]
    local moved=prior and (prior.x~=a.x or prior.y~=a.y or prior.size~=a.size)
    local heightChanged=prior and prior.z~=a.z
    local immediate=not hasTimer() or MGTravel.committing(a.id) or
        (a.size==1 and MGRegistry.profile(a.config,a.base)<=MGRegistry.maps[a.map].units)
    local current=MGRegistry.put(a,os.time(),nil,immediate)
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
    elseif current.faction=="friend" or (prior and prior.faction=="friend") then MGOverlay.changed(current.map) end
end
local function sync(ct)
    if not ct then return end
    local id=DB.getPath(ct)
    local t=CombatManager.getTokenFromCT(ct)
    local token,map=tokenKey(t)
    local m=MGRegistry.maps[map]
    if not m or DB.getValue(ct,"pf1at_marker",0)==1 or DB.getValue(ct,"pf1wd_wall","")~="" then
        forget(id)
        return
    end
    local old=MGRegistry.actors[id]
    if old and old.token~=token then byToken[old.token]=nil; MGOverlay.changed(old.map) end
    local actor=ActorManager.resolveActor(ct)
    local record=ActorManager.getRecordType(actor)=="charsheet" and ActorManager.getCreatureNode(actor) or ct
    local space=DB.getValue(ct,"space",m.units)
    local size=math.max(1,math.ceil(space/m.units))
    if GameSystem.getDistanceUnitsPerGrid()==m.units and TokenManager.calcTokenSpace then
        size=math.ceil(TokenManager.calcTokenSpace(space))
    end
    if size>32 then forget(id); return end
    local x,y,z,px,py=locate(m,t,size)
    local a={id=id,token=token,instance=t,map=map,x=x,y=y,z=z,px=px,py=py,space=space,size=size,
        record=record,name=DB.getValue(ct,"name",""),owner=ActorManager.getOwner(actor) or "",
        faction=DB.getValue(ct,"friendfoe","neutral"),base=DB.getValue(ct,"reach",m.units),
        config=config(record)}
    commit(a)
    if TokenManager.updateSizeHelper and (not old or old.token~=token or old.config.enabled~=a.config.enabled) then
        pcall(TokenManager.updateSizeHelper,t,ct)
    end
end

-- Avoid CoreRPG's linear CT reverse scan on the common movement path.
local function moved(t)
    if not hasTimer() then pump() end
    local token,map=tokenKey(t)
    if probe and probe.id==map then probe.moves=probe.moves+1 end
    local a=MGRegistry.actors[byToken[token]]
    if not a then sync(CombatManager.getCTFromToken(t)); return end
    local x,y,z,px,py=locate(MGRegistry.maps[map],t,a.size)
    if x==a.x and y==a.y then
        a.px,a.py=px,py
        if z~=a.z then
            a.z=z
            MGRegistry.touch(MGRegistry.maps[map])
            invalidate(map)
        end
        return
    end
    commit({id=a.id,token=token,instance=t,map=map,x=x,y=y,z=z,px=px,py=py,space=a.space,size=a.size,
        record=a.record,name=a.name,owner=a.owner,faction=a.faction,base=a.base,config=a.config})
end
function commitStep(a,p)
    local m=MGRegistry.maps[a.map]
    local t=a.instance
    if not t or not t.setPosition or tokenKey(t)~=a.token then return nil,"token unavailable" end
    local x,y=locate(m,t,a.size)
    if x~=a.x or y~=a.y then return nil,"token moved externally" end
    local ok,err=pcall(t.setPosition,m.ox+(p.x+a.size/2)*m.grid,m.oy+(p.y+a.size/2)*m.grid)
    if not ok then return nil,tostring(err) end
    -- Engines may deliver onMove inline, later or not at all. Same-cell
    -- updates are idempotent and never publish another transition.
    moved(t)
    local current=MGRegistry.actors[a.id]
    if not current or current.x~=p.x or current.y~=p.y then return nil,"engine did not confirm step" end
    return true
end
local function deleted(t)
    local token=tokenKey(t)
    if token then forget(byToken[token]) end
end
local function transferred(t,old,id)
    local actor=old and byToken[DB.getPath(old).."#"..tostring(id)]
    if actor then sync(DB.findNode(actor)) else moved(t) end
end
local function fieldChanged(field) sync(DB.getParent(field)) end
local function sheetChanged(field)
    local node=DB.getParent(field)
    local ct=ActorManager.getCTNode(node)
    if ct then sync(ct) end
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

local function snapshot(m)
    local stamp=MGGrid.clock()
    local data,problem,trace=MGWalls.capture(m.node)
    local segments,invalid=convert(m,data)
    problem=problem or invalid
    m.trace=trace
    m.toggles=data and data.toggles
    m.openToggles=data and data.open
    m.source=data and (data.disabled and "LoS off" or (data.empty and "no occluders" or "live")) or "failed"
    m.checked=os.time()
    local changed=updateEstimate(m,problem)
    local rebuilt=MGRegistry.geometry(m,segments,problem)
    MGDoors.captured(m)
    if rebuilt or changed then invalidate(m.id) end
    MGGrid.count("exports")
    MGGrid.timed("export",stamp)
end
-- Temporary GM diagnostic. The image state signal is generic and may be
-- absent or read-only. Never consume a click or export from a notification.
function stopProbe()
    local p=probe
    probe=nil
    if p then MGDoors.probe(p.id,nil) end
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
    end
    MGDebug.invalidate(id)
    MGOverlay.clear(id)
end
local function readMap(id,full,force)
    local image=images[id]
    if not image then return end
    local node=image.getDatabaseNode()
    local grid=image.getGridSize()
    local _,height=Image.getGridSize(node)
    local units=Image.getDistanceBaseUnits(node)
    local ox,oy=image.getGridOffset()
    ox,oy=ox or 0,oy or 0
    local w,h=Image.getSize(node)
    local diag=Interface.getDistanceDiagMult()
    diag=diag=="*" and "*" or tonumber(diag) or 1.5
    if image.getGridType()~="square" or not grid or grid<=0 or (height and height~=grid)
        or not units or units<=0 or not w or not h or w<=0 or h<=0 then
        discard(id)
        errors[id]="requires a bounded square grid with positive scale"
        return
    end
    local m=MGRegistry.maps[id]
    local spec=table.concat({grid,units,ox,oy,w,h,diag},"/")
    if not m or m.spec~=spec then
        discard(id)
        m=MGRegistry.register({id=id,node=node,grid=grid,gridType="square",units=units,
            suffix=Image.getDistanceSuffix(node),ox=ox,oy=oy,diagonal=diag,spec=spec,
            bounds={left=math.ceil(-ox/grid),top=math.ceil(-oy/grid),
                right=math.floor((w-ox)/grid),bottom=math.floor((h-oy)/grid)}})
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
function readDoors(id)
    if not Session.IsHost or not ready or busy or not images[id] or (probe and probe.id==id) then return end
    busy=true
    refreshMap(id,false,true)
    busy=false
    MGGrid.count("doorChecks")
end

function refresh()
    if not Session.IsHost then return end
    for id in pairs(images) do refreshMap(id,true,true) end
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
    MGDoors.probe(id,p)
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
        .." | Click callbacks "..(p.input and tostring(p.clicks) or "unavailable").." | Near door "..(p.hits or 0).." | Pointer over door "..(p.pointer and "yes" or "no")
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
    MGDoors.attach(id,image)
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
    MGDoors.detach(id)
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
function onTabletopInit()
    MGPlayerRange.install()
    if not Session.IsHost or ready then return end
    ready=true
    originalReach=TokenManager.getReachUnderlayGridUnits
    if originalReach then TokenManager.getReachUnderlayGridUnits=hoverRadius end
    GameManager.addEventFunction("onImageInit",opened)
    GameManager.addEventFunction("onImageClose",closed)
    Token.addEventHandler("onMove",moved)
    Token.addEventHandler("onTargetUpdate",function() MGOverlay.draw() end)
    Token.addEventHandler("onHover",function(t,over)
        local key,id=tokenKey(t)
        local a=MGRegistry.actors[byToken[key]]
        if over and a and a.config.enabled and MGOverlay.enabled() then MGDoors.review(a,a.effective) end
        MGOverlay.hover(id,key,over)
    end)
    Token.addEventHandler("onDelete",deleted)
    Token.addEventHandler("onContainerChanged",transferred)
    Token.addEventHandler("onAdd",function(t) sync(CombatManager.getCTFromToken(t)) end)
    for _,field in ipairs({"space","reach","friendfoe","tokenrefnode","tokenrefid","name","link",
        "pf1at_marker","pf1wd_wall"}) do
        CombatManager.addAllCombatantFieldChangeHandler(field,"onUpdate",fieldChanged)
    end
    for _,field in ipairs(fields) do
        DB.addHandler("charsheet.*."..field,"onUpdate",sheetChanged)
        CombatManager.addAllCombatantFieldChangeHandler(field,"onUpdate",fieldChanged)
    end
    DB.addHandler(CombatManager.getTrackerPath()..".*","onDelete",function(ct) forget(DB.getPath(ct)) end)
    OptionsManager.registerCallback("HRDD",refresh)
    for _,image in ipairs(ImageManager.getActiveImages()) do opened(image) end
    MGDebug.install()
    MGTrial.install()
end
function onClose()
    stopProbe()
    MGDoors.onClose()
    ready=false
    if originalReach and TokenManager.getReachUnderlayGridUnits==hoverRadius then
        TokenManager.getReachUnderlayGridUnits=originalReach
    end
end
