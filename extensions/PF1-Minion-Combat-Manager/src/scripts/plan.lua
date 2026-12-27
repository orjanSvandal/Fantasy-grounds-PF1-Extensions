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
    plan.cache.byID=plan.byID
    plan.rules=MCMEconomy.options()
    plan.pool,plan.inReach,plan.canHit,plan.families,plan.meleeCosts,plan.costs={},{},{},{},{},{}
    plan.self=MCMActor.target(n.id)
    plan.self.attacks=n.attacks
    local parts={tostring(plan.rules.noProvoke),tostring(plan.rules.replace),tostring(plan.rules.noBackfire),tostring(n.cmb),tostring(n.str),tostring(n.dex),tostring(n.bluff),
        n.feintTarget or "",n.id,n.effectKey,n.rangedAbilities or "",n.maneuverText or "",tostring(n.disabled),tostring(n.hp),n.feats,tostring(n.power),tostring(n.speed),
        tostring(n.acrobatics),tostring(n.restricted),tostring(n.temporary),tostring(n.init),tostring(plan.self.ac),tostring(plan.self.sizeCategory),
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
        local node=DB.findNode(t.id)
        parts[#parts+1]=tostring(DB.getValue(node,"aoo",0)).."/"..tostring(DB.getValue(node,"aoomax",1))
        for _,k in ipairs({"id","distance","sizeCategory","caster","maneuverText","intelligence","strength","dexterity","speed","feats","traits","bab","sense","wis","init","hp","ac","flat","touch","cmd","effectKey","uncanny","blindFight","conceal","noFlank","noPrecision","noCrit","dr","denied"}) do
            parts[#parts+1]=tostring(t[k])
        end
    end
    for _,id in ipairs(plan.partners) do
        local ally=MCMActor.target(id)
        parts[#parts+1]=ally.effectKey..tostring(ally.hp)..tostring(ally.init)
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
        local exposure=r.attackExposure or {}
        if p.type=="ranged" then exposure=MCMDanger.ranged(cache,n,p,destination) end
        scenarios[i].exposure=exposure
        for key,data in pairs(exposure) do risks[key]=data end
    end
    if n.feintTarget==t.id then
        for i,p in ipairs(ref.profiles) do
            if p.type=="melee" then scenarios[i].denied=true; break end
        end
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
    if a.feinted and ref.profiles[index].type=="melee" then
        s.denied=true
        step.attack.label=(step.attack.label or "").." [CA]"
        if not a.extended then a.feinted=nil end
    end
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
    a.rank,a.meleeGoal=meta.rank,meta.attack and meta.attack.hasMelee
    a.routeCost=r.future and r.future.cost or r.cost
    local key={t.id,kind,r.kind,meta.attack and meta.attack.key or ""}
    for _,p in ipairs(r.path) do key[#key+1]=p.x..","..p.y end
    local signature=table.concat(key,"/")
    if plan.seen[signature] then return end
    if not MCMDanger.prepare(plan,a,r) then return end
    if not ref and r.future and plan.template.horizon==2 then
        local nextS=details(n,meta.attack,t,r.future.destination,plan.partners,plan.cache)
        if nextS then
            local nextOut=MCMStats.compare(plan.cache,n,meta.attack,t,nextS)
            local remaining=math.max(0,r.future.cost-r.cost)
            if remaining<=n.state.speed and (not meta.attack.full or remaining==0) then
                a.futureValue=(nextOut.effective or 0)*n.state.speed/(n.state.speed+t.state.speed)
            end
        end
    end
    if ref then
        a.scenarios,a.cover,a.flank,a.penalty,a.attackRisk=details(n,ref,t,r.destination,plan.partners,plan.cache,r)
        if not a.scenarios then return end
        a.family=ref.profiles[1].name
        a.partners=r.partners
    end
    plan.seen[signature]=true
    return a
end

local function clone(x)
    local y={}
    for k,v in pairs(x) do y[k]=v end
    return y
end

local function admit(plan,a)
    if not MCMEconomy.legal(plan.npc.state,a) then return end
    if not MCMDanger.estimate(plan,a) then
        if a.special then MCMTurn.log(plan.owner,"Risk limit",a.special.kind.." vs "..a.target) end
        return
    end
    if a.provokingShot and plan.owner.auto then return end
    local id=a.target
    if a.routeCost and a.kind~="away" then
        plan.costs[id]=math.min(plan.costs[id] or math.huge,a.routeCost)
        if a.meleeGoal then plan.meleeCosts[id]=math.min(plan.meleeCosts[id] or math.huge,a.routeCost) end
    end
    if a.attack then
        plan.canHit[id],plan.families[a.family]=true,true
        if not a.path and a.attack.hasMelee then plan.engaged,plan.inReach[id]=true,true end
    end
    a.serial=#plan.pool+1
    a.order=a.order or 1
    plan.pool[a.serial]=a
end

local function price(plan,a)
    local ref,n=a.attack,plan.npc
    if not ref then
        if a.kind=="approach" and plan.canHit[a.target] and (not a.meleeGoal or plan.meleeCosts[a.target]) then return end
        return admit(plan,a)
    end
    if not MCMEconomy.legal(n.state,a) then return end
    local t=plan.byID[a.target]
    local variants=MCMObjectives.variants(plan,t,ref,a.scenarios)
    MCMSpecial.position(plan,a,t)
    for i,v in ipairs(variants) do
        local item=clone(a)
        item.order,item.feat,item.outcome,item.power=i,v.feat,v.outcome,n.power
        if v.outcome.unknown and a.movement=="step" then item.rank=6 end
        admit(plan,item)
    end
    for _,item in ipairs(MCMSpecial.generate(plan,a,t)) do admit(plan,item) end
end

local function expand(plan,a)
    price(plan,a)
    if a.attack and not a.attack.full and plan.npc.state.stand and plan.npc.state.full then
        local b=clone(a)
        b.stand,b.scenarios=true,{}
        for i,v in ipairs(a.scenarios) do
            local s=clone(v)
            if a.attack.profiles[i].type=="melee" then s.penalty=s.penalty+4 end
            b.scenarios[i]=s
        end
        price(plan,b)
    end
end

local function rank(plan,total)
    local groups,index={},{}
    for _,item in ipairs(plan.pool) do
        item.score=MCMUtility.score(plan,item)
        local key=item.target.."/"..(item.attack and item.attack.key or item.kind.."/"..item.movement)
        if item.attack and item.movement=="normal" then key=key.."/move" end
        if item.special then key=key.."/"..item.special.kind end
        local g=index[key]
        if not g then g={key=key,items={},indices={}}; groups[#groups+1]=g; index[key]=g end
        g.items[#g.items+1]=item
    end
    local function better(x,y) return MCMUtility.better(plan,x,y) end
    for _,g in ipairs(groups) do table.sort(g.items,better) end
    table.sort(groups,function(x,y) return better(x.items[1],y.items[1]) end)
    local candidates={}
    for _,g in ipairs(groups) do
        for _,item in ipairs(g.items) do
            if MCMSelector.eligible(item) then
                candidates[#candidates+1]=item
                g.candidate=item
                break
            end
        end
    end
    table.sort(candidates,better)
    local best=candidates[1]
    if best and plan.template.rule==2 then
        for i=#candidates,2,-1 do
            local a=candidates[i]
            if a.target~=best.target or a.rank~=best.rank or a.order~=best.order then table.remove(candidates,i) end
        end
    end
    plan.recommendation=nil
    local selected=MCMSelector.recommend(plan,candidates)
    plan.actions,plan.groups,plan.specialGroups={},{},{}
    if plan.owner.auto then
        plan.actions[1]=selected
        if selected and selected.checks then MCMTurn.acro(plan.owner,"Recommendation",selected.target) end
        return false
    end
    for i,g in ipairs(groups) do
        local special=g.items[1].special
        local visible=i<=total or plan.recommendation and g.candidate==plan.recommendation
        if visible then plan.groups[#plan.groups+1]=g end
        if special then
            plan.specialGroups[#plan.specialGroups+1]=g
        end
        if visible or special then
            for _,item in ipairs(g.items) do
                plan.actions[#plan.actions+1]=item
                g.indices[#g.indices+1]=#plan.actions
                if item.checks then MCMTurn.acro(plan.owner,"Recommendation",g.key.." checks="..#item.checks) end
            end
        end
    end
    return #groups>total
end

local function fill(plan,total)
    local report=plan.report
    while report and plan.cursor<#report.results do
        plan.cursor=plan.cursor+1
        local row=report.results[plan.cursor]
        local a=materialize(plan,row)
        if a then expand(plan,a) end
    end
    -- Tied steps can fill a Geo page with variations of one attack.
    -- Continue the same bounded cursor once before ranking in either mode.
    if report and not report.complete and not report.reason and not plan.extended then
        local groups,count={},0
        for _,item in ipairs(plan.pool) do
            local key=item.target.."/"..(item.attack and item.attack.key or item.kind)
            if not item.provokingShot and not groups[key] then groups[key]=true; count=count+1 end
        end
        if count<plan.template.count then
            plan.extended=true
            plan.report=assert(PF1MapGeometry.continueTactical(report.context,#report.results+16))
            return fill(plan,total)
        end
    end
    plan.reason=report and report.reason
    plan.more=rank(plan,total) or report and not report.complete and not report.reason
    if plan.slow then MCMTurn.acro(plan.owner,"Search","rows="..plan.cursor.." alternatives="..#plan.pool) end
    if plan.reason then MCMTurn.log(plan.owner,"Search inconclusive",plan.reason) end
    if not plan.owner.auto or #plan.actions==0 and (report and report.freshness=="valid" or
        not report and (#plan.npc.attacks>0 or plan.npc.state.blocked)) then
        plan.actions[#plan.actions+1]={actor=plan.npc.id,kind="end",cost=0}
    end
end

function more(plan)
    if not plan.more then return end
    local r=plan.report
    if r and not r.complete and not r.reason then
        plan.report=assert(PF1MapGeometry.continueTactical(r.context,#r.results+plan.template.count))
    end
    fill(plan,#plan.groups+plan.template.count)
end

function generate(n,e,template)
    local plan=collect(n,template or MCMTemplates.resolve(n),e)
    local f=plan.template
    MCMTurn.log(e,"Template",f.name)
    if MCMTurn.debugEnabled() then
        MCMTurn.log(e,"Maneuver inputs",string.format("rule=%d CMB=%s Bluff=%s native=%s",
            f.rule,tostring(n.cmb),tostring(n.bluff),tostring(not not MCMResolve.available())))
    end
    for _,entry in ipairs(n.entries) do
        if entry.problem then MCMTurn.log(e,"Unsupported "..entry.key,entry.problem) end
    end
    for _,ref in ipairs(n.attacks) do
        for _,p in ipairs(ref.profiles) do MCMTurn.log(e,ref.label,p.name.." / "..p.category) end
    end
    for _,t in ipairs(plan.targets) do
        MCMTurn.log(e,t.id,"AC "..tostring(t.ac).." HP "..tostring(t.hp).." CMD "..tostring(t.cmd))
    end
    plan.base=MCMStats.reference(n)
    MCMObjectives.build(plan)
    if n.state.stand and plan.targets[1] and EffectManager and EffectManager.removeCondition then
        admit(plan,{actor=n.id,target=plan.targets[1].id,stand=true,kind="stand",movement="stationary",
            rank=9,cost=0,defense=0})
    end
    local total=e.auto and 1 or f.count
    if #plan.objectives>0 then
        local options={speed=n.state.speed,objectives=plan.objectives,profiles=plan.profiles,
            partners=plan.partners,maxUniqueResults=math.min(64,math.max(16,#plan.targets*(f.rule==2 and 4 or 2))),maxStates=4096,execution="mcm/"..e.id}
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
