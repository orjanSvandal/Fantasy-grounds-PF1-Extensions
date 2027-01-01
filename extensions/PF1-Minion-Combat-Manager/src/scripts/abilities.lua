-- Host-local ability registry. Printed feats never expand the parser output.
local rules={}
local function register(key,scope,read)
    rules[#rules+1]={key=key,scope=scope,read=read}
end
local vitalNames={"Vital Strike","Improved Vital Strike","Greater Vital Strike"}
register("grab","natural hit",function(n,f,text)
    return text:match("%f[%a]grab%f[%A]")~=nil or f["improved grab"]
end)
register("pounce","charge",function(n,f,text)
    return text:find("%f[%a]pounce%f[%A]")~=nil
end)
-- Manual declaration and Geo-confirmed movement share the same effects.
function beginCharge(n)
    assert(EffectManager.addEffectByTable(n.native,{sName="Charge; AC: -2",
        sSource=n.id,nDuration=1,nInit=n.init or 0}),"Cannot apply Charge penalty")
end

function chargeAttack(step)
    step.attack.modifier=step.attack.modifier+2
end

register("constrict","grapple check",function(n,f,text)
    local clause=text:match("%f[%a]constrict%s*(%b())")
    if not clause then return end
    local count,sides,bonus,kind=clause:gsub("%s+",""):match("^%((%d*)d(%d+)([+-]?%d*)(%a*)%)$")
    if not count or bonus=="+" or bonus=="-" or (kind~="" and kind~="bludgeoning" and kind~="slashing" and kind~="piercing") then return end
    count=tonumber(count) or 1
    if count<1 or count>40 or tonumber(sides)<2 or tonumber(sides)>100 then return end
    local dice={}
    for i=1,count do dice[i]="d"..sides end
    return {label="Constrict",range="M",clauses={{dice=dice,modifier=tonumber(bonus) or 0,
        dmgtype=kind=="" and "bludgeoning" or kind,mult=1}}}
end)
register("rake","grapple or pounce",function(n,f,text)
    local bonus,damage=text:match("%f[%a]rake%s*%(%s*2%s+claws%s+([+-]%d+)%s*,%s*(%d*d%d+[+-]?%d*)%s*%)")
    if bonus then return "2 claws "..bonus.." melee ("..damage..")" end
end)
register("vital","Attack action",function(n,f)
    local b=n.bab or 0
    if b<6 or not f["vital strike"] then return end
    if b<11 or not f["improved vital strike"] then return 1 end
    return b>=16 and f["greater vital strike"] and 3 or 2
end)
register("devastating","damage",function(n,f,text,r)
    if r.vital and f["devastating strike"] and n.bab>=9 then return 2*r.vital end
end)
-- The printed feat is authoritative, including class-granted bonus feats.
register("rapid","ranged full attack",function(n,f)
    return f["rapid shot"]==true
end)
register("manyshot","first bow attack of a full attack",function(n,f)
    return f.manyshot==true
end)
register("gap","full attack",function(n,f)
    return f["hammer the gap"] and (n.bab or 0)>=6
end)
register("tw","round",function(n,f)
    if f["two weapon rend"] and (n.bab or 0)>=11 and n.str and (not n.dexterity or n.dexterity>=17)
        and f["double slice"] and f["two weapon fighting"] and f["improved two weapon fighting"] then
        return {name="Two-Weapon Rend",count=1,sides=10,mod=math.floor(1.5*n.str)}
    end
end)
register("rend","round",function(n,f,text)
    if not text:find("rend",1,true) then return end
    text=text:gsub("−","-"):gsub("\194\160"," "):gsub("%s+"," "):gsub("rend %(ex%)","rend"):gsub("([+-]) (%d)","%1%2")
    local need,kind,count,sides,mod=text:match("%f[%a]rend%s*%(%s*(%d+)%s+([%a ]-)%s*[,;]%s*(%d*)d(%d+)%s*([+-]?%d*)%s*%)")
    if need and tonumber(need)>=2 and tonumber(need)<=8 and tonumber(sides)>=2 and tonumber(sides)<=100
        and (tonumber(count) or 1)<=30 then
        return {name="Rend",kind=MCMWeapons.naturalKind(kind) or kind:gsub("s$",""),need=tonumber(need),count=tonumber(count) or 1,sides=tonumber(sides),mod=tonumber(mod) or 0}
    end
end)

register("fury","round",function(n,f,text,r)
    if r.rend and f["rending fury"] and (n.bab or 0)>=6 and r.rend.need%2==0 then
        r.rend.need=r.rend.need/2
        r.rend.extra=f["improved rending fury"] and n.bab>=9
        return true
    end
end)
local history,cache,epoch,revision={},{},0,{}
local function round() return DB.getValue("combattracker.round",0) or 0 end
function supportsResults()
    return PF1AutoDamage and PF1AutoDamage.npcVerdictVersion and PF1AutoDamage.npcVerdictVersion()==1
end

local function recognize(n,text)
    local f={}
    for feat in (n.feats or ""):lower():gsub("%-"," "):gmatch("[^,;\n]+") do
        f[feat:gsub("%b()",""):gsub("%s+"," "):match("^%s*(.-)%s*$")]=true
    end
    local r={}
    for _,rule in ipairs(rules) do r[rule.key]=rule.read(n,f,text,r) end
    return r
end

function inspect(n,text)
    local key=table.concat({n.feats or "",n.bab or "",n.str or "",n.dexterity or "",text},"/")
    local old=cache[n.id]
    if not old or old.key~=key then
        old={key=key,value=recognize(n,text)}
        cache[n.id]=old
    end
    n.abilities=old.value
    n.track=supportsResults() and (old.value.rend or old.value.tw or old.value.gap) or nil
    n.historyKey=n.track and (key.."/"..round().."/"..epoch.."/"..(revision[n.id] or 0)) or text
end

-- Activation-scoped streaks end at a turn boundary. Round receipts survive.
local opening
function startTurn(node)
    opening=nil
    if node and DB.getChildList then
        for _,fx in ipairs(DB.getChildList(node,"effects")) do
            if DB.getValue(fx,"label","")=="Grappled" and DB.getValue(fx,"isactive",1)==1 then
                local actor=DB.getPath(node)
                local target=DB.getValue(node,"mcm.holding","")
                if target=="" then target=DB.getValue(fx,"source_name","") end
                if target~="" and DB.findNode(target) then
                    if opening then opening=nil; break end
                    local peer
                    for _,other in ipairs(DB.getChildList(DB.findNode(target),"effects")) do
                        if DB.getValue(other,"label","")=="Grappled" and DB.getValue(other,"isactive",1)==1 then
                            if peer then peer=nil; break end
                            peer=DB.getPath(other)
                        end
                    end
                    if peer then opening={actor=actor,target=target,path=DB.getPath(fx),peer=peer} end
                end
            end
        end
    end
    for _,h in pairs(history) do h.last,h.streak=nil,0 end
end

function heldAtStart(n,t)
    local node=DB.findNode(n.id)
    return opening and opening.actor==n.id and opening.target==t.id and MCMResolve.held(n,t)
        and DB.getValue(node,"mcm.grip","")==opening.path and DB.getValue(node,"mcm.held","")==opening.peer
end

function rakeReady(n,t,claim)
    if not opening or not n.grappleRake or n.state.conditions.Pinned or n.state.blocked or n.state.conditions.Nauseated
        or opening.actor~=n.id or opening.target~=t.id then return false end
    local path=opening.path
    local pair=MCMResolve.controller(t,n)
    local node=DB.findNode(n.id)
    if not (pair and pair.victim==path and pair.grip==opening.peer or
        MCMResolve.held(n,t) and DB.getValue(node,"mcm.grip","")==path and
        DB.getValue(node,"mcm.held","")==opening.peer) then return false end
    if claim then opening=nil end
    return true
end

function forget(id)
    if opening and (opening.actor==id or opening.target==id) then opening=nil end
    history[id],cache[id]=nil,nil
    revision[id]=(revision[id] or 0)+1
    for _,h in pairs(history) do
        h.targets[id]=nil
        if h.last==id then h.last,h.streak=nil,0 end
    end
end

function clear()
    opening=nil
    history,cache,epoch,revision={},{},epoch+1,{}
end

function vital(n,r)
    local tier=n.abilities and n.abilities.vital
    if not tier or r.full or #r.steps~=1 or r.onlySlot or (r.line or ""):lower():find("vital strike") then return end
    local a=r.steps[1].attack
    if a.bOpportunity or a.opportunity or a.cm or a.spell or a.charge then return end
    local d=r.steps[1].damage
    local base=d and d.clauses and d.clauses[1]
    if base and base.dice and #base.dice>0 and not r.steps[1].attack.touch then return tier,vitalNames[tier] end
end

function choices(n,r,list,target)
    local tier,name=vital(n,r)
    if tier then
        local size=#list
        for i=1,size do
            local v=list[i]
            list[#list+1]={key=v.key=="" and name or v.key.." + "..name,melee=v.melee,ranged=v.ranged,vital=tier}
        end
    end
    if MCMActive.canStun(n,r) and (not target or MCMActive.eligible(target,n)) then
        local slot=MCMActive.stunSlot(r)
        for i=1,#list do
            local v=list[i]
            local label="Stunning Fist"..(#r.steps>1 and (" #"..slot) or "")
            list[#list+1]={key=v.key=="" and label or v.key.." + "..label,
                melee=v.melee,ranged=v.ranged,vital=v.vital,stun=true,stunSlot=slot}
        end
    end
    return list
end

-- A compact state shared by the probability branches and actual receipts.
-- Every state transition is pure. Only record() commits a resolved outcome.
function initial(n,target)
    local h=history[n.id]
    if not h or h.round~=round() then return {hits=0,hand=0,streak=0} end
    local prior=h.targets[target]
    return {hits=prior and prior.hits or 0,hand=prior and prior.hand or 0,
        streak=h.last==target and h.streak or 0,rend=h.rend,tw=h.tw}
end

function stateKey(h)
    return table.concat({h.hits,h.hand,h.streak,h.rend and 1 or 0,h.tw and 1 or 0,h.prone and 1 or 0,h.grip and 1 or 0},".")
end

function transition(n,r,i,h,hit)
    local a=n.abilities
    local p,step=r.profiles[i],r.steps[i]
    local nextState={grip=h.grip,prone=h.prone,hits=h.hits,hand=h.hand,streak=0,rend=h.rend,tw=h.tw}
    if not hit then return nextState end
    local rider
    if a.gap and r.full then nextState.streak=h.streak+1 end
    if p.category=="natural" and a.rend and not h.rend and MCMWeapons.naturalKind(p.name)==a.rend.kind then
        nextState.hits=h.hits+1
        if nextState.hits>=a.rend.need then
            nextState.rend,rider=true,a.rend
        end
    elseif a.tw and not h.tw and p.type=="melee" and p.category~="natural" and
        (step.role=="mainhand" or step.role=="offhand") then
        local hand=step.role=="mainhand" and 1 or 2
        if h.hand~=0 and h.hand~=hand then nextState.tw,rider=true,a.tw end
        nextState.hand=hand
    end
    return nextState,rider,a.gap and r.full and h.streak or 0
end

function clause(base,tier,rider)
    local c={dmgtype=base.dmgtype or "",mult=1,dice={},modifier=rider and rider.mod or 0}
    if rider then
        for j=1,rider.count do c.dice[j]="d"..rider.sides end
        if rider.extra then c.dice[#c.dice+1]="d6" end
    else
        for j=1,tier do
            for _,die in ipairs(base.dice) do c.dice[#c.dice+1]=die end
        end
    end
    return c
end

-- Mark the original slot before Haste copies or maneuver substitutions.
-- Never transfer the arrow after a miss or a replaced slot.
function bowSlot(n,r)
    if not (r.full and n.abilities and n.abilities.manyshot) then return end
    for i,p in ipairs(r.profiles) do
        local name=(p.name or ""):gsub("^composite ","")
        if p.type=="ranged" and (name=="longbow" or name=="shortbow" or name=="bow") then
            local step=r.steps[i]
            local a=step.attack
            if step.grant or a.opportunity or a.bOpportunity or a.cm or a.spell or a.charge or a.manyshot then return end
            local text=(r.line or ""):lower()
            if text:find("%sor%s") then
                local d=step.damage or {}
                text=((a.label or "").." "..text:sub(d.startpos or 1,d.endpos or 0)):lower()
            end
            if text:find("%f[%a]manyshot%f[%A]") or text:find("%f[%d]2%s+arrows?%f[%A]") or text:find("two arrows") then return end
            for _,link in ipairs(step.extraDamage or {}) do
                if not link.damage and not link.critical and link.application~="combined" and not link.weaponDamage then return end
            end
            if step.damage and step.damage.clauses and step.damage.clauses[1] then return i end
            return
        end
    end
end

function arrow(step,clean)
    local api=PF1AutoDamageMechanics
    assert(api and api.extraDamageVersion==1 and api.damageApplications,"Manyshot requires Auto Damage 1.9.0")
    local links={}
    for i,v in ipairs(step.extraDamage or {}) do links[i]=v end
    links[#links+1]={application="separate",critical=false,weaponDamage=clean}
    return links
end

function prepare(n,target,r,i,choice)
    local step=r.steps[i]
    local clauses=step.damage and step.damage.clauses
    local tier=choice and choice.vital
    if tier then
        assert(tier==vital(n,r),"Vital Strike eligibility changed")
        clauses[#clauses+1]=clause(clauses[1],tier)
        clauses[1].modifier=(clauses[1].modifier or 0)+(n.abilities.devastating or 0)
    end
    if i==r.manyshot then
        assert(not tier and r.full and not step.grant,"Invalid Manyshot slot")
        -- Snapshot before hit-only riders. Auto Damage removes precision.
        step.extraDamage=arrow(step,n.track and PF1AutoDamageRecords.copy(step.damage) or nil)
    end
    if not n.track or not (clauses and clauses[1]) and step.noWeaponDamage then return end
    assert(clauses and clauses[1],"Missing damage for hit-dependent ability")
    local h=initial(n,target)
    local success,rider,gap=transition(n,r,i,h,true)
    if rider then
        local bonus=clause(clauses[1],nil,rider)
        if rider==n.abilities.rend and PF1AutoDamageMechanics.extraDamageVersion==1 then
            -- Hit-only damage belongs to this attempt, not to the underlying
            -- weapon (which a reaction can replay). Keep one DR application.
            step.extraDamage=step.extraDamage or {}
            table.insert(step.extraDamage,{application="combined",critical=false,
                damage={label=rider.name,clauses={bonus}}})
        else
            clauses[#clauses+1]=bonus
        end
        step.damage.label=(step.damage.label or step.label or "").." + "..rider.name
    end
    if gap>0 then clauses[1].modifier=(clauses[1].modifier or 0)+gap end
    return {actor=n.id,target=target,slot=i,role=step.role,weapon=r.profiles[i].name,round=round(),
        rend=n.abilities.rend,epoch=epoch,revision=revision[n.id],success=success,miss=transition(n,r,i,h,false)}
end

function record(p,id,result)
    if not p then return true end
    if p.used or not id or not result or type(result.hit)~="boolean" or p.round~=round() or p.epoch~=epoch or p.revision~=revision[p.actor] then return false end
    local h=history[p.actor]
    if not h or h.round~=p.round then h={round=p.round,targets={},contexts={}}; history[p.actor]=h end
    if h.contexts[id] then return false end
    p.used=true
    local state=result.hit and p.success or p.miss
    if p.rend and MCMTurn and MCMTurn.debugEnabled and MCMTurn.debugEnabled() then
        Debug.console("MCM Rend",id,p.actor,p.target,p.round,p.weapon,result.hit,p.rend.kind,
            state.hits,p.rend.need,state.rend and "spent" or "pending",result.damageApplied)
    end
    h.contexts[id]={target=p.target,weapon=p.weapon,role=p.role,slot=p.slot,hit=result.hit,critical=result.critical,damageApplied=result.damageApplied}
    h.targets[p.target]=state
    h.last,h.streak,h.rend,h.tw=p.target,state.streak,state.rend,state.tw
    revision[p.actor]=(revision[p.actor] or 0)+1
    return true
end

-- A single attack can identify the off-hand weapon from an unambiguous
-- paired routine. Never infer a two-handed grip across alternatives.
function bind(n)
    local roles={}
    for _,r in ipairs(n.attacks) do
        if r.full then
            for i,p in ipairs(r.profiles) do
                local role=r.steps[i].role
                if role=="mainhand" or role=="offhand" then
                    if roles[p.name] and roles[p.name]~=role then roles[p.name]="mixed"
                    else roles[p.name]=role end
                end
            end
        end
    end
    for _,r in ipairs(n.attacks) do
        local step=r.steps[1]
        if not r.full and roles[r.profiles[1].name]=="offhand" and step.evidence~="explicit" and n.abilities.tw then
            step.role,step.scale,step.evidence="offhand",1,"paired full routine"
        end
    end
    -- Use the printed Rake clause, parsed and copied by the normal providers.
    -- Restrict to natural attacks with matching reach, no extra printed claws.
    local line=n.abilities.rake
    if not line then return end
    if not n.abilities.pounce and not (n.state and n.state.bound) then return end
    local parsed=PF1AutoDamageRecords.npcChoices(n.native,line)
    if #parsed~=1 or #parsed[1].steps~=2 then return end
    local extra=MCMWeapons.routine(n,parsed[1],line,"grapple-rake")
    if not extra or not extra.steps[1].damage or extra.profiles[1].category~="natural" then return end
    extra.freeRake,extra.full,extra.originalCount=true,false,2
    for _,step in ipairs(extra.steps) do step.rake=true end
    if n.state and n.state.bound then n.grappleRake=extra end
    if not n.abilities.pounce then return end
    n.rakes={}
    for _,r in ipairs(n.attacks) do
        local count,ok=0,r.full and r.melee and not r.line:lower():find("rake")
        for i,p in ipairs(r.profiles) do
            if p.category~="natural" or p.max~=n.reach then ok=false end
            if not r.steps[i].grant and p.name:match("^claws?$") then count=count+1 end
        end
        if ok and count<=2 then
            local key=r.key.."/rake"
            local extra=MCMWeapons.routine(n,parsed[1],line,key)
            if extra and extra.steps[1].damage and extra.profiles[1].category=="natural" then
                local v=PF1AutoDamageRecords.copy(r)
                v.key,v.profile.id,v.rake,v.label=key,key,true,r.label.." + Rake"
                for i,step in ipairs(extra.steps) do
                    local slot=v.originalCount+i
                    step.original,step.rake=slot,true
                    table.insert(v.steps,slot,step)
                    table.insert(v.profiles,slot,extra.profiles[i])
                end
                v.originalCount=v.originalCount+2
                if v.haste then v.haste=v.haste+2 end
                r.rakeVariant=true
                n.rakes[#n.rakes+1]=v
            end
        end
    end
end
