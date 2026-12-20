-- Planning reads registrations and asks TRM for eligible movement AoOs.
-- Only the locked execution may roll checks or acquire leases.
function available()
    return PF1SkillChecks and PF1SkillChecks.apiVersion==1 and type(PF1SkillChecks.execute)=="function"
        and PF1MapGeometry.suppressThreat and PF1MapGeometry.releaseSuppression and PF1TR.api.query
end

local function probability(n,t,adjust)
    if not t or not t.cmd or not n.acrobatics then return 0 end
    return math.max(0,math.min(1,(21+n.acrobatics-t.cmd-adjust)/20))
end

function policy(plan,fast)
    local n,f=plan.npc,plan.template
    if f.acro==0 or not available() or not n.acrobatics or n.restricted then return end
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
    local v=PF1MapGeometry.validatePath(n.id,row.path,row.options)
    if not v or not v.valid or v.freshness~="valid" or v.terrainStatus=="unavailable" then return end
    local checks,byID={},{}
    for _,tr in ipairs(v.transitions) do
        if tr.terrain~=1 then return end
        local occupants=PF1MapGeometry.occupants(n.map,tr.to)
        if not occupants then return end
        for id,body in pairs(occupants) do
            if id~=n.id and body.faction~=n.faction then return end
        end
        local ids={}
        for id in pairs(tr.conditionalExposure) do ids[#ids+1]=id end
        table.sort(ids)
        for _,id in ipairs(ids) do
            local check=byID[id]
            if not check then
                local t=plan.byID[id]
                local dc=(fast and 10 or 0)+2*#checks
                local p=probability(n,t,dc)
                if not t or not t.cmd or p*100<plan.template.minimum then return end
                check={id=id,name=t.name,adjust=dc,chance=p,registrations={}}
                byID[id]=check
                checks[#checks+1]=check
            end
            for key,data in pairs(tr.conditionalExposure[id]) do
                if not verify(n,tr,id,key,data) then return end
                local indices=check.registrations[key] or {}
                indices[#indices+1]=tr.index
                check.registrations[key]=indices
            end
        end
    end
    if #checks>0 then return checks end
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
                local lease=assert(PF1MapGeometry.suppressThreat(e.npc.map,{source=check.id,registration=key,
                    mover=e.actor,execution=e.action.options.execution,transitions=indices}))
                e.leases[#e.leases+1]=lease
                MCMTurn.log(e,"Suppressed "..check.id,lease)
            end
        end
    end
end

function release(e)
    for _,id in ipairs(e.leases or {}) do
        local ok,released=pcall(PF1MapGeometry.releaseSuppression,id)
        MCMTurn.log(e,ok and released and "Released" or "Release failed",id)
    end
    e.leases=nil
end
