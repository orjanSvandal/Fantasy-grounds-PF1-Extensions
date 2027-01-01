local memory={}
function clearHistory() memory={} end
function forget(id) memory[id]=nil end
function remember(a,success)
    if a and a.actor then memory[a.actor]=nil end
    if a and a.target then
        memory[a.actor]={target=a.target,family=a.family,success=success}
    end
end

function direct(f,out,b)
    if not out or out.unknown then return 0 end
    -- Price the five-HP capacity loss separately from actual weapon damage.
    local drain=5*(out.levels or 0)
    if f.rule==1 then return (out.expected+drain)/b end
    local p=out.kill or 0
    return (out.expected+drain+(out.effective-out.expected)*f.eff/100)/b+
        f.finish/100*p*math.min(1,p*100/f.knee)
end

local function spacing(plan,pos)
    local near,d
    for _,t in ipairs(plan.targets) do
        local dist=pos and PF1MapGeometry.measure(plan.npc.map,pos,t.id,"distance") or t.distance
        if dist and not t.state.blocked and (not d or dist<d) then d,near=dist,t end
    end
    if not near then return 0 end
    local x=math.max(0,d-(near.body.effective or 5))
    return x/(x+math.max(5,near.speed and near.state.speed or plan.npc.speed or 30))
end

local function style(plan,a)
    if not a.path then return 0 end
    local f=plan.template
    if f.style==2 then
        plan.initial=plan.initial or spacing(plan)
        local key=a.destination.x.."/"..a.destination.y
        plan.spacing=plan.spacing or {}
        if not plan.spacing[key] then plan.spacing[key]=spacing(plan,a.destination) end
        return plan.spacing[key]-plan.initial
    elseif f.style==1 then
        local v=plan.npc.speed or 30
        local cost=plan.meleeCosts[a.target]
        if not cost or cost<=0 or v==0 then return 0 end
        local left=math.max(0,cost-(a.distance or a.cost))
        if not (a.attack and a.attack.hasMelee or a.kind=="approach" and a.meleeGoal) then
            local t=plan.byID[a.target]
            local d=PF1MapGeometry.measure(plan.npc.map,{x=a.destination.x,y=a.destination.y,size=plan.npc.size},t.id,"distance")
            left=math.max(0,cost+(d or t.distance)-t.distance)
        end
        return v/(v+left)-v/(v+cost)
    end
    return 0
end

local function switch(plan,a)
    if not a.attack then return 0 end
    local m=memory[a.actor]
    local w=plan.engaged and not plan.inReach[a.target] and 1 or 0
    if m and plan.canHit[m.target] then
        if m.target~=a.target then w=w+1 end
        if m.success and plan.families[m.family] and m.family~=a.family then w=w+1 end
    end
    return w/3
end

function score(plan,a)
    local f,b=plan.template,plan.base
    local out=a.outcome
    local p=out and out.kill or 0
    local survive=1-(a.fall or 0)
    local directValue=direct(f,out,b)
    if out and not out.unknown and f.rule==0 then
        directValue=direct(f,{levels=(out.levels or 0)*survive,expected=out.expected*survive,effective=out.effective*survive,kill=p*survive},b)
    end
    a.direct=directValue*100
    -- Value recovery while a move is available. The discount reflects a
    -- future move saved and loss of the prone melee disadvantage.
    local risk=a.excess or 0
    if f.policy==0 and a.path and a.safe==false then risk=risk+100 end
    if a.stand then
        local recovery=50*survive-100*(a.fall or 0)
        risk=risk-recovery
    end
    if f.rule~=0 then return a.direct*survive-risk end
    a.switch=switch(plan,a)*f.persist
    a.position=style(plan,a)*f.position
    local ally,control,future=0,0,0
    if f.horizon>0 then
        ally=f.team*(a.ally or 0)*(a.special and 1 or (1-p))/b
        control=f.control*(a.control or 0)/b
        if f.horizon==2 then future=100*(a.futureValue or 0)/b end
    end
    local position=a.position
    if f.horizon>0 and a.defense then
        local gain=f.control*a.defense*(1-p)/b
        if gain*position>0 then position=math.abs(gain)>math.abs(position) and gain or position
        else position=position+gain end
    end
    if position*future>0 then
        if math.abs(position)>math.abs(future) then future=0 else position=0 end
    end
    a.teamPoints,a.controlPoints,a.futurePoints=ally,control,future
    return a.direct+survive*(position+ally+control+future)-f.protect*(a.loss or 0)-a.switch-risk
end

function better(plan,x,y)
    local f=plan.template
    if f.rule==2 then
        local d,e=plan.costs[x.target] or math.huge,plan.costs[y.target] or math.huge
        if d~=e then return d<e end
        if x.target~=y.target then return (x.target or "")<(y.target or "") end
        if plan.npc.state.stand and x.score~=y.score then return x.score>y.score end
        if x.rank~=y.rank then return x.rank<y.rank end
        if x.order~=y.order then return x.order<y.order end
    elseif x.score~=y.score then return x.score>y.score end
    if x.loss~=y.loss then return x.loss<y.loss end
    if x.attack and not y.attack then return true end
    if y.attack and not x.attack then return false end
    if x.kind=="approach" or y.kind=="approach" then
        if x.kind~=y.kind then return x.kind=="approach" end
        if x.routeCost~=y.routeCost then return x.routeCost<y.routeCost end
        if x.distance~=y.distance then return x.distance>y.distance end
    end
    if x.cost~=y.cost then return x.cost<y.cost end
    if x.rank~=y.rank then return x.rank<y.rank end
    return x.serial<y.serial
end

function select(plan)
    return plan.actions[1]
end
