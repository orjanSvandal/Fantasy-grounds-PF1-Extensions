-- Host-side range evaluation. Catalogue entries are private. Return fresh
-- records so a caller cannot change another attack's weapon definition.
local catalogue,modifiers
local names,featNames={},{}
local nameCount,featCount=0,0
local limits={projectile=10,thrown=5,early=5,advanced=10}
local function init()
    if catalogue then return end
    catalogue,modifiers={},{}
    local function add(kind,feet,list,maximum)
        for group in list:gmatch("[^|]+") do
            local row={name=group:match("^[^/]+"),kind=kind,increment=feet,increments=maximum or limits[kind]}
            for name in group:gmatch("[^/]+") do catalogue[name]=row end
        end
    end
    -- PF1 Core Rulebook, Ultimate Equipment and Ultimate Combat. Standard
    -- single-projectile mode only. Slashes separate spelling variants.
    add("projectile",20,"blowgun")
    add("projectile",30,"hand crossbow/crossbow hand|repeating hand crossbow/crossbow repeating hand")
    add("projectile",50,"sling")
    add("projectile",60,"shortbow/short bow")
    add("projectile",70,"composite shortbow/composite short bow/shortbow composite/comp shortbow/comp short bow/short bow composite")
    add("projectile",80,"light crossbow/crossbow light|repeating light crossbow/crossbow repeating light|halfling sling staff/sling staff")
    add("projectile",100,"longbow/long bow")
    add("projectile",110,"composite longbow/composite long bow/longbow composite/comp longbow/comp long bow/long bow composite")
    add("projectile",120,"heavy crossbow/crossbow heavy|repeating heavy crossbow/crossbow repeating heavy")
    add("thrown",10,"dagger/daggers|club|throwing axe/axe throwing/throwing axes|trident|bolas/bola|shuriken|starknife/star knife|harpoon|alchemist s fire|holy water|acid flask|tanglefoot bag")
    add("thrown",10,"net|snag net",1)
    add("thrown",20,"spear/spears|shortspear/short spear|dart/darts|light hammer/hammer light|pilum|aklys|thunderstone")
    add("thrown",30,"javelin/javelins|chakram|boomerang")
    add("early",10,"buckler gun|coat pistol/pistol coat|dagger pistol/pistol dagger|fire lance|sword cane pistol")
    add("early",20,"pistol/pistols|blunderbuss|double barreled pistol/pistol double barreled/double barrel pistol|pepperbox|dragon pistol")
    add("early",30,"axe musket|culverin|warhammer musket")
    add("early",40,"musket/muskets|double barreled musket/musket double barreled/double barrel musket")
    add("early",50,"double hackbut")
    add("advanced",20,"revolver/revolvers|shotgun|double barreled shotgun/shotgun double barreled")
    add("advanced",80,"rifle/rifles|pepperbox rifle/rifle pepperbox")
    for word in ("mwk masterwork mastercrafted silver silvered cold iron darkwood steel mithral adamantine magical magic flaming frost shocking corrosive holy unholy keen returning seeking ghost touch bane burst thundering oversized large medium small tiny huge colossal gargantuan ranged thrown projectile attack attacks full primary secondary iterative rapid shot str strength bonus rating"):gmatch("%S+") do
        modifiers[word]=true
    end
end

local function match(label)
    init()
    if names[label]~=nil then return names[label] end
    local text=label:lower():gsub("%(composite%)"," composite "):gsub("%b()"," "):gsub("%b[]"," "):gsub("range%s+increment%s*:?%s*%d+%s*ft"," ")
    local words,base={},{}
    for w in text:gmatch("%a+") do
        words[#words+1]=w
        if not modifiers[w] then base[#base+1]=w end
    end
    local row=catalogue[table.concat(words," ")] or catalogue[table.concat(base," ")]
    if nameCount>=512 then names,nameCount={},0 end
    nameCount=nameCount+1
    names[label]=row or false
    return row
end

local function children(node,field)
    return (DB.getChildList or DB.getChildren)(node,field) or {}
end
local function native(a,label)
    if not a or not a.record or not DB then return end
    local selected
    label=label:lower()
    for _,node in pairs(children(a.record,"weaponlist")) do
        if DB.getValue(node,"type",0)==1 and DB.getValue(node,"name",""):lower()==label then
            if selected then return nil,"ambiguous weapon" end
            selected=node
        end
    end
    return selected
end
local function details(node)
    local text=DB.getValue(node,"properties",""):lower()
    local _,path=DB.getValue(node,"shortcut","","")
    local item
    if path and path~="" then
        item=path:sub(1,1)=="." and DB.getChild(node,path) or DB.findNode(path)
    end
    if item then text=text.." "..DB.getValue(item,"subtype",""):lower() end
    text=text:gsub("[,;:]+"," "):gsub("%s+"," ")
    local kind
    if text:find("advanced firearm",1,true) or text:find("firearm advanced",1,true) then kind="advanced"
    elseif text:find("early firearm",1,true) or text:find("firearm early",1,true) then kind="early"
    elseif text:find("%f[%a]thrown%f[%A]") or text:find("melee",1,true) then kind="thrown"
    elseif text:find("%f[%a]projectile%f[%A]") then kind="projectile" end
    return DB.getValue(node,"rangeincrement",0),kind
end

-- Preview uses the same classifications, retaining its legacy ten-band
-- fallback for uncategorised custom records and its own manual cap.
function previewSteps(node)
    local _,kind=details(node)
    local row=DataCommon and DataCommon.isPFRPG and DataCommon.isPFRPG() and match(DB.getValue(node,"name",""))
    if row and (not kind or row.kind==kind) then return row.increments end
    return limits[kind] or 10
end

function identify(a,weapon)
    if type(weapon)=="string" then weapon={name=weapon} end
    if type(weapon)~="table" then return nil,"invalid weapon" end
    local name=weapon.name or weapon.label
    if type(name)~="string" or #name>512 or not name:find("%a") then return nil,"invalid name" end
    local node,err=native(a,name)
    if err then return nil,err end
    local feet,kind
    if node then feet,kind=details(node) end
    local pf=DataCommon.isPFRPG()
    local row=pf and match(name)
    local explicit=weapon.increment or weapon.rangeincrement or weapon.rangeIncrement or name:lower():match("range%s+increment%s*:?%s*(%d+)%s*ft")
    if not feet or feet<=0 then feet=tonumber(explicit or (row and row.increment)) end
    if not feet or feet<1 or feet>=math.huge or feet~=feet then return nil,"unknown range increment" end
    if not kind and not weapon.kind and name:lower():find("%f[%a]thrown%f[%A]") then kind="thrown" end
    kind=kind or weapon.kind or (row and row.kind) or nil
    if kind and not limits[kind] then return nil,"unknown weapon kind" end
    if not pf and (kind=="early" or kind=="advanced") then return nil,"unsupported firearm rules" end
    local count=weapon.increments or (row and row.kind==kind and row.increments) or limits[kind]
    if count and (type(count)~="number" or count<1 or count%1~=0) then return nil,"invalid maximum" end
    return {name=row and row.name or name,kind=kind or "unknown",increment=feet,increments=count,
        firearm=kind=="early" or kind=="advanced",
        maxRange=count and feet*count or nil,touchIncrements=kind=="early" and 1 or kind=="advanced" and 5 or 0}
end

local function far(text)
    if featNames[text]==nil then
        if featCount>=512 then featNames,featCount={},0 end
        featCount=featCount+1
        featNames[text]=text:lower():find("far shot",1,true)~=nil
    end
    return featNames[text]
end
local function hasFarShot(a)
    if not a.record or not DB then return false end
    if DB.getPath(a.record):match("^charsheet%.") then
        for _,feat in pairs(children(a.record,"featlist")) do
            if far(DB.getValue(feat,"name","")) then return true end
        end
        return false
    end
    return far(DB.getValue(a.record,"feats",""))
end
function pointBlankName(text)
    return type(text)=="string" and text:lower():find("%f[%a]point[%s%-]+blank%s+shot%f[%A]")~=nil
end

-- Inspect feat names only. Read once per planning request, never per node.
function hasPointBlank(a)
    if not (Session and Session.RulesetName=="PFRPG" and a.record and DB and DB.getValue) then return false end
    if a.pc or (DB.getPath and (DB.getPath(a.record) or ""):match("^charsheet%.")) then
        if DB.getChildList or DB.getChildren then
            for _,feat in pairs(children(a.record,"featlist")) do
                if pointBlankName(DB.getValue(feat,"name","")) then return true end
            end
        end
        return false
    end
    return pointBlankName(DB.getValue(a.record,"feats",""))
end

function bonuses(r,feat,d)
    r.pointBlankShot=feat==true and d<=30
    r.attackBonus=r.pointBlankShot and 1 or 0
    r.damageBonus=r.attackBonus
    return r
end

local function endpoint(m,a,p)
    if not p then return a end
    local pos=MGEligibility.position(a,p,m)
    if not pos or not MGGrid.validHeight(p) then return end
    pos.elevation,pos.z=p.elevation,p.z
    return pos
end
function evaluate(a,t,weapon,opt,eligibility)
    if not a or not t or a==t or a.map~=t.map then return nil,"invalid actors" end
    local m=MGRegistry.maps[a.map]
    if not m or type(opt)~="table" then return nil,"invalid request" end
    local from,to=endpoint(m,a,opt.position),endpoint(m,t,opt.targetPosition)
    if not from or not to then return nil,"invalid position" end
    local w,err=identify(a,weapon)
    if not w then return nil,err end
    local distance,method
    if eligibility then distance,method=eligibility.geometry.distance,eligibility.geometry.distanceSource
    else distance,method=MGGrid.rangedDistance(m,a,t,from,to) end
    local band=math.max(1,math.ceil(distance/w.increment))
    local feat=hasFarShot(a)
    if feat and not DataCommon.isPFRPG() then return nil,"unsupported Far Shot rules" end
    local r={weapon=w,distance=distance,distanceSource=method,increment=w.increment,band=band,farShot=feat,
        penalty=-(band-1)*(feat and 1 or 2),maxRange=w.maxRange,touch=band<=w.touchIncrements}
    if eligibility then bonuses(r,eligibility.effective.pointBlankShot,distance)
    else bonuses(r,hasPointBlank(a),distance) end
    if w.maxRange then r.inRange=distance<=w.maxRange end
    return r
end
