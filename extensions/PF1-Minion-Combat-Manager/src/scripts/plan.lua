local function partners(n)
    local ids={}
    for id,a in pairs(assert(PF1MapGeometry.getMap(n.map)).actors) do
        if id~=n.id and a.faction==n.faction and MCMActor.canAct(DB.findNode(id)) then ids[#ids+1]=id end
    end
    table.sort(ids)
    return ids
end

local function collect(n,template,e)
    local plan={npc=n,template=template,owner=e,partners=partners(n),targets={},byID={},ids={},cache={},
        profiles={},objectives={},meta={},estimates={},actions={},seen={},cursor=0}
    local parts={n.id,n.effects,tostring(n.speed),tostring(n.acrobatics),tostring(n.restricted),
        tostring(n.intelligence),n.sneak and n.sneak.count.."d"..n.sneak.sides or "",table.concat(plan.partners,",")}
    for _,r in ipairs(n.entries) do parts[#parts+1]=r.key..r.line end
    for id in pairs(assert(PF1MapGeometry.getMap(n.map)).actors) do
        if MCMActor.opponent(id,n.map) then
            local t=MCMActor.target(id,n)
            plan.targets[#plan.targets+1]=t
            plan.byID[id]=t
        end
    end
    table.sort(plan.targets,function(a,b) return a.distance<b.distance or a.distance==b.distance and a.id<b.id end)
    for i,t in ipairs(plan.targets) do
        t.order=i
        plan.ids[i]=t.id
        for _,k in ipairs({"id","distance","hp","ac","flat","touch","cmd","effects","conceal","noFlank","noPrecision","noCrit","dr","denied"}) do
            parts[#parts+1]=tostring(t[k])
        end
    end
    plan.signature=table.concat(parts,"|")
    return plan
end

function current(plan,n)
    return (not plan.report or PF1MapGeometry.isCurrent(plan.report))
        and collect(n,plan.template,plan.owner).signature==plan.signature
end

local function details(n,ref,t,destination,allies)
    local row,why=PF1MapGeometry.hypothetical(n.id,destination,{targets={t.id},profiles=ref.profiles,partners=allies})
    assert(row and row.freshness=="valid",why or "Invalid attack geometry")
    local info=row.targets[t.id]
    if not info then return end
    local scenarios,risks={},{}
    local worst,flank,penalty=nil,false,0
    for i,p in ipairs(ref.profiles) do
        local r=info.profiles[p.id]
        if not r or not r.valid or r.cover.kind=="total" then return end
        local f=r.flanking and r.flanking.flanking and not t.noFlank or false
        scenarios[i]={distance=info.distance,cover=r.cover.ac,flank=f,denied=t.denied,
            penalty=r.penalty or 0,increment=r.increment}
        if not worst or worst.ac<r.cover.ac then worst=r.cover end
        flank=flank or f
        penalty=math.min(penalty,r.penalty or 0)
        for key,data in pairs(r.attackExposure or {}) do risks[key]=data end
    end
    return scenarios,worst,flank,penalty,risks
end

function recheck(n,a)
    for _,ref in ipairs(n.attacks) do
        if ref.key==a.attack.key and ref.line==a.attack.line and ref.full==a.attack.full and #ref.steps==#a.attack.steps then
            local t=MCMActor.target(a.target,n)
            local scenarios=assert(details(n,ref,t,a.destination,partners(n)),"Attack position no longer legal")
            return ref,t,scenarios
        end
    end
    error("Native CT attack changed")
end

-- Only mutate the freshly parsed, single-use step passed to Auto Damage.
function dispatchStep(n,a,index)
    local ref,t,scenarios=recheck(n,a)
    local step=assert(ref.steps[index],"Attack component missing")
    local s=scenarios[index]
    local cover=s.cover
    if t.effects:find("cover") or ModifierManager and ModifierManager.getKey and
        (ModifierManager.getKey("DEF_COVER") or ModifierManager.getKey("DEF_PCOVER") or ModifierManager.getKey("DEF_SCOVER")) then
        cover=0
    end
    step.attack.modifier=step.attack.modifier+s.penalty-cover+(s.flank and 2 or 0)
    if MCMStats.precision(n,ref,index,t,s) then
        local clauses=step.damage.clauses
        local dice={}
        for i=1,n.sneak.count do dice[i]="d"..n.sneak.sides end
        local base=clauses[1].dmgtype or ""
        clauses[#clauses+1]={dice=dice,modifier=0,mult=1,dmgtype=(base~="" and base.."," or "").."precision"}
    end
    return ref,step
end

local function materialize(plan,r)
    local meta=plan.meta[r.id]
    local n,t=plan.npc,meta.target
    local move=r.kind~="stationary"
    local ref=r.action=="attack" and meta.attack or nil
    local kind=r.action
    if ref then
        assert(r.kind~="double" and (not ref.full or r.kind~="normal"),"Illegal attack economy")
        if r.kind=="step" then kind=ref.full and "stepFull" or "stepSingle"
        elseif move then kind=ref.melee and "advance" or "advanceShot"
        else kind=ref.full and "full" or "single" end
    end
    local a={actor=n.id,target=t.id,attack=ref,kind=kind,movement=r.kind,options=r.options,
        destination=r.destination,path=move and r.path or nil,snapshot=plan.report,cost=r.cost,distance=r.distance,
        movementRisk=r.movementExposure,safe=not next(r.movementExposure) and not next(r.conditionalExposure)}
    if meta.fast~=nil then
        a.checks=MCMAcrobatics.requirements(plan,r,meta.fast)
        if not a.checks then return end
        a.fast=meta.fast
    end
    if ref then
        local s
        s,a.cover,a.flank,a.penalty,a.attackRisk=details(n,ref,t,r.destination,plan.partners)
        if not s then return end
        a.outcome=MCMStats.compare(plan.cache,n,ref,t,s)
        a.scenarios=s
        local preview=plan.estimates[t.id.."/"..ref.key].charge
        if preview and not preview.unknown then a.chargePreview=preview.expected end
    end
    local key={t.id,kind,r.kind,ref and ref.key or "",tostring(a.fast)}
    for _,p in ipairs(r.path) do key[#key+1]=p.x..","..p.y end
    local signature=table.concat(key,"/")
    if plan.seen[signature] then return end
    plan.seen[signature]=true
    return a
end

local function fill(plan,total)
    local report=plan.report
    while report do
        while plan.cursor<#report.results and #plan.actions<total do
            plan.cursor=plan.cursor+1
            local row=report.results[plan.cursor]
            local a=materialize(plan,row)
            MCMTurn.log(plan.owner,"Geometry "..row.id,a and a.kind or "incompatible or duplicate")
            if a then plan.actions[#plan.actions+1]=a end
        end
        if #plan.actions>=total or report.complete or report.status=="inconclusive" then break end
        report=assert(PF1MapGeometry.continueTactical(report.context,#report.results+total-#plan.actions))
        plan.report=report
    end
    plan.reason=report and report.reason
    plan.more=report and not report.complete and not report.reason
    if plan.reason then MCMTurn.log(plan.owner,"Search inconclusive",plan.reason) end
    if not plan.owner.auto then plan.actions[#plan.actions+1]={actor=plan.npc.id,kind="end",cost=0} end
end

function more(plan)
    if not plan.more then return end
    table.remove(plan.actions)
    fill(plan,#plan.actions+plan.template.count)
end

function generate(n,e,template)
    local plan=collect(n,template or MCMTemplates.resolve(n),e)
    local f=plan.template
    MCMTurn.log(e,"Template",f.name)
    for _,entry in ipairs(n.entries) do
        if entry.problem then MCMTurn.log(e,"Unsupported "..entry.key,entry.problem) end
    end
    for _,ref in ipairs(n.attacks) do
        for _,p in ipairs(ref.profiles) do MCMTurn.log(e,ref.label,p.name.." / "..p.category) end
    end
    for _,t in ipairs(plan.targets) do
        MCMTurn.log(e,t.id,"AC "..tostring(t.ac).." HP "..tostring(t.hp).." CMD "..tostring(t.cmd))
    end
    MCMObjectives.build(plan)
    local total=e.auto and 1 or f.count
    if #plan.objectives>0 then
        local options={speed=n.speed or 0,objectives=plan.objectives,profiles=plan.profiles,
            partners=plan.partners,maxUniqueResults=total,execution="mcm/"..e.id}
        if MCMTurn.debugEnabled() then
            for key,outcomes in pairs(plan.estimates) do
                for kind,value in pairs(outcomes) do
                    MCMTurn.log(e,key.." "..kind,value.unknown and "unknown" or
                        string.format("%.2f damage, %.2f effective, %s defeat, sneak %s",value.expected,
                            value.effective,tostring(value.kill),tostring(value.sneak)))
                end
            end
            for i,o in ipairs(plan.objectives) do
                local m=plan.meta[o.id]
                MCMTurn.log(e,"Priority "..i.." "..o.id,table.concat({o.target,o.profile or "-",o.movement,o.goal,
                    o.cover or "-",tostring(o.flanking),m.score,tostring(m.outcome and m.outcome.sneak)}," "))
            end
        end
        plan.report=assert(PF1MapGeometry.tacticalSearch(n.id,options))
    end
    fill(plan,total)
    return plan
end
