-- An objective describes assumptions, never a route. Geometry owns feasibility.
local function allowed(f,ref)
    return (not ref.hasMelee or f.allowMelee==1) and (ref.melee or f.allowRanged==1)
        and (ref.full and f.full==1 or not ref.full and f.single==1)
end

local function modes(plan)
    local f,st=plan.template,plan.npc.state
    local list={{kind="stationary",budget=0,policy="normal"}}
    if (st.step or st.stand and st.speed>5) and f.step==1 then
        list[#list+1]={kind="step",budget=5,policy="normal"}
    end
    if st.remaining>0 and st.walk then
        for _,kind in ipairs({"normal","double"}) do
            local function add(policy)
                list[#list+1]={kind=kind,policy=policy,budget=st.remaining*(kind=="double" and 2 or 1)}
            end
            if kind=="normal" or st.full then
                if f.policy~=2 then add("safe") end
                if plan.slow then add(plan.slow) end
                if plan.review then add(plan.review) end
                add("normal")
            end
        end
    end
    if st.charge and f.move==1 and EffectManager and EffectManager.addEffectByTable then
        list[#list+1]={kind="charge",policy="normal",budget=st.chargeBudget}
    end
    return list
end

local function record(plan,t,ref,m,goal,score,rank,cover,flank,limit,out)
    local index=#plan.objectives+1
    local id="o"..index
    local o={id=id,target=t.id,profile=ref and ref.key,movement=m.kind,goal=goal,
        budget=m.budget,threatPolicy=m.policy,cover=cover,flanking=flank,maxDistance=limit}
    if ref and not ref.melee and m.kind=="step" and goal=="minimum" and cover=="any" and next(MCMDanger.threats(plan.cache,plan.npc,plan.npc)) then
        o.allOptimal=true
    end
    if goal=="away" then o.targets=plan.ids end
    if goal=="approach" then o.lookahead=math.max(t.distance+plan.npc.speed,plan.npc.speed*2) end
    plan.objectives[index]=o
    plan.meta[id]={index=index,target=t,attack=ref,rank=rank,score=score,outcome=out}
end

-- Prior to search only the live shot has a real anchor. Use its Geo
-- verdict as the baseline. Returned destinations are priced independently.
local function baseline(plan,t,ref)
    local live={distance=t.distance,valid=true,bounds={}}
    if ref.melee then return live end
    for i,p in ipairs(ref.profiles) do
        if p.weapon then
            local shot=MCMWeapons.shot(plan.cache,plan.npc,t,p)
            live.distance=shot.distance
            live.bounds[shot.increment]=true
            if MCMWeapons.usable(shot) then live[i]=shot else live.valid=false end
        end
    end
    if plan.npc.sneak then live.bounds[30]=true end
    return live
end

local function assumptions(live,ref,t,cover,flank)
    local s={}
    for i,p in ipairs(ref.profiles) do
        local shot=live[i]
        s[i]={distance=p.weapon and live.distance or t.distance,cover=cover,flank=flank,denied=t.denied,
            attackBonus=shot and shot.attackBonus,damageBonus=shot and shot.damageBonus,
            touch=shot and shot.touch,penalty=shot and shot.penalty or 0}
    end
    return s
end

local function distances(live,ref,m)
    local distance=live.distance
    if m.kind=="stationary" then return live.valid and {distance} or {} end
    if ref.melee then return {distance} end
    -- Request only distinct tactical goals, never reconstruct Geo's bands.
    local result={}
    for d in pairs(live.bounds) do
        if d>0 and d<ref.max and d>=distance-2*m.budget and d<distance+2*m.budget then result[#result+1]=d end
    end
    table.sort(result)
    result[#result+1]=ref.max
    return result
end

-- Feats share geometry. Price every legal combination across the entire
-- routine before ordering objectives, then repeat with effective modifiers.
function variants(plan,t,ref,scenario,manual)
    local f=plan.template
    local list={}
    for i,feat in ipairs(plan.choices[ref.key]) do
        if (not feat.stun or MCMActive.eligible(t,plan.npc,plan.cache)) and not (feat.vital and scenario[1] and scenario[1].charge) then
            local out=MCMStats.compare(plan.cache,plan.npc,ref,t,scenario,feat)
            local value=MCMUtility.direct(f,out,plan.base)
            list[#list+1]={outcome=out,feat=feat,index=i,value=f.rule==2 and i or value}
        end
    end
    -- Both choices use the same verified weapon positions. Repeat or
    -- remove the matching scenario alongside slot two, including Haste.
    if ref.alternate and not (manual and ref.rapid) then
        local other=ref.alternate
        local sc={}
        for i,v in ipairs(scenario) do sc[i]=v end
        if other.rapid then table.insert(sc,2,sc[1]) else table.remove(sc,2) end
        for i=1,#list do
            local base=list[i].feat
            local label=other.rapid and "Rapid Shot" or "Without Rapid Shot"
            local feat={key=base.key=="" and label or base.key.." + "..label,ranged=base.ranged}
            local out=MCMStats.compare(plan.cache,plan.npc,other,t,sc,feat)
            local value=MCMUtility.direct(f,out,plan.base)
            list[#list+1]={outcome=out,feat=feat,index=#list+1,value=f.rule==2 and list[i].value or value,
                alternate=other,scenarios=sc}
        end
    end
    if #list>1 then
        table.sort(list,function(a,b) return a.value>b.value or a.value==b.value and a.index<b.index end)
    end
    return list
end

local function attacks(plan,t,ref,m,live)
    local n,f=plan.npc,plan.template
    local st=n.state
    local stationary,step=m.kind=="stationary",m.kind=="step"
    if (ref.rake and m.kind~="charge") or (ref.rakeVariant and m.kind=="charge") then return end
    if m.kind=="double" or m.kind=="normal" and (ref.full or f.move==0 or not st.full)
        or live.distance>ref.max+2*m.budget+(ref.hasMelee and 5 or 0) then return end
    if not (MCMEconomy.weapon(st,ref,false) or st.stand and st.full and MCMEconomy.weapon(st,ref,true)) then return end
    if m.kind=="charge" then
        if not ref.melee or ref.onlySlot or ref.full and not n.abilities.pounce then return end
        if t.chargeSight==nil then t.chargeSight=PF1MapGeometry.measure(n.map,n.id,t.id,"sight")==true end
        if not t.chargeSight then return end
        local hypothetical=assumptions(live,ref,t,0,false)
        for _,v in ipairs(hypothetical) do v.charge=true end
        local best=variants(plan,t,ref,hypothetical)[1]
        record(plan,t,ref,m,"minimum",best.value,6,"any",false,nil,best.outcome)
        return
    end
    local function request(goal,grade,flank,d)
        local key=table.concat({t.id,ref.key,flank and 1 or 0},"/")
        local v=plan.prices[key]
        if not v then
            v=variants(plan,t,ref,assumptions(live,ref,t,0,flank))[1]
            plan.prices[key]=v
        end
        local rank=stationary and (ref.full and 1 or 2) or step and (ref.full and 3 or 4) or 5
        record(plan,t,ref,m,goal,v.value,rank,grade,flank,d,v.outcome)
    end
    if stationary then
        if live.valid then request("minimum","any",false) end
        return
    end
    request("minimum","any",false)
    if f.rule==2 and ref.melee then return end
    if ref.melee and #plan.partners>0 and not t.noFlank then request("minimum","any",true) end
    if not ref.melee then
        request("minimum","none",false)
        if m.kind=="normal" and f.style~=2 then request("furthest","any",false,ref.max) end
        for _,limit in ipairs(distances(live,ref,m)) do
            if f.style~=0 or limit<ref.max then
                request(f.style==2 and "furthest" or f.style==1 and "closest" or "minimum","any",false,limit)
            end
        end
    end
end

function build(plan)
    local f,n=plan.template,plan.npc
    plan.choices,plan.prices={},{}
    plan.slow=MCMAcrobatics.policy(plan)
    plan.review=MCMDanger.reviewPolicy(plan)
    local movement=modes(plan)
    local routines={}
    for _,r in ipairs(n.attacks) do routines[#routines+1]=r end
    for _,r in ipairs(n.rakes or {}) do routines[#routines+1]=r end
    if f.rule==0 and (n.cmb or n.bluff) then
        for _,r in ipairs(n.substitutions or {}) do routines[#routines+1]=r end
    end
    -- Movement needs a destination band, not an executable attack. Build
    -- these once per actor, independent of attack type and action budget.
    local routes,seen={},{}
    local function band(ref)
        local p=ref.profile
        local k=table.concat({p.type,p.min or 0,ref.max},"/")
        if seen[k] then return end
        seen[k]=true
        routes[#routes+1]=ref
        if ref.positionOnly then plan.profiles[#plan.profiles+1]=p end
    end
    for _,ref in ipairs(routines) do
        if allowed(f,ref) then
            plan.choices[ref.key]=MCMAbilities.choices(n,ref,MCMFeats.alternatives(n,ref))
            plan.profiles[#plan.profiles+1]=ref.profile
            if f.approach==1 and not ref.rake and not ref.onlySlot then band(ref) end
        end
    end
    if f.approach==1 and #routes==0 and f.allowMelee==1 and n.reach and n.reach>0
        and (#n.entries==0 or #n.attacks>0) then
        local p={id="mcm-body",type="melee",min=n.minimum or 0,max=n.reach}
        band({key=p.id,profile=p,max=p.max,positionOnly=true,hasMelee=true})
    end
    for i,t in ipairs(plan.targets) do
        for _,ref in ipairs(routines) do
            if allowed(f,ref) and (not ref.web or MCMActive.canWeb(n,t)) then
                local live=baseline(plan,t,ref)
                if MCMTurn.debugEnabled() and live.valid and live.distance<=ref.max+2*n.state.speed+5 then
                    local hypothetical={}
                    plan.estimates[t.id.."/"..ref.key]=hypothetical
                    for _,kind in ipairs({"normal","denied","touch","flank"}) do
                        local scenario=assumptions(live,ref,t,0,false)
                        for _,component in ipairs(scenario) do component[kind]=true end
                        hypothetical[kind]=MCMStats.compare(plan.cache,n,ref,t,scenario)
                    end
                end
                for _,m in ipairs(movement) do attacks(plan,t,ref,m,live) end
            end
        end
        for _,ref in ipairs(routes) do
            for _,m in ipairs(movement) do
                if m.kind=="double" or m.kind=="normal" then
                    record(plan,t,ref,m,"approach",0,m.kind=="double" and 7 or 8)
                end
            end
        end
        if i==1 and f.away==1 and f.rule==0 then
            for _,m in ipairs(movement) do
                if m.kind=="normal" or m.kind=="double" then record(plan,t,nil,m,"away",0,9) end
            end
        end
    end
    table.sort(plan.objectives,function(x,y)
        local a,b=plan.meta[x.id],plan.meta[y.id]
        if (a.rank>=7)~=(b.rank>=7) then return a.rank<7 end
        -- Geo stops on the first inconclusive objective. Prove progress
        -- before asking whether a safer route to the same future goal exists.
        if x.goal=="approach" and y.goal=="approach" then
            local ordinaryX,ordinaryY=x.threatPolicy=="normal",y.threatPolicy=="normal"
            if ordinaryX~=ordinaryY then return ordinaryX end
        end
        if a.score~=b.score then return a.score>b.score end
        if a.rank~=b.rank then return a.rank<b.rank end
        return a.index<b.index
    end)
end
