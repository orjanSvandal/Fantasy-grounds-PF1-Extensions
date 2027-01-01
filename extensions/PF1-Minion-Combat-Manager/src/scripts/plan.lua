function partners(n)
    local ids={}
    for id,a in pairs(assert(PF1MapGeometry.getMap(n.map)).actors) do
        if id~=n.id and a.faction==n.faction and MCMActor.canAct(DB.findNode(id)) then ids[#ids+1]=id end
    end
    table.sort(ids)
    return ids
end

-- Invalidate Geo continuations on sheet, effect and equipment edits even
-- when the token geometry has not changed. Retain explicit CT signatures
-- for providers that synthesize their facts outside database callbacks.
local revision=0
local function changed() revision=revision+1 end
local watched={"charsheet.*.weaponlist","charsheet.*.abilities","charsheet.*.attackbonus",
    "charsheet.*.featlist","charsheet.*.inventorylist","combattracker.list.*.attacks",
    "combattracker.list.*.effects","combattracker.effects","combattracker.list.*.mcmabilities","combattracker.list.*.spellset"}
local function watch(handler)
    if not Session.IsHost or not handler then return end
    for _,path in ipairs(watched) do handler(path,"onChildUpdate",changed) end
end
function onTabletopInit() watch(DB.addHandler) end
function onTabletopClose() watch(DB.removeHandler) end

local function collect(n,template,e)
    local plan={npc=n,template=template,owner=e,partners=partners(n),targets={},byID={},ids={},cache={},
        profiles={},objectives={},meta={},estimates={},actions={},seen={},cursor=0,groups={},groupIndex={}}
    plan.cache.byID=plan.byID
    plan.rules=MCMEconomy.options()
    plan.pool,plan.inReach,plan.canHit,plan.families,plan.meleeCosts,plan.costs={},{},{},{},{},{}
    plan.self=MCMActor.target(n.id)
    plan.self.attacks=n.attacks
    local parts={revision,tostring(n.escapeArtist),tostring(n.charisma),tostring(n.strength),tostring(n.dexterity),tostring(plan.rules.noProvoke),tostring(plan.rules.replace),tostring(plan.rules.noBackfire),tostring(n.cmb),tostring(n.recordedCMB),tostring(n.bab),tostring(n.baseSize),tostring(n.str),tostring(n.dex),tostring(n.bluff),
        n.feintTarget or "",n.id,n.effectKey,n.historyKey or "",n.rangedAbilities or "",n.maneuverText or "",tostring(n.disabled),tostring(n.hp),n.feats,tostring(n.speed),
        tostring(n.acrobatics),tostring(n.restricted),tostring(n.temporary),tostring(n.init),tostring(plan.self.ac),tostring(plan.self.sizeCategory),
        tostring(n.intelligence),n.sneak and n.sneak.count.."d"..n.sneak.sides or "",table.concat(plan.partners,",")}
    for _,r in ipairs(n.entries) do parts[#parts+1]=r.key..r.line end
    for _,ref in ipairs(n.attacks) do
        parts[#parts+1]=tostring(ref.haste)
        for _,step in ipairs(ref.steps) do parts[#parts+1]=tostring(step.scale) end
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
        for _,k in ipairs({"id","distance","temporary","cmb","concentration","disabled","sizeCategory","caster","maneuverText","creatureType","mindless","intelligence","strength","dexterity","speed","feats","traits","bab","sense","wis","init","hp","ac","flat","touch","cmd","effectKey","uncanny","blindFight","conceal","noFlank","noPrecision","noCrit","dr","denied"}) do
            parts[#parts+1]=tostring(t[k])
        end
    end
    for _,id in ipairs(plan.partners) do
        local ally=MCMActor.target(id)
        parts[#parts+1]=table.concat({ally.effectKey,tostring(ally.hp),tostring(ally.init),tostring(ally.feats),tostring(ally.bab)},"/")
    end
    plan.signature=table.concat(parts,"|")
    return plan
end

function current(plan,n)
    return (not plan.report or PF1MapGeometry.isCurrent(plan.report))
        and collect(n,plan.template,plan.owner).signature==plan.signature
end

function details(n,ref,t,destination,allies,cache,candidate,adjudicated)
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
        if not r or (not adjudicated and r~=candidate and not r.valid) or (r.cover and r.cover.kind=="total") then return end
        local shot=p.weapon and MCMWeapons.shot(cache,n,t,p,destination)
        if not adjudicated and shot and not MCMWeapons.usable(shot) then return end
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
            assert(not result.errors or not next(result.errors),"Geo attack eligibility handler failed")
            effective=result.effective
            cache[key]=effective
        end
        if effective.cover=="total" then return end
        local f=effective.flanking and not t.noFlank or false
        local cover={kind=effective.cover,ac=effective.cover=="none" and 0 or effective.cover=="partial" and 2 or 4}
        scenarios[i]={distance=shot and shot.distance or info.distance,cover=cover.ac,flank=f,denied=t.denied,
            attackBonus=effective.attackBonus,damageBonus=effective.damageBonus,
            penalty=shot and shot.penalty or 0,increment=shot and shot.band,touch=touch,shot=shot}
        if not worst or worst.ac<cover.ac then worst=cover end
        flank=flank or f
        penalty=math.min(penalty,scenarios[i].penalty)
        local exposure=r.attackExposure or {}
        if p.type=="ranged" and not cache.forecast then exposure=MCMDanger.ranged(cache,n,p,destination) end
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

function routine(n,a)
    for _,ref in ipairs(a.attack.freeRake and {n.grappleRake} or a.attack.rake and n.rakes or a.attack.onlySlot and n.substitutions or n.attacks) do
        if a.attack.baseKey and ref.key==a.attack.baseKey then
            ref=assert(ref.alternate,"Rapid Shot eligibility changed")
        end
        if ref.key==a.attack.key and ref.line==a.attack.line and ref.full==a.attack.full and
            (ref.originalCount or #ref.steps)==(a.attack.originalCount or #a.attack.steps) then
            if a.special and a.special.cost=="replace" then
                assert(MCMWeapons.replaceable(ref,a.special.slot),"Maneuver requires a manufactured weapon slot")
            end
            assert(ref.web==a.attack.web and ref.riders==a.attack.riders,"NPC ability configuration changed")
            assert(ref.manyshot==a.attack.manyshot,"Manyshot eligibility changed")
            for i=1,ref.originalCount or #ref.steps do
                assert(ref.steps[i].scale==a.attack.steps[i].scale,"Native CT weapon role changed")
            end
            return ref
        end
    end
    error("Native CT attack changed")
end

function recheck(n,a,index,adjudicated)
    local ref=routine(n,a)
    local t=MCMActor.target(a.target,n)
    local view=ref
    if index then
        -- Earlier slots, including the paid maneuver, are already history.
        view={key=ref.key,full=ref.full,steps={assert(ref.steps[index])},profiles={assert(ref.profiles[index])}}
    end
    local scenarios=assert(details(n,view,t,adjudicated and n or a.destination,partners(n),nil,nil,adjudicated),"Attack position no longer legal")
    if index then scenarios={[index]=scenarios[1]} end
    return ref,t,scenarios
end

-- Only mutate the freshly parsed, single-use step passed to Auto Damage.
local function automatic(option,n)
    local value=OptionsManager and OptionsManager.getOption(option)
    return value=="all" or value==n.faction and value~=nil
end

function dispatchStep(n,a,index)
    local ref,t,scenarios=recheck(n,a,index)
    local step=assert(ref.steps[index],"Attack component missing")
    local s=scenarios[index]
    local fx=MCMEffects.snapshot({},n,t,ref.profiles[index])
    -- Native cover keys subtract from attack. Defense adds only cover in
    -- excess of the roll tag. A numeric fallback has no such tag.
    local cover=math.max(0,s.cover-fx.cover)
    if automatic("PF1MG_COVER",n) then
        cover=0
    end
    local flank=s.flank and not fx.noFlank and not automatic("PF1MG_FLANK",n)
    local penalty=automatic("PF1MG_RANGE",n) and 0 or s.penalty
    step.attack.modifier=step.attack.modifier+penalty-cover+(flank and 2 or 0)
    if ref.freeRake and n.exemptRake then step.attack.modifier=step.attack.modifier+2 end
    if a.feinted and ref.profiles[index].type=="melee" then
        s.denied=true
        step.attack.label=(step.attack.label or "").." [CA]"
        if not a.extended then a.feinted=nil end
    end
    if a.movement=="charge" then MCMAbilities.chargeAttack(step) end
    MCMFeats.apply(n,a,ref,index,t,s,fx)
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
        elseif r.kind=="charge" then kind=ref.full and "pounce" or "charge"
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
    if not ref and r.future and not meta.attack.positionOnly and plan.template.horizon==2 then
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
        if r.kind=="charge" then
            if not r.options.chargeTarget then return end
            local v=PF1MapGeometry.validatePath(n.id,r.path,r.options)
            if not v or not v.valid or v.terrainStatus=="unavailable" then return end
            a.pounce=ref.full
            for _,v in ipairs(a.scenarios) do v.charge=true end
        end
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

-- Rake is one free printed pair, separate from the paid routine. Price
-- it against the same opponent and resolve it before the hold can end.
function openingRake(n,t,a,cache,partnersForActor)
    if not MCMAbilities.rakeReady(n,t) or a.movement and a.movement~="stationary"
        or a.attack and a.attack.line:lower():find("rake") then return end
    local claws=0
    for i,p in ipairs(a.attack and a.attack.profiles or {}) do
        if not a.attack.steps[i].grant and p.name:match("^claws?$") then claws=claws+1 end
    end
    if claws>2 then return end
    local ref=n.grappleRake
    cache.rakePositions=cache.rakePositions or {}
    local sc=cache.rakePositions[t.id]
    if sc==nil then
        sc=details(n,ref,t,n,partnersForActor or partners(n),cache) or false
        if sc and n.exemptRake then
            for _,v in ipairs(sc) do v.penalty=(v.penalty or 0)+2 end
        end
        cache.rakePositions[t.id]=sc
    end
    if not sc then return end
    local feat=a.feat
    if feat and feat.vital then feat=nil end
    local out=MCMStats.compare(cache,n,ref,t,sc,feat)
    if out.unknown then return end
    return {actor=n.id,target=t.id,attack=ref,destination=n,movement="stationary",feat=feat,bab=n.bab,outcome=out}
end

local function admit(plan,a)
    if plan.owner.remainingMove and (a.attack or a.special or not (a.stand or a.movement=="normal")) then return end
    if not MCMEconomy.legal(plan.npc.state,a) then return end
    if plan.holding and a.attack and not (a.special and a.special.maintain) then a.release=true end
    if plan.npc.grappleRake and a.target and a.kind~="Release" and plan.template.allowMelee==1 then
        local t=plan.byID[a.target]
        a.opening=openingRake(plan.npc,t,a,plan.cache,plan.partners)
        if a.opening then
            a.outcome=MCMStats.append(t,a.outcome or MCMStats.empty(t),a.opening.outcome)
        end
    end
    MCMDanger.estimate(plan,a)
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
        -- An approach to a square we already occupy cannot improve reach.
        if a.kind=="approach" and a.meleeGoal and plan.inReach[a.target] then return end
        return admit(plan,a)
    end
    if not MCMEconomy.legal(n.state,a) then return end
    local t=plan.byID[a.target]
    local variants=ref.onlySlot and {} or MCMObjectives.variants(plan,t,ref,a.scenarios)
    if ref.onlySlot then for i,v in ipairs(plan.choices[ref.key]) do variants[i]={feat=v} end end
    MCMSpecial.position(plan,a,t)
    for i,v in ipairs(variants) do
        if not ref.onlySlot then
            local item=clone(a)
            if v.alternate then item.attack,item.scenarios=v.alternate,v.scenarios end
            item.order,item.feat,item.outcome,item.bab=i,v.feat,v.outcome,n.bab
            if plan.holding then
                -- Choosing an ordinary routine releases the hold first.
                local released={}
                for j,sc in ipairs(item.scenarios) do
                    local fx=MCMEffects.snapshot(plan.cache,n,t,item.attack.profiles[j])
                    released[j]=clone(sc)
                    released[j].penalty=(sc.penalty or 0)+(fx.boundPenalty or 0)
                end
                item.outcome=MCMStats.compare(plan.cache,n,item.attack,t,released,v.feat)
            end
            if v.outcome.unknown and a.movement=="step" then item.rank=6 end
            if n.generated then MCMActive.utility(plan,t,item) end
            admit(plan,item)
            if n.generated and n.generated.rage and v.outcome.components then
                local option=MCMModes.offer(plan,t,item)
                if option then admit(plan,option) end
            end
        end
        if not v.alternate and not ref.web and not v.feat.vital and not v.feat.stun and a.movement~="charge" then
            for _,special in ipairs(MCMSpecial.generate(plan,a,t,v.feat)) do admit(plan,special) end
        end
    end
end

local function expand(plan,a)
    price(plan,a)
    if a.path then MCMActive.offer(plan,a,admit) end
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

local function rank(plan)
    local groups,index={},{}
    for _,item in ipairs(plan.pool) do
        item.score=MCMUtility.score(plan,item)
        local key=(item.target or "").."/"..(item.attack and (item.attack.baseKey or item.attack.key) or item.kind.."/"..item.movement)
        if item.attack and item.movement=="normal" then key=key.."/move" end
        if item.stand then key=key.."/stand" end
        if item.special then key=key.."/"..(item.special.skill or item.special.kind) end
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
            if not item.manualOnly and MCMSelector.eligible(item) then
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
    return groups,candidates
end

-- Ranking is deterministic. Only this final presentation/selection phase
-- may request a random recommendation.
local function selectGroups(plan,total)
    local groups,candidates=rank(plan)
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
        local visible=i<=total or g.items[1].stand and not special or plan.recommendation and g.candidate==plan.recommendation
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
            local key=(item.target or "").."/"..(item.attack and (item.attack.baseKey or item.attack.key) or item.kind)
            if not item.provokingShot and not groups[key] then groups[key]=true; count=count+1 end
        end
        if count<plan.template.count then
            plan.extended=true
            plan.report=assert(PF1MapGeometry.continueTactical(report.context,#report.results+16))
            return fill(plan,total)
        end
    end
    plan.reason=report and report.reason
    plan.more=selectGroups(plan,total) or report and not report.complete and not report.reason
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
        if MCMTurn.debugEnabled() then
            for i,p in ipairs(ref.profiles) do
                local step=ref.steps[i]
                MCMTurn.log(e,ref.label,p.name.." / "..p.category.." "..(step.role or "")..
                    " scale="..MCMFeats.multiplier(ref,i)/2 .." "..step.evidence..(step.uncertain and " (uncertain)" or ""))
            end
        end
    end
    for _,t in ipairs(plan.targets) do
        MCMTurn.log(e,t.id,"AC "..tostring(t.ac).." HP "..tostring(t.hp).." CMD "..tostring(t.cmd))
    end
    plan.base=MCMStats.reference(n)
    MCMObjectives.build(plan)
    MCMActive.offer(plan,nil,admit)
    if n.state.bound then
        for _,t in ipairs(plan.targets) do
            for _,action in ipairs(MCMSpecial.grappleOptions(plan,t)) do
                if action.kind=="Release" then plan.holding=t.id end
                admit(plan,action)
            end
        end
    end
    if n.state.stand and EffectManager and EffectManager.removeCondition then
        admit(plan,{actor=n.id,stand=true,kind="stand",movement="stationary",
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
        -- A bounded search can stop at an unreachable first target. Retry
        -- only unvisited ordinary approach goals, never an exhausted tree.
        local report=plan.report
        if report.freshness=="valid" and (report.reason=="lookahead limit" or report.reason=="search limit") then
            local pending={}
            for i=#report.objectives+1,#plan.objectives do
                local o=plan.objectives[i]
                if o.goal=="approach" and o.threatPolicy=="normal" and o.target~=plan.objectives[#report.objectives].target then
                    pending[#pending+1]=o
                end
            end
            if #pending>0 then
                local rest=clone(options)
                rest.objectives=pending
                local other=assert(PF1MapGeometry.tacticalSearch(n.id,rest))
                if PF1MapGeometry.isCurrent(report) and #other.results>0 then
                    -- Neither the search context nor its result array belongs to us.
                    plan.report=clone(report)
                    plan.report.results=clone(report.results)
                    for _,row in ipairs(other.results) do table.insert(plan.report.results,row) end
                end
            end
        end
    end
    fill(plan,total)
    return plan
end
