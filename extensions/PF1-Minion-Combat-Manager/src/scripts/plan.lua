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
        profiles={},objectives={},meta={},estimates={},actions={},seen={},cursor=0,groups={},groupIndex={}}
    local parts={n.id,n.effectKey,tostring(n.hp),n.feats,tostring(n.power),tostring(n.speed),tostring(n.acrobatics),tostring(n.restricted),
        tostring(n.intelligence),n.sneak and n.sneak.count.."d"..n.sneak.sides or "",table.concat(plan.partners,",")}
    for _,r in ipairs(n.entries) do parts[#parts+1]=r.key..r.line end
    for _,ref in ipairs(n.attacks) do
        for _,p in ipairs(ref.profiles) do
            if p.weapon then parts[#parts+1]=table.concat({p.category,p.increment,p.maxRange},"/") end
        end
    end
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
        for _,k in ipairs({"id","distance","hp","ac","flat","touch","cmd","effectKey","uncanny","blindFight","conceal","noFlank","noPrecision","noCrit","dr","denied"}) do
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

local function details(n,ref,t,destination,allies,cache,candidate)
    cache=cache or {}
    -- The tactical row already certifies a single component. Mixed routines
    -- and execution rechecks still require fresh per-component legality.
    local info
    if candidate and #ref.profiles==1 then
        info={distance=candidate.targetDistance,profiles={[ref.profiles[1].id]=candidate}}
    else
        local row,why=PF1MapGeometry.hypothetical(n.id,destination,{targets={t.id},profiles=ref.profiles,partners=allies})
        assert(row and row.freshness=="valid",why or "Invalid attack geometry")
        info=row.targets[t.id]
        if not info then return end
    end
    local scenarios,risks={},{}
    local worst,flank,penalty=nil,false,0
    for i,p in ipairs(ref.profiles) do
        local r=info.profiles[p.id]
        if not r or (r~=candidate and not r.valid) or r.cover.kind=="total" then return end
        local shot=p.weapon and MCMWeapons.shot(cache,n,t,p,destination)
        if shot and not MCMWeapons.usable(shot) then return end
        local attack=ref.steps[i].attack
        local touch=attack.touch or (shot and shot.touch) or false
        local key=table.concat({t.id,ref.key,p.type,p.min or 0,p.max or 0,destination.x,destination.y,
            attack.label or "",touch and 1 or 0},"/")
        local effective=cache[key]
        if not effective then
            local opt={type=p.type,min=p.min,max=p.max,partners=allies,
                properties={range=attack.range or (p.type=="melee" and "M" or "R"),description=attack.label or "",
                    full=ref.full,touch=touch,weapon=shot and p.weapon.name or nil}}
            if destination.x~=n.x or destination.y~=n.y then opt.position=destination end
            local result=assert(PF1MapGeometry.attackEligibility(n.id,t.id,opt))
            effective=result.effective
            cache[key]=effective
        end
        if effective.cover=="total" then return end
        local f=effective.flanking and not t.noFlank or false
        local cover={kind=effective.cover,ac=effective.cover=="none" and 0 or effective.cover=="partial" and 2 or 4}
        scenarios[i]={distance=shot and shot.distance or info.distance,cover=cover.ac,flank=f,denied=t.denied,
            penalty=shot and shot.penalty or 0,increment=shot and shot.band,touch=touch,shot=shot}
        if not worst or worst.ac<cover.ac then worst=cover end
        flank=flank or f
        penalty=math.min(penalty,scenarios[i].penalty)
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
local function automatic(option,n)
    local value=OptionsManager and OptionsManager.getOption(option)
    return value=="all" or value==n.faction and value~=nil
end

function dispatchStep(n,a,index)
    local ref,t,scenarios=recheck(n,a)
    local step=assert(ref.steps[index],"Attack component missing")
    local s=scenarios[index]
    local fx=MCMEffects.snapshot({},n,t,ref.profiles[index])
    -- Native cover keys subtract from attack. Defense adds only cover in
    -- excess of the roll tag. A numeric fallback has no such tag.
    local cover=math.max(0,s.cover-fx.cover)
    if automatic("PF1MG_COVER",n) or ModifierManager and ModifierManager.getKey and
        (ModifierManager.getKey("DEF_COVER") or ModifierManager.getKey("DEF_PCOVER") or ModifierManager.getKey("DEF_SCOVER")) then
        cover=0
    end
    local flank=s.flank and not fx.noFlank and not automatic("PF1MG_FLANK",n)
    local penalty=automatic("PF1MG_RANGE",n) and 0 or s.penalty
    step.attack.modifier=step.attack.modifier+penalty-cover+(flank and 2 or 0)
    MCMFeats.apply(n,a,ref,index)
    if MCMStats.precision(n,ref,index,t,s,fx) then
        local clauses=step.damage.clauses
        local dice={}
        for i=1,n.sneak.count do dice[i]="d"..n.sneak.sides end
        local base=clauses[1].dmgtype or ""
        clauses[#clauses+1]={dice=dice,modifier=0,mult=1,dmgtype=(base~="" and base.."," or "").."precision"}
    end
    -- A firearm targeting touch AC remains a weapon for Deadly Aim.
    if s.shot and s.shot.touch and not automatic("PF1MG_FIREARM",n) then step.attack.touch=true end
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
        s,a.cover,a.flank,a.penalty,a.attackRisk=details(n,ref,t,r.destination,plan.partners,plan.cache,r)
        if not s then return end
        a.variants=MCMObjectives.variants(plan,t,ref,s)
        a.scenarios=s
        local preview=plan.estimates[t.id.."/"..ref.key].charge
        if preview and not preview.unknown then a.chargePreview=preview.expected end
    end
    local key={t.id,kind,r.kind,ref and ref.key or "",tostring(a.fast)}
    for _,p in ipairs(r.path) do key[#key+1]=p.x..","..p.y end
    local signature=table.concat(key,"/")
    if plan.seen[signature] then
        if a.checks then MCMTurn.acro(plan.owner,"Duplicate route",r.id) end
        return
    end
    plan.seen[signature]=true
    return a
end

local function append(plan,a)
    local key=a.target.."/"..(a.attack and a.attack.key or a.kind.."/"..a.movement)
    if a.attack and a.movement=="normal" then key=key.."/move" end
    local group=plan.groupIndex[key]
    if not group then
        group={key=key,indices={}}
        plan.groupIndex[key]=group
        plan.groups[#plan.groups+1]=group
    end
    if a.checks and MCMTurn.traceAcro() then
        MCMTurn.acro(plan.owner,"Recommendation",key.." position="..(#group.indices+1).." checks="..#a.checks)
    end
    local variants=a.variants or {{}}
    a.variants=nil
    for _,v in ipairs(variants) do
        local item={}
        for k,value in pairs(a) do item[k]=value end
        item.feat,item.outcome,item.power=v.feat,v.outcome,plan.npc.power
        plan.actions[#plan.actions+1]=item
        group.indices[#group.indices+1]=#plan.actions
        if plan.owner.auto then break end
    end
end

local function fill(plan,total)
    local report=plan.report
    while report do
        while plan.cursor<#report.results and #plan.groups<total do
            plan.cursor=plan.cursor+1
            local row=report.results[plan.cursor]
            local a=materialize(plan,row)
            MCMTurn.log(plan.owner,"Geometry "..row.id,a and a.kind or "incompatible or duplicate")
            if a then append(plan,a) end
        end
        if #plan.groups>=total or report.complete or report.status=="inconclusive" then break end
        report=assert(PF1MapGeometry.continueTactical(report.context,#report.results+total-#plan.groups))
        plan.report=report
    end
    if MCMTurn.traceAcro() and plan.slow then
        local requested,shown=0,0
        for _,o in ipairs(plan.objectives) do
            if type(o.threatPolicy)=="function" then requested=requested+1 end
        end
        for _,a in ipairs(plan.actions) do if a.checks then shown=shown+1 end end
        local stop=not report and "no objectives" or report.reason or
            (#plan.groups>=total and "recommendation limit" or "search exhausted")
        MCMTurn.acro(plan.owner,"Search",string.format("conditional objectives=%d recommendations=%d %s",requested,shown,stop))
    end
    plan.reason=report and report.reason
    plan.more=report and not report.complete and not report.reason
    if plan.reason then MCMTurn.log(plan.owner,"Search inconclusive",plan.reason) end
    if not plan.owner.auto then plan.actions[#plan.actions+1]={actor=plan.npc.id,kind="end",cost=0} end
end

function more(plan)
    if not plan.more then return end
    table.remove(plan.actions)
    fill(plan,#plan.groups+plan.template.count)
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
