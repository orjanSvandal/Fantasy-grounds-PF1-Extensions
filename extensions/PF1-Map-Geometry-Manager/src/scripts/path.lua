-- Dijkstra over (anchor, diagonal parity). The heap accepts improved
-- duplicates. Stale labels are discarded when popped.
local function less(a,b)
    if a.cost~=b.cost then return a.cost<b.cost end
    if a.y~=b.y then return a.y<b.y end
    if a.x~=b.x then return a.x<b.x end
    return a.parity<b.parity
end
local function push(heap,node)
    local i = #heap+1
    while i>1 do
        local parent = math.floor(i/2)
        if not less(node,heap[parent]) then break end
        heap[i],i = heap[parent],parent
    end
    heap[i] = node
end
local function pop(heap)
    local first,last = heap[1],table.remove(heap)
    if #heap>0 then
        local i = 1
        while i*2<=#heap do
            local child = i*2
            if heap[child+1] and less(heap[child+1],heap[child]) then child = child+1 end
            if not less(heap[child],last) then break end
            heap[i],i = heap[child],child
        end
        heap[i] = last
    end
    return first
end

local directions = {{1,0},{0,1},{-1,0},{0,-1},{1,1},{-1,1},{-1,-1},{1,-1}}
function context(m,a,opts)
    return {map=m, actor=a, options=opts or {}, horizon=MGRegistry.horizon(m,a,opts and opts.execution), positions={}, edges={}}
end
local function placement(ctx,x,y,origin)
    local k = MGGrid.key(x,y)
    local pos = ctx.positions[k]
    if not pos or origin then
        local pass,stop,terrain,knowledge,why = MGGrid.placement(ctx.map,ctx.actor,x,y,ctx.options.spread,origin)
        if pass and not ctx.options.spread and knowledge~="known" then
            ctx.unknown=true
            if ctx.options.requireTerrain then pass,stop=false,false end
        end
        pos = {x=x,y=y,key=k,pass=pass,stop=stop,terrain=terrain,knowledge=knowledge,size=ctx.actor.size,origin=origin,why=why}
        if not origin then ctx.positions[k] = pos end
    end
    return pos
end

local function neighbors(ctx,pos,depth)
    local k=pos.key
    if ctx.horizon>0 then k=k.."/"..math.min(depth,ctx.horizon) end
    local list = ctx.edges[k]
    if list then return list end
    list = {}
    local m,a = ctx.map,ctx.actor
    local kind = ctx.options.spread and "effect" or "move"
    local threatened = false
    if not ctx.options.spread and next(m.reverse) then
        if a.size==1 then threatened=m.reverse[pos.key]
        else
            for y=pos.y,pos.y+a.size-1 do
                for x=pos.x,pos.x+a.size-1 do
                    if m.reverse[MGGrid.key(x,y)] then threatened=true; break end
                end
                if threatened then break end
            end
        end
    end
    for i,dir in ipairs(directions) do
        local x,y = pos.x+dir[1],pos.y+dir[2]
        local dest = placement(ctx,x,y)
        if dest.pass and not MGGrid.blocked(m,pos.x,pos.y,x,y,kind,a.size,nil,pos.origin) then
            local edge = {to=dest,diagonal=i>4}
            if threatened then
                local exposure,risk,pending = MGRegistry.departure(m,MGGrid.difference(pos,dest),a,
                    ctx.options.relevant,MGRegistry.elevation(m,a),ctx.options,depth+1,pos,dest)
                if next(pending) then edge.conditionalExposure=pending end
                if next(exposure) then edge.exposure = exposure end
                if next(risk) then edge.movementExposure = risk end
            end
            list[#list+1] = edge
        end
    end
    ctx.edges[k] = list
    return list
end

local function label(pos,parity,cost,dist,prev,edge)
    return {pos=pos,x=pos.x,y=pos.y,size=pos.size,parity=parity,cost=cost,distance=dist,
        depth=prev and prev.depth+1 or 0,conditionalExposure=edge and edge.conditionalExposure,
        previous=prev,exposure=edge and edge.exposure,movementExposure=edge and edge.movementExposure}
end

-- Spread begins at every occupied square and ignores occupants and terrain.
function cursor(ctx,safe,minimum)
    local m,a,opt = ctx.map,ctx.actor,ctx.options
    if m.problem then return nil,m.problem end
    if safe and MGRegistry.freshness(m)~="valid" then return nil,"pending threats" end
    local heap, seen, best, order = {},{[0]={},[1]={}},{},{}
    local out = {positions=best,order=order,explored=0,budget=0,safe=safe,execution=opt.execution,conditional=opt.conditional,
        freshness=MGRegistry.freshness(m),revision=m.revision,map=m.id,mapRef=m,epoch=m.epoch,actor=a.id,relevant=opt.relevant,requireTerrain=opt.requireTerrain}
    local function state(pos,depth)
        if safe and ctx.horizon>0 then return pos.key.."/"..math.min(depth,ctx.horizon) end
        return pos.key
    end
    for _,p in ipairs(opt.spread and opt.origins or {a}) do
        local pos = placement(ctx,p.x,p.y,not opt.spread)
        if not pos.pass and pos.why and not opt.spread then return nil,"invalid start ("..pos.why..")" end
        if pos.pass then
            local root = label(pos,0,0,0)
            push(heap,root)
            seen[0][state(pos,0)] = root
        end
    end
    if #heap==0 then return nil,ctx.unknown and opt.requireTerrain and "terrain unknown" or "invalid start" end
    MGGrid.count("searches")
    -- Keep unsettled labels on the heap. A caller can stop at a cost
    -- boundary and resume without repeating any expansions.
    function out.advance(budget,visit)
        local start=MGGrid.clock()
        local before=out.explored
        out.budget=math.max(budget,out.budget)
        while heap[1] and heap[1].cost<=budget do
            local node=heap[1]
            local parity,pos=node.parity,node.pos
            if seen[parity][state(pos,node.depth)]~=node then pop(heap)
            elseif out.explored >= (opt.maxStates or 12000) then out.truncated=true; break
            else
                pop(heap)
                out.explored=out.explored+1
                local stop
                if pos.stop and not best[pos.key] then
                    best[pos.key]=node
                    if node.cost>=(minimum or 0) then
                        order[#order+1]=node
                        if visit then
                            local done,ceiling=visit(node)
                            if ceiling then budget=math.min(budget,ceiling) end
                            stop=done
                        end
                    end
                end
                for _,edge in ipairs(neighbors(ctx,pos,node.depth)) do
                    if not safe or not edge.movementExposure then
                        local dest,nextParity,d=edge.to,parity,m.units
                        if edge.diagonal then
                            if m.diagonal==1.5 then d,nextParity=d*(1+parity),1-parity
                            elseif m.diagonal=="*" then d=d*math.sqrt(2) end
                        end
                        local cost=node.cost+d*dest.terrain
                        local k=state(dest,node.depth+1)
                        local old=seen[nextParity][k]
                        if not old or old.cost>cost then
                            local n=label(dest,nextParity,cost,node.distance+d,node,edge)
                            seen[nextParity][k]=n
                            push(heap,n)
                        end
                    end
                end
                if stop then out.found=node; break end
            end
        end
        out.frontier=heap[1]~=nil
        out.nextCost=heap[1] and heap[1].cost
        out.unknownTerrain=ctx.unknown or false
        MGGrid.count("states",out.explored-before)
        MGGrid.timed("path",start)
    end
    return out
end

function search(ctx,budget,safe,minimum,goal)
    local out,err=cursor(ctx,safe,minimum)
    if not out then return nil,err end
    if ctx.actor.mountID or ctx.actor.riderID then budget=math.min(budget,MGMounted.budget(ctx.actor).remaining or budget) end
    out.advance(budget,goal)
    out.advance=nil
    if minimum and minimum>0 then
        for k,node in pairs(out.positions) do if node.cost<minimum then out.positions[k]=nil end end
    end
    return out
end

function reconstruct(node)
    if not node then return nil,"no destination" end
    local result = {path={},distance=node.distance,cost=node.cost,exposure={},movementExposure={},conditionalExposure={},
        destination=MGGrid.point(node.x,node.y,node.size)}
    local stack = {}
    result.terrainStatus="known"
    while node do
        stack[#stack+1] = node
        local state=node.pos and node.pos.knowledge
        if state and (state=="unavailable" or result.terrainStatus=="known") then result.terrainStatus=state end
        if node.exposure then MGRegistry.merge(result.exposure,node.exposure) end
        if node.movementExposure then MGRegistry.merge(result.movementExposure,node.movementExposure) end
        if node.conditionalExposure then MGRegistry.merge(result.conditionalExposure,node.conditionalExposure) end
        node = node.previous
    end
    for i=#stack,1,-1 do
        local p = stack[i]
        result.path[#result.path+1] = MGGrid.point(p.x,p.y,p.size)
    end
    return result
end

function find(m,a,b,budget,opt)
    local ctx = context(m,a,opt)
    local dest=placement(ctx,b.x,b.y)
    if not dest.stop then return nil,ctx.unknown and opt.requireTerrain and "terrain unknown" or "invalid destination" end
    local out,err = search(ctx,budget,opt.safe,opt.minimum,function(n)
        return n.x==b.x and n.y==b.y
    end)
    if not out then return nil,err end
    if not out.found then
        if out.truncated then return nil,"search limit" end
        if out.frontier then return nil,"outside search budget" end
        return nil,"unreachable"
    end
    local result = reconstruct(out.found)
    result.map,result.mapRef,result.actor=m.id,m,a.id
    result.freshness,result.epoch,result.revision = out.freshness,out.epoch,out.revision
    return result
end
function spread(m,a,b,budget)
    local ctx = context(m,MGGrid.point(a.x,a.y),{spread=true,origins=MGGrid.cells(a)})
    local out,err = search(ctx,budget,false,0,function(n) return MGGrid.covers(b,n.x,n.y) end)
    if not out then return nil,err end
    if out.found then return out.found.cost end
    return nil,(out.frontier or out.truncated) and "search limit" or "unreachable"
end
