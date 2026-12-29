-- Objective pairs are ordered normal, then reaction-avoiding.
names = {"Shortest melee","Shortest ranged","Closest ranged","Furthest ranged","Approach","Retreat"}

local function result(m,a,t,i,n,d,budget,opt,reason,freshness)
    if not n then return {available=false,reason=reason,target=t.id,freshness=freshness} end
    local r = MGPath.reconstruct(n)
    r.available,r.target,r.remaining,r.targetDistance = true,t.id,budget-n.cost,d
    r.freshness = freshness
    local cells = MGGrid.cells(n)
    if m.raised then
        for _,cell in ipairs(cells) do cell.elevation,cell.bodyHeight=MGGrid.bottom(m,a),MGGrid.body(m,a) end
    end
    r.geometric = MGRegistry.lookup(m,cells,false)
    r.active = MGRegistry.lookup(m,cells,true)
    if i<=4 then
        local origin={z=a.z,elevation=a.elevation,bodyHeight=MGGrid.body(m,a),x=n.x,y=n.y,size=a.size,id=a.id,faction=a.faction,config=a.config}
        r.cover=MGCover.test(m,origin,t,{ranged=i~=1,limit=i==1 and opt.meleeMax or math.max(opt.range,MGGrid.distance(m,n,t)),
            ignoreAllies=opt.ignoreAllies})
    end
    if i>=2 and i<=4 then
        if MGWeapons then MGWeapons.bonuses(r,opt.pointBlank,d) end
        r.increment = math.max(1,math.ceil(d/opt.increment))
        r.penalty = r.increment==1 and 0 or -2*(r.increment-1)
        r.attackExposure = MGRegistry.lookup(m,cells,true,a,opt.attackRelevant or opt.relevant)
    end
    return r
end

local function candidate(m,a,t,n,cache,opt)
    local c = cache[n.pos.key]
    if not c then
        local d = MGGrid.distance(m,n,t)
        local shot=opt.range>0 and MGGrid.rangedDistance(m,a,t,n) or d
        c = {d=d,shotDistance=shot,melee=opt.meleeMax>0 and MGGrid.meleeRange(m,a,t,opt.meleeMin,opt.meleeMax,n),
            ranged=shot<=opt.range and opt.range>0}
        cache[n.pos.key] = c
    end
    return c
end
local function valid(m,t,n,c,limit,melee)
    local field = melee and "strike" or "shot"
    if c[field]==nil then
        c[field] = MGCover.test(m,n,t,{any=true,limit=melee and limit or math.max(limit,c.d),ranged=not melee})
        MGGrid.count("validations")
    end
    return c[field]
end
local function contact(m,t,n,c)
    if c.d>m.units*1.5 then return false end
    if c.contact==nil then c.contact=MGCover.test(m,n,t,{any=true,limit=m.units*1.5}) end
    return c.contact
end

-- The first reachable contact is a shortest actual route around obstacles.
-- Use its last legal stopping point in budget even if a detour must initially
-- increase straight-line distance. Never invent a route through a sealed wall.
local function score(m,a,t,opt,search,cache,output,offset)
    local best,more = {},{}
    local speed = opt.speed
    local function choose(i,n,d) best[i] = {node=n,d=d} end
    for _,n in ipairs(search.order) do
        local c = candidate(m,a,t,n,cache,opt)
        local d = c.d
        if n.cost<=speed*2 and (not best[6] or d>best[6].d) then choose(6,n,d) end
        if not best[5] and contact(m,t,n,c) then
            local step = n
            while step and (step.cost>speed*2 or not step.pos.stop) do step = step.previous end
            if step then choose(5,step,MGGrid.distance(m,step,t)) end
        end
        if not best[1] and not more[1] and c.melee and valid(m,t,n,c,opt.meleeMax,true) then
            if n.cost<=speed then choose(1,n,MGGrid.meleeDistance(m,a,t,n)) else more[1]=true end
        end
        d=c.shotDistance
        if c.ranged and not more[2] and (not best[2] or (n.cost<=speed and
            (d<best[3].d or d>best[4].d))) and valid(m,t,n,c,opt.range,false) then
            if n.cost<=speed then
                if not best[2] then choose(2,n,d) end
                if not best[3] or d<best[3].d then choose(3,n,d) end
                if not best[4] or d>best[4].d then choose(4,n,d) end
            else more[2],more[3],more[4] = true,true,true end
        end
        if n.cost>speed*2 and best[5] and (opt.meleeMax==0 or best[1] or more[1])
            and (opt.range==0 or best[2] or more[2]) then break end
    end
    for i=1,6 do
        local reason
        if (i==1 and opt.meleeMax==0) or (i>=2 and i<=4 and opt.range==0) then
            reason="disabled"
        elseif more[i] then reason="needs more movement"
        elseif search.truncated or search.frontier then reason="search limit"
        else reason="unreachable" end
        local b = best[i] or {}
        if search.truncated and (i>=3 and search.order[#search.order]
            and search.order[#search.order].cost<=speed*(i>=5 and 2 or 1)) then
            b={}
        end
        output[2*i-1+offset] = result(m,a,t,i,b.node,b.d,speed*(i>=5 and 2 or 1),
            opt,reason,search.freshness)
    end
end

function evaluate(m,a,opt,targets)
    local start = MGGrid.clock()
    local report = {targets={},order={},freshness=MGRegistry.freshness(m),revision=m.revision}
    local cache = {}
    if MGWeapons then opt.pointBlank=MGWeapons.hasPointBlank(a) end
    opt.range = opt.increment*opt.increments
    if opt.maxRange then opt.range = math.min(opt.range,opt.maxRange) end
    for _,t in ipairs(targets) do
        report.targets[t.id],cache[t.id] = {},{}
        report.order[#report.order+1] = t.id
    end
    if #targets==0 then return report end
    local ctx = MGPath.context(m,a,opt)
    local double = opt.speed*2
    -- Bounded continuation only for unresolved routes/attack eligibility.
    local limit = double + (opt.lookahead or math.max(8*m.units,opt.speed))
    -- Saved walls support a GM route estimate, never reaction avoidance.
    local pending=report.freshness=="pending"
    if pending then
        for _,t in ipairs(targets) do
            for i=2,12,2 do report.targets[t.id][i]={available=false,target=t.id,reason="pending threats",freshness="pending"} end
        end
    end
    for offset=0,((pending or m.estimated or opt.safe==false) and 0 or 1) do
        local need,remaining = {},0
        for _,t in ipairs(targets) do
            need[t.id] = {contact=true,melee=opt.meleeMax>0,ranged=opt.range>0}
            remaining=remaining+1+(opt.meleeMax>0 and 1 or 0)+(opt.range>0 and 1 or 0)
        end
        local function done(n)
            if remaining==0 then return n.cost>double end
            for _,t in ipairs(targets) do
                local req = need[t.id]
                if req then
                    local c = candidate(m,a,t,n,cache[t.id],opt)
                    if req.contact and contact(m,t,n,c) then req.contact=false; remaining=remaining-1 end
                    if req.melee and c.melee and valid(m,t,n,c,opt.meleeMax,true) then
                        req.melee=false; remaining=remaining-1
                    end
                    if req.ranged and c.ranged and valid(m,t,n,c,opt.range,false) then
                        req.ranged=false; remaining=remaining-1
                    end
                    if not (req.contact or req.melee or req.ranged) then need[t.id]=nil end
                end
            end
            return remaining==0 and n.cost>double
        end
        local search,problem = MGPath.search(ctx,limit,offset==1,0,done)
        if not search then return nil,problem end
        local stamp=MGGrid.clock()
        for _,t in ipairs(targets) do score(m,a,t,opt,search,cache[t.id],report.targets[t.id],offset) end
        MGGrid.timed("candidate",stamp)
    end
    MGGrid.timed("combat",start)
    return report
end
