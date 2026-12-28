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

local function probability(plan,t,adjust)
    local n=plan.npc
    if not t or not t.cmd or not n.acrobatics then return 0 end
    if not plan.skill then
        local value,dice=MCMEffects.skill(n,"acrobatics","dexterity")
        plan.skill={bonus=n.acrobatics+value,dice=dice}
    end
    return MCMStats.maneuverChance(plan.cache or {},plan.skill.bonus,t.cmd+adjust,plan.skill.dice,true)
end

function policy(plan)
    local n,f=plan.npc,plan.template
    local ok,why=available()
    if MCMTurn.traceAcro() then
        MCMTurn.acro(plan.owner,"Planning",f.name.." policy="..f.policy.." bonus="..tostring(n.acrobatics).." restriction="..tostring(n.restricted))
        MCMTurn.acro(plan.owner,"Providers",why or "Skill Checks, Geo and TRM available")
    end
    if not ok then return reject(plan,why) end
    if f.rule~=0 or f.policy==0 then return reject(plan,"strict target or safe policy") end
    if not n.acrobatics then return reject(plan,"missing Acrobatics modifier") end
    if n.restricted or not n.speed or n.speed<=0 then return reject(plan,"movement restriction or missing speed") end
    return function(mover,reactor,key,data)
        return mover.id==n.id and type(data)=="string" and key=="pf1tr."..data and plan.byID[reactor.id]~=nil
    end
end

-- Crossing a hostile footprint also requires Geo authorization and a
-- failed-entry stop. Current Geo rejects these routes before execution.
function dcOffset(prior,fast,occupied)
    return 2*prior+(fast and 10 or 0)+(occupied and 5 or 0)
end

-- A verified departure is charged once even if multiple reactors cover it.
function requirements(plan,row,v)
    if not plan.slow or not v or v.terrainStatus=="unavailable" then return end
    local checks,byID,costs={},{},{}
    for _,tr in ipairs(v.transitions) do
        if tr.terrain~=1 then return reject(plan,"terrain") end
        local occupants=PF1MapGeometry.occupants(plan.npc.map,tr.to)
        if not occupants then return end
        for id,body in pairs(occupants) do
            if id~=plan.npc.id and body.faction~=plan.npc.faction then return reject(plan,"occupied route") end
        end
        local any=false
        for _,risk in ipairs(tr.mcmThreats or {}) do
            if risk.key then
                local check=byID[risk.id]
                if not check then
                    check={id=risk.id,name=risk.target.name,prior=#checks,departures={},registrations={}}
                    checks[#checks+1]=check
                    byID[risk.id]=check
                end
                local indices=check.registrations[risk.key] or {}
                indices[#indices+1]=tr.index
                check.registrations[risk.key]=indices
                check.departures[tr.index]=true
                any=true
            end
        end
        if any then costs[tr.index]=tr.cost end
    end
    if #checks==0 then return end
    -- Buy half speed for complete opponent exposures in encounter order.
    -- A shared departure costs extra only once. Classify checks only after
    -- the final speed of every departure is known.
    local slow,spent,fast={},row.cost,false
    for _,c in ipairs(checks) do
        local extra=0
        for index in pairs(c.departures) do
            if not slow[index] then extra=extra+costs[index] end
        end
        if spent+extra<=row.options.budget then
            spent=spent+extra
            for index in pairs(c.departures) do slow[index]=true end
        end
    end
    for _,c in ipairs(checks) do
        local t=plan.byID[c.id]
        c.fast=false
        for index in pairs(c.departures) do
            if not slow[index] then c.fast,fast=true,true end
        end
        c.adjust=dcOffset(c.prior,c.fast,false)
        c.dc=t.cmd and t.cmd+c.adjust
        c.chance=probability(plan,t,c.adjust)
        if MCMTurn.traceAcro() then
            MCMTurn.acro(plan.owner,"Leave AoO",string.format("%s CMD=%s DC=%s chance=%.0f%%",c.id,tostring(t.cmd),
                tostring(t.cmd and t.cmd+c.adjust),c.chance*100))
        end
    end
    return checks,fast,spent
end

function dispatch(n,check,callback)
    assert(available() and not n.restricted and MCMActor.opponent(check.id,n.map),"Acrobatics unavailable")
    assert(check.adjust==dcOffset(check.prior,check.fast,false),"Acrobatics speed changed")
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
