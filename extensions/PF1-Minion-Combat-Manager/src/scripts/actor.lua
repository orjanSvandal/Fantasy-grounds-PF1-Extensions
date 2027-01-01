function hostile(node)
    return Session.IsHost and node and DB.getValue(node,"friendfoe","")=="foe"
        and ActorManager.isRecordType(node,"npc") and not ActorManager.isPC(node)
end

function identity(node)
    local _,source=DB.getValue(node,"sourcelink","","")
    local name=DB.getValue(node,"name","")
    local base=CombatManager.stripCreatureNumber and CombatManager.stripCreatureNumber(name) or name:gsub("%s+%d+%s*$","")
    return source or "",base:lower()
end

function identical(a,b)
    local x,n=identity(a)
    local y,m=identity(b)
    if x~="" and y~="" then return x==y end
    return n~="" and n==m
end

local function field(node,key)
    local value=DB.getValue(node,key,"")
    if value~="" then return tostring(value) end
    local path=identity(node)
    local source=path~="" and DB.findNode(path)
    return source and tostring(DB.getValue(source,key,"")) or ""
end

function caster(node)
    local path=identity(node)
    local source=path~="" and DB.findNode(path)
    if #DB.getChildList(node,"spellclasslist")>0 or (source and #DB.getChildList(source,"spellclasslist")>0) then return true end
    local text=(field(node,"specialattacks").." "..field(node,"specialqualities").." "..field(node,"text")):lower()
    return text:find("spell[%s%-]like")~=nil or text:find("spellcasting")~=nil
        or text:find("spells known")~=nil or text:find("spells prepared")~=nil or field(node,"spells")~="" or field(node,"spelllike")~=""
end

-- Configuration must not depend on map readiness or native attack parsing.
function intelligence(node)
    local score=tonumber(DB.getValue(node,"intelligence",""))
    if score and score>0 then return score end
    local source=identity(node)
    local original=source~="" and DB.findNode(source)
    if original then score=tonumber(DB.getValue(original,"intelligence","")) or score end
    return score
end

function incapacitated(node)
    local h=ActorHealthManager
    local status=h.getHealthStatus(node)
    local actor=ActorManager.resolveActor(node)
    local function condition(name)
        return EffectManager and EffectManager.hasCondition and
            EffectManager.hasCondition(actor,name,{bIgnoreExpire=true})
    end
    for _,name in ipairs({"Dead","Unconscious","Paralyzed","Stunned","Dazed","SKIPTURN","Helpless","Cowering","Petrified"}) do
        if condition(name) then return name end
    end
    if status and (status==h.STATUS_DEAD or status==h.STATUS_DESTROYED or status==h.STATUS_UNCONSCIOUS or status=="Dead") then return status end
    local hp=DB.getValue(node,"hp",0)
    if hp>0 and DB.getValue(node,"wounds",0)>hp then
        local traits=field(node,"specialqualities"):lower()
        if (not traits:find("orc ferocity",1,true) and traits:find("%f[%a]ferocity%f[%A]")) or
            field(node,"feats"):lower():find("%f[%a]diehard%f[%A]") or condition("Ferocity") or condition("Diehard") then
            return nil,true
        end
        return "Negative HP"
    end
    if h.isDyingOrDeadStatus(status) or condition("Dying") then return "Dying" end
    return nil,status and (status==h.STATUS_DISABLED or status==h.STATUS_STAGGERED)
end

function canAct(node)
    return hostile(node) and DB.getValue(node,"hp",0)>0 and not incapacitated(node)
end

function opponent(id,map)
    local node=DB.findNode(id)
    if not node or DB.getValue(node,"friendfoe","")~="friend" or ActorHealthManager.isDyingOrDead(node) then return end
    if not ActorManager.isPC(node) and not ActorManager.isRecordType(node,"npc") then return end
    local a=PF1MapGeometry.getActor(id)
    if a and a.map==map and a.token then return a end
end

local function effects(node)
    local list,signature={},{}
    for _,v in ipairs(DB.getChildList(node,"effects")) do
        if DB.getValue(v,"isactive",1)==1 then
            list[#list+1]=DB.getValue(v,"label",""):lower()
            local ids={}
            for _,target in ipairs(DB.getChildList(v,"targets")) do ids[#ids+1]=DB.getValue(target,"noderef","") end
            table.sort(ids)
            signature[#signature+1]=table.concat({list[#list],table.concat(ids,","),DB.getValue(v,"duration",0),
                DB.getValue(v,"source_name",""),DB.getValue(v,"apply","")},"@")
        end
    end
    table.sort(list)
    table.sort(signature)
    return table.concat(list,"; "),table.concat(signature,";")
end

local function number(node,key)
    if node then return tonumber((DB.getValue(node,key,""))) end
end

local races={human=true,elf=true,dwarf=true,halfling=true,gnome=true,halfelf=true,
    halforc=true,orc=true,goblin=true,hobgoblin=true,kobold=true}
local otherTypes={"monstrous humanoid","magical beast","aberration","animal","construct",
    "dragon","fey","ooze","outsider","plant","undead","vermin"}
local function classify(s)
    s=(s or ""):lower():gsub("[%p%s]+"," "):gsub("^ ",""):gsub(" $","")
    if s=="" then return end
    local main=s:match("^(.-) augmented ") or s
    if main:find("%f[%a]monstrous humanoid%f[%A]") then return "other" end
    if main:find("%f[%a]humanoid%f[%A]") then return "humanoid" end
    for _,kind in ipairs(otherTypes) do
        if (" "..main.." "):find(" "..kind.." ",1,true) then return "other" end
    end
    if races[(main:gsub(" ",""))] then return "humanoid" end
end

function creatureType(explicit,race)
    local known=classify(explicit)
    if known then return known end
    local basic=(race or ""):lower():gsub("%b()",""):gsub("^%s+",""):gsub("%s+$","")
    if basic=="monstrous humanoid" then return "other" end
    for _,kind in ipairs(otherTypes) do if basic==kind then return "other" end end
    if classify(race)=="humanoid" then return "humanoid" end
    return "unknown"
end

function target(id,actor)
    local n=assert(DB.findNode(id),"Target removed")
    local native=ActorManager.resolveActor(n)
    local pc=ActorManager.isPC(native)
    local sheet=pc and ActorManager.getCreatureNode and ActorManager.getCreatureNode(native)
    local function value(k,ct)
        return number(sheet,k) or number(n,ct)
    end
    local hp=value("hp.total","hp")
    local temp=value("hp.temporary","hptemp") or 0
    local wounds=value("hp.wounds","wounds") or 0
    local fx,signature=effects(n)
    local traits=(field(n,"specialqualities").." "..field(n,"type")):lower()
    local nativeQueries=EffectManager and EffectManager.getBonusData
    local props=traits..";"..(nativeQueries and "" or fx)
    local t={id=id,name=DB.getValue(n,"name",id),native=native,ac=value("ac.totals.general","ac_final"),
        touch=value("ac.totals.touch","ac_touch"),flat=value("ac.totals.flatfooted","ac_flatfooted"),
        cmd=value("ac.totals.cmd","cmd"),hp=hp and math.max(0,hp-wounds+temp),temporary=temp,
        denied=not nativeQueries and fx:find("flat%-?footed")~=nil,conceal=0,resist={},effectKey=signature,effects=fx}
    t.nativeCMD=t.cmd or 10
    t.maneuverText=field(n,"babgrp"):lower()
    if not t.cmd or t.cmd<=0 then
        t.cmd=tonumber(field(n,"babgrp"):upper():match("CMD%s*([+%-]?%d+)"))
    end
    local function ability(label)
        return props:find(label:lower(),1,true) or ActorManager35E and ActorManager35E.hasSpecialAbility
            and ActorManager35E.hasSpecialAbility(native,label)
    end
    t.blindFight=ActorManager35E and ActorManager35E.hasFeat and ActorManager35E.hasFeat(native,"Blind-Fight")
    t.uncanny=ability("Uncanny Dodge") or ability("Improved Uncanny Dodge")
    if t.uncanny or fx:find("if:") or fx:find("ift:") then t.denied=false end
    t.noFlank=ability("Improved Uncanny Dodge") or props:find("cannot be flanked")
    t.noPrecision=props:find("immune:%s*precision") or props:find("immune to precision") or props:find("ooze") or props:find("swarm")
    t.noCrit=props:find("immune:%s*critical") or props:find("immune to critical") or props:find("ooze") or props:find("swarm")
    if nativeQueries then
        t.armor=ActorManager35E and ActorManager35E.getArmorComps and ActorManager35E.getArmorComps(native)
        t.denied=false
    elseif fx:find("tconc") or fx:find("invisible") or fx:find("displacement") or
        (actor and actor.effects:find("blinded")) then t.conceal=.5
    elseif fx:find("conceal") or fx:find("%f[%a]conc%f[%A]") or fx:find("blur") then t.conceal=.2 end
    if not nativeQueries then
        for chance in (fx.." "..(actor and actor.effects or "")):gmatch("vconc:%s*(%d+)") do
            t.conceal=math.min(1,math.max(t.conceal,tonumber(chance)/100))
        end
    end
    if props:find("elemental") or props:find("incorporeal") then
        t.noPrecision,t.noCrit,t.partial=true,true,true
    end
    if props:find("fortification") then t.noPrecision,t.partial=true,true end
    for term in props:gmatch("[^;]+") do
        local dr=term:match("^%s*dr:%s*(%d+)%s*%-?%s*$") or term:match("dr%s+(%d+)/%-")
        if dr then t.dr=math.max(t.dr or 0,tonumber(dr))
        elseif term:find("dr[: ]") then t.partial=true end
        local amount,element=term:match("^%s*resist:%s*(%d+)%s+(%a+)%s*$")
        if element then t.resist[element]=math.max(t.resist[element] or 0,tonumber(amount)) end
    end
    if fx~="" or props:find("resist") or props:find("immun") then t.partial=true end
    t.feats=field(n,"feats"):lower()
    if sheet and ActorManager35E and ActorManager35E.hasFeat and ActorManager35E.hasFeat(native,"Combat Reflexes") then
        t.feats=t.feats.." combat reflexes"
    end
    t.traits=traits.." "..field(n,"specialabilities"):lower().." "..field(n,"senses"):lower()
    t.speed=number(sheet,"speed.final") or tonumber(field(n,"speed"):match("^%s*(%d+)"))
    local spells=(field(n,"specialattacks").." "..field(n,"text").." "..field(n,"specialqualities")):lower()
    t.caster=(sheet and #DB.getChildList(sheet,"spellclasslist")>0) or #DB.getChildList(n,"spellclasslist")>0
        or spells:find("spellcasting")~=nil or spells:find("spells prepared")~=nil
        or spells:find("spells known")~=nil or field(n,"spells")~=""
    t.strength=number(sheet,"abilities.strength.score") or tonumber(field(n,"strength"))
    t.dexterity=number(sheet,"abilities.dexterity.score") or tonumber(field(n,"dexterity"))
    t.bab=number(sheet,"attackbonus.base") or number(n,"bab") or tonumber(field(n,"babgrp"):match("[+-]?%d+"))
    t.wis=number(sheet,"abilities.wisdom.bonus") or (tonumber(field(n,"wisdom")) and math.floor((tonumber(field(n,"wisdom"))-10)/2))
    if not t.wis and ActorManager35E and ActorManager35E.getAbilityBonus and number(sheet,"abilities.wisdom.score") then
        t.wis=ActorManager35E.getAbilityBonus(native,"wisdom")
    end
    t.sense=tonumber(field(n,"skills"):lower():match("sense motive%s*([+-]%d+)"))
    if sheet then
        for _,v in pairs(DB.getChildList(sheet,"skilllist")) do
            if DB.getValue(v,"label",""):lower()=="sense motive" then t.sense=number(v,"total") end
        end
    end
    local explicit=field(n,"creaturetype")
    if explicit=="" then explicit=field(n,"type") end
    local sheetType=sheet and DB.getValue(sheet,"creaturetype","") or ""
    if sheetType=="" and sheet then sheetType=DB.getValue(sheet,"type","") end
    local race=sheet and DB.getValue(sheet,"race","") or ""
    if race=="" then race=field(n,"race") end
    t.creatureType=classify(sheetType) or creatureType(explicit,race)
    t.intelligence=number(sheet,"abilities.intelligence.score") or intelligence(n)
    local intText=field(n,"intelligence"):lower():gsub("%s","")
    t.mindless=t.intelligence==0 or t.traits:find("%f[%a]mindless%f[%A]")~=nil
        or not t.intelligence and (intText=="-" or intText=="—" or intText=="–")
    t.concentration=tonumber(spells:match("concentration%s*([+-]%d+)"))
    t.cmb=number(n,"grapple") or number(sheet,"attackbonus.grapple.total")
    if not t.cmb or t.cmb==0 then t.cmb=tonumber(t.maneuverText:match("cmb%s*([+%-]?%d+)")) or t.cmb end
    t.init=number(n,"initresult")
    t.body=PF1MapGeometry.getActor(id)
    if ActorCommonManager and ActorCommonManager.getSize then
        t.sizeCategory,t.baseSize=ActorCommonManager.getSize(native,{bIgnoreExpire=true})
    end
    local reason,limited=incapacitated(n)
    t.disabled,t.incapacitated=limited,reason
    t.state=MCMEconomy.state(t)
    if actor then
        local c=MCMEconomy.maneuverConditions(t,actor)
        t.applied=c
        t.denied=t.denied or not t.uncanny and (c["Flat-Footed"] or c.Flatfooted) or c["@CA"] or false
    end
    if t.body then t.x,t.y,t.map=t.body.x,t.body.y,t.body.map end
    if actor then t.distance=assert(PF1MapGeometry.measure(actor.map,actor.id,id,"distance")) end
    return t
end

function energyProfile(node,sa)
    if DB.getValue(node,"mcmabilities.energy.disabled",0)~=1 then
        return MCMCatalog.energy(sa or field(node,"specialattacks"))
    end
end

local function entries(npc,node,specialAttacks)
    local sa=(specialAttacks or field(node,"specialattacks")):lower():gsub("\194\160"," ")
    npc.energyDrain=energyProfile(node,sa)
    npc.rockThrowing=sa:find("%f[%a]rock%s+throwing%f[%A]")~=nil
    if npc.rockThrowing then
        npc.rockIncrement=tonumber(sa:gsub("%(ex%)",""):match("%f[%a]rock%s+throwing%s*%(%s*(%d+)%s*ft%.?%s*%)"))
    end
    npc.substitutions={}
    local rows={}
    for i,row in ipairs(DB.getChildList(node,"attacks")) do rows[i]=row end
    table.sort(rows,function(a,b) return DB.getPath(a)<DB.getPath(b) end)
    local single,fullLine=field(node,"atk"),field(node,"fullatk")
    for i,row in ipairs(rows) do
        local line=DB.getValue(row,"value","")
        -- Native CT rows can be edited/reordered or recreated on restore.
        -- Match a distinctive printed line before using the legacy ordinal.
        local full=i==2 or (i==1 and single=="" and fullLine~="")
        if single~=fullLine and (line==single or line==fullLine) then full=line==fullLine end
        if line~="" and (i<=2 or line==single or line==fullLine) then
            -- Native parsing can fold "claws +8 (1d4), bite +8" into
            -- one label. Separate complete attack spans on the parser copy
            -- only. Preserve the original CT text for manual dispatch.
            local parsed=line
            if full and npc.abilities and npc.abilities.rend then
                parsed=line:gsub("(%b())%s*,%s*()",function(previous,pos)
                    local label=line:match("^%d*%s*([%a ]+)%s+[+-]%d+[%d/+-]*%s*%a*%s*%(",pos)
                    if label and previous:lower():find("d%d") and MCMWeapons.naturalKind(MCMWeapons.normalize(label)) then
                        return previous.." and "
                    end
                end)
            end
            for k,choice in ipairs(PF1AutoDamageRecords.npcChoices(npc.native,parsed)) do
                local key=DB.getPath(row).."/"..k
                local ref,why=MCMWeapons.routine(npc,choice,parsed,key)
                npc.entries[#npc.entries+1]={line=line,key=key,problem=why}
                if ref and ref.web and (full or #choice.steps~=1) then ref=nil end
                if ref and (full or #choice.steps==1) then
                    ref.line,ref.full,ref.row,ref.combo=line,full,DB.getPath(row),k
                    MCMWeapons.sequence(npc,ref)
                    if ref.hasMelee then npc.melee=true end
                    if not ref.melee then npc.ranged=true end
                    if npc.state then MCMWeapons.substitutions(npc,ref,npc.substitutions) end
                    if not ref.incompatible then npc.attacks[#npc.attacks+1]=ref end
                end
            end
        end
    end
end

-- A condition mentioned in an IFT filter or an effect title is not a
-- condition on the mover. Only query native conditions that occur in the CT.
local function restriction(native,fx,speed,traits)
    for _,condition in ipairs({"Prone","Entangled","Grappled","Exhausted","Pinned"}) do
        local term=condition:lower()
        if fx:find(term,1,true) then
            if EffectManager and EffectManager.hasCondition then
                if EffectManager.hasCondition(native,condition,{bIgnoreExpire=true}) then return condition end
            elseif ("; "..fx..";"):find(";%s*"..term.."%s*;") then return condition end
        end
    end
    if speed:find("armor") then return "armor in speed" end
    if speed:find("load") or traits:find("medium load") or traits:find("heavy load") then return "load" end
end

local function landSpeed(speed)
    return tonumber(speed:match("^%s*(%d+)%s*ft") or speed:match("^%s*(%d+)%s*$"))
end

-- A reaction can change the mover between validation and a committed step.
-- Re-read movement inputs without parsing attack routines at every hook.
function movementState(npc,spent)
    local node=DB.findNode(npc.id)
    if not node then return end
    local reason,limited=incapacitated(node)
    if reason then return end
    local mover={native=npc.native,disabled=limited,speed=landSpeed(field(node,"speed"):lower())}
    if not EffectManager or not EffectManager.hasCondition then mover.effects=effects(node) end
    return MCMEconomy.state(mover,spent)
end

function read(id)
    local node=DB.findNode(id)
    assert(canAct(node),"NPC unavailable or unable to act")
    local a,why=PF1MapGeometry.getActor(id)
    assert(a and a.map and a.token,why or "Missing token or map")
    local speed=field(node,"speed"):lower()
    local skills=field(node,"skills"):lower():gsub("−","-"):gsub("–","-")
    local acro=skills:match("%f[%a]acrobatics%s*([+-]%s*%d+)")
    local fx,signature=effects(node)
    local text={}
    for _,key in ipairs({"specialattacks","specialqualities","abilities","text","description","feats"}) do
        text[#text+1]=field(node,key)
    end
    for _,list in ipairs({"abilitylist","specialabilitylist","abilities"}) do
        for _,v in ipairs(DB.getChildList(node,list)) do
            text[#text+1]=DB.getValue(v,"name","").." "..DB.getValue(v,"description","")
        end
    end
    local traits=table.concat(text," "):lower():gsub("sneak%s+attack%s*%b()","sneak attack ")
    local count,sides=traits:match("sneak%s+attack%s*:?%s*%+?%s*(%d+)[dD](%d+)")
    local npc={id=id,name=DB.getValue(node,"name",""),source=identity(node),native=ActorManager.resolveActor(node),
        map=a.map,x=a.x,y=a.y,size=a.size,token=a.token,faction=a.faction,reach=a.effective,baseReach=a.base,minimum=a.minimum,
        speed=landSpeed(speed),
        intelligence=intelligence(node),hp=DB.getValue(node,"hp",0)-DB.getValue(node,"wounds",0),health=ActorHealthManager.getHealthStatus(node),
        acrobatics=acro and tonumber((acro:gsub("%s",""))),effectKey=signature,effects=fx,
        caster=caster(node),entries={},attacks={}}
    npc.rangedAbilities=field(node,"specialqualities"):lower()
    for _,effect in ipairs(DB.getChildList(node,"effects")) do
        local label=DB.getValue(effect,"label",""):lower()
        if DB.getValue(effect,"isactive",1)==1 and label:find("point[%s%-]+blank%s+shot") then
            npc.printedPBSAttack=npc.printedPBSAttack or label:find("%f[%a]atk%s*:")
            npc.printedPBSDamage=npc.printedPBSDamage or label:find("%f[%a]dmg%s*:")
        end
        if DB.getValue(effect,"isactive",1)==1 and #DB.getChildList(effect,"targets")==0
            and (label:match("^point%-?%s*blank master%s*%b()$") or label=="close combat shot") then
            npc.rangedAbilities=npc.rangedAbilities.." "..label
        end
    end
    npc.feintTarget=field(node,"mcm.feint")
    local expires=tonumber(field(node,"mcm.feintUntil"))
    if expires and DB.getValue("combattracker.round",0)>expires then npc.feintTarget="" end
    npc.bluff=tonumber((skills:gsub("([+-])%s+","%1"):match("%f[%a]bluff%s*([+-]%d+)")))
    -- Skill Checks also accepts standard untrained skills. Require a real
    -- ability score so a missing sheet field cannot create a guessed bonus.
    local function untrained(ability)
        if ActorManager35E and ActorManager35E.getAbilityBonus and tonumber(field(node,ability)) then
            return ActorManager35E.getAbilityBonus(npc.native,ability)
        end
    end
    npc.acrobatics=npc.acrobatics or untrained("dexterity")
    npc.escapeArtist=tonumber((skills:gsub("([+-])%s+","%1"):match("%f[%a]escape%s+artist%s*([+-]%d+)"))) or untrained("dexterity")
    npc.bluff=npc.bluff or untrained("charisma")
    local block=field(node,"babgrp"):upper()
    local printed=tonumber(block:match("CMB%s*([+%-]?%d+)"))
    npc.maneuverText=block:lower()
    npc.bab=number(node,"bab") or tonumber(block:match("^%s*([+-]?%d+)") or block:match("BAB%s*([+-]?%d+)") or block:match("BASE%s+ATK%s*([+-]?%d+)"))
    npc.cmb=number(node,"grapple") or number(node,"cmb")
    if not npc.cmb or npc.cmb==0 then npc.cmb=printed or npc.cmb end
    npc.strength,npc.dexterity=tonumber(field(node,"strength")),tonumber(field(node,"dexterity"))
    npc.charisma=tonumber(field(node,"charisma"))
    if npc.strength and npc.strength>0 then npc.str=math.floor((npc.strength-10)/2) end
    if npc.dexterity and npc.dexterity>0 then npc.dex=math.floor((npc.dexterity-10)/2) end
    if ActorCommonManager and ActorCommonManager.getSize then
        npc.sizeCategory,npc.baseSize=ActorCommonManager.getSize(npc.native,{bIgnoreExpire=true})
        npc.baseSize=npc.baseSize or npc.sizeCategory
    end
    npc.grabText=(text[1].." "..text[2]):lower()
    local rakeNote=npc.grabText:match("%f[%a]rake%s*%b()%s*([^,;]*)")
    npc.exemptRake=rakeNote and (rakeNote:find("without penalty") or rakeNote:find("no penalty"))
    npc.init=number(node,"initresult")
    npc.temporary=number(node,"hptemp") or 0
    npc.restricted=restriction(npc.native,fx,speed,traits)
    if count and tonumber(count)>0 and tonumber(count)<=50 and tonumber(sides)<=100 and tonumber(sides)>1 then
        npc.sneak={count=tonumber(count),sides=tonumber(sides)}
    end
    npc.training=traits.." "..field(node,"specialabilities"):lower()
    MCMFeats.inspect(npc,field(node,"feats"))
    MCMAbilities.inspect(npc,(text[1].." "..field(node,"specialabilities").." "..text[2]):lower())
    MCMCMB.inspect(npc,printed)
    local _,limited=incapacitated(node)
    npc.disabled=limited
    npc.state=MCMEconomy.state(npc)
    npc.generated=MCMGeneration.read(node)
    entries(npc,node,text[1])
    MCMWeapons.rapidShots(npc)
    MCMAbilities.bind(npc)
    for _,r in ipairs(npc.attacks) do
        if r.grab then npc.hasGrab=true end
        if (r.grab or r.trip) and MCMAbilities.supportsResults() then npc.track=true end
        if (r.trip or r.grab or npc.abilities.rend or npc.abilities.tw or npc.abilities.gap) and not npc.track then
            npc.missingVerdict=true
        end
    end
    return npc
end


-- Read the same structures as a PC weapon button without constructing a roll.
function routines(t)
    if t.attacks then return t.attacks end
    local body=t.body or {}
    local src={id=t.id,native=t.native,strength=t.strength,dexterity=t.dexterity,feats=t.feats,training=t.traits,entries={},attacks={},baseReach=body.base or 5,reach=body.effective or 5}
    local node=DB.findNode(t.id)
    if node and not ActorManager.isPC(t.native) then entries(src,node) end
    local sheet=ActorManager.getCreatureNode and ActorManager.getCreatureNode(t.native)
    if sheet and CharManager and CharManager.getWeaponAttackRollStructures then
        for _,w in pairs(DB.getChildList(sheet,"weaponlist")) do
            local _,atk=CharManager.getWeaponAttackRollStructures(w)
            local _,dmg=CharManager.getWeaponDamageRollStructures(w)
            if atk and dmg and not atk.cm then
                local kind=atk.range=="R" and "ranged" or "melee"
                local b=DB.getValue(sheet,"attackbonus.base",0)+ActorManager35E.getAbilityBonus(t.native,atk.stat)
                    +DB.getValue(w,"bonus",0)
                for _,k in ipairs({"size","misc","temporary"}) do b=b+DB.getValue(sheet,"attackbonus."..kind.."."..k,0) end
                local steps={}
                local count=math.min(12,math.max(1,DB.getValue(w,"attacks",1)))
                for j=1,count do
                    local a={}
                    for k,v in pairs(atk) do a[k]=v end
                    a.modifier=b+DB.getValue(w,"attack"..j.."modifier",0)-5*(j-1)
                    steps[j]={attack=a,damage=dmg}
                end
                local ref=MCMWeapons.routine(src,{steps=steps,label=atk.label},atk.label,DB.getPath(w))
                if ref and not ref.incompatible then
                    ref.full=count>1
                    MCMWeapons.sequence(src,ref)
                    ref.weaponPath=DB.getPath(w)
                    local _,link=DB.getValue(w,"shortcut","","")
                    local item=link and link~="" and DB.findNode(link)
                    ref.equipped=(not item or DB.getValue(item,"carried",2)==2) and DB.getValue(w,"carried",2)==2
                    src.attacks[#src.attacks+1]=ref
                end
            end
        end
    end
    t.attacks=src.attacks
    return t.attacks
end
