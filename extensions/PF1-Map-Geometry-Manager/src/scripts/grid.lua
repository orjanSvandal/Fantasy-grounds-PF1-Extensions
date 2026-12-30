-- Grid positions are integer top-left cells. Walls use continuous grid
-- coordinates, so (0,0) is the corner and (.5,.5) the center of cell 0,0.
-- FGU may load this script before it exposes the math library.
local bucket = 8
local epsilon = 1e-7
local stats = {}
function reset() stats = {} end
function count(name, amount) stats[name] = (stats[name] or 0) + (amount or 1) end
function measurements() return stats end
function clock() return os and os.clock and os.clock() * 1000 or 0 end
function timed(name, start) count(name .. "Ms", clock() - start) end

function key(x,y) return (x+0) .. "," .. (y+0) end
function snap(x) return math.floor(x+.5) end
function point(x,y,size) return {x=x, y=y, size=size or 1} end
function cells(p)
    local list = {}
    for y=p.y,p.y+(p.size or 1)-1 do
        for x=p.x,p.x+(p.size or 1)-1 do list[#list+1] = point(x,y) end
    end
    return list
end
local function fullCells(left,top,right,bottom,tolerance)
    return {left=math.ceil(left-tolerance),top=math.ceil(top-tolerance),
        right=math.floor(right+tolerance),bottom=math.floor(bottom+tolerance)}
end

-- Keep the original zero-origin rounding only for the bounded fallback.
function estimatedBounds(grid,ox,oy,w,h)
    return fullCells(-ox/grid,-oy/grid,(w-ox)/grid,(h-oy)/grid,0)
end

-- Convert one transformed, convex image to complete grid footprints once
-- per snapshot. Ordered vertices distinguish rotations with identical extents.
function imageBounds(m,quad)
    local left,top,right,bottom=math.huge,math.huge,-math.huge,-math.huge
    local signature={}
    for i,p in ipairs(quad) do
        local x,y=(p[1]-m.ox)/m.grid,(p[2]-m.oy)/m.grid
        if not (math.abs(x)<1000000 and math.abs(y)<1000000) then return end
        p[1],p[2]=x,y
        left,top=math.min(left,x),math.min(top,y)
        right,bottom=math.max(right,x),math.max(bottom,y)
        signature[i]=string.format("%.17g,%.17g",x,y)
    end
    local a,b,c=quad[1],quad[2],quad[4]
    local dx,dy,ux,uy=b[1]-a[1],b[2]-a[2],c[1]-a[1],c[2]-a[2]
    if math.abs(dx*uy-dy*ux)<epsilon then return end
    local bounds=fullCells(left,top,right,bottom,epsilon)
    if not ((dx==0 and uy==0) or (dy==0 and ux==0)) then
        -- Cache the horizontal span at each grid line. Convexity means
        -- containment of the top and bottom edges suffices even for Large+.
        if bounds.bottom-bounds.top>65536 then return end
        local spans={}
        for y=bounds.top,bounds.bottom do
            local lo,hi=math.huge,-math.huge
            for i,p in ipairs(quad) do
                local q=quad[i%4+1]
                if p[2]~=q[2] and y>=math.min(p[2],q[2])-epsilon and y<=math.max(p[2],q[2])+epsilon then
                    local t=math.max(0,math.min(1,(y-p[2])/(q[2]-p[2])))
                    local x=p[1]+t*(q[1]-p[1])
                    lo,hi=math.min(lo,x),math.max(hi,x)
                end
            end
            spans[y]={math.ceil(lo-epsilon),math.floor(hi+epsilon)}
        end
        bounds.spans=spans
    end
    return bounds,table.concat(signature,"/")
end

function inside(m,x,y,n)
    local b = m.bounds
    if not b then return true end
    if not (x>=b.left and y>=b.top and x+n<=b.right and y+n<=b.bottom) then return false end
    if not b.spans then return true end
    local first,last=b.spans[y],b.spans[y+n]
    return first~=nil and last~=nil and x>=first[1] and x+n<=first[2] and x>=last[1] and x+n<=last[2]
end
function covers(p,x,y)
    return x >= p.x and x < p.x+p.size and y >= p.y and y < p.y+p.size
end
function difference(a,b)
    local out = {}
    for _,p in ipairs(cells(a)) do
        if not covers(b,p.x,p.y) then out[#out+1] = p end
    end
    return out
end

local function separation(a,b)
    local dx = math.max(0, a.x-b.x-(b.size or 1)+1, b.x-a.x-(a.size or 1)+1)
    local dy = math.max(0, a.y-b.y-(b.size or 1)+1, b.y-a.y-(a.size or 1)+1)
    return dx,dy
end

function distance(m,a,b,metric)
    local dx,dy=separation(a,b)
    if metric == "direct" or m.diagonal == "*" then return math.sqrt(dx*dx+dy*dy)*m.units end
    local d = math.max(dx,dy)
    if m.diagonal ~= 1 then d = d + math.floor(math.min(dx,dy)/2) end
    return d*m.units
end

-- CoreRPG ActorManager.getDistanceBetween delegates to this engine call.
function nativeDistance(a,b)
    if a.instance and b.instance and Token and Token.getDistanceBetween then
        local ok,d=pcall(Token.getDistanceBetween,a.instance,b.instance)
        if ok and type(d)=="number" and d>=0 and d<math.huge then return d end
    end
    return nil,"native distance unavailable"
end

function validHeight(p)
    if p.elevation~=nil and p.z~=nil then return false end
    local h=p.elevation
    if h==nil then h=p.z end
    return h==nil or (type(h)=="number" and math.abs(h)<math.huge)
end

local function height(m,a,p)
    if p.elevation~=nil then return p.elevation end
    if p~=a and p.z~=nil then return MGRegistry.elevation(m,p) end
    if a.instance and a.instance.getHeight then
        local ok,z=pcall(a.instance.getHeight)
        if ok and type(z)=="number" then return MGRegistry.elevation(m,{z=z}) end
    end
    return MGRegistry.elevation(m,a)
end

local function current(a,p)
    return p==a or (p.x==a.x and p.y==a.y and p.elevation==nil and p.z==nil)
end

-- Three-axis steps count as a single diagonal. The second-longest
-- axis gives the diagonal count, including three-axis advances.
local function spatial(m,dx,dy,dz)
    local longest=math.max(dx,dy,dz)
    if m.diagonal=="*" then return math.sqrt(dx*dx+dy*dy+dz*dz)*m.units,longest end
    if dx<dy then dx,dy=dy,dx end
    local extra=m.diagonal==1 and 0 or math.floor(math.max(dy,math.min(dx,dz))/2)
    return (longest+extra)*m.units,longest
end

-- Keep the movement metric planar. Positions are top-left anchors, with
-- optional elevation in map units or raw token z in image units.
function rangedDistance(m,a,b,from,to)
    from,to=from or a,to or b
    if current(a,from) and current(b,to) then
        local d=nativeDistance(a,b)
        if d then return d,"native" end
    end
    local dz=math.abs(height(m,a,from)-height(m,b,to))/m.units
    local dx,dy=separation(from,to)
    return spatial(m,dx,dy,dz),"estimated"
end

-- A 10-foot reach includes the second diagonal on a standard d20 grid.
function melee(m,d,limit)
    return d <= limit or (not m.portable and limit == 10 and m.units == 5 and d == 15 and m.diagonal == 1.5)
end
function inRange(m,a,b,lo,hi)
    local d = distance(m,a,b)
    if d < lo then return false end
    if d <= hi then return true end
    return melee(m,d,hi) and math.max(a.x-b.x-b.size+1,b.x-a.x-a.size+1,
        a.y-b.y-b.size+1,b.y-a.y-a.size+1) == 2
end

-- CT elevations are bottoms. Measure between the nearest occupied layers,
-- counting the first touching layer like an adjacent horizontal square.
function bottom(m,a)
    return a.elevation or (a.z or 0)*m.units/(m.grid or m.units)
end
function body(m,a)
    if a.bodyHeight then return a.bodyHeight end
    if a.space and a.space>0 then return a.space end
    return (a.size or 1)*m.units
end
function meleeDistance(m,a,b,from,to)
    from,to=from or a,to or b
    local dx,dy=separation(from,to)
    local dz=0
    if a.z~=b.z or a.elevation~=b.elevation then
        local delta=bottom(m,b)-bottom(m,a)
        dz=math.max(0,math.abs(delta)-math.max(0,body(m,delta>0 and a or b)-m.units))/m.units
    end
    return spatial(m,dx,dy,dz)
end
function meleeBand(m,d,longest,lo,hi)
    return d>=lo and (d<=hi or (longest==2 and melee(m,d,hi)))
end
function meleeRange(m,a,b,lo,hi,from,to)
    if a.z==b.z and a.elevation==b.elevation then return inRange(m,from or a,to or b,lo,hi) end
    local d,longest=meleeDistance(m,a,b,from,to)
    return meleeBand(m,d,longest,lo,hi)
end

function new(info)
    if MGStartup and MGStartup.portable() then
        info.portable,info.five=true,Session.RulesetName=="5E"
    end
    info.units, info.diagonal = info.units or 5, info.diagonal or (info.portable and 1 or 1.5)
    info.walls, info.index, info.terrain = {}, {}, info.terrain or {}
    info.actors, info.occupied, info.reverse = {}, {}, {}
    info.revision, info.lines, info.lineCount = 0, {}, 0
    return info
end

local function bins(a,b) return math.floor(math.min(a,b)/bucket), math.floor(math.max(a,b)/bucket) end
local function signature(s)
    return string.format("%.12g/%.12g/%.12g/%.12g/%s/%s/%s/%s/%s",s.ax,s.ay,s.bx,s.by,
        tostring(s.move),tostring(s.sight),tostring(s.effect),tostring(s.open),tostring(s.door))
end

-- Multisegment doors and reordered exports compare by geometry, not row index.
function replace(m,segments,problem,boundsChanged)
    local changed, nextWalls = {}, {}
    for _,s in ipairs(segments) do
        local id = signature(s)
        if not m.walls[id] and not nextWalls[id] then changed[#changed+1] = s end
        -- Keep diagnostic metadata current even when a flag change does
        -- not alter the collision signature or invalidate a planned path.
        if m.walls[id] then m.walls[id].kind,m.walls[id].flags=s.kind,s.flags end
        nextWalls[id] = s
    end
    for id,s in pairs(m.walls) do
        if not nextWalls[id] then changed[#changed+1] = s end
    end
    local all = boundsChanged or m.problem ~= problem
    if all or #changed > 0 then
        m.problem, m.walls, m.index = problem, nextWalls, {}
        m.lines, m.lineCount, m.revision = {}, 0, m.revision+1
        for _,s in pairs(nextWalls) do
            if not s.open then
                local l,r = bins(s.ax,s.bx)
                local t,b = bins(s.ay,s.by)
                for x=l,r do
                    for y=t,b do
                        local k = key(x,y)
                        local list = m.index[k] or {}
                        list[#list+1], m.index[k] = s, list
                    end
                end
            end
        end
    end
    return changed, all
end

local function cross(ax,ay,bx,by,cx,cy)
    return (bx-ax)*(cy-ay)-(by-ay)*(cx-ax)
end
local function touches(s,x,y,u,v)
    if math.max(s.ax,s.bx)<math.min(x,u) or math.min(s.ax,s.bx)>math.max(x,u)
        or math.max(s.ay,s.by)<math.min(y,v) or math.min(s.ay,s.by)>math.max(y,v) then return false end
    return cross(x,y,u,v,s.ax,s.ay)*cross(x,y,u,v,s.bx,s.by) <= epsilon
        and cross(s.ax,s.ay,s.bx,s.by,x,y)*cross(s.ax,s.ay,s.bx,s.by,u,v) <= epsilon
end

-- Clip the wall against the open rectangle occupied by the entire body.
-- For diagonal sweeps, two additional parallel planes trim the unused corners.
local function clip(lo,hi,p,d,a,b)
    if math.abs(d) < epsilon then
        if p <= a or p >= b then return 1,0 end
        return lo,hi
    end
    local t,u = (a-p)/d,(b-p)/d
    return math.max(lo,math.min(t,u)), math.min(hi,math.max(t,u))
end
local function swept(s,x,y,u,v,n,departing)
    local dx,dy = s.bx-s.ax,s.by-s.ay
    local lo,hi = clip(0,1,s.ax,dx,math.min(x,u)+epsilon,math.max(x,u)+n-epsilon)
    if lo>hi then return false end
    lo,hi = clip(lo,hi,s.ay,dy,math.min(y,v)+epsilon,math.max(y,v)+n-epsilon)
    if lo>hi then return false end
    if x~=u and y~=v then
        local slope = (v-y)/(u-x)
        local start = y-slope*x
        lo,hi = clip(lo,hi,s.ay-slope*s.ax,dy-slope*dx,
            start-math.max(n*slope,0)+epsilon,
            start+n-math.min(n*slope,0)-epsilon)
    end
    if lo>hi then return false end
    if departing then
        -- A preplaced token may graze a hand-drawn wall. Ignore only the
        -- part already inside the original outer half-cell on a receding
        -- edge. Any new contact, interior crossing or approach still blocks.
        local ax,bx=s.ax+lo*dx,s.ax+hi*dx
        local ay,by=s.ay+lo*dy,s.ay+hi*dy
        local l,r=math.min(ax,bx),math.max(ax,bx)
        local t,b=math.min(ay,by),math.max(ay,by)
        if l>=x-epsilon and r<=x+n+epsilon and t>=y-epsilon and b<=y+n+epsilon then
            local here=x==u and y==v
            if ((here or u>x) and r<x+.5-epsilon) or ((here or u<x) and l>x+n-.5+epsilon)
                or ((here or v>y) and b<y+.5-epsilon) or ((here or v<y) and t>y+n-.5+epsilon) then
                return false
            end
        end
    end
    return true
end

function blocked(m,x,y,u,v,kind,n,hits,departing)
    count("indexQueries")
    if not next(m.index) then return false end
    local l,r = bins(math.min(x,u), math.max(x,u)+(n or 0))
    local t,b = bins(math.min(y,v), math.max(y,v)+(n or 0))
    if l==r and t==b and not hits then
        local list = m.index[key(l,t)]
        if not list then return false end
        for _,s in ipairs(list) do
            if s[kind]~=false and ((n and swept(s,x,y,u,v,n,departing)) or
                (not n and touches(s,x,y,u,v))) then return true end
        end
        return false
    end
    local seen = hits and {}
    for i=l,r do
        for j=t,b do
            local list = m.index[key(i,j)]
            if list then
                for _,s in ipairs(list) do
                    if s[kind] ~= false and (not seen or not seen[s])
                        and ((n and swept(s,x,y,u,v,n,departing)) or (not n and touches(s,x,y,u,v))) then
                        if not hits then return true end
                        seen[s], hits[#hits+1] = true, s
                    end
                end
            end
        end
    end
    return hits and #hits>0 or false
end

-- When all corners are hidden a narrow gap may still expose the target
-- edge. Project blocking segments onto that edge, clipping their depth
-- between the origin and the edge. Any remaining interval has effect.
-- For horizontal edges swap axes so that depth is always X.
function exposedEdge(m,x,y,edge,lo,hi,swap)
    local u,v=edge,hi
    if swap then u,v=hi,edge end
    local l,r=bins(math.min(x,swap and lo or u),math.max(x,u))
    local top,bottom=bins(math.min(y,swap and v or lo),math.max(y,v))
    if swap then x,y=y,x end
    local depth=edge-x
    if math.abs(depth)<epsilon then return false end
    local gaps={{lo,hi}}
    for i=l,r do
        for j=top,bottom do
            for _,s in ipairs(m.index[key(i,j)] or {}) do
                if s.effect~=false then
                    local ax,ay,bx,by=s.ax,s.ay,s.bx,s.by
                    if swap then ax,ay,bx,by=ay,ax,by,bx end
                    ax,bx=(ax-x)/depth,(bx-x)/depth
                    if ax>bx then ax,bx,ay,by=bx,ax,by,ay end
                    if bx>0 and ax<=1 then
                        if ax<=0 then
                            ay=ay+(by-ay)*(-ax)/(bx-ax)
                            ax=1e-12
                        end
                        if bx>1 then
                            by=ay+(by-ay)*(1-ax)/(bx-ax)
                            bx=1
                        end
                        local p,q=y+(ay-y)/ax,y+(by-y)/bx
                        if p>q then p,q=q,p end
                        for k=#gaps,1,-1 do
                            local a,b=gaps[k][1],gaps[k][2]
                            if q>a and p<b then
                                table.remove(gaps,k)
                                if p-a>epsilon then gaps[#gaps+1]={a,p} end
                                if b-q>epsilon then gaps[#gaps+1]={q,b} end
                            end
                        end
                        if #gaps==0 then return false end
                    end
                end
            end
        end
    end
    return true
end

-- A clear ray must come from an eligible source cell, including when a
-- farther square of a large token can see past a corner but cannot strike.
function clear(m,a,b,kind,limit,isMelee)
    if m.problem then return nil,m.problem end
    count(kind.."Checks")
    if not next(m.index) then return true end
    for y=a.y,a.y+a.size-1 do
        for x=a.x,a.x+a.size-1 do
            for v=b.y,b.y+b.size-1 do
                for u=b.x,b.x+b.size-1 do
                    local p,q = point(x,y),point(u,v)
                    if not limit or distance(m,p,q)<=limit or (isMelee and inRange(m,p,q,0,limit)) then
                        local id = kind..key(x,y).."/"..key(u,v)
                        local clearRay = m.lines[id]
                        if clearRay == nil then
                            count("misses")
                            clearRay = not blocked(m,x+.5,y+.5,u+.5,v+.5,kind)
                            if m.lineCount >= 4096 then m.lines,m.lineCount = {},0 end
                            m.lines[id], m.lineCount = clearRay,m.lineCount+1
                        else count("hits") end
                        if clearRay then return true end
                    end
                end
            end
        end
    end
    return false
end

function index(indexTable,points,id,value)
    for _,p in ipairs(points) do
        local k = key(p.x,p.y)
        local row = indexTable[k] or {}
        row[id] = value
        if next(row) then indexTable[k] = row else indexTable[k] = nil end
    end
end

function occupants(m,p)
    local found={}
    for _,cell in ipairs(cells(p)) do
        local k=key(cell.x,cell.y)
        for id,b in pairs(m.occupied[k] or {}) do
            found[id]=b
            if b.riderID then found[b.riderID]=m.actors[b.riderID] end
        end
    end
    return found
end
function terrainAt(m,x,y)
    local value=m.terrain[key(x,y)]
    if value==nil and m.terrainProvider then
        local ok,result=pcall(m.terrainProvider,m.id,x,y)
        if not ok then return 1,"unavailable" end
        value=result
    end
    if value==nil then return 1,"assumed" end
    if type(value)~="number" or not (value>=1 and value<math.huge) then return 1,"unavailable" end
    return value,"known"
end

function placement(m,a,x,y,spread,origin,departingIDs)
    local n = a.size
    if not inside(m,x,y,n) then return false,false,nil,nil,"outside map bounds" end
    if blocked(m,x,y,x,y,spread and "effect" or "move",n,nil,origin) then
        return false,false,nil,nil,"wall intersects footprint"
    end
    if spread then return true,true,1 end
    local canEnd, terrain, knowledge = true,1,"known"
    for j=y,y+n-1 do
        for i=x,x+n-1 do
            local k = key(i,j)
            local cost,status=terrainAt(m,i,j)
            terrain=math.max(terrain,cost)
            if status=="unavailable" or knowledge=="known" then knowledge=status end
            if m.occupied[k] then
                for id,other in pairs(m.occupied[k]) do
                    if (departingIDs and not departingIDs[id]) or (not departingIDs and id~=a.id and id~=a.mountID) then
                        local mover=a.mountID and m.actors[a.mountID] or a
                        if (m.portable and not m.five) or other.faction~=mover.faction or other.faction=="neutral" then
                            return false,false,nil,nil,"occupied footprint"
                        end
                        canEnd = false
                    end
                end
            end
        end
    end
    return true,canEnd,terrain,knowledge
end
