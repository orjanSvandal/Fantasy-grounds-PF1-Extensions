-- Only the NPC evidence and activation lifetime belong here.
function inspect(n,feats)
    n.feats=feats:lower()
    local pw=PF1StatEffects
    if not n.bab and pw and pw.API_VERSION==1 and pw.evaluateNumber then
        n.bab=pw.evaluateNumber("[SOURCE.BAB]",{SOURCE=n.native})
    end
end

-- The native NPC parser guesses statmult from unadjusted damage thresholds.
-- Preserve it for native rolls. Determine PA role from the detached slot.
local secondary={wing=true,wings=true,hoof=true,hooves=true,tentacle=true,tentacles=true,["tail slap"]=true}
local two={greatsword=true,greataxe=true,earthbreaker=true,falchion=true,scythe=true,quarterstaff=true,
    greatclub=true,halberd=true,spear=true,["heavy flail"]=true,["earth breaker"]=true,["elven curve blade"]=true,
    longspear=true,glaive=true,guisarme=true,ranseur=true,bardiche=true,fauchard=true,
    ["spiked chain"]=true,["double axe"]=true,naginata=true,["lucerne hammer"]=true}
local light={dagger=true,kukri=true,handaxe=true,["short sword"]=true,shortsword=true,starknife=true,
    ["light mace"]=true,["light hammer"]=true,["light pick"]=true,sickle=true,sap=true,kama=true}
local versatile={longsword=true,["long sword"]=true,scimitar=true,battleaxe=true,warhammer=true,
    ["bastard sword"]=true,["dwarven waraxe"]=true,["heavy pick"]=true,["heavy mace"]=true,
    flail=true,morningstar=true,club=true,shortspear=true,["temple sword"]=true,katana=true}
local groups={
    ["light blades"]="|rapier|dagger|kukri|short sword|shortsword|starknife|",
    ["heavy blades"]="|longsword|bastard sword|greatsword|scimitar|falchion|",
    axes="|greataxe|battleaxe|handaxe|",spears="|spear|shortspear|longspear|",
    polearms="|glaive|halberd|guisarme|ranseur|bardiche|naginata|fauchard|"}
local function matches(group,name,natural)
    group=group:gsub("^%s+",""):gsub("%s+$",""):gsub("^blades,%s*(%a+)$","%1 blades")
    return group==name or group=="natural" and natural or groups[group] and groups[group]:find("|"..name.."|",1,true)
end

local function training(text,name,natural)
    local best=0
    for block in text:gmatch("weapon training%s*(%b())") do
        local list=block:sub(2,-2):gsub("blades,%s*(%a+)","%1 blades")
        for group,num in list:gmatch("([^,;]+)%s*%+%s*(%d+)") do
            if matches(group,name,natural) then best=math.max(best,tonumber(num)) end
        end
    end
    for group,num in text:gmatch("weapon training%s*%(([^)]+)%)%s*%+%s*(%d+)") do
        if matches(group,name,natural) then best=math.max(best,tonumber(num)) end
    end
    return best
end

local function evidence(n,ref,i,name,natural)
    local step=ref.steps[i]
    local a,d=step.attack,step.damage
    local clause=d and d.clauses and d.clauses[1]
    local printed=clause and tonumber(clause.modifier)
    local feats=n.feats or ""
    local label=a.label or ""
    local prefix=a.startpos and ref.line:sub(a.startpos) or ""
    local plus=tonumber(a.enhancement) or tonumber(label:match("^%s*%+(%d+)%s")) or
        tonumber(prefix:match("^%s*%+(%d+)%s")) or 0
    local regular,greater=false,false
    for key in feats:gsub("greater weapon specialization","greater_specialization"):gmatch("weapon specialization%s*%(([^)]+)%)") do
        if key==name then regular=true end
    end
    for key in feats:gmatch("greater weapon specialization%s*%(([^)]+)%)") do
        if key==name then greater=true end
    end
    local traits=n.training or feats
    if natural then
        local amulet=traits:match("%+(%d+)%s+amulet of mighty fists") or traits:match("amulet of mighty fists%s+%+(%d+)")
        plus=math.max(plus,tonumber(amulet) or 0)
    end
    local fixed=plus+(regular and 2 or 0)+(greater and 2 or 0)+training(traits,name,natural)
    local str=n.str
    if not str and n.strength and n.strength>0 then str=math.floor((n.strength-10)/2) end
    local stat=(a.damageStat or d and d.stat or ""):lower()
    if stat=="dexterity" or stat=="dex" or label:lower():find("%f[%a]agile%f[%A]") and feats:find("weapon finesse",1,true)
        or name=="rapier" and feats:find("fencing grace",1,true) then
        local dex=n.dex or (n.dexterity and math.floor((n.dexterity-10)/2))
        if dex and printed and printed-fixed==dex then return 2,"Dexterity damage" end
        return nil,"alternate damage ability"
    end
    if not printed or not str or str<=0 then return nil,"missing or nonpositive Strength evidence" end
    local net=printed-fixed
    local match
    for scale=1,3 do
        if math.floor(str*scale/2)==net then
            if match then return nil,"rounded tie" end
            match=scale
        end
    end
    return match,"printed "..printed.." less "..fixed.." known, STR "..str
end

local function identify(ref,i,component,paired,manufactured,off,double)
    local step,p=ref.steps[i],ref.profiles[i]
    local a=step.attack
    local label=(a.label or ""):lower()
    local name=p.name
    if p.type=="ranged" then return 2,nil,"ranged" end
    local natural=p.category=="natural" and name~="unarmed strike"
    if a.offhand or label:find("off[%s%-]?hand") then return 1,"offhand","explicit" end
    if a.secondary or label:find("secondary") then return 1,"secondary","explicit" end
    if a.twohanded or label:find("two[%s%-]?hand") then return 3,"mainhand","explicit" end
    local scale,why=component.match,component.why
    if natural then
        if not a.primary and manufactured then return 1,"secondary","with manufactured weapon" end
        if scale==3 then return 3,"primary",why end
        if not a.primary and (scale==1 or secondary[name] and scale~=2) then return 1,"secondary",why,not scale end
        return 2,"primary",why,not scale
    end
    if a.mainhand or label:find("main[%s%-]?hand") or label:find("one[%s%-]?hand") then return 2,"mainhand","explicit" end
    if two[name] and not paired then return 3,"mainhand","two-handed weapon" end
    if paired then
        if component==off then
            if scale==1 and not double then return 1,"offhand",why end
            return 1,"offhand",double and "Double Slice, paired weapons" or "paired weapons",true
        end
        return 2,"mainhand",why,scale~=2
    end
    if scale==3 and (versatile[name] or a.onehanded) and not a.light then
        return 3,"mainhand",why
    end
    return 2,"mainhand",why,scale~=2
end

function classify(n,ref)
    -- startpos identifies one printed component even for identical weapons.
    -- Repeated iterative bonuses share its evidence. Alternatives never mix.
    local components,slots,weapons={},{},{}
    local double=(n.feats or ""):find("double slice",1,true)
    local off,main,half
    for i,p in ipairs(ref.profiles) do
        local a=ref.steps[i].attack
        local pos=a.startpos or a
        local c=components[pos]
        if not c then
            c={name=p.name}
            components[pos]=c
            if p.type=="melee" then
                local natural=p.category=="natural"
                c.match,c.why=evidence(n,ref,i,p.name,natural)
                if not natural then
                    weapons[#weapons+1]=c
                    local label=(a.label or ""):lower()
                    if a.offhand or label:find("off[%s%-]?hand") then off=c end
                    if a.mainhand or label:find("main[%s%-]?hand") then main=c end
                    if c.match==1 and not double then half=c end
                end
            end
        end
        slots[i]=c
    end
    local first,other=weapons[1],weapons[2]
    local paired=#weapons==2 and (first.name~=other.name or off or main or half or double
        or (n.feats or ""):find("two[%s%-]weapon fighting"))
    if paired and not off then
        if main then off=main==first and other or first
        elseif half then off=half
        elseif light[first.name] and not light[other.name] then off=first
        else off=other end
    end
    for i,step in ipairs(ref.steps) do
        step.scale,step.role,step.evidence,step.uncertain=identify(ref,i,slots[i],paired,first,off,double)
    end
end

function multiplier(ref,i)
    local p,step=ref.profiles[i],ref.steps[i]
    local a=step.attack
    if a.touch and not p.firearm then return 0 end
    if p.type=="ranged" then return 2 end
    if a.offhand or a.secondary then return 1 end
    if step.scale then return step.scale end
    -- Legacy detached callers may supply only an explicit damage ratio.
    -- Native routines always have a classified scale above.
    local ratio=tonumber(step.damage and step.damage.statmult)
    if a.twohanded or ratio==1.5 then return 3 end
    return ratio==0.5 and 1 or 2
end

local labels={melee="Power Attack",ranged="Deadly Aim"}
function alternatives(n,ref)
    local list={{key=""}}
    if ref.web or not n.bab or n.bab<1 or not EffectManager or not EffectManager.addEffectByTable then return list end
    for _,kind in ipairs({"melee","ranged"}) do
        local name=labels[kind]
        if n.feats:find(name:lower(),1,true) and not n.effects:gsub("%s",""):find(name:lower():gsub("%s",""),1,true) then
            local lowest
            for i,p in ipairs(ref.profiles) do
                if p.type==kind and multiplier(ref,i)>0 then lowest=math.min(lowest or 3,multiplier(ref,i)) end
            end
            if lowest and lowest>0 then
                local prior=#list
                for j=1,prior do
                    local f=list[j]
                    local nextChoice={key=f.key=="" and name or f.key.." + "..name,melee=f.melee,ranged=f.ranged}
                    nextChoice[kind]=lowest
                    list[#list+1]=nextChoice
                end
            end
        end
    end
    return list
end

local keys={melee="powerAttack",ranged="deadlyAim"}

-- Cached on a source/target/mode snapshot. Precision defenses use CT facts
-- only. Auto Damage's optional manual concealment buttons are irrelevant.
local function facts(n,t,mode,fx)
    if fx.offense then return fx.offense end
    local f=n.native and PF1AutoDamageMechanics.snapshot(n.native,t and t.native,
        {mode=mode,precision=n.sneak~=nil,opportunity=fx.opportunity}) or {}
    f.conceal=fx.conceal or 0
    f.noPrecision=fx.noPrecision or f.noPrecision or false
    f.noFlank=fx.noFlank or f.noFlank or false
    f.denied=fx.denied or f.denied or false
    f.precision=fx.precision or f.precision or (n.effects or ""):match("sneak attack[^;]*;%s*dmg:")
    fx.offense=f
    return f
end

local function attackInfo(mode,scale,touch,firearm)
    return {mode=mode,powerAttackMultiplier=scale/2,touch=touch,firearm=firearm,
        role=mode=="melee" and (scale==1 and "secondary" or "primary") or nil}
end

function evaluate(n,ref,i,t,s,fx,choice,without,owned)
    local p,step=ref.profiles[i],ref.steps[i]
    local mode=p.type
    local f=facts(n,t,mode,fx)
    -- Scoped to one actor/target/filter snapshot, never a live dispatch.
    local cache,key
    if not owned then
        fx.mechanics=fx.mechanics or {}
        cache=fx.mechanics[step] or {}
        fx.mechanics[step]=cache
        key=table.concat({choice and choice[mode] or 0,s.touch and 1 or 0,s.flank and 1 or 0,
            s.denied and 1 or 0,without and 1 or 0,mode=="ranged" and (s.distance or "?") or 0},"/")
        if cache[key] then return cache[key] end
    end
    local requested={}
    local k=keys[mode]
    if choice and choice[mode] then requested[k]=true end
    if owned and owned[k] and not (f.represented and f.represented[k]) then
        -- The activation and dispatch may share a pre-write snapshot.
        local copy={}
        for key,v in pairs(f) do copy[key]=v end
        copy.represented={[k]=owned[k]}
        f=copy
    end
    local atk=attackInfo(mode,multiplier(ref,i),step.attack.touch or s.touch,p.firearm)
    atk.role=step.role or atk.role
    local sneak=n.sneak and not without
    local result=assert(PF1AutoDamageMechanics.evaluate({ruleset="PFRPG",facts=f,
        actor={bab=n.bab,requested=requested},attack=atk,
        geometry={distance=s.distance,flanking=s.flank,denied=s.denied,noFlank=t and t.noFlank},
        damage={clauses=step.damage and step.damage.clauses,existingPrecision=(ref.line or ""):lower():find("sneak")~=nil},
        sneakAttack={requested=sneak,available=sneak,dice=n.sneak}}))
    if cache then cache[key]=result end
    return result
end

function activate(n,a)
    local choice=a.feat
    if not choice or choice.key=="" or a.activated then return end
    assert(n.bab==a.bab,"BAB changed")
    a.activated={}
    for _,mode in ipairs({"melee","ranged"}) do
        local scale=choice[mode]
        if scale then
            local name,k=labels[mode],keys[mode]
            assert(n.feats:find(name:lower(),1,true) and not n.effects:gsub("%s",""):find(name:lower():gsub("%s",""),1,true),"Feat state changed")
            local result=assert(PF1AutoDamageMechanics.evaluate({ruleset="PFRPG",
                actor={bab=n.bab,requested={[k]=true}},attack=attackInfo(mode,scale)}))
            local value=result.mechanics[k]
            assert(value.active,"Offensive option unavailable")
            local text=string.format("%s; ATK: %d %s; DMG: %d %s",name,value.attack,mode,value.damage,mode)
            assert(EffectManager.addEffectByTable(n.native,{sName=text,nDuration=1,
                nInit=DB.getValue(DB.findNode(n.id),"initresult",0),sSource=n.id}),"Could not apply "..name)
            a.activated[k]={attack=value.attack,damage=value.damage,label=name:lower()}
        end
    end
end

function apply(n,a,ref,index,t,s,fx)
    if a.activated then
        for _,entry in pairs(a.activated) do assert(n.effects:find(entry.label,1,true),"Offensive feat removed") end
    end
    activate(n,a)
    local result=evaluate(n,ref,index,t,s or {},fx or {},a.feat,false,a.activated)
    local step=ref.steps[index]
    -- Send the aggregate for chat separately from the numerical delta.
    local key=keys[ref.profiles[index].type]
    local item=result.mechanics[key]
    step.offense=item.active and {[key]=item} or nil
    step.attack.modifier=step.attack.modifier+result.attack.modifier
    local clauses=step.damage and step.damage.clauses
    if clauses and clauses[1] then
        clauses[1].modifier=(clauses[1].modifier or 0)+result.damage.modifier
        if result.damage.precision then clauses[#clauses+1]=result.damage.precision end
    end
end

-- ATK (including a named numerical activation) already enters native CMB.
-- Only the unrepresented attack delta belongs on the grapple roll.
function maneuver(n,t,fx,choice,owned)
    local f=facts(n,t,"melee",fx)
    if owned and owned.powerAttack and not (f.represented and f.represented.powerAttack) then
        f.represented={powerAttack=owned.powerAttack}
    end
    local requested=choice and choice.melee and true or nil
    local key=requested and "requestedCMB" or "activeCMB"
    if not owned and fx[key] then return fx[key].attack.modifier,fx[key].mechanics end
    local value=assert(PF1AutoDamageMechanics.evaluate({ruleset="PFRPG",facts=f,
        actor={bab=n.bab,requested={powerAttack=requested}},
        attack={mode="melee",maneuver=true,powerAttackMultiplier=1}}))
    if not owned then fx[key]=value end
    return value.attack.modifier,value.mechanics
end
