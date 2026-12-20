-- A distribution maps integer damage to probability. Keep means uncapped
-- and combine only the surviving HP buckets plus one absorbing defeat bucket.
local function combine(left,right,cap)
    local out={}
    for x,p in pairs(left) do
        if x>=cap then out[cap]=(out[cap] or 0)+p
        else
            for y,q in pairs(right) do
                local z=math.min(x+y,cap)
                out[z]=(out[z] or 0)+p*q
            end
        end
    end
    return out
end

local function mean(d)
    local sum=0
    for x,p in pairs(d) do sum=sum+x*p end
    return sum
end

local function dice(cache,terms)
    table.sort(terms)
    local key=table.concat(terms,",")
    if cache[key] then return cache[key] end
    local dist={[0]=1}
    local width=0
    for _,sides in ipairs(terms) do
        if sides<2 or sides>100 or width+sides>2000 then return end
        local nextDist,sum={},0
        for x=1,width+sides do
            sum=sum+(dist[x-1] or 0)-(dist[x-sides-1] or 0)
            if sum>0 then nextDist[x]=sum/sides end
        end
        dist,width=nextDist,width+sides
    end
    cache[key]=dist
    return dist
end

local function damage(cache,step,crit,extra,t)
    local groups={}
    for i,c in ipairs(step.damage.clauses) do
        local kind=(c.dmgtype or ""):lower()
        local group="physical"
        for _,element in ipairs({"acid","cold","electricity","fire","sonic","force","positive","negative"}) do
            if kind:find("%f[%a]"..element.."%f[%A]") and not (element=="cold" and kind:find("cold iron")) then group=element; break end
        end
        local g=groups[group] or {terms={},mod=0}
        groups[group]=g
        local times=crit and (tonumber(c.mult) or (i==1 and 2 or 1)) or 1
        if times<1 or times>10 or (not c.modifier and not c.dice) then return end
        g.mod=g.mod+times*(tonumber(c.modifier) or 0)
        for _,die in ipairs(c.dice or {}) do
            local sides=tonumber(((type(die)=="table" and die.type or die) or ""):match("^d(%d+)$"))
            if not sides then return end
            for j=1,times do g.terms[#g.terms+1]=sides end
        end
        if i==1 then
            g.main=true
            if extra then for j=1,extra.count do g.terms[#g.terms+1]=extra.sides end end
        end
    end
    local all={[0]=1}
    for k,g in pairs(groups) do
        local dr=k=="physical" and t.dr or (t.resist or {})[k]
        local roll=dice(cache,g.terms)
        if not roll then return end
        local adjusted={}
        for x,p in pairs(roll) do
            local y=math.max(0,math.max(g.main and 1 or 0,x+g.mod)-(dr or 0))
            adjusted[y]=(adjusted[y] or 0)+p
        end
        all=combine(all,adjusted,math.huge)
    end
    return all
end

function precision(n,ref,i,t,s)
    if not n.sneak or t.noPrecision or (t.conceal or 0)>0 then return false end
    local ranged=ref.profiles[i].type=="ranged"
    if ranged and (not s.distance or s.distance>30) then return false end
    if not (s.denied or (not ranged and s.flank and not t.noFlank)) then return false end
    local step=ref.steps[i]
    local clauses=step.damage and step.damage.clauses
    if not clauses or not clauses[1] or ref.line:lower():find("sneak") or
        (n.effects or ""):find("sneak") or (n.effects or ""):find("dmg:") then return false,true end
    for i,c in ipairs(clauses) do
        local kind=(c.dmgtype or ""):lower()
        local ambiguous=i>1 and #(c.dice or {})>0 and (kind=="" or kind==(clauses[1].dmgtype or ""):lower())
        if kind:find("precision") or ambiguous then return false,true end
    end
    return true
end

local function add(dist,d,p)
    for x,q in pairs(d) do dist[x]=(dist[x] or 0)+p*q end
end

local function component(ctx,n,ref,t,i,s,bonus)
    local step=ref.steps[i]
    local a=step.attack
    local ac=t.ac
    if a.touch or s.touch then ac=t.touch
    elseif s.denied then ac=t.flat end
    local modifier=tonumber(a.modifier)
    local flank=s.flank and not t.noFlank and ref.profiles[i].type=="melee"
    local adjust=(flank and 2 or 0)+(s.penalty or 0)-(s.cover or 0)+(s.charge and 2 or 0)
    local key=table.concat({ref.key,t.id,i,tostring(ac),adjust,bonus and 1 or 0},"/")
    if ctx.parts[key] then return ctx.parts[key] end
    if not ac or not modifier or not (step.damage and step.damage.clauses and step.damage.clauses[1]) then return end
    local hit=math.min(.95,math.max(.05,(21+modifier+adjust-ac)/20))
    local threat=math.min(hit,(21-(tonumber(a.crit) or 20))/20)
    local confirmed=t.noCrit and 0 or threat*hit
    local visible=1-(t.conceal or 0)
    local normal=damage(ctx.dice,step,false,bonus and n.sneak,t)
    local critical=damage(ctx.dice,step,true,bonus and n.sneak,t)
    if not normal or not critical then return end
    local d={[0]=1-hit*visible}
    add(d,normal,(hit-confirmed)*visible)
    add(d,critical,confirmed*visible)
    local c={hit=hit*visible,critical=confirmed*visible,damage=d,mean=mean(d),sneak=bonus,adjust=adjust}
    ctx.parts[key]=c
    return c
end

function evaluate(ctx,n,ref,t,scenarios,without)
    ctx.dice,ctx.parts=ctx.dice or {},ctx.parts or {}
    local cap=t.hp or math.huge
    local out={components={},distribution={[0]=1},expected=0,partial=t.partial or not t.hp or (n.effects or "")~=""}
    for i=1,#ref.steps do
        local s=scenarios[i] or scenarios
        local bonus,ambiguous=precision(n,ref,i,t,s)
        if ambiguous then out.partial=true; out.ambiguous=true end
        bonus=bonus and not without
        local c=component(ctx,n,ref,t,i,s,bonus)
        if not c then out.unknown=true; out.partial=true; return out end
        out.components[i]=c
        out.sneak=out.sneak or bonus
        out.expected=out.expected+c.mean
        out.distribution=combine(out.distribution,c.damage,cap)
    end
    out.effective=mean(out.distribution)
    out.kill=t.hp and (out.distribution[cap] or 0)
    return out
end

function compare(ctx,n,ref,t,scenarios)
    ctx.outcomes=ctx.outcomes or {}
    local parts={ref.key,t.id}
    for i,p in ipairs(ref.profiles) do
        local s=scenarios[i] or scenarios
        parts[#parts+1]=table.concat({s.denied and 1 or 0,s.touch and 1 or 0,s.flank and 1 or 0,
            s.charge and 1 or 0,s.cover or 0,s.penalty or 0,
            p.type=="ranged" and s.distance and s.distance<=30 and 1 or 0},",")
    end
    local key=table.concat(parts,"/")
    if ctx.outcomes[key] then return ctx.outcomes[key] end
    local outcome=evaluate(ctx,n,ref,t,scenarios)
    if n.sneak and outcome.sneak then outcome.base=evaluate(ctx,n,ref,t,scenarios,true) end
    ctx.outcomes[key]=outcome
    return outcome
end
