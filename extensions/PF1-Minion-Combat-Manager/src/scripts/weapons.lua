-- PF1 CRB equipment, Ultimate Equipment arms and Ultimate Combat firearms.
-- Distances in feet. The index is static. An override is supplied per lookup.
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
local function missiles(kind,count,groups)
    for distance,list in pairs(groups) do
        register(list,{kind=kind,increment=distance,increments=count})
    end
end
local aliases={
    ["long bow"]="longbow",["short bow"]="shortbow",["long spear"]="longspear",["short spear"]="shortspear",
    ["comp longbow"]="composite longbow",["comp shortbow"]="composite shortbow",
    ["composite long bow"]="composite longbow",["composite short bow"]="composite shortbow",
    ["longbow composite"]="composite longbow",["shortbow composite"]="composite shortbow",
    ["axe throwing"]="throwing axe",["hammer light"]="light hammer",["sling staff halfling"]="halfling sling staff",
    ["sling staff"]="halfling sling staff",["bola"]="bolas",["star knife"]="starknife",
    ["crossbow light"]="light crossbow",["crossbow heavy"]="heavy crossbow",["crossbow hand"]="hand crossbow",
    ["longspear mwk"]="longspear",["hammer lucerne"]="lucerne hammer",["axe dwarven long"]="dwarven longaxe",
    ["crossbow repeating heavy"]="repeating heavy crossbow",["crossbow repeating light"]="repeating light crossbow",
    ["crossbow repeating hand"]="repeating hand crossbow",["staff sling"]="halfling sling staff",
    ["musket double barreled"]="double barreled musket",["rifle pepperbox"]="pepperbox rifle",
    ["pistol coat"]="coat pistol",["pistol dagger"]="dagger pistol",["pistol double barreled"]="double barreled pistol"
}
local modifiers={}
local initialized=false

-- FGU may not expose Lua globals until after script loading.
local function initializeCatalog()
    missiles("projectile",10,{
        [20]="blowgun",[30]="hand crossbow|repeating hand crossbow",
        [40]="tube arrow shooter",[50]="sling|atlatl|kestros",
        [60]="shortbow",[70]="composite shortbow",
        [80]="light crossbow|repeating light crossbow|double crossbow|underwater light crossbow|halfling sling staff",
        [100]="longbow",[110]="composite longbow",
        [120]="heavy crossbow|repeating heavy crossbow|underwater heavy crossbow"
    })
    missiles("thrown",5,{
        [5]="keros oil|star candle firework",
        [10]="dagger|club|throwing axe|trident|bolas|shuriken|starknife|dan bong|harpoon|iron brush|lungchuan tamo|sibat|throwing shield|wahaika|wooden stake|wushu dart|acid|alchemist s fire|holy water|tanglefoot bag|alkali flask|burst jar|flash powder|fuse grenade|ghast retch flask|itching powder|liquid ice|pellet grenade|shard gel|sneezing powder|tangleburn bag",
        [15]="hunga munga",
        [20]="spear|shortspear|dart|light hammer|pilum|aklys|kyoketsu shoge|rope dart|thunderstone|bottled lightning",
        [30]="javelin|chakram|boomerang",[50]="amentum"
    })
    missiles("thrown",1,{[10]="net|snag net"})
    missiles("early firearm",5,{
        [10]="buckler gun|coat pistol|dagger pistol|fire lance|sword cane pistol",
        [20]="pistol|double barreled pistol|pepperbox|dragon pistol",
        [30]="axe musket|culverin|warhammer musket",[40]="musket|double barreled musket",[50]="double hackbut"
    })
    missiles("advanced firearm",10,{[20]="revolver|shotgun|double barreled shotgun",[80]="rifle|pepperbox rifle"})
    register("glaive|longspear|guisarme|lance|ranseur|bardiche|bec de corbin|bill|double chained kama|flying blade|glaive guisarme|hooked lance|horsechopper|kusarigama|kyoketsu shoge|lucerne hammer|mancatcher|meteor hammer|naginata|rhomphaia|tepoztopilli|tri point double edged sword|fauchard|dwarven longhammer|dwarven longaxe|branched spear|boarding pike|longaxe|longhammer|elven branched spear|gill hook|dwarven giant sticker",{reach=true})
    register("whip|scorpion whip",{reach=true,adjacent=true,fixed=15,provokes=true})
    register("spiked chain|chain spiked",{reach=false})
    register("meteor hammer|kusarigama|double chained kama|kyoketsu shoge",{alternateHead=true})
    register("bite|claw|claws|gore|slam|slams|sting|stings|talon|talons|tentacle|tentacles|tail slap|wing|wings|hoof|hooves|pincer|pincers|tendril|tongue|tail spike|vine|quills|rake|rakes|unarmed strike",{natural=true})
    register("dagger|club|spear|shortspear|light hammer|throwing axe|trident|starknife|dan bong|iron brush|lungchuan tamo|kyoketsu shoge|sibat|wahaika|wooden stake|aklys|throwing shield|chakram|hunga munga|dagger pistol|axe musket|warhammer musket|sword cane pistol",{dual=true})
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
    if key=="brush" and raw:find("iron brush") then key="iron brush" end
    return aliases[key] or key
end

function classify(npc,attack,line,override)
    local name=normalize(attack.label or "")
    local w=override or catalog[name] or {}
    local text=line:sub(attack.startpos or 1,(attack.endpos or #line+1)-1):lower()
    local tail=line:sub(attack.endpos or #line+1):lower()
    text=text.." "..(tail:match("^%s*[,;]?%s*(range[%w%s%.:]+)") or "")
    if attack.range=="M" and (attack.label or ""):lower():find("%f[%a]ranged%f[%A]") then return nil,"ambiguous native bonus" end
    local ranged=attack.range=="R" or (attack.range~="M" and (text:find("%f[%a]ranged%f[%A]")
        or (not w.dual and w.increment and not text:find("%f[%a]melee%f[%A]"))))
    if ranged then
        local explicit=text:match("range%s+increment%s*:?%s*(%d+)%s*ft")
        local maximum=text:match("range%s*:?%s*(%d+)%s*ft")
        local increment=tonumber(attack.rangeincrement or attack.rangeIncrement or explicit or maximum or w.increment)
        if not increment or increment<=0 then return nil,"unknown ranged increment" end
        local count=tonumber(attack.increments) or w.increments or (text:find("thrown") and 5 or text:find("projectile") and 10 or 1)
        return {name=name,category=w.kind or "ranged",type="ranged",increment=increment,increments=count,
            maxRange=tonumber(maximum),provokes=true}
    end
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
            hi=math.min(hi,p.increment*p.increments,p.maxRange or math.huge)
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
