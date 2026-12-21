-- An objective describes assumptions, never a route. Geometry owns feasibility.
local function allowed(f,ref)
    return (not ref.hasMelee or f.allowMelee==1) and (ref.melee or f.allowRanged==1)
        and (ref.full and f.full==1 or not ref.full and f.single==1)
end

local function modes(plan)
    local f,s=plan.template,plan.npc.speed or 0
    local list={{kind="stationary",budget=0,policy="normal"}}
    if s>5 and f.step==1 then list[#list+1]={kind="step",budget=5,policy="normal"} end
    if s>0 then
        for _,kind in ipairs({"normal","double"}) do
            local budget=s*(kind=="double" and 2 or 1)
            local function add(policy,cost,fast)
                list[#list+1]={kind=kind,policy=policy,budget=cost,fast=fast}
            end
            if f.nearest==0 or f.exposed==0 then add("safe",budget) end
            if plan.slow and f.nearest==0 then
                add(plan.slow,budget/2,false)
                if plan.fast then add(plan.fast,budget,true) end
            end
            if f.exposed==1 then add("normal",budget) end
        end
    end
    return list
end

local function record(plan,t,ref,m,goal,score,rank,cover,flank,limit,out)
    local index=#plan.objectives+1
    local id="o"..index
    local o={id=id,target=t.id,profile=ref and ref.key,movement=m.kind,goal=goal,
        budget=m.budget,threatPolicy=m.policy,cover=cover,flanking=flank,maxDistance=limit}
    if goal=="away" then o.targets=plan.ids end
    if goal=="approach" then o.lookahead=math.max(t.distance,plan.npc.speed*2) end
    plan.objectives[index]=o
    plan.meta[id]={index=index,target=t,attack=ref,fast=m.fast,rank=rank,score=score,outcome=out}
end

local function assumptions(ref,t,d,cover,flank)
    local s={}
    for i,p in ipairs(ref.profiles) do
        local inc=p.increment and math.max(1,math.ceil(d/p.increment))
        s[i]={distance=d,cover=cover,flank=flank,denied=t.denied,
            penalty=inc and (2-2*inc) or 0}
    end
    return s
end

-- Range bands are upper bounds. Re-evaluate actual increments and every
-- component at the returned destination before presenting an estimate.
local function bands(plan,t,ref,m)
    if m.kind=="stationary" then return {t.distance} end
    local low=math.max(0,t.distance-2*m.budget)
    local high=math.min(ref.max,t.distance+2*m.budget)
    local bounds={[high]=true}
    if not ref.melee then
        for _,p in ipairs(ref.profiles) do
            if p.increment then
                for i=1,p.increments do
                    local d=i*p.increment
                    if d>=low and d<high then bounds[d]=true end
                end
            end
        end
        for _,d in ipairs({plan.template.distance,plan.npc.sneak and 30 or 0}) do
            if d>0 and d>=low and d<high then bounds[d]=true end
        end
    end
    local result={}
    for d in pairs(bounds) do result[#result+1]=d end
    table.sort(result)
    return result
end

-- Feats share geometry. Price every legal combination across the entire
-- routine before ordering objectives, then repeat with effective modifiers.
function variants(plan,t,ref,scenario)
    local f=plan.template
    local list={}
    for i,feat in ipairs(plan.choices[ref.key]) do
        local out=MCMStats.compare(plan.cache,plan.npc,ref,t,scenario,feat)
        local priced=(f.sneak==0 and out.base) or out
        local value=f.damage*priced.expected+f.effective*(priced.effective or 0)+f.kill*(priced.kill or 0)
        list[i]={outcome=out,feat=feat,index=i,value=f.nearest==1 and i or value}
    end
    if #list>1 then
        table.sort(list,function(a,b) return a.value>b.value or a.value==b.value and a.index<b.index end)
    end
    return list
end

local grades={{"none",0},{"partial",2},{"any",4}}
local function attacks(plan,t,ref,m)
    local f,n=plan.template,plan.npc
    local stationary=m.kind=="stationary"
    local step=m.kind=="step"
    if m.kind=="double" or (m.kind=="normal" and (ref.full or f.move==0))
        or t.distance>ref.max+2*m.budget+(ref.hasMelee and 5 or 0) then return end
    local seek=ref.hasMelee and #plan.partners>0 and not t.noFlank and
        (f.flank==1 or (f.sneak==1 and n.sneak))
    for _,d in ipairs(bands(plan,t,ref,m)) do
        for mask=seek and 1 or 0,0,-1 do
            local flank=mask==1
            for _,grade in ipairs(f.cover>0 and grades or {{"any",0}}) do
                local key=table.concat({t.id,ref.key,d,grade[2],mask},"/")
                local best=plan.prices[key]
                if not best then
                    best=variants(plan,t,ref,assumptions(ref,t,d,grade[2],flank))[1]
                    plan.prices[key]=best
                end
                local out=best.outcome
                local score=best.value
                    -f.near*t.distance/5+(ref.melee and f.melee or f.ranged)-f.cover*grade[2]
                if not out.unknown and not ref.melee and f.distance>0 then score=score-math.abs(d-f.distance)/5 end
                if m.kind=="normal" then
                    local risk=m.policy=="safe" and 0 or (m.fast~=nil and .5 or 1)
                    score=score-f.risk*risk
                    if t.distance<=ref.max and t.distance>=ref.profile.min then score=score-f.risk*2 end
                end
                -- Ties prefer no movement. Without usable stats keep a native
                -- stationary routine, or a normal single before an unpriced step.
                local rank=stationary and (ref.full and 1 or 2) or step and (ref.full and 3 or 4) or 5
                if out.unknown and step and f.nearest==0 then rank=6 end
                local goal=not out.unknown and not ref.melee and f.distance>0 and not stationary and "furthest" or "minimum"
                record(plan,t,ref,m,goal,score,rank,grade[1],flank,not ref.melee and d or nil,out)
            end
        end
    end
end

function build(plan)
    local f,n=plan.template,plan.npc
    plan.choices,plan.prices={},{}
    plan.slow=MCMAcrobatics.policy(plan,false)
    if f.fast==1 then plan.fast=MCMAcrobatics.policy(plan,true) end
    local movement=modes(plan)
    for _,ref in ipairs(n.attacks) do
        plan.choices[ref.key]=MCMFeats.alternatives(n,ref)
        if allowed(f,ref) then plan.profiles[#plan.profiles+1]=ref.profile end
    end
    for i,t in ipairs(plan.targets) do
        for _,ref in ipairs(n.attacks) do
            if allowed(f,ref) then
                local hypothetical={}
                plan.estimates[t.id.."/"..ref.key]=hypothetical
                for _,kind in ipairs({"normal","denied","touch","flank"}) do
                    local scenario={distance=t.distance}
                    scenario[kind]=true
                    hypothetical[kind]=MCMStats.compare(plan.cache,n,ref,t,scenario)
                end
                if f.charge==1 and ref.melee and not ref.full then
                    hypothetical.charge=MCMStats.compare(plan.cache,n,ref,t,{charge=true,denied=t.denied})
                end
                for _,m in ipairs(movement) do
                    attacks(plan,t,ref,m)
                    if f.approach==1 and (m.kind=="double" or (f.nearest==0 and m.kind=="normal")) then
                        local rank=m.kind=="double" and 7 or 8
                        record(plan,t,ref,m,"approach",-t.distance,rank)
                    end
                end
            end
        end
        if i==1 and f.away==1 then
            for _,m in ipairs(movement) do
                if m.kind=="normal" or m.kind=="double" then
                    record(plan,t,nil,m,"away",0,7)
                end
            end
        end
    end
    table.sort(plan.objectives,function(x,y)
        local a,b=plan.meta[x.id],plan.meta[y.id]
        if f.nearest==1 then
            if a.target~=b.target then return a.target.order<b.target.order end
        else
            if (a.rank>=7)~=(b.rank>=7) then return a.rank<7 end
            if a.score~=b.score then return a.score>b.score end
        end
        if a.rank~=b.rank then return a.rank<b.rank end
        return a.index<b.index
    end)
end
