-- PF1 cover is directional. Keep the wall-only firing corners separate
-- from intervening creatures, which can move without changing any walls.
local corners={{0,0},{1,0},{1,1},{0,1}}
local inset=.00001

-- From a lattice point on a rectangular footprint a straight ray cannot
-- re-enter after leaving. A tangent along the perimeter is legal.
local function outward(a,x,y,u,v)
    return (x==a.x and u<=x) or (x==a.x+a.size and u>=x)
        or (y==a.y and v<=y) or (y==a.y+a.size and v>=y)
end

-- A ragged wall or the near face of a closed door can pass between a
-- cell center and its corner. A strike cannot start beyond that barrier.
local function origins(m,s)
    if not next(m.index) then return end
    local key="corners/"..MGGrid.key(s.x,s.y)
    local denied=m.lines[key]
    if denied~=nil then return denied end
    denied=false
    if MGGrid.blocked(m,s.x,s.y,s.x,s.y,"effect",1) then
        local cx,cy=s.x+.5,s.y+.5
        for i,c in ipairs(corners) do
            local x,y=s.x+c[1],s.y+c[2]
            if MGGrid.blocked(m,cx,cy,x+(cx-x)*inset,y+(cy-y)*inset,"effect") then
                denied=denied or {}
                denied[i]=true
            end
        end
    end
    if m.lineCount>=4096 then m.lines,m.lineCount={},0 end
    m.lines[key],m.lineCount=denied,m.lineCount+1
    return denied
end

local function clear(m,s,t,x,y,u,v,ray)
    -- Both evaluation and tracing use these exact inset endpoints.
    local ax,ay=x+(s.x+.5-x)*inset,y+(s.y+.5-y)*inset
    local bx,by=u+(t.x+.5-u)*inset,v+(t.y+.5-v)*inset
    if ray then
        ray.ax,ray.ay,ray.bx,ray.by=ax,ay,bx,by
        ray.hits={}
    end
    return not next(m.index) or not MGGrid.blocked(m,ax,ay,bx,by,"effect",nil,ray and ray.hits)
end

-- Walk from a grid corner to a corner or fractional sample. Ties advance both
-- axes. A grid-edge ray never enters a creature on either side.
-- Only after the XY walk hits an occupied cell. Clip the centre-height
-- segment to its entry/exit times there. Bare cells have no known volume.
local function crosses(m,a,b,who,i,j,dx,dy)
    if a.noHeight or b.noHeight or who.noHeight or not (a.elevation or a.z) or not (b.elevation or b.z)
        or not (who.elevation or who.z) then return true end
    -- Preserve planar screening when all three stand on the same floor.
    if a.z==b.z and a.z==who.z and a.elevation==b.elevation and a.elevation==who.elevation then return true end
    local start,finish=MGGrid.bottom(m,a),MGGrid.bottom(m,b)
    local base=MGGrid.bottom(m,who)
    if start==finish and start==base then return true end
    local h=start+MGGrid.body(m,a)*.5
    local slope=finish+MGGrid.body(m,b)*.5-h
    local lo=h+slope*math.max((i-1)/dx,(j-1)/dy)
    local hi=h+slope*math.min(i/dx,j/dy,1)
    if lo>hi then lo,hi=hi,lo end
    return hi>base and lo<base+MGGrid.body(m,who)
end
local function creatures(m,a,b,x,y,u,v,exclude,cells)
    local target=b.id
    local dx,dy=math.abs(u-x),math.abs(v-y)
    if dx==0 or dy==0 then return false,false end
    local sx,sy=u>x and 1 or -1,v>y and 1 or -1
    local i,j=1,1
    if sx<0 then x=x-1 end
    if sy<0 then y=y-1 end
    local ally,other=false,false
    local nx,ny=dx,dy
    if cells then nx,ny=math.ceil(dx),math.ceil(dy) end
    while i<=nx and j<=ny do
        local row
        if cells then
            -- Lazily memoize only crossed cells in this occupancy snapshot.
            local col=cells[x]
            if not col then col={}; cells[x]=col end
            row=col[y]
            if row==nil then
                row=m.occupied[MGGrid.key(x,y)] or false
                col[y]=row
                cells.count=cells.count+1
            end
        else row=m.occupied[MGGrid.key(x,y)] end
        if row then
            for id,who in pairs(row) do
                if id~=a.id and id~=target and (not who.riderID or (who.riderID~=a.id and who.riderID~=target)) and not (exclude and exclude[id])
                    and crosses(m,a,b,who,i,j,dx,dy) then
                    if (a.faction=="friend" or a.faction=="foe") and who.faction==a.faction then
                        ally=true
                    else other=true end
                end
            end
        end
        local w,h=i*dy,j*dx
        if w<=h then x,i=x+sx,i+1 end
        if w>=h then y,j=y+sy,j+1 end
    end
    return ally,other
end

local function soft(m,a,t,x,y,exclude,target)
    local ally,other=false,false
    for _,c in ipairs(corners) do
        local u,v=t.x+c[1],t.y+c[2]
        if outward(a,x,y,u,v) then
            local f,o=creatures(m,a,target,x,y,u,v,exclude)
            ally,other=ally or f,other or o
        end
    end
    return ally,other
end

-- A lane is either adjacent melee (true), or one or more origins each
-- with four unobstructed wall rays. Ignore the intended target's full body.
function uncovered(m,a,t,lanes,mover)
    if lanes==true then return true end
    local occupants=m.occupied[MGGrid.key(t.x,t.y)]
    for _,origin in ipairs(lanes) do
        local ally,other=soft(m,a,t,origin[1],origin[2],occupants,mover or t)
        if not other and (not ally or a.config.ignoreAllies) then return true end
    end
    return false
end

local function grade(visible,total,totalAllowed)
    if visible==total then return "none" end
    if visible==0 and totalAllowed then return "total" end
    if visible*2>total then return "partial" end
    return "cover"
end

-- All counts refer to one origin (all eligible origins for adjacent melee).
-- A slit can allow an attack even when every corner is hidden by a wall.
local function classify(r,isGap)
    local hard=grade(r.visible,r.rays,not isGap)
    r.hard=hard
    r.softRays=r.softRays or r.rays
    r.softVisible=r.softVisible or r.softRays
    r.soft=grade(r.softVisible,r.softRays)
    r.combinedVisible=r.combinedVisible or r.visible
    r.kind=hard=="total" and hard or grade(r.combinedVisible,r.rays)
    if hard~="total" then
        r.ac=r.kind=="none" and 0 or r.kind=="partial" and 2 or 4
        r.reflex=hard=="none" and 0 or hard=="partial" and 1 or 2
    end
    return r
end
local rank={none=0,partial=1,cover=2,total=3}
local function better(r,b)
    if not b or r.kind~=b.kind then return not b or rank[r.kind]<rank[b.kind] end
    if r.hard~=b.hard then return rank[r.hard]<rank[b.hard] end
    return r.visible*b.rays>b.visible*r.rays
end

local function gap(a,m,s,t,x,y)
    if not outward(a,x,y,t.x+.5,t.y+.5) then return false end
    local ox,oy=x+(s.x+.5-x)*inset,y+(s.y+.5-y)*inset
    local pad=inset/2
    local left,right=t.x+pad,t.x+1-pad
    local top,bottom=t.y+pad,t.y+1-pad
    if (ox<left or ox>right) and MGGrid.exposedEdge(m,ox,oy,ox<left and left or right,top,bottom,false) then
        return true
    end
    return (oy<top or oy>bottom) and MGGrid.exposedEdge(m,ox,oy,oy<top and top or bottom,left,right,true)
end

-- Evaluate one occupied square pair. Never combine partial views from
-- different origins for a reach or ranged attack. Adjacent melee instead
-- checks every eligible line and uses wall cover alone.
local function pair(m,a,b,s,t,opt,ignore,lanes)
    -- An attack straight up can leave through the top face. Preserve all
    -- wall tests and the original planar sight/effect probes.
    local stacked=not opt.any and s.x==t.x and s.y==t.y and MGGrid.bottom(m,a)~=MGGrid.bottom(m,b)
    local adjacent=not opt.ranged and math.max(math.abs(t.x-s.x),math.abs(t.y-s.y))==1
    local best,seen,total=nil,0,0
    local denied=origins(m,s)
    -- Match uncovered() when shading a cell occupied by a larger target.
    local occupants=opt.shadeOnly and m.occupied[MGGrid.key(t.x,t.y)]
    local trace=opt.trace
    local screens=not adjacent and not lanes and not opt.any
    local hidden
    for i,c in ipairs(corners) do
        local x,y=s.x+c[1],s.y+c[2]
        local n,count=0,0
        local ally,other,combined,softClear=false,false,0,0
        -- A threat needs all four corners from one origin. Eliminate
        -- inward origins and stop at the first failed ray for this test.
        if not lanes or adjacent or outward(a,x,y,t.x+.5,t.y+.5) then
            for j,d in ipairs(corners) do
                local u,v=t.x+d[1],t.y+d[2]
                local allowed=stacked or outward(a,x,y,u,v)
                local rejected=denied and denied[i]
                local ray
                if trace then
                    ray={source=i,target=j,sourceCell=s,targetCell=t,x=x,y=y,u=u,v=v,rejected=rejected,eligible=allowed}
                    trace[#trace+1]=ray
                    -- Also record the direct intersection for vetoed origins.
                    ray.direct=clear(m,s,t,x,y,u,v,ray)
                    ray.reason=not allowed and "inward" or rejected and "origin blocked" or
                        (ray.direct and "clear" or "wall")
                end
                if allowed then
                    count=count+1
                    -- Keep flags in locals on the hot path. A wall hit never
                    -- short-circuits the occupancy walk for a full query.
                    local hardBlocked=rejected or (ray and not ray.direct) or
                        (not ray and not clear(m,s,t,x,y,u,v))
                    if not hardBlocked then
                        if opt.any then return true end
                        n=n+1
                    elseif lanes then
                        if adjacent then return false end
                        break
                    end
                    if screens then
                        local softAllyBlocked,softOtherBlocked=creatures(m,a,b,x,y,u,v,occupants)
                        ally,other=ally or softAllyBlocked,other or softOtherBlocked
                        local screened=softOtherBlocked or (softAllyBlocked and not ignore)
                        if not screened then softClear=softClear+1 end
                        local blocked=hardBlocked or (screened and not opt.ignoreSoft)
                        if not blocked then combined=combined+1 end
                        if ray then
                            ray.hardBlocked,ray.blocked=hardBlocked,blocked
                            ray.softAllyBlocked,ray.softOtherBlocked=softAllyBlocked,softOtherBlocked
                        end
                    elseif ray then
                        ray.hardBlocked,ray.blocked=hardBlocked,hardBlocked
                        ray.softAllyBlocked,ray.softOtherBlocked=false,false
                    end
                end
            end
        end
        if adjacent then
            seen,total=seen+n,total+count
        elseif count==4 or n>0 then
            if lanes then
                if n==4 then lanes[#lanes+1]={x,y} end
            elseif not opt.any and (not opt.shadeOnly or n>0) then
                local r=classify({visible=n,rays=4,softVisible=softClear,softRays=count,combinedVisible=combined,
                    softAlly=ally,softOther=other,ignoreAllies=ignore,origin={x=x,y=y},source=s,target=t,adjacent=false})
                if n==0 and not (denied and denied[i]) then
                    hidden=hidden or {}
                    hidden[i]=r
                end
                if r.kind=="none" then return r end
                if better(r,best) then best=r end
            end
        end
    end
    if lanes then return adjacent and total>0 and seen==total end
    if adjacent and total>0 and not opt.any then
        if trace then trace.seen,trace.total=seen,total end
        best=classify({visible=seen,rays=total,softAlly=false,softOther=false,
            ignoreAllies=ignore,source=s,target=t,adjacent=true})
    end
    if best and best.kind~="total" then return best end
    -- A gap can expose the middle without exposing a corner. It allows
    -- an ordinary attack with cover but never an attack of opportunity.
    for i,c in ipairs(corners) do
        local x,y=s.x+c[1],s.y+c[2]
        if not (denied and denied[i]) and gap(a,m,s,t,x,y) then
            if trace then trace.gap=i end
            if opt.any then return true end
            local r=hidden and hidden[i]
            return classify(r or {visible=0,rays=4,softAlly=false,softOther=false,ignoreAllies=ignore,
                origin={x=x,y=y},source=s,target=t,adjacent=adjacent},true)
        end
    end
    return best
end

-- Collect all fully clear origins once per wall revision for threat cells.
function lanesFor(m,a,t)
    local lanes={}
    for y=a.y,a.y+a.size-1 do
        for x=a.x,a.x+a.size-1 do
            local s=MGGrid.point(x,y)
            if (x==a.x or y==a.y or x==a.x+a.size-1 or y==a.y+a.size-1)
                and MGGrid.inRange(m,s,t,0,a.effective) and pair(m,a,t,s,t,{},false,lanes) then return true end
        end
    end
    if #lanes>0 then return lanes end
end

local function evaluate(m,a,b,opt)
    if m.problem then return nil,m.problem end
    opt=opt or {}
    local ignore=opt.ignoreAllies
    if ignore==nil then ignore=a.config and a.config.ignoreAllies or false end
    local best,eligible
    local volume=opt.limit and not opt.ranged and (a.id or a.z or a.elevation)
        and (b.id or b.z or b.elevation) and (a.z~=b.z or a.elevation~=b.elevation)
    local source=opt.sourceCell or a
    for y=source.y,source.y+source.size-1 do
        for x=source.x,source.x+source.size-1 do
            local s=MGGrid.point(x,y)
            for v=b.y,b.y+b.size-1 do
                for u=b.x,b.x+b.size-1 do
                    local t=MGGrid.point(u,v)
                    if not opt.limit or (opt.ranged and MGGrid.distance(m,s,t)<=opt.limit)
                        or (volume and MGGrid.meleeRange(m,a,b,0,opt.limit,s,t))
                        or (not opt.ranged and not volume and MGGrid.inRange(m,s,t,0,opt.limit)) then
                        eligible=true
                        local r=pair(m,a,b,s,t,opt,ignore)
                        if r==true then return true end
                        if r and better(r,best) then best=r end
                        if best and best.kind=="none" then return best end
                    end
                end
            end
        end
    end
    if opt.any then return false end
    if not eligible then return nil,"out of range" end
    return best or classify({visible=0,rays=4,softAlly=false,softOther=false,ignoreAllies=ignore})
end

-- Ranged attacks keep one origin for the entire footprint. Wall samples
-- survive movement. The occupancy memo belongs to one map view and epoch.
local function areaCache(m)
    local cache=m.areaCache
    if not cache or cache.index~=m.index then
        cache={index=m.index,hard={size=0}}
        m.areaCache=cache
    end
    if cache.epoch~=m.epoch or cache.occupied~=m.occupied then
        -- A sparse hypothetical or visibility-filtered view may copy m's fields.
        cache={index=m.index,hard=cache.hard,epoch=m.epoch,
            occupied=m.occupied,cells={count=0},results={},count=0}
        m.areaCache=cache
    end
    if cache.cells.count>8192 then cache.cells={count=0} end
    if cache.hard.size>=32768 then cache.hard={size=0} end
    if cache.count>=2048 then cache.results,cache.count={},0 end
    return cache
end

-- Level zero uses the original inset corner rays. Levels 1, 2 and 4
-- use the centres of equal-area tiles. Each pass replaces the previous
-- estimate, so coarse samples never receive extra weight.
local function sample(m,a,b,r,opt,cache,level)
    local s,x,y=r.source,r.origin.x,r.origin.y
    local hard,soft,both,n=0,0,0,0
    local walls=r.walls
    local trace=level==0 and opt.trace
    local offset=level==0 and 0 or level==1 and 4 or level==2 and 5 or 9
    local width=b.size*b.size
    local step=level==0 and 4 or level*level
    for ty=b.y,b.y+b.size-1 do
        for tx=b.x,b.x+b.size-1 do
            local t=level==0 and MGGrid.point(tx,ty)
            for j=1,step do
                local u,v
                if level==0 then u,v=tx+corners[j][1],ty+corners[j][2]
                else u,v=tx+((j-1)%level+.5)/level,ty+(math.floor((j-1)/level)+.5)/level end
                n=n+1
                local allowed=r.stacked or outward(a,x,y,u,v)
                local ray
                if trace then
                    ray={source=r.corner,target=j,sourceCell=s,targetCell=t,x=x,y=y,u=u,v=v,eligible=allowed}
                    trace[#trace+1]=ray
                    ray.direct=clear(m,s,t,x,y,u,v,ray)
                    ray.reason=not allowed and "inward" or (ray.direct and "clear" or "wall")
                end
                local blocked=not allowed
                if allowed and walls then
                    local index=offset*width+n
                    blocked=walls[index]
                    if ray then blocked=not ray.direct
                    elseif blocked==nil then
                        if level==0 then blocked=not clear(m,s,t,x,y,u,v)
                        else blocked=MGGrid.blocked(m,x+(s.x+.5-x)*inset,y+(s.y+.5-y)*inset,u,v,"effect") end
                        walls[index]=blocked
                        cache.hard.size=cache.hard.size+1
                    end
                end
                local f,o=false,false
                if allowed then f,o=creatures(m,a,b,x,y,u,v,nil,cache.cells) end
                r.softAlly,r.softOther=r.softAlly or f,r.softOther or o
                local screened=o or (f and not r.ignoreAllies)
                local covered=blocked or (screened and not opt.ignoreSoft)
                if not blocked then hard=hard+1 end
                if not screened then soft=soft+1 end
                if not covered then both=both+1 end
                if ray and allowed then
                    ray.hardBlocked,ray.softAllyBlocked,ray.softOtherBlocked,ray.blocked=blocked,f,o,covered
                end
            end
        end
    end
    -- A finer grid can miss a narrow obstruction hit on the coarser grid.
    -- Retain evidence of coverage, without counting the same area twice.
    r.hardSeen=r.hardSeen or hard<n
    r.softSeen=r.softSeen or soft<n
    r.coverSeen=r.coverSeen or both<n
    if level==0 then
        r.visible,r.softVisible,r.combinedVisible,r.rays,r.softRays=hard,soft,both,n,n
    else
        MGGrid.count("areaSamples",n)
        r.hardExposed,r.softExposed,r.exposed,r.samples=hard,soft,both,n
    end
end

local function areaGrade(visible,n,obstruction)
    if visible==n and obstruction then return "partial" end
    return grade(visible,n)
end
local function finishArea(r)
    r.hard=areaGrade(r.hardExposed,r.samples,r.hardSeen)
    r.soft=areaGrade(r.softExposed,r.samples,r.softSeen)
    r.kind=areaGrade(r.exposed,r.samples,r.coverSeen)
    r.ac=r.kind=="none" and 0 or r.kind=="partial" and 2 or 4
    r.reflex=r.hard=="none" and 0 or r.hard=="partial" and 1 or 2
    return r
end
local function byCorners(a,b)
    if a.combinedVisible~=b.combinedVisible then return a.combinedVisible>b.combinedVisible end
    if a.visible~=b.visible then return a.visible>b.visible end
    return a.order<b.order
end
local function byExposure(a,b)
    if a.exposed~=b.exposed then return a.exposed>b.exposed end
    return byCorners(a,b)
end

-- Portable systems use the same independently flagged rays. Select a
-- single origin over the full footprint. Only a hard barrier can deny LoE.
local function obstruction(m,r,open)
    local n=r.rays
    local clear=r.combinedVisible
    local kind=not open and "total" or clear==n and "none" or "obstructed"
    if m.five and kind=="obstructed" then kind,r.ac=MGFive.cover(clear,n) end
    r.obstruction,r.kind,r.clearSamples,r.sampleCount=true,kind,clear,n
    r.blockedFraction=1-clear/n
    r.effect=open
    return r
end

local function ranged(m,a,b,opt,ignore,cache,key)
    local candidates={}
    local source=opt.sourceCell or a
    local hasWalls=next(m.index)~=nil
    -- A range limit determines whether an attack exists, never which
    -- fraction of an otherwise legal target contributes to its area.
    if not m.portable and opt.limit and b.size>1 and hasWalls and
        not test(m,a,b,{any=true,ranged=true,limit=opt.limit,sourceCell=opt.sourceCell}) then
        return classify({visible=0,rays=4,softAlly=false,softOther=false,ignoreAllies=ignore})
    end
    local firstHidden
    for sy=source.y,source.y+source.size-1 do
        for sx=source.x,source.x+source.size-1 do
            local s=MGGrid.point(sx,sy)
            if not opt.limit or MGGrid.distance(m,s,b)<=opt.limit then
                local denied=origins(m,s)
                local stacked=MGGrid.covers(b,sx,sy) and MGGrid.bottom(m,a)~=MGGrid.bottom(m,b)
                for i,c in ipairs(corners) do
                    local x,y=sx+c[1],sy+c[2]
                    if not (denied and denied[i]) and (stacked or outward(a,x,y,b.x+b.size*.5,b.y+b.size*.5)) then
                        local r={stacked=stacked,source=s,target=MGGrid.point(b.x,b.y,b.size),origin={x=x,y=y},corner=i,
                            order=#candidates+1,softAlly=false,softOther=false,ignoreAllies=ignore,adjacent=false}
                        if hasWalls then
                            local k=key.."/"..sx.."/"..sy.."/"..i
                            r.walls=cache.hard[k]
                            if not r.walls then r.walls={}; cache.hard[k]=r.walls end
                        end
                        sample(m,a,b,r,opt,cache,0)
                        if m.portable and r.combinedVisible==r.rays then return obstruction(m,r,true) end
                        if r.combinedVisible==r.rays then
                            sample(m,a,b,r,opt,cache,1)
                            if r.exposed==r.samples then return finishArea(r) end
                        end
                        if r.visible>0 then candidates[#candidates+1]=r
                        else firstHidden=firstHidden or r end
                    end
                end
            end
        end
    end
    if m.portable then
        if #candidates>0 then
            table.sort(candidates,byCorners)
            return obstruction(m,candidates[1],true)
        end
        local open=test(m,a,b,{any=true,ranged=true,limit=opt.limit,sourceCell=opt.sourceCell})
        return obstruction(m,firstHidden or {visible=0,combinedVisible=0,rays=4},open)
    end
    if #candidates==0 then
        -- Preserve the exact old corner/edge gap verdict, even for a slit
        -- too small to hit any of the area samples.
        local effect=test(m,a,b,{any=true,ranged=true,limit=opt.limit,sourceCell=opt.sourceCell})
        return classify(firstHidden or {visible=0,rays=4,softAlly=false,softOther=false,ignoreAllies=ignore},effect)
    end
    table.sort(candidates,byCorners)
    for _,r in ipairs(candidates) do
        if not r.samples then sample(m,a,b,r,opt,cache,1) end
    end
    table.sort(candidates,byExposure)
    local best
    for _,r in ipairs(candidates) do
        -- A partial result with no wall bonus can only be improved by
        -- an entirely clear origin. All such origins were checked above.
        if best and best.kind=="partial" and best.hard=="none" then break end
        -- A blocked wall corner rules out improving partial hard cover
        -- to no hard cover. Never drop a Medium origin on its centre alone.
        local inferior=best and best.kind=="partial" and best.hard=="partial" and r.visible<r.rays
        if not inferior then
            local n=r.samples
            local obscured=r.exposed==0 and r.combinedVisible==0 and
                (r.visible==r.rays or r.visible==0)
            if not obscured and (r.exposed*2<=n or (n==1 and r.combinedVisible<=2)) then
                sample(m,a,b,r,opt,cache,2)
                if r.exposed*2==r.samples or r.hardExposed*2==r.samples then
                    sample(m,a,b,r,opt,cache,4)
                end
            end
            finishArea(r)
            if better(r,best) then best=r end
            if best.kind=="none" then break end
        end
    end
    return best
end

local function area(m,a,b,opt)
    if opt.limit and MGGrid.distance(m,opt.sourceCell or a,b)>opt.limit then return nil,"out of range" end
    local ignore=opt.ignoreAllies
    if ignore==nil then ignore=a.config and a.config.ignoreAllies or false end
    local cache=areaCache(m)
    local key=table.concat({a.x,a.y,a.size,b.x,b.y,b.size},"/")
    -- Registered bodies already invalidate this epoch. Projected bodies
    -- can share XY with a live actor and still use another height.
    local k=table.concat({key,a.id or "",b.id or "",a.faction or "",ignore and 1 or 0,
        opt.ignoreSoft and 1 or 0,opt.limit or "*"},"/")
    local reusable=not opt.trace and not opt.sourceCell
    if reusable and (m.raised or a.elevation or b.elevation or (a.z or 0)~=0 or (b.z or 0)~=0)
        and (not a.id or not b.id or a~=m.actors[a.id] or b~=m.actors[b.id]) then
        k=table.concat({k,MGGrid.bottom(m,a),MGGrid.body(m,a),MGGrid.bottom(m,b),MGGrid.body(m,b)},"/")
    end
    if reusable and cache.results[k] then MGGrid.count("areaHits"); return cache.results[k] end
    local r=ranged(m,a,b,opt,ignore,cache,key)
    r.walls,r.order,r.corner,r.stacked=nil,nil,nil,nil
    r.hardSeen,r.softSeen,r.coverSeen=nil,nil,nil
    if reusable then cache.results[k]=r; cache.count=cache.count+1 end
    return r
end


function test(m,a,b,opt)
    MGGrid.count("coverEvaluations")
    if m.problem then return nil,m.problem end
    if m.portable and not (opt and opt.any) then return area(m,a,b,opt or {}) end
    if opt and opt.ranged and not opt.any then return area(m,a,b,opt) end
    if not opt or not opt.any or opt.sourceCell or (opt.limit and not opt.ranged and (a.z~=b.z or a.elevation~=b.elevation)) then return evaluate(m,a,b,opt) end
    local k=table.concat({"effect/",a.x,a.y,a.size,b.x,b.y,b.size,opt.limit or "*",
        opt.ranged and "r" or "m"},"/")
    local result=m.lines[k]
    if result~=nil then MGGrid.count("hits"); return result end
    MGGrid.count("misses")
    result=evaluate(m,a,b,opt)
    if m.lineCount>=4096 then m.lines,m.lineCount={},0 end
    m.lines[k],m.lineCount=result,m.lineCount+1
    return result
end
