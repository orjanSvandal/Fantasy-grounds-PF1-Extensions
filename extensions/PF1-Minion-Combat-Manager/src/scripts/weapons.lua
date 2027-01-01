-- Adapt native CT components to Geo profiles. Geo owns all ranged data.
-- Its ranged catalogue does not describe melee reach or natural attacks.
local catalog={}
local function names(list)
    return list:gmatch("[^|]+")
end
local function register(list,values)
    for name in names(list) do
        local data=catalog[name] or {}
        for k,v in pairs(values) do data[k]=v end
        catalog[name]=data
    end
end
local aliases={["long spear"]="longspear",["short spear"]="shortspear",
    ["hammer lucerne"]="lucerne hammer",["axe dwarven long"]="dwarven longaxe"}
local modifiers={}
local initialized=false

-- FGU may not expose Lua globals until after script loading.
local function initializeCatalog()
    register("glaive|longspear|guisarme|lance|ranseur|bardiche|bec de corbin|bill|double chained kama|flying blade|glaive guisarme|hooked lance|horsechopper|kusarigama|kyoketsu shoge|lucerne hammer|mancatcher|meteor hammer|naginata|rhomphaia|tepoztopilli|tri point double edged sword|fauchard|dwarven longhammer|dwarven longaxe|branched spear|boarding pike|longaxe|longhammer|elven branched spear|gill hook|dwarven giant sticker",{reach=true})
    register("whip|scorpion whip",{reach=true,adjacent=true,fixed=15,provokes=true})
    register("bite|claw|claws|gore|slam|slams|sting|stings|talon|talons|tentacle|tentacles|tail slap|wing|wings|hoof|hooves|pincer|pincers|tendril|tongue|tail spike|vine|quills|rake|rakes|unarmed strike",{natural=true})
    for key in ("mwk masterwork mastercrafted adamantine mithral silver silvered alchemical darkwood cold iron steel magical magic flaming frost shocking corrosive holy unholy keen returning seeking distance ghost touch bane vicious agile brilliant energy burst thundering oversized large medium small tiny huge colossal gargantuan melee ranged thrown projectile"):gmatch("%S+") do
        modifiers[key]=true
    end
    initialized=true
end

function normalize(label)
    if not initialized then initializeCatalog() end
    local text=label:lower():gsub("%b()"," "):gsub("%b[]"," "):gsub("[%+%-]%d+"," "):gsub("[^%a]+"," ")
    local words={}
    for w in text:gmatch("%a+") do words[#words+1]=w end
    local out={}
    for _,w in ipairs(words) do
        if not modifiers[w] then out[#out+1]=w end
    end
    local raw=table.concat(words," ")
    if raw:find("%f[%a]unarmed strikes?%f[%A]") then return "unarmed strike" end
    local key=table.concat(out," ")
    if catalog[raw] then return raw end
    return aliases[key] or key
end

local function ranged(npc,attack,line,rock)
    local label=attack.label or ""
    -- Preserve the exact label for native weaponlist matching. The shared
    -- parser can leave an explicit increment outside the attack span.
    local tail=line:sub(attack.endpos or #line+1):lower()
    local increment=attack.rangeincrement or attack.rangeIncrement or
        tail:match("^%s*[,;]?%s*range%s+increment%s*:?%s*(%d+)%s*ft")
    local input={name=label,increment=tonumber(increment),increments=tonumber(attack.increments),kind=attack.kind}
    if rock then
        input.increment=npc.rockIncrement or input.increment
        input.kind,input.increments="thrown",5
    end
    local key=table.concat({label,tostring(input.increment),tostring(input.increments),input.kind or ""},"/")
    npc.weapons=npc.weapons or {}
    local w=npc.weapons[key]
    if not w then
        local why
        w,why=PF1MapGeometry.rangedWeapon(input,npc.id)
        if not w then
            local hint=rock and " (check Special Attacks for rock throwing (X ft.))" or ""
            return nil,"Ranged "..label.." - "..tostring(why)..hint
        end
        npc.weapons[key]=w
    end
    -- An explicit increment with no documented maximum proves only one band.
    return {name=w.name,category=w.kind,firearm=w.firearm,type="ranged",increment=w.increment,
        increments=w.increments or 1,maxRange=w.maxRange or w.increment,provokes=true,
        weapon=input,weaponKey=key,explicitRange=input.increment~=nil}
end

function shot(cache,n,t,p,pos)
    local moved=pos and (pos.x~=n.x or pos.y~=n.y)
    local key=table.concat({t.id,p.weaponKey,moved and pos.x or n.x,moved and pos.y or n.y},"/")
    cache.shots=cache.shots or {}
    if not cache.shots[key] then
        local opt=moved and {position=pos} or {}
        cache.shots[key]=assert(PF1MapGeometry.rangedAttack(n.id,t.id,p.weapon,opt))
    end
    return cache.shots[key]
end

function usable(shot)
    return shot.inRange==true or (shot.inRange==nil and shot.band==1)
end

-- Match complete natural names only. "Left claw" is a claw, "claw blade" is not.
local anatomical={left=true,right=true,front=true,rear=true,fore=true,hind=true,primary=true,secondary=true}
function naturalKind(name)
    if not initialized then initializeCatalog() end
    name=name:gsub(" attacks?$","")
    while anatomical[name:match("^%a+")] do name=name:gsub("^%a+%s*","") end
    local singular=name=="hooves" and "hoof" or name:gsub("s$","")
    if catalog[singular] and catalog[singular].natural then return singular end
    if catalog[name] and catalog[name].natural then return name end
end

function classify(npc,attack,line)
    local label=(attack.label or ""):lower()
    local name=normalize(label)
    local web=npc.generated and npc.generated.web
    if web and (name=="web" or name=="web touch") and attack.range=="R" and attack.modifier==web.attack then
        local profile,why=ranged(npc,{label="Web",rangeincrement=web.increment,kind="thrown",increments=5},line)
        if profile then profile.web=true end
        return profile,why
    end
    local rock=npc.rockThrowing and (name=="rock" or name=="rocks")
    if rock and attack.range=="M" then
        local span=line:sub(attack.startpos or 1,attack.endpos or -1):lower()
        if span:find("%f[%a]melee%f[%A]") then rock=false end
    end
    local prefix=attack.startpos and line:sub(1,attack.startpos-1):lower() or ""
    local marked=label:find("%f[%a]ranged%f[%A]") or prefix:find("%f[%a]ranged%s*:%s*$")
    -- Native NPC parsing defaults unmarked bows to M. Require a bow
    -- identity and let Geo supply the actual projectile profile.
    local bow=name:gsub("^composite ","")
    local implicit=(bow=="longbow" or bow=="shortbow" or bow=="bow")
        and not line:sub(attack.startpos or 1,attack.endpos or -1):lower():find("%f[%a]melee%f[%A]")
    if attack.range=="R" or marked or rock or implicit then
        return ranged(npc,attack,line,rock)
    end
    local rend=npc.abilities and npc.abilities.rend
    if rend and naturalKind(name)==rend.kind and not catalog[name] then name=rend.kind end
    local w=catalog[name] or {}
    local base=npc.baseReach or npc.reach
    local reach=tonumber(attack.reach)
    if not reach and not base then return nil,"missing reach" end
    local lo,hi=npc.minimum or 0,reach or npc.reach or base
    if w.natural then lo,hi=0,reach or base end
    if w.reach and not w.natural and not reach then
        lo=w.adjacent and 0 or base+5
        hi=w.fixed or base*2
    end
    if hi<=0 or lo>hi then return nil,"unsupported reach band" end
    return {name=name,category=w.natural and "natural" or w.reach and "reach" or "melee",
        type="melee",min=lo,max=hi,provokes=w.provokes or false}
end

-- Parser alternatives can share the same native damage table.
-- Each slot owns a detached copy including all nested clauses and dice.
local function copy(v)
    if type(v)~="table" then return v end
    local result={}
    for k,x in pairs(v) do result[k]=copy(x) end
    return result
end

function sequence(n,ref)
    ref.originalCount=#ref.steps
    if not ref.full then return end
    ref.manyshot=MCMAbilities.bowSlot(n,ref)
    if not n.grants then
        local api=PF1AutoDamageMechanics
        local facts=api.snapshot(n.native,nil,{mode="melee"})
        n.grants=assert(api.evaluateRoutine({ruleset="PFRPG",facts=facts,routine={full=true}})).grants
    end
    if not n.grants[1] then return end
    -- Keep annotations on mutually exclusive alternatives separate.
    local line=ref.line:lower()
    local label=line:find("%sor%s") and (ref.label or ""):lower() or line
    if label:find("%f[%a]haste%f[%A]") then ref.printedHaste=true; return end
    local first=ref.steps[1].attack
    for index,step in ipairs(ref.steps) do
        if step.attack.haste or step.grant=="haste" then ref.printedHaste=true; return end
        if index>1 and first.label==step.attack.label and first.modifier==step.attack.modifier then
            ref.uncertainHaste=true
        end
    end
    for _,grant in ipairs(n.grants) do
        if grant.key=="haste" and grant.count==1 then
            local i=ref.originalCount+1
            ref.steps[i]=copy(ref.steps[1])
            ref.steps[i].grant="haste"
            ref.profiles[i]=copy(ref.profiles[1])
            ref.profiles[i].id=ref.key.."."..i
            ref.haste=i
            return
        end
    end
end

local sizes={fine=-4,diminutive=-3,tiny=-2,small=-1,medium=0,large=1,huge=2,gargantuan=3,colossal=4}
local function riders(n,ref,i,p,text)
    local step=ref.steps[i]
    local name=p.name:gsub("s$","")
    local function grants(kind)
        if text:find("%f[%a]"..kind.."%f[%A]") then return true end
        for clause in (n.grabText or ""):gmatch("[^;]+") do
            if clause:match("%f[%a]"..kind.."%s*%([^)]-%f[%a]"..name.."s?%f[%A]") then return true end
        end
    end
    if grants("trip") then step.trip,ref.trip=true,true end
    if grants("grab") then
        step.grab,ref.grab=true,true
        local rules=text.." "..(n.grabText or "")
        local limit=rules:match("%f[%a]grab%s*%([^)]-(%a+)%s+or smaller")
        step.grabLimit=sizes[limit]
        step.grabLarger=rules:find("grab%s*%([^)]-one size larger")~=nil
    end
end

-- Intersect the component bands for the single Geo objective.
function routine(npc,choice,line,key)
    local ref={key=key,line=line,label=choice.label,steps={},profiles={},melee=true}
    local lo,hi=0,math.huge
    local lower=line:lower()
    local loss=lower:find("damage") or lower:find("drain") or lower:find("penalty")
    local anchor
    for i,step in ipairs(choice.steps) do
        local p,why=classify(npc,step.attack,line)
        if not p then return nil,why end
        p.id=key.."."..i
        ref.steps[i]=copy(step)
        ref.steps[i].original=i
        if p.type=="ranged" then
            local slot=ref.steps[i]
            if slot.attack.range~="R" then
                -- The native parser defaults an unmarked component to melee.
                slot.attack.range,slot.attack.stat="R","dexterity"
                ref.rangeOverride=true
            end
            if slot.damage then slot.damage.range="R" end
            if p.explicitRange then
                -- PFRPG transports the attack label, not rangeincrement.
                -- Geo accepts explicit increments in this label on live rolls.
                local label=slot.attack.label
                if not label:lower():find("range%s+increment%s*:?%s*%d+%s*ft") then
                    slot.attack.label=label.." (range increment "..p.increment.." ft)"
                end
                ref.rangeOverride=true
            end
        end
        local d=step.damage
        if p.category=="natural" or npc.generated or npc.energyDrain or loss then
            local text=d and d.startpos and d.endpos and line:sub(d.startpos,d.endpos):lower() or ""
            if p.category=="natural" then riders(npc,ref,i,p,text) end
            if MCMCatalog.bindEnergy(ref.steps[i],text,npc.energyDrain) then ref.riders=true end
            if npc.generated then MCMGeneration.attach(npc,ref,ref.steps[i],p,text) end
            -- A native die for Strength damage must never turn into HP
            -- damage because the consequence provider is missing.
            if loss then
                if MCMCatalog.hasLoss({atk=text}) and not ref.steps[i].lossBound then
                    return nil,"Check ability loss, save and installed consequence providers"
                end
            end
        end
        ref.profiles[i]=p
        if p.type=="ranged" then
            ref.melee=false
            hi=math.min(hi,p.maxRange)
        else
            lo=math.max(lo,p.min)
            hi=math.min(hi,p.max)
            ref.hasMelee=true
        end
        if not anchor or p.type=="melee" then anchor=p end
    end
    if not anchor then return nil,"missing attack" end
    if hi<lo then ref.incompatible=true end
    ref.profile={id=key,type=anchor.type,min=lo,max=hi,increment=anchor.increment,increments=anchor.increments,
        maxRange=hi,provokes=not ref.melee or anchor.provokes}
    MCMFeats.classify(npc,ref)
    ref.max=hi
    return ref
end

-- Replacing an attack spends an original manufactured melee slot.
-- A body-reach proxy is created only from an already eligible weapon.
function replaceable(ref,i)
    local p,step=ref.profiles[i],ref.steps[i]
    if not p or not step or p.type~="melee" or step.grant or step.rapid or step.noWeaponDamage then return false end
    if ref.onlySlot then return ref.onlySlot==i and ref.manufacturedSlot==i end
    return p.category~="natural" and not naturalKind(p.name or "") and not step.attack.touch
        and step.role~="primary" and step.role~="secondary"
        and not step.attack.natural and not step.attack.spell
end

-- A reach weapon can have a dead zone where a body-reach maneuver is
-- legal. Request a second Geo profile only if substituting changes legality.
function substitutions(n,ref,out)
    local reach=n.baseReach
    if not reach or reach<=0 then return end
    for slot,p in ipairs(ref.profiles) do
        if replaceable(ref,slot) and
            (p.min>0 or p.max<reach or n.state and n.state.bound and
                (ref.steps[slot].attack.twohanded or MCMFeats.multiplier(ref,slot)==3)) then
            local lo,hi=0,reach
            for i,v in ipairs(ref.profiles) do
                if i~=slot then
                    lo=math.max(lo,v.min or 0)
                    hi=math.min(hi,v.max or v.maxRange)
                end
            end
            if lo<=hi then
                local r=copy(ref)
                r.key=ref.key.."/body/"..slot
                r.onlySlot,r.manufacturedSlot=slot,slot
                r.profiles[slot]={type="melee",name="unarmed strike",min=0,max=reach,id=r.key}
                r.profile={type="melee",min=lo,max=hi,id=r.key}
                r.max=hi
                out[#out+1]=r
            end
        end
    end
end

-- Compare only original printed slots. A provider Haste grant has already
-- been appended and follows the selected routine, including its penalty.
local function rapidAlternative(n,r)
    local p=r.profiles[1]
    local name=p.name or ""
    local feats=n.feats or ""
    local bow=name:gsub("^composite ","")
    local reload=(name=="light crossbow" or name=="hand crossbow")
        and feats:find("rapid reload%s*%("..name.."%)")
    local thrown=p.category=="thrown" and (name=="shuriken" or feats:find("quick draw",1,true))
        and not name:find("net") and not r.web
    if not (bow=="bow" or bow=="longbow" or bow=="shortbow" or reload or thrown) then
        return "weapon or free reload not established"
    end
    local count=r.originalCount
    local top=tonumber(r.steps[1].attack.modifier)
    if not top or not n.bab or n.bab<0 then return "missing BAB or attack bonus" end
    local expected=math.min(4,math.max(1,math.ceil(n.bab/5)))
    local text=r.line:lower()
    if text:find("%sor%s") then text=r.label:lower() end
    local marked=text:find("%f[%a]rapid[%s%-]+shot%f[%A]")
    local combined=text:find("two[%s%-]weapon") or text:find("off[%s%-]hand") or text:find("%f[%a]speed%f[%A]")
    if combined or text:find("without rapid") or text:find("no rapid") or text:find("%f[%a]haste%f[%A]") or r.printedHaste
        or (n.effects or ""):find("rapid[%s%-]+shot") then return "other printed or active attack adjustment" end
    local duplicate=count>1 and tonumber(r.steps[2].attack.modifier)==top
    if marked then r.rapid=true end
    if count~=expected+(duplicate and 1 or 0) then return "attack count conflicts with BAB" end
    for i=1,count do
        local step=r.steps[i]
        local a=step.attack
        if r.profiles[i].weaponKey~=p.weaponKey or r.profiles[i].type~="ranged"
            or a.offhand or a.haste or a.opportunity or a.bOpportunity or a.spell or a.touch
            or not (step.damage and step.damage.clauses and step.damage.clauses[1]) then
            return "mixed weapons or special attack"
        end
        if tonumber(a.modifier)~=top-5*math.max(0,i-(duplicate and 2 or 1)) then return "irregular iteratives" end
    end
    local single
    for _,other in ipairs(n.attacks) do
        if not other.full and other.profiles[1].weaponKey==p.weaponKey then
            local bonus=tonumber(other.steps[1].attack.modifier)
            if single and single~=bonus then return "conflicting single attacks" end
            single=bonus
        end
    end
    if duplicate then
        if not marked and (single~=top+2 or feats:find("two[%s%-]weapon fighting")) then
            return "unexplained repeated top bonus"
        end
        if single and single~=top+2 then return "printed penalty uncertain" end
        -- Only collapse identical repetitions of the same native component.
        local a,b=r.steps[1].damage,r.steps[2].damage
        if not a.startpos or a.startpos~=b.startpos or a.endpos~=b.endpos then return "distinct damage components" end
        r.rapid=true
    elseif marked or single and single~=top then return "printed bonus or annotation ambiguous" end

    local alt=copy(r)
    alt.baseKey,alt.key=r.key,r.key.."/toggleRapid"
    alt.rapid=not duplicate
    if duplicate then
        table.remove(alt.steps,2)
        table.remove(alt.profiles,2)
    else
        local extra=copy(r.steps[1])
        extra.rapid=true
        extra.original=nil
        table.insert(alt.steps,2,extra)
        table.insert(alt.profiles,2,copy(p))
    end
    alt.originalCount=count+(duplicate and -1 or 1)
    if r.haste then alt.haste=alt.originalCount+1 end
    for i,step in ipairs(alt.steps) do
        local delta=duplicate and 2 or -2
        step.attack.modifier=tonumber(step.attack.modifier)+delta
        if step.attack.pf1adFirst then step.attack.pf1adFirst=step.attack.pf1adFirst+delta end
        alt.profiles[i].id=alt.key.."."..i
    end
    r.alternate=alt
    return duplicate and "printed repeat and penalty verified" or "ordinary iteratives verified"
end

function rapidShots(n)
    for _,r in ipairs(n.attacks) do
        if r.full and not r.hasMelee and (n.abilities.rapid or r.line:lower():find("%f[%a]rapid[%s%-]+shot%f[%A]")) then
            local reason=rapidAlternative(n,r)
            if MCMTurn.debugEnabled() then Debug.console("Minions Rapid Shot",n.id,r.line,reason) end
        end
    end
end
