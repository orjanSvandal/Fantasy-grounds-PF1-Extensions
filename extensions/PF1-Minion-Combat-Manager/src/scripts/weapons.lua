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
    local key=table.concat(out," ")
    if catalog[raw] then return raw end
    return aliases[key] or key
end

local function ranged(npc,attack,line)
    local label=attack.label or ""
    -- Preserve the exact label for native weaponlist matching. The shared
    -- parser can leave an explicit increment outside the attack span.
    local tail=line:sub(attack.endpos or #line+1):lower()
    local increment=attack.rangeincrement or attack.rangeIncrement or
        tail:match("^%s*[,;]?%s*range%s+increment%s*:?%s*(%d+)%s*ft")
    local input={name=label,increment=tonumber(increment),increments=tonumber(attack.increments),kind=attack.kind}
    local key=table.concat({label,tostring(input.increment),tostring(input.increments),input.kind or ""},"/")
    npc.weapons=npc.weapons or {}
    local w=npc.weapons[key]
    if not w then
        local why
        w,why=PF1MapGeometry.rangedWeapon(input,npc.id)
        if not w then return nil,why end
        npc.weapons[key]=w
    end
    -- An explicit increment with no documented maximum proves only one band.
    return {name=w.name,category=w.kind,type="ranged",increment=w.increment,
        increments=w.increments or 1,maxRange=w.maxRange or w.increment,provokes=true,
        weapon=input,weaponKey=key}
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

function classify(npc,attack,line)
    local label=(attack.label or ""):lower()
    if attack.range=="M" and label:find("%f[%a]ranged%f[%A]") then return nil,"ambiguous native bonus" end
    if attack.range=="R" or (not attack.range and label:find("%f[%a]ranged%f[%A]")) then
        return ranged(npc,attack,line)
    end
    local name=normalize(label)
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

-- Geometry accepts one search profile per objective. Intersect the bands
-- here, then check every distinct native component at the returned footprint.
function routine(npc,choice,line,key)
    local ref={key=key,line=line,label=choice.label,steps=choice.steps,profiles={},melee=true}
    local lo,hi=0,math.huge
    local anchor
    for i,step in ipairs(choice.steps) do
        local p,why=classify(npc,step.attack,line)
        if not p then return nil,why end
        p.id=key.."."..i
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
    if not anchor or hi<lo then return nil,"incompatible component reach" end
    ref.profile={id=key,type=anchor.type,min=lo,max=hi,increment=anchor.increment,increments=anchor.increments,
        maxRange=hi,provokes=not ref.melee or anchor.provokes}
    ref.max=hi
    return ref
end
