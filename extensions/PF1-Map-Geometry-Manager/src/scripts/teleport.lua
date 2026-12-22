-- Requests carry CT references, never caller-supplied actor data or footprints.
local function finite(v) return type(v)=="number" and math.abs(v)<math.huge end
local function identify(ref)
    if type(ref)=="string" then return ref end
    if ref then return MGNative.resolve(ref) end
end
local function copyPosition(p)
    if type(p)=="table" and finite(p.x) and finite(p.y) then return {x=p.x,y=p.y} end
end
function normalize(q)
    if type(q)~="table" or type(q.tokens)~="table" or #q.tokens==0 then return nil,"missing participants" end
    local r={anchor=identify(q.anchor),tokens={},radius=q.radius}
    if type(r.anchor)~="string" then return nil,"missing anchor" end
    local seen={}
    for k,v in pairs(q.tokens) do
        local id=identify(v)
        if type(k)~="number" or k%1~=0 or k<1 or k>#q.tokens or type(id)~="string" or seen[id] then
            return nil,"invalid or duplicate participant"
        end
        seen[id],r.tokens[k]=true,id
    end
    if #r.tokens~=#q.tokens then return nil,"invalid participant list" end
    for i=1,#q.tokens do if not r.tokens[i] then return nil,"sparse participant list" end end
    local polar=q.distance~=nil or q.direction~=nil
    if (q.position~=nil and polar) or (q.destinations~=nil and (q.position~=nil or polar)) then
        return nil,"choose only one teleport destination method"
    end
    if q.destinations~=nil then
        if type(q.destinations)~="table" then return nil,"invalid destinations" end
        -- Resolve aliases before checking uniqueness and before client JSON encoding.
        r.destinations={}
        for ref,p in pairs(q.destinations) do
            local id=identify(ref)
            if not seen[id] then return nil,"destination for nonparticipant" end
            if r.destinations[id] then return nil,"duplicate destination" end
            r.destinations[id]=copyPosition(p)
            if not r.destinations[id] then return nil,"invalid individual destination" end
        end
        for _,id in ipairs(r.tokens) do
            if not r.destinations[id] then return nil,"missing individual destination" end
        end
    elseif q.position~=nil then
        r.position=copyPosition(q.position)
        if not r.position then return nil,"invalid anchor position" end
    elseif finite(q.distance) and q.distance>=0 and finite(q.direction) then
        r.distance,r.direction=q.distance,q.direction%360
    else return nil,"expected position, distance and direction, or destinations" end
    if r.radius~=nil and (not finite(r.radius) or r.radius<0) then return nil,"invalid alternative radius" end
    return r
end

local function resolve(id)
    if not Session.IsHost then return MGNative.visibleActor(id) end
    local a=MGRegistry.actors[id]
    if a then
        if a.nativeBody then
            local p=MGMounted.point(a)
            p.id,p.map=a.id,a.map
            return p,MGRegistry.maps[a.map]
        end
        return a,MGRegistry.maps[a.map]
    end
end
function displacement(m,p,q)
    -- A translation measures the same corner on each body, not the gap
    -- between two footprints which may partially overlap.
    return MGGrid.distance(m,MGGrid.point(p.x,p.y),MGGrid.point(q.x,q.y))
end

function calculate(q)
    local a,m=resolve(q.anchor)
    if not m then return nil,"anchor unavailable" end
    local r={map=m.id,type="teleport",cost=0,anchor=a.id,tokens={}}
    if not q.destinations then
        local x,y
        if q.position then x,y=q.position.x,q.position.y
        else
            -- Compass bearings clockwise from north. Map Y increases south.
            local angle=q.direction*math.pi/180
            local cells=q.distance/m.units
            x,y=a.x+cells*math.sin(angle),a.y-cells*math.cos(angle)
        end
        x,y=MGGrid.snap(x),MGGrid.snap(y)
        if math.abs(x)>=1000000 or math.abs(y)>=1000000 then return nil,"destination out of supported range" end
        r.destination=MGGrid.point(x,y,a.size)
        r.dx,r.dy=x-a.x,y-a.y
    end
    for i,id in ipairs(q.tokens) do
        local body=resolve(id)
        if not body or body.map~=m.id then return nil,"participant unavailable or on another map" end
        local x,y
        if q.destinations then
            local target=q.destinations[id]
            x,y=MGGrid.snap(target.x),MGGrid.snap(target.y)
        else x,y=body.x+r.dx,body.y+r.dy end
        if math.abs(x)>=1000000 or math.abs(y)>=1000000 then return nil,"destination out of supported range" end
        local p=MGGrid.point(x,y,body.size)
        r.tokens[i]={id=id,original=MGGrid.point(body.x,body.y,body.size),requested=p,footprint=MGGrid.cells(p)}
    end
    return r
end

-- The only geometry test here is a stationary placement. Walls enclosing
-- a region tell us nothing about whether its interior is floor or rock.
local function conflicts(m,row,moving)
    local p=row.requested
    local _,stop,_,_,reason=MGGrid.placement(m,row,p.x,p.y,false,false,moving)
    if stop then return end
    if reason=="outside map bounds" then row.conflicts[#row.conflicts+1]="outside map" end
    if reason=="wall intersects footprint" then row.conflicts[#row.conflicts+1]="wall" end
    for _,cell in ipairs(row.footprint) do
        for id in pairs(m.occupied[MGGrid.key(cell.x,cell.y)] or {}) do
            if not moving[id] then
                row.conflicts[#row.conflicts+1]="occupied"
                return
            end
        end
    end
end

local function reserve(reserved,p,value)
    for y=p.y,p.y+p.size-1 do
        for x=p.x,p.x+p.size-1 do reserved[MGGrid.key(x,y)]=value end
    end
end
local function free(reserved,p)
    for y=p.y,p.y+p.size-1 do
        for x=p.x,p.x+p.size-1 do if reserved[MGGrid.key(x,y)] then return false end end
    end
    return true
end

-- Enumerate legal footprints once. Fix valid destinations, then assign
-- the most constrained rows first. Minimise total displacement with an
-- admissible lower bound. No greedy reservation can strand a larger body.
local function alternatives(m,r,moving)
    local reserved,work={},{}
    local radius=r.radius
    local n=math.floor(radius/m.units)
    local remaining,capacity=2000000,65536
    for _,row in ipairs(r.tokens) do
        if row.valid then reserve(reserved,row.requested,true)
        else work[#work+1]={row=row,options={}} end
    end
    for _,w in ipairs(work) do
        local row=w.row
        local p=row.requested
        for y=p.y-n,p.y+n do
            for x=p.x-n,p.x+n do
                local q=MGGrid.point(x,y,p.size)
                local d=displacement(m,p,q)
                remaining=remaining-p.size*p.size
                if remaining<0 then return "limit" end
                if d<=radius and free(reserved,q) then
                    local _,stop=MGGrid.placement(m,row,x,y,false,false,moving)
                    if stop then
                        if capacity==0 then return "limit" end
                        capacity=capacity-1
                        w.options[#w.options+1]={point=q,d=d}
                    end
                end
            end
        end
        if #w.options==0 then return "none" end
        table.sort(w.options,function(a,b)
            if a.d~=b.d then return a.d<b.d end
            if a.point.y~=b.point.y then return a.point.y<b.point.y end
            return a.point.x<b.point.x
        end)
    end
    table.sort(work,function(a,b)
        if #a.options~=#b.options then return #a.options<#b.options end
        return a.row.id<b.row.id
    end)
    local lower={[#work+1]=0}
    for i=#work,1,-1 do lower[i]=lower[i+1]+work[i].options[1].d end
    local best,bestCost,chosen=nil,math.huge,{}
    -- Iterative backtracking keeps the Lua stack independent of party size.
    local at,i,total={},1,0
    while i>0 do
        local w=work[i]
        if not w then
            best,bestCost={},total
            for j,v in ipairs(chosen) do best[j]=v end
        end
        at[i]=(at[i] or 0)+1
        local v=w and w.options[at[i]]
        if not v or total+v.d+lower[i+1]>=bestCost-1e-7 then
            at[i]=nil
            i=i-1
            if i>0 then
                reserve(reserved,chosen[i].point,nil)
                total=total-chosen[i].d
            end
        else
            remaining=remaining-v.point.size*v.point.size
            if remaining<0 then return "limit" end
            if free(reserved,v.point) then
                reserve(reserved,v.point,true)
                chosen[i]=v
                i,total=i+1,total+v.d
            end
        end
    end
    if not best then return "none" end
    for i,w in ipairs(work) do
        w.row.alternative,w.row.alternativeDistance,w.row.found=best[i].point,best[i].d,true
    end
    return "found"
end

function validate(q)
    local r,why=calculate(q)
    if not r then return nil,why end
    local m=MGRegistry.maps[r.map]
    if not m or m.problem then return nil,"live geometry unavailable" end
    r.radius=q.radius or math.min(30,32*m.units)
    if r.radius>32*m.units then return nil,"radius exceeds 32 cells" end
    r.revision,r.epoch=m.revision,m.epoch
    local moving,occupied,overlap={},{},{}
    -- If a mount leaves alone, the dismounted rider remains an obstacle
    -- at its native location. Use a sparse, request-local occupancy view.
    for _,row in ipairs(r.tokens) do moving[row.id]=true end
    local view
    for _,row in ipairs(r.tokens) do
        local rider=m.actors[row.id].riderID
        if rider and not moving[rider] then
            if not view then
                view={}
                for k,v in pairs(m) do view[k]=v end
                view.occupied={}
                if setmetatable then setmetatable(view.occupied,{__index=m.occupied})
                else for k,v in pairs(m.occupied) do view.occupied[k]=v end end
            end
            local a=m.actors[rider]
            for _,cell in ipairs(MGGrid.cells(a.nativeBody)) do
                local k=MGGrid.key(cell.x,cell.y)
                local entries={[rider]=a}
                for id,v in pairs(view.occupied[k] or {}) do entries[id]=v end
                view.occupied[k]=entries
            end
        end
    end
    m=view or m
    for _,row in ipairs(r.tokens) do
        for _,p in ipairs(row.footprint) do
            local k=MGGrid.key(p.x,p.y)
            local body=m.actors[row.id]
            local unit=body.mountID or row.id
            if occupied[k] and occupied[k]~=unit then overlap[k]=true end
            occupied[k]=unit
        end
    end
    r.valid,r.canForce=true,true
    for _,row in ipairs(r.tokens) do
        local a=m.actors[row.id]
        row.name,row.conflicts,row.found=a.name,{},false
        row.size,row.faction=row.requested.size,a.faction
        conflicts(m,row,moving)
        if not MGGrid.inside(m,row.requested.x,row.requested.y,row.size) then r.canForce=false end
        for _,cell in ipairs(row.footprint) do
            if overlap[MGGrid.key(cell.x,cell.y)] then row.conflicts[#row.conflicts+1]="group overlap"; break end
        end
        row.valid=#row.conflicts==0
        row.status=row.valid and "valid" or "invalid"
        if not row.valid then r.valid=false end
    end
    r.status=r.valid and "valid" or "invalid"
    r.search=r.valid and "unneeded" or alternatives(m,r,moving)
    r.canPlace=r.valid or r.search=="found"
    return r
end

function result(r,status,reason,choice)
    local m=MGRegistry.maps[r.map]
    r.status,r.reason,r.override=status,reason,choice=="force"
    for _,row in ipairs(r.tokens) do
        local a=m and m.actors[row.id]
        if a then
            row.actual=MGGrid.point((a.nativeBody or a).x,(a.nativeBody or a).y,(a.nativeBody or a).size)
            row.distance=displacement(m,row.requested,row.actual)
            row.displacement=displacement(m,row.original,row.actual)
        end
        row.usedAlternative=choice=="nearest" and row.found and row.alternativeDistance>0 and
            row.actual~=nil and row.actual.x==row.alternative.x and row.actual.y==row.alternative.y
    end
    return r
end

function execute(r,choice)
    local ok,why,partial=MGNative.teleportBatch(MGRegistry.maps[r.map],r.tokens,choice=="nearest")
    return result(r,ok and "completed" or (partial and "partial" or "failed"),why,choice)
end
