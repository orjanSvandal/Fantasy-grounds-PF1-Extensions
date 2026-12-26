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

function canAct(node)
    if not hostile(node) or DB.getValue(node,"hp",0)<=0 then return false end
    local h=ActorHealthManager
    local status=h.getHealthStatus(node)
    if h.isDyingOrDeadStatus(status) or status==h.STATUS_UNCONSCIOUS or status==h.STATUS_DISABLED then return false end
    if EffectManager and EffectManager.hasCondition then
        local actor=ActorManager.resolveActor(node)
        for _,condition in ipairs({"Dead","Unconscious","Paralyzed","Stunned"}) do
            if EffectManager.hasCondition(actor,condition,{bIgnoreExpire=true}) then return false end
        end
    end
    return true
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
            signature[#signature+1]=list[#list].."@"..table.concat(ids,",")
        end
    end
    table.sort(list)
    table.sort(signature)
    return table.concat(list,"; "),table.concat(signature,";")
end

local function number(node,key)
    if node then return tonumber((DB.getValue(node,key,""))) end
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
        denied=fx:find("flat%-?footed")~=nil,conceal=0,resist={},effectKey=signature,effects=fx}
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
    local key=ModifierManager and ModifierManager.getKey
    t.manualConceal=key and (key("DEF_TCONC") and .5 or key("DEF_CONC") and .2) or 0
    if nativeQueries then
        t.armor=ActorManager35E and ActorManager35E.getArmorComps and ActorManager35E.getArmorComps(native)
        t.denied=false
    elseif fx:find("tconc") or fx:find("invisible") or fx:find("displacement") or
        (actor and actor.effects:find("blinded")) or (key and key("DEF_TCONC")) then t.conceal=.5
    elseif fx:find("conceal") or fx:find("%f[%a]conc%f[%A]") or fx:find("blur") or
        (key and key("DEF_CONC")) then t.conceal=.2 end
    for chance in (fx.." "..(actor and actor.effects or "")):gmatch("vconc:%s*(%d+)") do
        t.conceal=math.min(1,math.max(t.conceal,tonumber(chance)/100))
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
    t.intelligence=number(sheet,"abilities.intelligence.score") or tonumber(field(n,"intelligence"))
    t.concentration=tonumber(spells:match("concentration%s*([+-]%d+)"))
    t.cmb=number(n,"grapple") or number(sheet,"attackbonus.grapple.total")
    t.init=number(n,"initresult")
    t.body=PF1MapGeometry.getActor(id)
    if ActorCommonManager and ActorCommonManager.getSize then
        t.sizeCategory=ActorCommonManager.getSize(native,{bIgnoreExpire=true})
    end
    t.disabled=ActorHealthManager.STATUS_DISABLED~=nil and
        ActorHealthManager.getHealthStatus(n)==ActorHealthManager.STATUS_DISABLED
    t.state=MCMEconomy.state(t)
    if t.body then t.x,t.y,t.map=t.body.x,t.body.y,t.body.map end
    if actor then t.distance=assert(PF1MapGeometry.measure(actor.map,actor.id,id,"distance")) end
    return t
end

local function entries(npc,node)
    local rows=DB.getChildList(node,"attacks")
    table.sort(rows,function(a,b) return DB.getPath(a)<DB.getPath(b) end)
    for i,row in ipairs(rows) do
        local line=DB.getValue(row,"value","")
        local full=i==2 or (i==1 and field(node,"atk")=="" and field(node,"fullatk")~="")
        if i<=2 and line~="" then
            for k,choice in ipairs(PF1AutoDamageRecords.npcChoices(npc.native,line)) do
                local key=DB.getPath(row).."/"..k
                local ref,why=MCMWeapons.routine(npc,choice,line,key)
                npc.entries[#npc.entries+1]={line=line,key=key,problem=why}
                if ref and (full or #choice.steps==1) then
                    ref.full=full
                    if ref.hasMelee then npc.melee=true end
                    if not ref.melee then npc.ranged=true end
                    npc.attacks[#npc.attacks+1]=ref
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
        speed=tonumber(speed:match("^%s*(%d+)%s*ft") or speed:match("^%s*(%d+)%s*$")),
        intelligence=tonumber(field(node,"intelligence")),hp=DB.getValue(node,"hp",0)-DB.getValue(node,"wounds",0),health=ActorHealthManager.getHealthStatus(node),
        acrobatics=acro and tonumber((acro:gsub("%s",""))),effectKey=signature,effects=fx,
        caster=caster(node),entries={},attacks={}}
    npc.feintTarget=field(node,"mcm.feint")
    npc.bluff=tonumber((skills:gsub("([+-])%s+","%1"):match("%f[%a]bluff%s*([+-]%d+)")))
    -- Skill Checks also accepts standard untrained skills. Require a real
    -- ability score so a missing sheet field cannot create a guessed bonus.
    local function untrained(ability)
        if ActorManager35E and ActorManager35E.getAbilityBonus and tonumber(field(node,ability)) then
            return ActorManager35E.getAbilityBonus(npc.native,ability)
        end
    end
    npc.acrobatics=npc.acrobatics or untrained("dexterity")
    npc.bluff=npc.bluff or untrained("charisma")
    npc.cmb=number(node,"grapple") or number(node,"cmb") or tonumber(field(node,"babgrp"):upper():match("CMB%s*([+%-]?%d+)"))
    npc.init=number(node,"initresult")
    npc.temporary=number(node,"hptemp") or 0
    npc.restricted=restriction(npc.native,fx,speed,traits)
    if count and tonumber(count)>0 and tonumber(count)<=50 and tonumber(sides)<=100 and tonumber(sides)>1 then
        npc.sneak={count=tonumber(count),sides=tonumber(sides)}
    end
    MCMFeats.inspect(npc,field(node,"babgrp"),field(node,"feats"))
    npc.state=MCMEconomy.state(npc)
    entries(npc,node)
    return npc
end


-- Read the same structures as a PC weapon button without constructing a roll.
function routines(t)
    if t.attacks then return t.attacks end
    local body=t.body or {}
    local src={id=t.id,native=t.native,entries={},attacks={},baseReach=body.base or 5,reach=body.effective or 5}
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
                if ref then
                    ref.full=count>1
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
