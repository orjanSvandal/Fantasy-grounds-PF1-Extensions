-- Only the NPC evidence and activation lifetime belong here.
function inspect(n,feats)
    n.feats=feats:lower()
    local pw=PF1StatEffects
    if not n.bab and pw and pw.API_VERSION==1 and pw.evaluateNumber then
        n.bab=pw.evaluateNumber("[SOURCE.BAB]",{SOURCE=n.native})
    end
end

local secondary={wing=true,wings=true,hoof=true,hooves=true,tentacle=true,tentacles=true,["tail slap"]=true}
local two={greatsword=true,greataxe=true,earthbreaker=true,falchion=true,scythe=true,quarterstaff=true,
    greatclub=true,halberd=true,spear=true,["heavy flail"]=true,["earth breaker"]=true,["elven curve blade"]=true}
function multiplier(ref,i)
    local p,a=ref.profiles[i],ref.steps[i].attack
    local label=(a.label or ""):lower()
    if a.touch and not p.firearm then return 0 end
    if p.type=="ranged" then return 2 end
    if a.offhand or a.secondary or label:find("off[%s%-]?hand") or label:find("secondary") then return 1 end
    if a.twohanded or label:find("two[%s%-]?hand") then return 3 end
    local ratio=tonumber(ref.steps[i].damage and ref.steps[i].damage.statmult)
    if ratio==1.5 then return 3 end
    if ratio==.5 then return 1 end
    if p.category=="natural" then
        if a.primary then return 2 end
        for _,other in ipairs(ref.profiles) do
            if other.type=="melee" and other.category~="natural" then return 1 end
        end
        if secondary[p.name] then return 1 end
        return 2
    end
    if two[p.name] then return 3 end
    return 2
end

local labels={melee="Power Attack",ranged="Deadly Aim"}
function alternatives(n,ref)
    local list={{key=""}}
    if not n.bab or n.bab<1 or not EffectManager or not EffectManager.addEffectByTable then return list end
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
