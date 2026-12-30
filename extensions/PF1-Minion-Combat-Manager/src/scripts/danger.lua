-- Never reserve or spend a reaction while inspecting a route.
local function usable(t)
    if not t or not t.state.react then return false end
    local node=DB.findNode(t.id)
    local max=DB.getValue(node,"aoomax",nil)
    return not max or DB.getValue(node,"aoo",0)<max
end

-- TRM registers all reach consumers in Geo, including stand, enter
-- and zero-cost notifications. A second bounded search may admit these
-- for inspection, never for automatic suppression.
function reviewPolicy(plan)
    if plan.template.policy~=0 or not (PF1TR and PF1TR.api and PF1TR.api.query) then return end
    for _,target in ipairs(plan.targets) do
        local reach=PF1MapGeometry.reach and PF1MapGeometry.reach(target.id)
        for key,data in pairs(reach and reach.registrations or {}) do
            if type(data)=="string" and key=="pf1tr."..data then
                return function(mover,reactor,k,payload)
                    return mover.id==plan.npc.id and plan.byID[reactor.id]~=nil
                        and type(payload)=="string" and k=="pf1tr."..payload
                end
            end
        end
    end
end

function query(plan,tr,live)
    local risks={}
    -- A rider and mount may have different height, eligibility and leases.
    -- Never roll for, or suppress, a linked partner's departure.
    local member=tr.members and tr.members[plan.npc.id] or tr
    local api=PF1TR and PF1TR.api
    for _,exposure in ipairs({member.conditionalExposure or {},member.movementExposure or {}}) do
        for id,regs in pairs(exposure) do
            local t=plan.byID[id]
            if live and t and DB.findNode(id) then t=MCMActor.target(id) end
            if not t then
                risks[#risks+1]={id=id,unknown=true,priority=-1}
            elseif usable(t) then
                for key,data in pairs(regs) do
                    local verified=false
                    if api and api.query and type(data)=="string" and key=="pf1tr."..data then
                        local event={event="movement",phase="leave",source=plan.npc.id,map=plan.npc.map,
                            location=tr.from,transition=tr,candidates={[data]=true},metadata=tr}
                        for _,r in ipairs(api.query(event)) do
                            if r.id==data and r.costs and (r.costs.aoo or 0)>0 and
                                (r.owner==id or ActorManager.getCTNodeName and ActorManager.getCTNodeName(ActorManager.resolveActor(r.owner))==id) then
                                risks[#risks+1]={id=id,target=t,key=key,link=r.link,priority=r.priority or 0}
                                verified=true
                            end
                        end
                        if not verified and MCMTurn.traceAcro() then MCMTurn.acro(plan.owner,"No eligible leave AoO",key) end
                    else
                        risks[#risks+1]={id=id,target=t,priority=-1}
                    end
                end
            end
        end
    end
    table.sort(risks,function(a,b)
        if a.id~=b.id then return a.id<b.id end
        if a.priority~=b.priority then return a.priority>b.priority end
        return (a.key or "")<(b.key or "")
    end)
    return risks
end

function routines(t)
    if not t.inspected then
        t.inspected=true
        local ok,list=pcall(MCMActor.routines,t)
        t.attacks=ok and list or {}
    end
    return t.attacks
end

-- A single opportunity attack never inherits the whole full-attack routine.
function profile(plan,t,link,defender,charging)
    defender=defender or plan.self
    local key=t.id.."/"..defender.id.."/"..(link or "")..(charging and "/charge" or "")
    plan.threats=plan.threats or {}
    if plan.threats[key] then return plan.threats[key] end
    local ctx={opportunity=true}
    local best,match
    local path=link and link:match("^attack:(.+)")
    for _,ref in ipairs(routines(t)) do
        local exact=path and ref.weaponPath and ref.weaponPath:sub(-#path)==path
        if exact or ref.equipped~=false then
            for i,p in ipairs(ref.profiles) do
                if p.type=="melee" then
                    local one={key=ref.key.."/"..i,line=ref.line,steps={ref.steps[i]},profiles={p}}
                    local ok,out=pcall(MCMStats.evaluate,ctx,t,one,defender,{penalty=charging and 2 or 0},false)
                    if ok and not out.unknown then
                        if not best or out.expected>best.expected then best=out end
                        if exact then match=out; break end
                    end
                end
            end
        end
    end
    best=match or best
    if not best then
        local d=math.max(1,math.ceil((defender.hp or 10)*.2))
        best={expected=.5*d,partial=true,fallback=true,distribution={[0]=.5,[d]=.5}}
    end
    plan.threats[key]=best
    return best
end

function prepare(plan,a,row)
    a.provocations={}
    a.movementRisk=a.provocations
    if not a.path then return true end
    if row.freshness~="valid" then return false end
    if row.kind=="step" then return true end
    if not next(row.conditionalExposure) and not next(row.movementExposure) then return true end
    local v=PF1MapGeometry.validatePath(plan.npc.id,row.path,row.options)
    if not v or not v.valid or v.freshness~="valid" then return false end
    local route={transitions={},terrainStatus=v.terrainStatus}
    for _,tr in ipairs(v.transitions) do
        for id,member in pairs(tr.members or {}) do
            if id~=plan.npc.id and (next(member.movementExposure or {}) or next(member.conditionalExposure or {})) then
                a.partnerExposure=true
            end
        end
        local risks=query(plan,tr)
        route.transitions[#route.transitions+1]={mcmThreats=risks,index=tr.index,to=tr.to,terrain=tr.terrain,cost=tr.cost}
        for _,risk in ipairs(risks) do
            if risk.unknown then a.unknownRisk=true end
            local old=a.provocations[risk.id]
            if not old or (risk.link or "")~="" and (old.link or "")=="" then a.provocations[risk.id]=risk end
        end
    end
    local checks,fast,cost
    if row.kind~="charge" then checks,fast,cost=MCMAcrobatics.requirements(plan,row,route) end
    a.checks,a.fast,a.cost=checks,fast,cost or row.cost
    a.safe=not a.partnerExposure and not next(a.provocations)
    for _,c in ipairs(checks or {}) do a.provocations[c.id].chance=c.chance end
    return true
end

function estimate(plan,a)
    local d,used,last={},{},{}
    local function include(t,link,chance)
        if not usable(t) then return end
        local node=DB.findNode(t.id)
        local remaining=DB.getValue(node,"aoomax",1)-DB.getValue(node,"aoo",0)
        local hit=profile(plan,t,link,nil,a.movement=="charge")
        a.fallback=a.fallback or hit.fallback
        if (used[t.id] or 0)>=remaining then
            -- A successful skill check can leave the last reaction available
            -- for a separate provocation later in the same combination.
            local prior=last[t.id]
            if prior and prior.chance<1 and chance==1 then
                local mixed={}
                for x,p in pairs(prior.damage) do mixed[x]=p*prior.chance end
                for x,p in pairs(hit.distribution) do mixed[x]=(mixed[x] or 0)+p*(1-prior.chance) end
                prior.chance,prior.damage=1,mixed
            end
            return
        end
        d[#d+1]={chance=chance,damage=hit.distribution}
        last[t.id]=d[#d]
        used[t.id]=(used[t.id] or 0)+1
    end
    if a.stand then
        local exposed=threats(plan.cache,plan.npc,plan.npc)
        if not plan.standLinks then
            plan.standLinks={}
            local api=PF1TR.api
            if api.has and api.has("mcm_provoke","stand") and api.query then
                local _,links=registrations({event="mcm_provoke",phase="stand",source=plan.npc.id,map=plan.npc.map,
                    metadata={execution=plan.owner.id}},exposed)
                plan.standLinks=links
            end
        end
        for id in pairs(exposed) do
            local response=plan.standLinks[id]
            include(plan.byID[id],response and response.link,1)
        end
        a.standRisk=#d>0
    end
    for _,risk in pairs(a.provocations or {}) do include(risk.target,risk.link,1-(risk.chance or 0)) end
    if a.special and a.special.provokes then include(plan.byID[a.target],nil,1) end
    for i,s in ipairs(a.scenarios or {}) do
        local exposure=s.exposure or {}
        if next(exposure) and not (a.special and (a.special.alone or a.special.cost=="replace" and a.special.slot==i)) then
            if a.attack.profiles[i].type=="ranged" then a.provokingShot=true end
            local api=PF1TR.api
            local owners={}
            if api.has and api.has("mcm_provoke","ranged") and not a.path then
                local _,links=registrations({event="mcm_provoke",phase="ranged",source=a.actor,target=a.target,map=plan.npc.map},exposure)
                owners=links
            end
            for id in pairs(exposure) do include(plan.byID[id],owners[id] and owners[id].link,1) end
        end
    end
    a.loss,a.fall=MCMStats.incoming(d,math.max(1,plan.self.hp or plan.npc.hp))
    a.excess=math.max(0,a.fall*100-plan.template.limit)
end

function available(id)
    local node=DB.findNode(id)
    return node and DB.getValue(node,"aoo",0)<DB.getValue(node,"aoomax",1)
end

-- Geometric reach also works when a guard has no movement registration.
-- Only TRM can authorize and spend a real opportunity.
function threats(cache,n,pos)
    cache.threatMap=cache.threatMap or {}
    local key=pos.x.."/"..pos.y
    if not cache.threatMap[key] then
        local g=PF1MapGeometry
        local cells=assert(g.squares(n.map,{x=pos.x,y=pos.y,size=n.size}))
        local ids,freshness=g.threats(n.map,cells,false,{mover=n.id})
        assert(ids and freshness=="valid",freshness or "No threat information")
        cache.threatMap[key]=ids
    end
    return cache.threatMap[key]
end

function ranged(cache,n,p,pos)
    local risks={}
    local feats=(n.feats or "").." "..(n.rangedAbilities or "")
    if feats:find("close combat shot",1,true) and p.category=="projectile" and p.name:find("bow") and not p.name:find("crossbow") then return risks end
    if feats:find("point%-blank master") or feats:find("point blank master",1,true) then
        local normalized=feats:gsub("point%-blank","point blank")
        for weapon in normalized:gmatch("point blank master%s*%(([^)]+)%)") do
            if MCMWeapons.normalize(weapon)==MCMWeapons.normalize(p.name) then return risks end
        end
    end
    for id in pairs(threats(cache,n,pos)) do
        if MCMActor.opponent(id,n.map) and available(id) then
            local opponent=cache.byID and cache.byID[id] or MCMActor.target(id)
            if opponent.state.react then risks[id]=true end
        end
    end
    return risks
end

function registrations(event,risks)
    local api=PF1TR.api
    local ids,owners,native={},{},{}
    local function reactor(r)
        if not r.costs or (r.costs.aoo or 0)<=0 then return end
        if risks[r.owner] then return r.owner end
        if ActorManager.getCTNodeName then
            return ActorManager.getCTNodeName(ActorManager.resolveActor(r.owner))
        end
    end
    -- A provider-owned attack gate will run on dispatch. Never also offer
    -- that owner our pre-dispatch ranged opportunity.
    if event.phase=="ranged" and api.has("attack","before") then
        for _,r in ipairs(api.query({event="attack",phase="before",attack="ranged",
            source=event.source,target=event.target,map=event.map,metadata={sRange="R"}})) do
            local id=reactor(r)
            if id then native[id]=true end
        end
    end
    for _,r in ipairs(api.query(event)) do
        local owner=reactor(r)
        if owner and risks[owner] and not native[owner] and not owners[owner] then
            ids[r.id],owners[owner]=true,r
        end
    end
    return ids,owners
end
