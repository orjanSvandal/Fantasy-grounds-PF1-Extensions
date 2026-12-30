-- Public facade. Treat returned records and search trees as read-only.
version = 1
teleportVersion = 2 -- Individual destinations and clockwise compass bearings.
local function host()
    if not Session or not Session.IsHost then return false end
    if MGNative and MGNative.ready then MGNative.pump() end
    return true
end
local function portable()
    return MGStartup and MGStartup.portable()
end
local function number(n)
    return type(n)=="number" and n>=0 and n<math.huge
end
local function integer(x)
    return type(x)=="number" and math.abs(x)<1000000 and x==math.floor(x)
end
local function valid(p)
    return type(p)=="table" and integer(p.x) and integer(p.y) and
        (not p.size or (integer(p.size) and p.size>=1 and p.size<=32))
end

function listMaps()
    if not host() then return nil,"host only" end
    local ids = {}
    for id in pairs(MGRegistry.maps) do ids[#ids+1]=id end
    table.sort(ids)
    return ids
end
function getMap(id)
    if not host() then return nil,"host only" end
    local m = MGRegistry.maps[id]
    if not m then return nil,"unknown map" end
    return m
end
function getActor(ref)
    if not host() then return nil,"host only" end
    local id = ref
    if type(ref)=="table" and ref.id then id=ref.id
    elseif type(ref)~="string" and ref and MGNative then id=MGNative.resolve(ref) end
    local a = MGRegistry.actors[id]
    if not a then return nil,"unknown actor" end
    return a
end
function freshness(map)
    local m,err=getMap(map)
    if not m then return nil,err end
    return MGRegistry.freshness(m),m.problem,m.revision
end
local function position(m,ref)
    if type(ref)=="table" and ref.hypothetical then
        if ref.map~=m.id or ref.mapRef~=m or ref.epoch~=m.epoch or not m.actors[ref.id] then return nil,"stale position" end
        return ref
    end
    if type(ref)=="table" and ref.id then ref=ref.id end
    if valid(ref) then
        if ref.map and ref.map~=m.id then return nil,"different map" end
        if not MGGrid.validHeight(ref) then return nil,"invalid elevation" end
        return {x=ref.x,y=ref.y,size=ref.size or 1,z=ref.z,elevation=ref.elevation}
    end
    local a,err = getActor(ref)
    if not a then return nil,err end
    if a.map~=m.id then return nil,"different map" end
    return a
end
function squares(map,ref)
    local m,err=getMap(map)
    if not m then return nil,err end
    local p,why=position(m,ref)
    if not p then return nil,why end
    local cells=MGGrid.cells(p)
    if p.id or p.elevation or p.z then
        for _,v in ipairs(cells) do v.elevation,v.bodyHeight=MGGrid.bottom(m,p),MGGrid.body(m,p) end
    end
    return cells
end

function cover(map,from,to,opt)
    local m,err=getMap(map)
    if not m then return nil,err end
    local a,e=position(m,from)
    if not a then return nil,e end
    local b,f=position(m,to)
    if not b then return nil,f end
    opt=opt or {}
    if type(opt)~="table" or (opt.limit~=nil and not number(opt.limit)) then return nil,"invalid cover options" end
    local trace=opt.trace==true and {} or nil
    local result,reason=MGCover.test(m,a,b,{ranged=opt.ranged,ignoreAllies=opt.ignoreAllies,
        ignoreSoft=opt.ignoreSoft==true,limit=opt.limit,trace=trace})
    if result and trace then result.trace=trace end
    return result,reason
end

local function query(m,a,b,kind,limit)
    MGGrid.count("queries")
    if kind=="spatial" then return MGGrid.rangedDistance(m,a,b) end
    if kind=="occupied" then return (MGGrid.meleeDistance(m,a,b)) end
    if kind=="native" then return MGGrid.nativeDistance(a,b) end
    if kind=="distance" or kind=="direct" then return MGGrid.distance(m,a,b,kind) end
    if m.problem then return nil,m.problem end
    if kind=="sight" then return MGGrid.clear(m,a,b,kind) end
    if kind=="effect" then return MGCover.test(m,a,b,{any=true}) end
    if kind=="spread" then
        if limit~=nil and not number(limit) then return nil,"invalid budget" end
        return MGPath.spread(m,a,b,limit or 100*m.units)
    end
    if kind=="blocked" then return MGGrid.blocked(m,a.x,a.y,b.x,b.y,"move",a.size) end
    return nil,"unknown query"
end
function measure(map,from,to,kind,limit)
    local m,err=getMap(map)
    if not m then return nil,err end
    local a,e=position(m,from)
    if not a then return nil,e end
    local b,f=position(m,to)
    if not b then return nil,f end
    return query(m,a,b,kind or "distance",limit)
end
function batch(map,from,targets,kinds,limit)
    local m,err=getMap(map)
    if not m then return nil,err end
    local a,e=position(m,from)
    if not a then return nil,e end
    if type(targets)~="table" or (kinds and type(kinds)~="table") then return nil,"invalid list" end
    local rows={}
    for i,target in ipairs(targets) do
        local b,why=position(m,target)
        local row={target=target,error=why}
        if b then
            for _,kind in ipairs(kinds or {"distance","sight","effect"}) do
                local value,problem=query(m,a,b,kind,limit)
                row[kind]=value
                row.error=row.error or problem
            end
        end
        rows[i]=row
    end
    return rows
end
function intersections(map,from,to,kind)
    local m,err=getMap(map)
    if not m then return nil,err end
    if m.problem then return nil,m.problem end
    if not valid(from) or not valid(to) then return nil,"expected two cells" end
    if kind~="effect" and kind~="sight" and kind~="move" then return nil,"unknown blocker" end
    local hits={}
    MGGrid.blocked(m,from.x+.5,from.y+.5,to.x+.5,to.y+.5,kind,nil,hits)
    return hits
end
function nearby(map,ref,radius)
    local m,err=getMap(map)
    if not m then return nil,err end
    local a,e=position(m,ref)
    if not a then return nil,e end
    if not number(radius) then return nil,"invalid radius" end
    local n,out=math.ceil(radius/m.units),{}
    local function check(b)
        if b.id~=a.id and not out[b.id] then
            local d=MGGrid.distance(m,a,b)
            if d<=radius then out[b.id]=d end
        end
    end
    if n>8 then
        for _,b in pairs(m.actors) do check(b) end
    else
        for y=a.y-n,a.y+a.size-1+n do
            for x=a.x-n,a.x+a.size-1+n do
                local row=m.occupied[MGGrid.key(x,y)]
                if row then for _,b in pairs(row) do check(b); if b.riderID then check(m.actors[b.riderID]) end end end
            end
        end
    end
    return out
end
function occupants(map,p)
    local m,err=getMap(map)
    if not m then return nil,err end
    if not valid(p) or (p.map and p.map~=m.id) then return nil,"invalid position" end
    return MGGrid.occupants(m,p)
end
function placement(actor,p)
    local a,err=getActor(actor)
    if not a then return nil,err end
    if not valid(p) or (p.map and p.map~=a.map) then return nil,"invalid position" end
    local m=MGRegistry.maps[a.map]
    if m.problem then return nil,m.problem end
    local pass,stop,terrain,knowledge=MGGrid.placement(m,a,p.x,p.y)
    return {traverse=pass,finish=stop,terrain=terrain,terrainStatus=knowledge}
end
function reach(actor,level)
    local a,err=getActor(actor)
    if not a then return nil,err end
    level=level or "geometric"
    if level~="active" and level~="geometric" and level~="raw" then return nil,"unknown level" end
    local cells=a.geometric
    if level=="raw" then cells=a.raw
    elseif level=="active" and cells and not MGRegistry.active(MGRegistry.maps[a.map],a) then cells={} end
    return {cells=cells,covered=a.covered,status=a.status,config=a.config,base=a.base,effective=a.effective,
        minimum=a.minimum,registrations=a.registrations}
end
function threats(map,points,active,opt)
    local m,err=getMap(map)
    if not m then return nil,err end
    if m.problem then return nil,m.problem end
    if type(points)~="table" then return nil,"expected cell list" end
    for _,p in ipairs(points) do if not valid(p) or not MGGrid.validHeight(p) or (p.bodyHeight~=nil and (type(p.bodyHeight)~="number" or not (p.bodyHeight>0 and p.bodyHeight<math.huge))) then return nil,"invalid cell" end end
    opt=opt or {}
    if type(opt)~="table" or (opt.mover and not m.actors[opt.mover]) or
        (opt.relevant and type(opt.relevant)~="function") then return nil,"invalid threat context" end
    return MGRegistry.lookup(m,points,active,m.actors[opt.mover],opt.relevant,opt.execution,opt.index),MGRegistry.freshness(m)
end
function switchProfile(actor,index)
    if portable() then return nil,"unsupported ruleset capability" end
    local a,err=getActor(actor)
    if not a then return nil,err end
    if index~=1 and index~=2 then return nil,"invalid profile" end
    if not a.record then return nil,"no character record" end
    DB.setValue(a.record,"mg_profile","string",index==2 and "2" or "")
    return true
end
function registerReaction(actor,name,data,opt)
    local a,err=getActor(actor)
    if not a then return nil,err end
    if type(name)~="string" or name=="" then return nil,"invalid registration" end
    if opt and type(opt)~="table" then return nil,"invalid registration options" end
    if opt and opt.index then a.indexed[name]=true end
    a.registrations[name]=data or true
    MGRegistry.registrationChanged(MGRegistry.maps[a.map],a)
    if MGOverlay then MGOverlay.reactions(a.map) end
    return true
end
function unregisterReaction(actor,name)
    local a,err=getActor(actor)
    if not a then return nil,err end
    if type(name)~="string" then return nil,"invalid registration" end
    a.registrations[name]=nil
    a.indexed[name]=nil
    MGRegistry.registrationChanged(MGRegistry.maps[a.map],a)
    if MGOverlay then MGOverlay.reactions(a.map) end
    return true
end
function subscribe(name,fn)
    if not host() then return nil,"host only" end
    if type(name)~="string" or (fn~=nil and type(fn)~="function") then return nil,"invalid subscription" end
    MGRegistry.listeners[name]=fn
    return true
end

local function options(opt)
    return type(opt)=="table" and number(opt.minimum or 0) and
        number(opt.maxStates or 12000) and not opt.spread and
        (not opt.conditional or type(opt.conditional)=="function") and (not opt.relevant or type(opt.relevant)=="function") and
        (not opt.attackRelevant or type(opt.attackRelevant)=="function")
end
function reachable(actor,budget,opt)
    local a,err=getActor(actor)
    if not a then return nil,err end
    opt=opt or {}
    if not number(budget) or not options(opt) then return nil,"invalid search" end
    return MGPath.search(MGPath.context(MGRegistry.maps[a.map],a,opt),budget,opt.safe,opt.minimum)
end
function path(actor,p,budget,opt)
    local a,err=getActor(actor)
    if not a then return nil,err end
    opt=opt or {}
    if not valid(p) or (p.map and p.map~=a.map) or not number(budget) or not options(opt) then return nil,"invalid search" end
    local m=MGRegistry.maps[a.map]
    if m.problem then return nil,m.problem end
    return MGPath.find(m,a,p,budget,opt)
end
function reconstruct(search,p)
    if not host() then return nil,"host only" end
    if type(search)~="table" or not search.positions or not valid(p) then return nil,"invalid search" end
    if search.map and not isCurrent(search) then return nil,"stale search" end
    return MGPath.reconstruct(search.positions[MGGrid.key(p.x,p.y)])
end
function evaluate(actor,input)
    if portable() then return nil,"unsupported ruleset capability" end
    local a,err=getActor(actor)
    if not a then return nil,err end
    if not options(input) or not number(input.speed) then return nil,"invalid combat options" end
    local opt={}
    for name,v in pairs(input) do opt[name]=v end
    if a.mountID or a.riderID then opt.speed=MGMounted.budget(a).remaining or opt.speed end
    for _,name in ipairs({"meleeMin","meleeMax","increment","increments"}) do
        opt[name]=opt[name] or 0
        if not number(opt[name]) then return nil,"invalid "..name end
    end
    if not integer(opt.increments) or not number(opt.maxRange or 0) or not number(opt.lookahead or 0)
        or (opt.targets and type(opt.targets)~="table") or (opt.filter and type(opt.filter)~="function") then
        return nil,"invalid ranges or targets"
    end
    local m,targets,seen=MGRegistry.maps[a.map],{},{}
    if m.problem then return nil,m.problem end
    local function add(t)
        if t.id~=a.id and not seen[t.id] and (not opt.filter or opt.filter(t)) then
            targets[#targets+1]=t
            seen[t.id]=true
        end
    end
    if opt.targets then
        for _,ref in ipairs(opt.targets) do
            local t,why=getActor(ref)
            if not t then return nil,why end
            if t.map~=m.id then return nil,"different map" end
            add(t)
        end
    else
        for _,t in pairs(m.actors) do if t.faction=="friend" then add(t) end end
    end
    table.sort(targets,function(x,y) return x.id<y.id end)
    local report,err=MGCombat.evaluate(m,a,opt,targets)
    if report then report.map,report.mapRef,report.epoch=m.id,m,m.epoch end
    return report,err
end

-- Replay exact anchors supplied by a movement provider, without moving
-- the token or emitting another native event. Reject gaps in the samples.
function suppressThreat(map,opt)
    if not host() then return nil,"host only" end
    return MGRegistry.suppress(map,opt)
end
function releaseSuppression(id)
    if not host() then return nil,"host only" end
    return MGRegistry.release(id)
end
function traceMovement(actor,anchors,opt)
    local a,err=getActor(actor)
    if not a then return nil,err end
    if opt and not options(opt) then return nil,"invalid movement options" end
    if type(anchors)~="table" or #anchors<2 then return nil,"expected movement anchors" end
    local previous
    for _,p in ipairs(anchors) do
        if not valid(p) or (p.map and p.map~=a.map) or
            (previous and math.max(math.abs(p.x-previous.x),math.abs(p.y-previous.y))>1) then
            return nil,"invalid movement samples"
        end
        previous=p
    end
    local first=MGGrid.point(anchors[1].x,anchors[1].y,a.size)
    local last=MGGrid.point(previous.x,previous.y,a.size)
    last.map,last.id,last.token,last.faction=a.map,a.id,a.token,a.faction
    last.mountID,last.riderID=a.mountID,a.riderID
    first.z,last.z=a.z,a.z
    last.bodyHeight=a.bodyHeight
    last.previous,last.cells=first,MGGrid.cells(last)
    first.cells=MGGrid.cells(first)
    return MGRegistry.movement(MGRegistry.maps[a.map],last,first,anchors,opt)
end

-- Additive v1 extensions. Positions, searches and reports are read-only.
function isCurrent(snapshot)
    if not host() then return nil,"host only" end
    if type(snapshot)~="table" then return false end
    local m=MGRegistry.maps[snapshot.map]
    return m~=nil and not m.problem and m==snapshot.mapRef and m.epoch==snapshot.epoch
        and m.revision==snapshot.revision
end
function setTerrainProvider(map,provider)
    local m,err=getMap(map)
    if not m then return nil,err end
    if provider~=nil and type(provider)~="function" then return nil,"invalid terrain provider" end
    m.terrainProvider=provider
    MGRegistry.touch(m)
    if MGNative and MGNative.ready then MGDebug.invalidate(map); MGOverlay.invalidate(map) end
    return true
end
local function plan(actor,opt,kind)
    if portable() then return nil,"unsupported ruleset capability" end
    local a,err=getActor(actor)
    if not a then return nil,err end
    return MGPlans.evaluate(a,opt or {},kind)
end
function evaluateProfiles(actor,opt) return plan(actor,opt,"profiles") end
function attackPositions(actor,opt) return plan(actor,opt,"positions") end
function fiveFootSteps(actor,opt) return plan(actor,opt,"step") end
function chargeOptions(actor,opt) return plan(actor,opt,"charge") end
function hypothetical(actor,p,opt)
    local a,err=getActor(actor)
    if not a then return nil,err end
    if not valid(p) or (p.map and p.map~=a.map) then return nil,"invalid position" end
    if portable() then
        if opt and (type(opt)~="table" or opt.profiles or opt.combinations or opt.min) then return nil,"unsupported combat profiles" end
        if opt and opt.max and (not number(opt.max) or opt.max>64*MGRegistry.maps[a.map].units) then return nil,"invalid reach" end
        local settings={targets={},partners={},max=opt and opt.max,requireTerrain=opt and opt.requireTerrain}
        local r,reason=MGPlans.hypothetical(a,p,settings)
        if r then r.attackExposure=nil end
        return r,reason
    end
    return MGPlans.hypothetical(a,p,opt or {})
end
function flanking(actor,target,opt)
    if portable() and Session.RulesetName~="5E" then return nil,"unsupported ruleset capability" end
    local a,err=getActor(actor)
    if not a then return nil,err end
    local b,why=getActor(target)
    if not b then return nil,why end
    if a.id==b.id or a.map~=b.map then return nil,"invalid target" end
    opt=opt or {}
    if type(opt)~="table" or (opt.position and (not valid(opt.position) or
        (opt.position.map and opt.position.map~=a.map))) then return nil,"invalid position" end
    return MGPlans.flanking(a,b,opt)
end
function candidatePath(report,row)
    if not host() then return nil,"host only" end
    if not isCurrent(report) or type(row)~="table" or row.mapRef~=report.mapRef or row.epoch~=report.epoch or row.map~=report.map
        or not row.actor or row.actor.id~=report.actor then return nil,"stale or invalid candidate" end
    if row.path then return row.path end
    if not row.node then return nil,"no path" end
    return MGPath.reconstruct(row.node).path
end
function validatePath(actor,path,opt)
    local a,err=getActor(actor)
    if not a then return nil,err end
    if type(opt)=="table" and (opt._internal or opt._parity or opt._distance) then return nil,"invalid options" end
    return MGTravel.validate(a,path,opt)
end
-- Display only. No trial route or movement job is created.
function previewPath(actor,path,snapshot,kind)
    local a,err=getActor(actor)
    if not a then return nil,err end
    if not isCurrent(snapshot) or snapshot.map~=a.map or snapshot.freshness~="valid"
        or (snapshot.actor and snapshot.actor~=a.id) then return nil,"stale or invalid snapshot" end
    if not MGNative.ready or not MGNative.controls()[a.map] or not MGOverlay.enabled() then
        return nil,"map or overlay unavailable"
    end
    if kind and kind~="normal" and kind~="double" and kind~="step" then return nil,"unsupported preview type" end
    local v,why=MGTravel.validate(a,path,{type=kind,map=a.map})
    if not v or not v.valid or v.freshness~="valid" or #path<2 then
        return nil,why or (v and v.reason) or "invalid preview"
    end
    return MGOverlay.previewPath(a,path,snapshot.epoch)
end

function executeMovement(actor,path,opt,callback)
    local a,err=getActor(actor)
    if not a then return nil,err end
    return MGTravel.execute(a,path,opt or {},callback)
end
function advanceMovement(id)
    if not host() then return nil,"host only" end
    return MGTravel.advance(id)
end
function cancelMovement(id,reason)
    if not host() then return nil,"host only" end
    return MGTravel.cancel(id,reason)
end
function getMovementStatus(id)
    if not host() then return nil,"host only" end
    return MGTravel.status(id)
end
function beforeMovement(key,fn)
    if not host() then return nil,"host only" end
    return MGTravel.subscribe(key,fn,true)
end
function subscribeMovement(key,fn)
    if not host() then return nil,"host only" end
    return MGTravel.subscribe(key,fn)
end

function tacticalSearch(actor,options)
    if portable() then return nil,"unsupported ruleset capability" end
    local a,err=getActor(actor)
    if not a then return nil,err end
    return MGTactical.search(a,options)
end
function continueTactical(context,maxUniqueResults)
    if portable() then return nil,"unsupported ruleset capability" end
    if not host() then return nil,"host only" end
    return MGTactical.resume(context,maxUniqueResults)
end

function calculateTeleport(request)
    if portable() and not Session.IsHost then return nil,"host only" end
    host()
    local q,err=MGTeleport.normalize(request)
    if not q then return nil,err end
    return MGTeleport.calculate(q)
end

function validateTeleport(request)
    if not host() then return nil,"host only" end
    local q,err=MGTeleport.normalize(request)
    if not q then return nil,err end
    return MGTeleport.validate(q)
end

function executeTeleport(request)
    local r,err=validateTeleport(request)
    if not r then return nil,err end
    if not r.valid then return MGTeleport.result(r,"invalid","placement requires GM resolution") end
    return MGTeleport.execute(r,"original")
end

function requestTeleport(request,callback)
    if portable() and not Session.IsHost then return nil,"host only" end
    return MGTeleportRequest.request(request,callback)
end

-- Pure queries. Avoid getActor's live event pump while planning.
local function rangeActor(ref)
    local id=type(ref)=="string" and ref or MGNative.resolve(ref)
    return MGRegistry.actors[id]
end
function rangedWeapon(weapon,source)
    if portable() and Session.RulesetName~="5E" then return nil,"unsupported ruleset capability" end
    if not Session.IsHost then return nil,"host only" end
    local a=source and rangeActor(source)
    if source and not a then return nil,"unknown actor" end
    if portable() then return MGFive.weapon(a,weapon) end
    return MGWeapons.identify(a,weapon)
end
function rangedAttack(source,target,weapon,opt)
    if portable() and Session.RulesetName~="5E" then return nil,"unsupported ruleset capability" end
    if not Session.IsHost then return nil,"host only" end
    if portable() then return MGFive.range(rangeActor(source),rangeActor(target),weapon,opt or {}) end
    return MGWeapons.evaluate(rangeActor(source),rangeActor(target),weapon,opt or {})
end

function attackEligibility(source,target,opt)
    if portable() and Session.RulesetName~="5E" then return nil,"unsupported ruleset capability" end
    return MGEligibility.evaluate(source,target,opt)
end
function registerAttackEligibility(key,fn,priority)
    if portable() and Session.RulesetName~="5E" then return nil,"unsupported ruleset capability" end
    if not Session.IsHost then return nil,"host only" end
    if type(fn)~="function" then return nil,"expected function" end
    return MGEligibility.register(key,priority or 0,fn)
end
function unregisterAttackEligibility(key)
    if portable() and Session.RulesetName~="5E" then return nil,"unsupported ruleset capability" end
    if not Session.IsHost then return nil,"host only" end
    return MGEligibility.register(key)
end

-- Mounted operations resolve registered CT identities on the host.
function mountedStatus(ref)
    if portable() then return nil,"unsupported ruleset capability" end
    local a,err=getActor(ref)
    if not a then return nil,err end
    return MGMounted.status(a)
end
function shareMount(first,second)
    if portable() then return nil,"unsupported ruleset capability" end
    local a,b=getActor(first),getActor(second)
    return a and b and MGMounted.partner(a)==b.id or false
end
function setMount(ref,action,mount)
    if portable() then return nil,"unsupported ruleset capability" end
    local a,err=getActor(ref)
    if not a then return nil,err end
    local h
    if mount~=nil then
        h,err=getActor(mount)
        if not h then return nil,err end
    end
    return MGMounted.change(a,action,h)
end
function mountedMovement(ref)
    if portable() then return nil,"unsupported ruleset capability" end
    local a,err=getActor(ref)
    if not a then return nil,err end
    return MGMounted.budget(a)
end
function resetMountedMovement(ref,limit,mode)
    if portable() then return nil,"unsupported ruleset capability" end
    local a,err=getActor(ref)
    if not a then return nil,err end
    if limit~=nil and not number(limit) then return nil,"invalid allowance" end
    return MGMounted.reset(a,limit,mode)
end
function setMountedMode(ref,mode)
    if portable() then return nil,"unsupported ruleset capability" end
    local a,err=getActor(ref)
    if not a then return nil,err end
    return MGMounted.mode(a,mode)
end
function mountedTurn(ref)
    if portable() then return nil,"unsupported ruleset capability" end
    local a,err=getActor(ref)
    if not a then return nil,err end
    return MGMounted.turn(a)
end
function nativeOverlaps(ref)
    local a,err=getActor(ref)
    if not a then return nil,err end
    return MGMounted.overlapsFor(a)
end
function overlappingPairs(map,npcOnly)
    local m,err=getMap(map)
    if not m then return nil,err end
    return MGMounted.pairsOnMap(m,npcOnly)
end
