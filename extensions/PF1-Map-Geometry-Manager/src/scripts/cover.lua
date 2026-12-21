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

-- Walk the interiors crossed by an integer corner ray. Ties advance both
-- axes. A grid-edge ray never enters a creature on either side.
local function creatures(m,a,target,x,y,u,v,exclude)
    local dx,dy=math.abs(u-x),math.abs(v-y)
    if dx==0 or dy==0 then return false,false end
    local sx,sy=u>x and 1 or -1,v>y and 1 or -1
    local i,j=1,1
    if sx<0 then x=x-1 end
    if sy<0 then y=y-1 end
    local ally,other=false,false
    while i<=dx and j<=dy do
        local row=m.occupied[MGGrid.key(x,y)]
        if row then
            for id,who in pairs(row) do
                if id~=a.id and id~=target and not (exclude and exclude[id]) then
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

local function soft(m,a,t,x,y,exclude)
    local ally,other=false,false
    for _,c in ipairs(corners) do
        local u,v=t.x+c[1],t.y+c[2]
        if outward(a,x,y,u,v) then
            local f,o=creatures(m,a,t.id,x,y,u,v,exclude)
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
    local target=mover and {x=t.x,y=t.y,id=mover.id} or t
    for _,origin in ipairs(lanes) do
        local ally,other=soft(m,a,target,origin[1],origin[2],occupants)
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
                local allowed=outward(a,x,y,u,v)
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
                        local softAllyBlocked,softOtherBlocked=creatures(m,a,b.id,x,y,u,v,occupants)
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
    local source=opt.sourceCell or a
    for y=source.y,source.y+source.size-1 do
        for x=source.x,source.x+source.size-1 do
            local s=MGGrid.point(x,y)
            for v=b.y,b.y+b.size-1 do
                for u=b.x,b.x+b.size-1 do
                    local t=MGGrid.point(u,v)
                    if not opt.limit or MGGrid.distance(m,s,t)<=opt.limit
                        or (not opt.ranged and MGGrid.inRange(m,s,t,0,opt.limit)) then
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

-- Only the existence of a wall-clear ray ignores creature positions.
-- Share the bounded geometry cache, invalidated by MGGrid.replace.
function test(m,a,b,opt)
    MGGrid.count("coverEvaluations")
    if m.problem then return nil,m.problem end
    if not opt or not opt.any or opt.sourceCell then return evaluate(m,a,b,opt) end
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
