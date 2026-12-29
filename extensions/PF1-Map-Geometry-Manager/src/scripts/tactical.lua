-- Ordered geometric objectives. The caller owns priority and action economy.
local function finite(x) return type(x)=="number" and x>=0 and x<math.huge end
local modes={stationary=true,normal=true,double=true,step=true,charge=true}
local goals={minimum=true,closest=true,furthest=true,approach=true,away=true}
local grades={none=0,partial=1,any=2,cover=2,total=3}
local function point(p) return MGGrid.point(p.x,p.y,p.size) end
local function copy(t) local r={}; for k,v in pairs(t) do r[k]=v end; return r end

local function tree(c,opt)
    for _,s in ipairs(c.trees) do
        if s.safe==opt.safe and s.conditional==opt.conditional and s.execution==opt.execution then return s end
    end
    local s,why=MGPath.cursor(MGPath.context(c.m,c.a,opt),opt.safe)
    if s then c.trees[#c.trees+1]=s end
    return s,why
end

local function objective(c,o)
    local a,m=c.a,c.m
    local mode=o.movement or "normal"
    local policy=o.threatPolicy or "normal"
    local goal=o.goal or "minimum"
    local cover=o.cover or "any"
    local f=c.ids[o.profile]
    local away=goal=="away"
    local approach=goal=="approach"
    local t=m.actors[o.target]
    local targets=away and o.targets or {o.target}
    local budget=o.budget or (mode=="step" and 5 or (c.opt.speed or 0)*((mode=="double" or mode=="charge") and 2 or 1))
    if not modes[mode] or not goals[goal] or not finite(budget) or not finite(o.lookahead or 0)
        or not finite(o.maxDistance or 0) or not grades[cover] or cover=="total"
        or (policy~="safe" and policy~="normal" and type(policy)~="function")
        or type(targets)~="table" or #targets==0 or (not away and not f)
        or (f and f.type=="ranged" and (o.flanking or mode=="charge"))
        or ((away or approach) and mode~="normal" and mode~="double") then
        return nil,"invalid objective"
    end
    if (a.mountID or a.riderID) and c.opt.budget then budget=math.min(budget,c.opt.budget) end
    for _,id in ipairs(targets) do if not m.actors[id] or id==a.id then return nil,"invalid target" end end
    if o.execution and type(o.execution)~="string" then return nil,"invalid execution" end
    local opt={type=mode,budget=budget,safe=policy~="normal",relevant=c.opt.relevant,
        conditional=type(policy)=="function" and policy or nil,execution=o.execution or c.opt.execution,
        maxStates=c.opt.maxStates,requireTerrain=c.opt.requireTerrain}
    local ties=o.allOptimal or c.opt.allOptimal
    local best,list=nil,{}
    local minimum=goal=="minimum" or approach
    local function visit(n)
        if minimum and best and n.cost>best then return true end
        if n.cost==0 and mode~="stationary" then return end
        local d,r
        if away then
            d=math.huge
            for _,id in ipairs(targets) do d=math.min(d,(c.distance(n,m.actors[id]))) end
        else d=c.distance(n,t,f) end
        if o.maxDistance and d>o.maxDistance then return end
        if not away then
            r=c.attack(n,t,f)
            if not r or not r.valid or r.cover.kind=="total" or grades[r.cover.kind]>grades[cover]
                or (o.flanking and not r.flanking.flanking) then return end
        end
        local dest=n
        if approach then
            while dest and (dest.cost>budget or not dest.pos.stop) do dest=dest.previous end
            if not dest or dest.cost==0 then return end
        end
        local score=minimum and n.cost or (goal=="closest" and d or -d)
        if not best or score<best then best,list=score,{} end
        if score==best and (ties or #list==0) then
            list[#list+1]={n=dest,attack=r,d=d,future=approach and n or nil}
        end
        if minimum then return not ties,best end
    end

    if mode=="stationary" then
        local loc=c.locate(a)
        if opt.requireTerrain and loc.terrainStatus~="known" then return nil,"terrain unknown" end
        if loc.occupiable then visit({x=a.x,y=a.y,size=a.size,cost=0,distance=0,path={point(a)}}) end
    elseif mode=="step" or mode=="charge" then
        local function direct(path)
            local v,err
            if mode=="step" then
                -- A step always has the same intrinsic AoO exemption.
                -- Share its validated transition across weapons and targets.
                local byScope=c.steps[opt.execution or false]
                if not byScope then byScope={}; c.steps[opt.execution or false]=byScope end
                local k=MGGrid.key(path[2].x,path[2].y).."/"..budget
                v=byScope[k]
                if not v then
                    v,err=MGTravel.validate(a,path,opt)
                    byScope[k]=v
                end
            else v,err=MGTravel.validate(a,path,opt) end
            if not v or not v.valid then
                if (err or v.reason)=="terrain unknown" then c.unknown=true end
                return
            end
            local n=point(path[#path])
            n.path,n.cost,n.distance,n.validation=path,v.cost,v.distance,v
            -- Direct samples need not arrive in cost order.
            visit(n)
        end
        if mode=="step" then
            for y=a.y-1,a.y+1 do for x=a.x-1,a.x+1 do
                if x~=a.x or y~=a.y then direct({point(a),MGGrid.point(x,y,a.size)}) end
            end end
        else
            local p=MGPlans.chargeStop(c,t,f)
            opt.chargeTarget,opt.chargeProfile,opt.targetX,opt.targetY,opt.targetSize=t.id,f,t.x,t.y,t.size
            if p and (p.x~=a.x or p.y~=a.y) then direct(MGTravel.line(a,p)) end
        end
        if c.unknown then return nil,"terrain unknown" end
    else
        local s,why=tree(c,opt)
        if not s then return nil,why end
        local limit=budget+(approach and (o.lookahead or 0) or 0)
        local done
        for _,n in ipairs(s.order) do
            if n.cost>limit then break end
            done=visit(n)
            if done then break end
        end
        if not done then
            s.advance(minimum and best or limit,visit)
            if s.truncated and s.nextCost and s.nextCost<=(minimum and best or limit)
                and not (minimum and best and not ties) then return nil,"search limit" end
        end
        if s.unknownTerrain and opt.requireTerrain then return nil,"terrain unknown" end
        if approach and not best and s.frontier then return nil,"lookahead limit" end
    end
    for _,item in ipairs(list) do
        item.options,item.targets,item.mode,item.goal=opt,targets,mode,goal
    end
    return list
end

local function materialize(c,item,o)
    local n,r=item.n,item.attack
    local v=n.validation or c.routes[n]
    if not v then
        v=not n.path and MGPath.reconstruct(n) or {}
        c.routes[n]=v
    end
    local path=n.path or v.path
    local opt=copy(item.options)
    opt.snapshot=c.snapshot
    local row={id=o.id,objectiveIDs={o.id},objectives={o},profile=o.profile,target=o.target,targets=item.targets,
        kind=item.mode,action=item.goal=="away" and "away" or (item.future and "approach" or "attack"),
        destination=point(n),cost=n.cost,distance=n.distance,targetDistance=item.d,path=path,options=opt,
        actor=c.locate(n).actor,exposure=v.exposure or {},movementExposure=v.movementExposure or {},
        conditionalExposure=v.conditionalExposure or {},attackExposure={},partners={},
        freshness=c.freshness,map=c.map,mapRef=c.m,epoch=c.epoch,revision=c.revision}
    if item.future then
        row.future={destination=point(item.future),cost=item.future.cost,cover=r.cover,
            partners=r.flanking and r.flanking.partners or {},targetDistance=item.d}
        row.targetDistance=c.distance(n,c.m.actors[o.target],c.ids[o.profile])
    elseif r then
        row.pointBlankShot,row.attackBonus,row.damageBonus=r.pointBlankShot,r.attackBonus,r.damageBonus
        row.cover,row.attackExposure,row.penalty,row.increment=r.cover,r.attackExposure,r.penalty or 0,r.increment
        row.partners=r.flanking and r.flanking.partners or {}
        row.flanking=next(row.partners)~=nil
    end
    return row
end

local function equivalent(a,b)
    if a.kind~=b.kind or a.profile~=b.profile or a.action~=b.action or #a.targets~=#b.targets
        or #a.path~=#b.path or a.options.execution~=b.options.execution then return false end
    for i,id in ipairs(a.targets) do if id~=b.targets[i] then return false end end
    for i,p in ipairs(a.path) do if p.x~=b.path[i].x or p.y~=b.path[i].y then return false end end
    -- Same path and execution give the same underlying threats. Distinguish
    -- different conditional dispositions on each individual departure.
    if a.options.conditional~=b.options.conditional then
        local function subset(one,two)
            for id,regs in pairs(one) do
                if not two[id] then return false end
                for key in pairs(regs) do if not two[id][key] then return false end end
            end
            return true
        end
        if not subset(a.conditionalExposure,b.conditionalExposure)
            or not subset(b.conditionalExposure,a.conditionalExposure) then return false end
    end
    return true
end

function resume(c,max)
    if type(c)~="table" or not PF1MapGeometry.isCurrent(c.snapshot) then return nil,"stale search" end
    if max~=nil and (not finite(max) or max<1 or max%1~=0 or max<#c.results) then return nil,"invalid result limit" end
    local objectives=c.opt.objectives
    while c.index<=#objectives and (not max or #c.results<max) and not c.reason do
        local o=objectives[c.index]
        if not c.pending then
            local rows,why=objective(c,o)
            if not rows then
                if why and why:find("^invalid ") then return nil,why end
                c.reason=why
                break
            end
            c.pending,c.offset=rows,1
            c.statuses[c.index]={id=o.id,status=#rows>0 and "feasible" or "impossible"}
        end
        local item=c.pending[c.offset]
        if item then
            local row=materialize(c,item,o)
            local duplicate
            for _,prior in ipairs(c.results) do
                if equivalent(prior,row) then duplicate=prior; break end
            end
            if duplicate then
                local ids=duplicate.objectiveIDs
                if ids[#ids]~=o.id then
                    ids[#ids+1]=o.id
                    duplicate.objectives[#duplicate.objectives+1]=o
                end
            else c.results[#c.results+1]=row end
            c.offset=c.offset+1
        end
        if c.offset>#c.pending then c.index,c.pending=c.index+1,nil end
    end
    if c.reason then c.statuses[c.index]={id=objectives[c.index].id,status="inconclusive",reason=c.reason} end
    local complete=c.index>#objectives
    return {context=c,results=c.results,objectives=c.statuses,complete=complete,reason=c.reason,
        status=c.reason and "inconclusive" or (#c.results>0 and "feasible" or "impossible"),
        actor=c.actor,map=c.map,mapRef=c.m,epoch=c.epoch,revision=c.revision,freshness=c.freshness}
end

function search(a,opt,view)
    if type(opt)~="table" or opt.allowed or opt.searches or type(opt.objectives)~="table" or #opt.objectives==0 then return nil,"expected objectives" end
    local ids={}
    for _,o in ipairs(opt.objectives) do
        if type(o)~="table" or type(o.id)~="string" or ids[o.id] then return nil,"expected unique objective IDs" end
        ids[o.id]=true
    end
    local m=MGRegistry.maps[a.map]
    local state=MGRegistry.freshness(m)
    if state~="valid" then
        local why=m.problem or "pending threats"
        return {status="inconclusive",reason=why,complete=false,results={},freshness=state,
            objectives={{id=opt.objectives[1].id,status="inconclusive",reason=why}}}
    end
    local c,why=MGPlans.tacticalContext(a,opt)
    if not c then return nil,why end
    if view then c.m=view end
    c.snapshot={map=c.map,mapRef=m,epoch=c.epoch,revision=c.revision}
    c.trees,c.statuses,c.results,c.index,c.routes,c.steps={},{},{},1,{},{}
    return resume(c,opt.maxUniqueResults)
end
