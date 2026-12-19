local function current(report)
    assert(report.freshness=="valid" and PF1MapGeometry.isCurrent(report),"Geometry stale or pending")
    return report
end

local function targets(npc)
    local g=PF1MapGeometry
    local map=assert(g.getMap(npc.map))
    local order,distance,complete={},{},true
    for id,actor in pairs(map.actors) do
        if actor.faction=="friend" and actor.status~="valid" then complete=false end
        if MCMActor.opponent(id,npc.map) then
            distance[id]=assert(g.measure(npc.map,npc.id,id,"distance"))
            order[#order+1]=id
        end
    end
    table.sort(order,function(a,b) return distance[a]<distance[b] or (distance[a]==distance[b] and a<b) end)
    return order,complete
end

local function here(npc,list,ref,steps)
    local query=steps and PF1MapGeometry.fiveFootSteps or PF1MapGeometry.evaluateProfiles
    return current(assert(query(npc.id,{
        targets=list,profiles={ref.profile},normal=false,safe=false
    })))
end

function recheck(npc,action,prospective)
    for _,ref in ipairs(npc.attacks) do
        if ref.key==action.attack.key and ref.line==action.attack.line and ref.full==action.attack.full then
            local row
            if prospective then
                row=assert(PF1MapGeometry.hypothetical(npc.id,action.destination,
                    {targets={action.target},profiles={ref.profile}}))
            else row=here(npc,{action.target},ref).stationary end
            assert(row.freshness=="valid" and row.targets[action.target].profiles.attack.valid,
                "No longer a legal attack position")
            return ref
        end
    end
    error("Native CT attack changed")
end

local function add(plan,target,kind,ref,row,report,details,safe)
    local move=row.cost>0
    local npc=plan.npc
    local double=move and row.cost>npc.speed
    local movement=move and (kind=="stepFull" and "step" or (double and "double" or "normal")) or nil
    local a={actor=npc.id,target=target,kind=kind,attack=ref,path=move and row.path or nil,
        destination=row.destination,cost=row.cost,snapshot=report,safe=safe,
        unknownRisk=not plan.complete,movement=movement,cover=details and details.cover,penalty=details and details.penalty,
        movementRisk=row.movementExposure or row.exposure,attackRisk=details and details.attackExposure}
    plan.actions[#plan.actions+1]=a
end

local function route(report,target,index,auto)
    local rows=report.targets[target]
    local safe=not auto and rows[index+1]
    if safe and safe.available then return safe,true end
    if rows[index].available then return rows[index],false end
end

-- Offer one validated step per full routine. Prefer the same destination
-- as the ordinary single attack when both options are available.
local function stepFull(plan,target,ref,report,preferred)
    local best
    for _,row in ipairs(report.steps or {}) do
        if row.cost==5 and row.targets[target].profiles.attack.valid then
            best=best or row
            if preferred and preferred.x==row.destination.x and preferred.y==row.destination.y then
                best=row
                break
            end
        end
    end
    if best then
        add(plan,target,"stepFull",ref,best,report,best.targets[target].profiles.attack,plan.complete)
    end
end

function generate(npc,auto)
    local g=PF1MapGeometry
    local list,complete=targets(npc)
    local plan={npc=npc,targets=list,complete=complete,actions={}}
    local normalOnly=auto or not complete
    local searches,stations={},{}
    local steps=not auto and npc.speed and npc.speed>5 and g.fiveFootSteps
    local function search(profile)
        local key=profile.increment or "melee"
        local count=profile.increments or 0
        key=tostring(key).."/"..count
        if not searches[key] then
            searches[key]=current(assert(g.evaluate(npc.id,{targets=plan.targets,speed=npc.speed,
                meleeMin=npc.minimum,meleeMax=npc.reach,increment=profile.increment,increments=count,safe=not normalOnly})))
        end
        return searches[key]
    end
    for _,target in ipairs(plan.targets) do
        local start=#plan.actions
        local approach,preferred
        for _,ref in ipairs(npc.attacks) do
            if not auto or ref.melee==(npc.melee==true) then
                local p=ref.profile
                local key=p.type.."/"..tostring(p.increment).."/"..tostring(p.increments)
                stations[key]=stations[key] or here(npc,plan.targets,ref,steps and ref.melee)
                local station=stations[key]
                local row=station.stationary
                local detail=row.targets[target].profiles.attack
                if detail.valid then
                    add(plan,target,ref.full and "full" or (ref.melee and "single" or "shot"),ref,row,station,detail)
                elseif ref.full then
                    if steps then stepFull(plan,target,ref,station,preferred) end
                elseif npc.speed and npc.speed>0 then
                    local report=search(p)
                    approach=report
                    local path,safe=route(report,target,ref.melee and 1 or 3,normalOnly)
                    if path and path.cost>0 and path.cost<=npc.speed and path.cover.kind~="total" then
                        if ref.melee and path.cost==5 then preferred=path.destination end
                        add(plan,target,ref.melee and "advance" or "advanceShot",ref,path,report,path,safe)
                    end
                end
            end
        end
        if #plan.actions==start and npc.speed and npc.speed>0 and (not auto or #npc.attacks>0) then
            local report=approach or search({})
            local path,safe=route(report,target,9,normalOnly)
            if path and path.cost>0 then add(plan,target,"move",nil,path,report,nil,safe) end
        end
        if auto and #plan.actions>start then break end
    end
    if not auto then plan.actions[#plan.actions+1]={actor=npc.id,kind="end",cost=0} end
    return plan
end
