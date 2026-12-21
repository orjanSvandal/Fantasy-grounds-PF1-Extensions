-- Planning reads registrations and asks TRM for eligible movement AoOs.
-- Only the locked execution may roll checks or acquire leases.
function available()
    local g,tr=PF1MapGeometry,PF1TR
    if not PF1SkillChecks or PF1SkillChecks.apiVersion~=1 or type(PF1SkillChecks.execute)~="function" then
        return false,"Skill Checks v1 execute unavailable"
    end
    if not g or g.version~=1 or not g.validatePath or not g.occupants or not g.suppressThreat or not g.releaseSuppression then
        return false,"Geo v1 path/occupancy/suppression API unavailable"
    end
    if not tr or tr.version~=1 or not tr.api or not tr.api.query then return false,"TRM v1 query unavailable" end
    return true
end

local function reject(plan,reason)
    MCMTurn.acro(plan.owner,"Rejected",reason)
    return nil
end

local function probability(n,t,adjust)
    if not t or not t.cmd or not n.acrobatics then return 0 end
    return math.max(0,math.min(1,(21+n.acrobatics-t.cmd-adjust)/20))
end

function policy(plan,fast)
    local n,f=plan.npc,plan.template
    local ok,why=available()
    if not fast and MCMTurn.traceAcro() then
        MCMTurn.acro(plan.owner,"Planning",string.format("%s acro=%d fast=%d minimum=%d%% nearest=%d bonus=%s speed=%s restricted=%s",
            f.name,f.acro,f.fast,f.minimum,f.nearest,tostring(n.acrobatics),tostring(n.speed),tostring(n.restricted or false)))
        MCMTurn.acro(plan.owner,"Providers",why or "Skill Checks, Geo and TRM available")
    end
    if not ok then return reject(plan,why) end
    if f.acro==0 then return reject(plan,"template disabled") end
    if f.nearest==1 then return reject(plan,"nearest priority ignores exposure") end
    if not n.acrobatics then return reject(plan,"missing Acrobatics modifier") end
    if n.restricted or not n.speed or n.speed<=0 then return reject(plan,"movement restriction or missing speed") end
    if MCMTurn.traceAcro() then
        for _,t in ipairs(plan.targets) do
            local actor=PF1MapGeometry.getActor(t.id)
            local dc=fast and 10 or 0
            local chance=probability(n,t,dc)*100
            local why=not (actor and next(actor.registrations or {})) and "no active registration"
                or not t.cmd and "missing CMD" or chance<f.minimum and "below threshold" or "eligible for search"
            MCMTurn.acro(plan.owner,fast and "Full speed" or "Half speed",
                string.format("%s CMD=%s DC=%s chance=%.0f%% %s",t.id,tostring(t.cmd),tostring(t.cmd and t.cmd+dc),chance,why))
        end
    end
    return function(_,reactor,key,data)
        local t=plan.byID[reactor.id]
        return type(data)=="string" and key=="pf1tr."..data and t and t.cmd
            and probability(n,t,fast and 10 or 0)*100>=f.minimum or false
    end
end

local function verify(n,tr,id,key,data)
    local list=PF1TR.api.query({event="movement",phase="leave",source=n.id,map=n.map,location=tr.from,
        transition=tr,candidates={[data]=true},metadata=tr})
    for _,r in ipairs(list) do
        if r.id==data and key=="pf1tr."..r.id and r.costs and (r.costs.aoo or 0)>0 then
            if r.owner==id or (ActorManager.getCTNodeName and
                ActorManager.getCTNodeName(ActorManager.resolveActor(r.owner))==id) then return true end
        end
    end
end

function requirements(plan,row,fast)
    local n=plan.npc
    local v,why=PF1MapGeometry.validatePath(n.id,row.path,row.options)
    if not v or not v.valid or v.freshness~="valid" or v.terrainStatus=="unavailable" then
        return reject(plan,why or (v and v.reason) or "invalid route or terrain unavailable")
    end
    local checks,byID={},{}
    for _,tr in ipairs(v.transitions) do
        if tr.terrain~=1 then return reject(plan,"nonstandard terrain") end
        local occupants=PF1MapGeometry.occupants(n.map,tr.to)
        if not occupants then return reject(plan,"occupancy unavailable") end
        for id,body in pairs(occupants) do
            if id~=n.id and body.faction~=n.faction then return reject(plan,"enemy occupies route") end
        end
        local ids={}
        for id in pairs(tr.conditionalExposure) do ids[#ids+1]=id end
        table.sort(ids)
        for _,id in ipairs(ids) do
            -- Geo also registers enter, through and reach-dependent triggers.
            -- Only a verified leave AoO incurs a check or receives a lease.
            for key,data in pairs(tr.conditionalExposure[id]) do
                if verify(n,tr,id,key,data) then
                    local check=byID[id]
                    if not check then
                        local t=plan.byID[id]
                        local dc=(fast and 10 or 0)+2*#checks
                        local p=probability(n,t,dc)
                        if not t or not t.cmd then return reject(plan,"missing CMD for "..id) end
                        if MCMTurn.traceAcro() then
                            MCMTurn.acro(plan.owner,"Leave AoO",string.format("%s %s CMD=%d DC=%d chance=%.0f%%",id,key,t.cmd,t.cmd+dc,p*100))
                        end
                        if p*100<plan.template.minimum then return reject(plan,"adjusted chance below minimum") end
                        check={id=id,name=t.name,adjust=dc,chance=p,registrations={}}
                        byID[id]=check
                        checks[#checks+1]=check
                    end
                    local indices=check.registrations[key] or {}
                    indices[#indices+1]=tr.index
                    check.registrations[key]=indices
                elseif MCMTurn.traceAcro() then
                    MCMTurn.acro(plan.owner,"No eligible leave AoO",key)
                end
            end
        end
    end
    if #checks==0 then return reject(plan,"no qualifying leave AoO on route") end
    MCMTurn.acro(plan.owner,"Accepted route",row.id.." checks="..#checks)
    return checks
end

function dispatch(n,check,callback)
    assert(available() and not n.restricted and MCMActor.opponent(check.id,n.map),"Acrobatics unavailable")
    return PF1SkillChecks.execute({source=n.native,target=ActorManager.resolveActor(check.id),
        skill="Acrobatics",defense="CMD",modifier=0,defenseModifier=check.adjust,opposed=false},callback)
end

function suppress(e)
    e.leases={}
    for _,check in ipairs(e.action.checks) do
        if check.success then
            for key,indices in pairs(check.registrations) do
                MCMTurn.acro(e,"Suppress "..check.id,key.." "..e.action.options.execution.." departures="..table.concat(indices,","))
                local lease=assert(PF1MapGeometry.suppressThreat(e.npc.map,{source=check.id,registration=key,
                    mover=e.actor,execution=e.action.options.execution,transitions=indices}))
                e.leases[#e.leases+1]=lease
                MCMTurn.acro(e,"Suppressed "..check.id,lease)
            end
        end
    end
end

function release(e)
    for _,id in ipairs(e.leases or {}) do
        local ok,released=pcall(PF1MapGeometry.releaseSuppression,id)
        MCMTurn.acro(e,ok and released and "Released" or "Release failed",id)
    end
    e.leases=nil
end
