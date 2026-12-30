-- Per-request spatial evaluation. No weapon knowledge or tactical ranking.
local function number(n) return type(n)=="number" and n>=0 and n<math.huge end
local function copy(t) local r={}; for k,v in pairs(t) do r[k]=v end; return r end
local function pt(p) return MGGrid.point(p.x,p.y,p.size) end
local function key(p) return MGGrid.key(p.x,p.y) end
local function same(p,q) return p.x==q.x and p.y==q.y end
local function actorAt(a,p)
    local z,h=p.z,p.elevation
    if z==nil and h==nil then z,h=a.z,a.elevation end
    return {z=z,elevation=h,noHeight=a.noHeight and not (p.z or p.elevation),bodyHeight=a.bodyHeight,space=a.space,id=a.id,mountID=a.mountID,riderID=a.riderID,token=a.token,map=a.map,size=a.size,faction=a.faction,name=a.name,
        x=p.x,y=p.y,base=a.base,effective=a.effective,minimum=a.minimum,config=a.config,
        hypothetical=true,mapRef=MGRegistry.maps[a.map],epoch=MGRegistry.maps[a.map].epoch}
end
-- Sparse occupancy overlay for another creature's rays, never a DB write.
local function view(m,a,q)
    if same(a,q) and a.z==q.z and a.elevation==q.elevation then return m end
    local occupied=setmetatable and setmetatable({},{__index=m.occupied}) or copy(m.occupied)
    for _,p in ipairs(a.cells) do
        local k=key(p)
        occupied[k]=copy(m.occupied[k] or {})
        occupied[k][a.mountID or a.id]=nil
    end
    local physical=q
    if a.mountID then
        local mount=m.actors[a.mountID]
        physical=actorAt(mount,{x=q.x,y=q.y,
            elevation=MGGrid.bottom(m,mount)+MGGrid.bottom(m,q)-MGGrid.bottom(m,a)})
        physical.noHeight=mount.noHeight
    end
    for _,p in ipairs(MGGrid.cells(q)) do
        local k=key(p)
        occupied[k]=copy(occupied[k] or {})
        occupied[k][physical.id]=physical
    end
    local localMap=copy(m)
    localMap.occupied=occupied
    return localMap
end

local function profile(p)
    if type(p)~="table" or type(p.id)~="string" or p.id=="" or
        (p.type~="melee" and p.type~="ranged") then return nil end
    local f=copy(p)
    f.min=f.min or 0
    if not number(f.min) then return nil end
    if f.type=="ranged" then
        if not number(f.increment) or f.increment==0 or not number(f.increments)
            or f.increments<1 or f.increments%1~=0 then return nil end
        f.max=f.increment*f.increments
        if f.provokes==nil then f.provokes=true end
    end
    if not number(f.max) or f.max==0 or (f.maxRange and not number(f.maxRange)) then return nil end
    f.max=math.min(f.max,f.maxRange or f.max)
    if f.min>f.max then return nil end
    return f
end
local function inRange(m,q,t,f,d,actor)
    if d<f.min then return false end
    if f.type=="melee" then return d<=f.max or (MGGrid.melee(m,d,f.max) and MGGrid.meleeRange(m,actor or q,t,f.min,f.max,q)) end
    return d<=f.max
end
local function resolve(m,ref)
    if type(ref)=="string" then return m.actors[ref] end
    if type(ref)=="table" and ref.id then return m.actors[ref.id] end
    if MGNative then return m.actors[MGNative.resolve(ref)] end
end

local function request(a,opt)
    if type(opt)~="table" or not number(opt.speed or 0) or not number(opt.budget or 0)
        or not number(opt.maxStates or 12000) or not number(opt.maxCandidates or 0)
        or (opt.maxCandidates and opt.maxCandidates%1~=0)
        or not number(opt.minimum or 0) or not number(opt.maximum or 0) then return nil,"invalid options" end
    if opt.spread or (opt.searches and type(opt.searches)~="table") or (opt.min and not number(opt.min))
        or (opt.max and not number(opt.max)) then return nil,"invalid attack options" end
    for _,k in ipairs({"profiles","combinations","targets","partners","partnerRanges"}) do
        if opt[k]~=nil and type(opt[k])~="table" then return nil,"invalid "..k end
    end
    for _,k in ipairs({"filter","less","relevant","attackRelevant","allowed","conditional"}) do
        if opt[k]~=nil and type(opt[k])~="function" then return nil,"invalid "..k end
    end
    local m=MGRegistry.maps[a.map]
    if m.problem then return nil,m.problem end
    if a.mountID or a.riderID then opt=MGMounted.plans(a,opt) end
    local c={m=m,a=a,opt=opt,profiles={},ids={},targets={},partners={},cache={},locations={},flanks={},
        map=a.map,mapRef=m,actor=a.id,epoch=m.epoch,revision=m.revision,freshness=MGRegistry.freshness(m)}
    for _,raw in ipairs(opt.profiles or {}) do
        local f=profile(raw)
        if not f or c.ids[f.id] then return nil,"invalid or duplicate profile" end
        if f.type=="melee" then c.hasMelee=true
        elseif c.pointBlank==nil and MGWeapons then c.pointBlank=MGWeapons.hasPointBlank(a) end
        c.profiles[#c.profiles+1]=f
        c.ids[f.id]=f
    end
    local combos={}
    for _,group in ipairs(opt.combinations or {}) do
        if type(group)~="table" or type(group.id)~="string" or group.id=="" or combos[group.id]
            or type(group.components)~="table" or #group.components==0 then return nil,"invalid combination" end
        combos[group.id]=true
        for _,id in ipairs(group.components) do if not c.ids[id] then return nil,"unknown component" end end
    end
    local seen={}
    local function add(t)
        if t and t~=a and not seen[t.id] then seen[t.id]=true; c.targets[#c.targets+1]=t end
    end
    if opt.targets then
        for _,ref in ipairs(opt.targets) do
            local t=resolve(m,ref)
            if not t or t==a then return nil,"invalid target" end
            add(t)
        end
    else
        for _,t in pairs(m.actors) do if t.faction=="friend" then add(t) end end
    end
    table.sort(c.targets,function(x,y) return x.id<y.id end)
    local function partner(b)
        if not b or b==a or b.id==a.mountID or b.id==a.riderID or b.faction~=a.faction or b.faction=="neutral" then return end
        local supplied=(opt.partnerRanges or {})[b.id] or {}
        if type(supplied)~="table" then return false end
        local hi,lo=supplied.max or b.effective,supplied.min or b.minimum
        if not number(hi) or not number(lo) then return false end
        if m.five then hi=math.min(hi,m.units) end
        c.partners[b.id]={actor=b,min=lo,max=hi}
    end
    if opt.partners then
        for _,ref in ipairs(opt.partners) do
            local b=resolve(m,ref)
            if not b or partner(b)==false then return nil,"invalid partner" end
        end
    else
        for _,b in pairs(m.actors) do if partner(b)==false then return nil,"invalid partner range" end end
    end
    return c
end

-- Segment between occupied square centers must cross opposite faces of
-- the defender's entire rectangle, including the opposite-corner case.
local function opposite(x,y,u,v,t)
    local function faces(l,h,top,bottom,x1,y1,x2,y2)
        if x1>x2 then x1,y1,x2,y2=x2,y2,x1,y1 end
        if x1>l or x2<h or x1==x2 then return false end
        local slope=(y2-y1)/(x2-x1)
        local yl,yr=y1+slope*(l-x1),y1+slope*(h-x1)
        return yl>=top and yl<=bottom and yr>=top and yr<=bottom
    end
    return faces(t.x,t.x+t.size,t.y,t.y+t.size,x,y,u,v)
        or faces(t.y,t.y+t.size,t.x,t.x+t.size,y,x,v,u)
end
local function flank(c,q,t,lo,hi)
    local out={flanking=false,partners={}}
    if c.m.five then
        if q.faction==t.faction or t.faction=="neutral" or MGGrid.meleeDistance(c.m,q,t)>c.m.units then return out end
        hi=math.min(hi,c.m.units)
    end
    if not MGGrid.meleeRange(c.m,q,t,lo,hi) then return out end
    local stamp=MGGrid.clock()
    MGGrid.count("flankChecks")
    local list=c.flanks[t.id]
    if not list then
        list={}
        for id,b in pairs(c.partners) do
            if id~=t.id and id~=t.mountID and id~=t.riderID and MGGrid.meleeRange(c.m,b.actor,t,b.min,b.max) then list[id]=b end
        end
        c.flanks[t.id]=list
    end
    local map
    for id,b in pairs(list) do
        local found
        for _,s in ipairs(MGGrid.cells(q)) do
            if MGGrid.meleeRange(c.m,q,t,lo,hi,s) then
                for _,p in ipairs(b.actor.cells) do
                    if opposite(s.x+.5,s.y+.5,p.x+.5,p.y+.5,t) and MGGrid.meleeRange(c.m,b.actor,t,b.min,b.max,p) then
                        map=map or view(c.m,c.a,q)
                        if MGCover.test(map,q,t,{limit=hi,any=true,sourceCell=s})
                            and (map.five and MGCover.test(map,b.actor,t,{limit=b.max,sourceCell=p,any=true})
                                or not map.five and MGCover.test(map,b.actor,t,{limit=b.max,sourceCell=p}).kind=="none") then
                            out.partners[id]={source=s,partner=p}
                            out.flanking,found=true,true
                            break
                        end
                    end
                end
            end
            if found then break end
        end
    end
    MGGrid.timed("flank",stamp)
    return out
end

local function location(c,p)
    local k=key(p)
    if c.locations[k] then MGGrid.count("locationHits"); return c.locations[k] end
    local q=actorAt(c.a,p)
    local cells=MGGrid.cells(q)
    local _,stop,cost,status=MGGrid.placement(c.m,q,q.x,q.y,false,same(q,c.a))
    local loc={actor=q,occupiable=stop,terrain=cost,terrainStatus=status,
        geometric=MGRegistry.lookup(c.m,cells,false,q,function() return true end),
        active=MGRegistry.lookup(c.m,cells,true,q,function() return true end),
        attackExposure=MGRegistry.lookup(c.m,cells,true,q,c.opt.attackRelevant or c.opt.relevant)}
    c.locations[k]=loc
    return loc
end
local function profileDistance(c,p,t,row,f)
    if not f then return row.distance end
    if f.type=="melee" then
        if not row.meleeDistance then
            local actor=p.hypothetical and p or c.a
            row.meleeDistance=actor.z==t.z and actor.elevation==t.elevation and row.distance or MGGrid.meleeDistance(c.m,actor,t,p)
        end
        return row.meleeDistance
    end
    if not row.rangedDistance then
        local origin=p
        if p.hypothetical and same(p,c.a) and p.z==c.a.z and p.elevation==c.a.elevation then origin=c.a end
        row.rangedDistance,row.distanceSource=MGGrid.rangedDistance(c.m,c.a,t,origin)
    end
    return row.rangedDistance
end
local function attacks(c,loc,t,row,profiles)
    local m,q=c.m,loc.actor
    if row.sight==nil then
        row.sight=MGGrid.clear(m,q,t,"sight")
        row.effect=MGCover.test(m,q,t,{any=true})
        MGGrid.count("lineQueries",2)
    end
    local flanks=row.flankCache
    for _,f in ipairs(profiles) do
        local d=profileDistance(c,q,t,row,f)
        local r={id=f.id,type=f.type,valid=false,distance=d,provokes=f.provokes or false}
        if f.type=="ranged" then
            r.distanceSource=row.distanceSource
            if MGWeapons then MGWeapons.bonuses(r,c.pointBlank and not f.spell,d) end
        end
        row.profiles[f.id]=r
        if not inRange(m,q,t,f,d) then r.reason="range"
        elseif f.requireSight and not row.sight then r.reason="sight"
        elseif f.requireEffect~=false and not row.effect then r.reason="effect"
        else
            local ranged=f.type=="ranged"
            local ck=table.concat({f.type,f.max,tostring(f.ignoreAllies)},"/")
            local cover=row.covers[ck]
            if not cover then
                -- A shorter native shot must survive the planar cover precheck.
                local limit=ranged and math.max(f.max,row.distance) or f.max
                cover=MGCover.test(m,q,t,{ranged=ranged,limit=limit,ignoreAllies=f.ignoreAllies})
                row.covers[ck]=cover
                MGGrid.count("coverChecks")
            else MGGrid.count("coverHits") end
            r.cover=cover
            if f.requireEffect~=false and cover.kind=="total" then r.reason="effect"
            elseif f.requireClear and cover.kind~="none" then r.reason="cover"
            else
                r.valid=true
                row.valid[#row.valid+1]=f.id
                r.attackExposure=r.provokes and loc.attackExposure or {}
                if ranged then
                    r.increment=math.max(1,math.ceil(d/f.increment))
                    r.penalty=2-2*r.increment
                else
                    local fk=f.min.."/"..f.max
                    if not flanks[fk] then flanks[fk]=flank(c,q,t,f.min,f.max) end
                    row.flanking[f.id]=flanks[fk]
                    r.flanking=flanks[fk]
                end
            end
        end
    end
end

-- Shared candidate evaluator. Defer all profile-specific work until that
-- objective reaches this square, even if later objectives use other weapons.
function tacticalContext(a,opt)
    local c,why=request(a,opt)
    if not c then return nil,why end
    c.locate=function(p) return location(c,p) end
    c.distance=function(p,t,f)
        local k=key(p)
        c.cache[k]=c.cache[k] or {}
        local row=c.cache[k][t.id]
        if not row then
            row={distance=MGGrid.distance(c.m,p,t),profiles={},valid={},flanking={},flankCache={},covers={}}
            c.cache[k][t.id]=row
            MGGrid.count("distances")
        end
        return profileDistance(c,p,t,row,f),row
    end
    c.attack=function(p,t,f)
        local d,row=c.distance(p,t,f)
        if not inRange(c.m,p,t,f,d,c.a) then return end
        if not row.profiles[f.id] then attacks(c,location(c,p),t,row,{f}) end
        return row.profiles[f.id]
    end
    return c
end

local function inspect(c,loc,t,includeInvalid)
    local q=loc.actor
    local k=key(q)
    local byTarget=c.cache[k]
    if not byTarget then byTarget={}; c.cache[k]=byTarget end
    if byTarget[t.id] then MGGrid.count("candidateHits"); return byTarget[t.id] end
    local m=c.m
    local d=MGGrid.distance(m,q,t)
    MGGrid.count("distances")
    local row={target=t.id,distance=d,profiles={},valid={},combinations={},flanking={},flankCache={},covers={}}
    local possible=false
    for _,f in ipairs(c.profiles) do
        if inRange(m,q,t,f,profileDistance(c,q,t,row,f)) then possible=true; break end
    end
    if not possible and not includeInvalid then return nil end
    attacks(c,loc,t,row,c.profiles)
    if row.rangedDistance and not c.hasMelee then row.distance=row.rangedDistance end
    for _,group in ipairs(c.opt.combinations or {}) do
        local combo={valid={},all=true,components={}}
        for i,id in ipairs(group.components) do
            local r=row.profiles[id]
            combo.components[i]=r
            if r.valid then combo.valid[#combo.valid+1]=id else combo.all=false end
        end
        row.combinations[group.id]=combo
    end
    if includeInvalid and not next(row.covers) then
        row.cover=MGCover.test(m,q,t)
        MGGrid.count("coverChecks")
    end
    byTarget[t.id]=row
    return row
end

local function candidate(c,p,kind,cost,distance,budget,includeInvalid)
    local loc=location(c,p)
    local r=copy(loc)
    r.kind,r.destination,r.cost,r.distance,r.remaining=kind,pt(loc.actor),cost,distance,budget-cost
    r.targets,r.validTargets,r.freshness={}, {},c.freshness
    r.map,r.epoch,r.revision,r.mapRef=c.map,c.epoch,c.revision,c.m
    for _,t in ipairs(c.targets) do
        local row=inspect(c,loc,t,includeInvalid)
        if row and (includeInvalid or #row.valid>0) then
            r.targets[t.id]=row
            if #row.valid>0 then r.validTargets[#r.validTargets+1]=t.id end
        end
    end
    return r
end
local function stationary(c)
    local r=candidate(c,c.a,"stationary",0,0,c.opt.speed or 0,true)
    r.path,r.exposure,r.movementExposure={pt(c.a)},{},{}
    return r
end
local function steps(c)
    local result,rejected={},{}
    for y=c.a.y-1,c.a.y+1 do
        for x=c.a.x-1,c.a.x+1 do
            local p=MGGrid.point(x,y,c.a.size)
            if not same(p,c.a) then
                local path={pt(c.a),p}
                local opt={type="step",budget=5,requireTerrain=c.opt.requireTerrain,allowDifficult=c.opt.allowDifficult,
                    execution=c.opt.execution,conditional=c.opt.conditional,relevant=c.opt.relevant,allowed=c.opt.allowed}
                local v=MGTravel.validate(c.a,path,opt)
                if v and v.valid then
                    local r=candidate(c,p,"step",v.cost,v.distance,5,true)
                    r.path,r.exposure,r.movementExposure,r.options,r.conditionalExposure=path,v.exposure,v.movementExposure,opt,v.conditionalExposure
                    result[#result+1]=r
                else rejected[key(p)]=v and v.reason or "unavailable" end
            end
        end
    end
    return result,rejected
end

-- A charge stops at the first in-band attack cell on the center approach.
-- No Dijkstra detour or deferred choice by a tactical controller.
local function stopFor(m,a,start,t,f)
    local at=actorAt(a,start)
    local dx,dy=t.x+(t.size-a.size)/2-start.x,t.y+(t.size-a.size)/2-start.y
    local n=math.max(math.abs(dx),math.abs(dy))
    if n==0 then return end
    for i=0,math.ceil(n) do
        at.x,at.y=start.x+math.floor(i*dx/n+.5),start.y+math.floor(i*dy/n+.5)
        local d=MGGrid.meleeDistance(m,at,t)
        if d==0 then return end
        if inRange(m,at,t,f,d) and (not f.requireSight or MGGrid.clear(m,at,t,"sight"))
            and (f.requireEffect==false or MGCover.test(m,at,t,{any=true,limit=f.max})) then
            if not f.requireClear or MGCover.test(m,at,t,{limit=f.max,ignoreAllies=f.ignoreAllies}).kind=="none" then
                return pt(at)
            end
        end
    end
end
function chargeValid(m,a,path,opt)
    local target=m.actors[opt.chargeTarget]
    if not target or not profile(opt.chargeProfile) or opt.chargeProfile.type~="melee" then return false end
    local dest=stopFor(m,a,path[1],target,opt.chargeProfile)
    return dest and same(dest,path[#path])
end
local function charges(c)
    local out={}
    local o,a=c.opt,c.a
    local maximum=o.maximum or 2*(o.speed or 0)
    for _,t in ipairs(c.targets) do
        for _,f in ipairs(c.profiles) do
            if f.type=="melee" then
                local p=stopFor(c.m,a,a,t,f)
                local r={target=t.id,profile=f.id,available=false,freshness=c.freshness}
                if not p then r.reason="no direct attack position"
                elseif same(a,p) then r.reason="already in reach"
                else
                    local path=MGTravel.line(a,p)
                    local opt={type="charge",budget=maximum,minimum=o.minimum or 10,allowDifficult=o.allowDifficult,
                        requireTerrain=o.requireTerrain,allowed=o.allowed,execution=o.execution,conditional=o.conditional,relevant=o.relevant,chargeTarget=t.id,
                        chargeProfile=f,targetX=t.x,targetY=t.y,targetSize=t.size}
                    local v,err=MGTravel.validate(a,path,opt)
                    if not v or not v.valid then r.reason=err or v.reason
                    else
                        r=candidate(c,p,"charge",v.cost,v.distance,maximum,true)
                        r.path,r.options,r.exposure,r.movementExposure,r.conditionalExposure=path,opt,v.exposure,v.movementExposure,v.conditionalExposure
                        r.available,r.target,r.profile=true,t.id,f.id
                    end
                end
                out[#out+1]=r
            end
        end
    end
    return out
end
local function report(c)
    return {map=c.map,mapRef=c.m,epoch=c.epoch,revision=c.revision,actor=c.actor,
        freshness=c.freshness,profiles=c.profiles,targets=c.targets,searches={},positions={}}
end
local function alternatives(c,r)
    local o=c.opt
    local budget=o.budget or (o.speed or 0)*(o.double and 2 or 1)
    local ctx=MGPath.context(c.m,c.a,o)
    for _,mode in ipairs({"normal","safe"}) do
        local safe=mode=="safe"
        if (not safe and o.normal~=false) or (safe and o.safe~=false and c.freshness=="valid") then
            local search,err
            if o.searches then
                search=o.searches[mode]
                if not search or search.mapRef~=c.m or search.actor~=c.a.id or search.epoch~=c.m.epoch
                    or not search.budget or search.budget<budget or (search.safe or false)~=safe or search.relevant~=o.relevant or search.execution~=o.execution or search.conditional~=o.conditional
                    or (search.requireTerrain or false)~=(o.requireTerrain or false) then return nil,"stale or incompatible search" end
            else search,err=MGPath.search(ctx,budget,safe) end
            if not search then return nil,err end
            r.searches[mode]=search
            if search.truncated then r.truncated=true end
            local stamp=MGGrid.clock()
            local list={}
            for _,n in ipairs(search.order) do
                if n.cost>budget then break end
                if n.cost>0 and (not o.filter or o.filter(n,mode)) then list[#list+1]=n end
            end
            if o.less then table.sort(list,o.less) end
            local count=0
            for _,n in ipairs(list) do
                if o.maxCandidates and count>=o.maxCandidates then r.limited=true; break end
                local row=candidate(c,n,o.double and "double" or "normal",n.cost,n.distance,budget,false)
                if #row.validTargets>0 then
                    row.node,row.mode=n,mode
                    row.options={type=row.kind,budget=budget,safe=safe,requireTerrain=o.requireTerrain,execution=o.execution,conditional=o.conditional,relevant=o.relevant,allowed=o.allowed}
                    local e,risk,pending={},{},{}
                    local v=n
                    while v do
                        if v.conditionalExposure then MGRegistry.merge(pending,v.conditionalExposure) end
                        if v.exposure then MGRegistry.merge(e,v.exposure) end
                        if v.movementExposure then MGRegistry.merge(risk,v.movementExposure) end
                        v=v.previous
                    end
                    row.movementExposure,row.exposure,row.conditionalExposure=risk,e,pending
                    r.positions[#r.positions+1]=row
                    count=count+1
                end
            end
            MGGrid.timed("attackPositions",stamp)
        elseif safe and o.safe~=false then r.safeUnavailable="pending threats" end
    end
    return true
end

function evaluate(a,opt,kind)
    local c,err=request(a,opt)
    if not c then return nil,err end
    local r=report(c)
    local stamp=MGGrid.clock()
    r.stationary=stationary(c)
    if kind=="step" or opt.steps then r.steps,r.rejectedSteps=steps(c) end
    if kind=="charge" or opt.charges then r.charges=charges(c) end
    if kind=="profiles" or kind=="positions" then
        local ok,why=alternatives(c,r)
        if not ok then return nil,why end
    end
    MGGrid.timed("profiles",stamp)
    return r
end
function hypothetical(a,p,opt)
    local c,err=request(a,opt)
    if not c then return nil,err end
    if not MGGrid.validHeight(p) then return nil,"invalid elevation" end
    local loc=location(c,p)
    if not loc.occupiable then return nil,"invalid destination" end
    if opt.requireTerrain and loc.terrainStatus~="known" then return nil,"terrain unknown" end
    local r=candidate(c,p,"hypothetical",0,0,0,true)
    local map=view(c.m,a,loc.actor)
    r.occupied=copy(c.m.occupied)
    for k,row in pairs(map.occupied) do r.occupied[k]=row end
    r.reach=MGRegistry.reachAt(map,loc.actor,opt.max,opt.min)
    return r
end
function flanking(a,t,opt)
    local c,err=request(a,opt)
    if not c then return nil,err end
    local p=opt.position or a
    local q=actorAt(a,p)
    if not select(2,MGGrid.placement(c.m,q,q.x,q.y)) then return nil,"invalid destination" end
    if not MGGrid.validHeight(p) or (opt.targetPosition and not MGEligibility.position(t,opt.targetPosition,c.m)) then return nil,"invalid position" end
    if opt.targetPosition then
        local before=t
        t=actorAt(t,opt.targetPosition)
        c.m=view(c.m,before,t)
    end
    local result=flank(c,q,t,opt.min or a.minimum,opt.max or a.effective)
    result.freshness=c.freshness
    return result
end

function chargeStop(c,t,f) return stopFor(c.m,c.a,c.a,t,f) end

-- Evaluate one attack without candidate generation. Both hypothetical bodies
-- share the same sparse occupancy overlay, including partner sight lines.
function attackGeometry(a,b,opt,from,to)
    local m=MGRegistry.maps[a.map]
    local q=opt.position and actorAt(a,opt.position) or a
    local t=opt.targetPosition and actorAt(b,opt.targetPosition) or b
    local ranged=opt.type=="ranged"
    -- Ranged rays exclude both endpoint IDs. Reuse the base occupancy
    -- cache even for hypothetical positions. Partner rays still need a view.
    local map=ranged and m or view(view(m,a,q),b,t)
    local raw={flanking={flanking=false,partners={}}}
    if ranged then
        if MGGrid.distance(map,q,t)==0 and MGGrid.meleeDistance(map,q,t)==0 then return nil,"overlapping actors" end
        raw.distance,raw.distanceSource=MGGrid.rangedDistance(map,a,b,from or q,to or t)
    else
        local d,axis=MGGrid.meleeDistance(map,q,t)
        if d==0 then return nil,"overlapping actors" end
        local hi=opt.max or a.effective
        raw.distance=d
        raw.inReach=MGGrid.meleeBand(map,d,axis,opt.min or a.minimum,hi)
    end
    raw.cover=MGCover.test(map,q,t,{ranged=ranged,ignoreAllies=opt.ignoreAllies,ignoreSoft=opt.ignoreSoft==true})
    if not raw.cover then return nil,"cover unavailable" end
    if not ranged then
        local c,err=request(a,{targets={b.id},partners=opt.partners,partnerRanges=opt.partnerRanges})
        if not c then return nil,err end
        -- Check actual partner availability only for plausible geometrical partners.
        local checkHealth=MGActorData.partnerHealthAvailable()
        for id,v in pairs(c.partners) do
            if not v.actor.config.enabled or (checkHealth and MGGrid.meleeRange(map,v.actor,t,v.min,v.max)
                and MGActorData.incapacitated(id)) then c.partners[id]=nil end
        end
        c.m,c.a=map,q
        raw.flanking=flank(c,q,t,opt.min or a.minimum,opt.max or a.effective)
    end
    return raw
end
