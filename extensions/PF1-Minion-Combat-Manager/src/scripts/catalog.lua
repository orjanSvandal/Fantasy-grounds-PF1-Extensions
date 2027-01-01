-- Pure PF1 recognition. Nothing in this file may start an action or roll.
local families={
    {"poison","Poison"},{"disease","Disease"},{"breath","Breath Weapon"},{"web","Web"},
    {"rage","Rage"},{"smite","Smite Evil"},{"stunning","Stunning Fist"},{"trample","Trample"},
    {"fear","Frightful Presence"},{"gaze","Gaze"},{"swallow","Swallow Whole"},
    {"fast","Fast Healing","native"},{"regen","Regeneration","native"},{"sr","Spell Resistance","native"},
    {"rend","Rend","routine"},{"grab","Grab","routine"},{"trip","Trip","routine"},
    {"constrict","Constrict","routine"},{"pounce","Pounce","routine"},{"rake","Rake","routine"},
    {"rock","Rock Throwing","routine"},{"staggered","Staggered","native"},
    {"rapid","Rapid Shot","routine"},{"manyshot","Manyshot","routine"},{"vital","Vital Strike","routine"},{"sneak","Sneak Attack","routine"},
    {"power","Power Attack","routine"},{"aim","Deadly Aim","routine"},{"tw","Two-Weapon Rend","routine"}
}
local ability={str="STR",strength="STR",dex="DEX",dexterity="DEX",con="CON",constitution="CON",
    int="INT",intelligence="INT",wis="WIS",wisdom="WIS",cha="CHA",charisma="CHA"}
local function clean(s)
    return tostring(s or ""):lower():gsub("<[^>]*>"," "):gsub("—"," "):gsub("–","-"):gsub("\194\160"," "):gsub("%s+"," ")
end
local function interval(amount,unit)
    if amount and ({round=true,day=true,hour=true,minute=true})[unit] then
        return {amount=tonumber(amount) or amount,unit=unit}
    end
end
local function duration(text)
    local a,u=text:match("for%s+([%dd+]+)%s+(%a+)")
    if u then return interval(a,(u:gsub("s$",""))) end
end
local function save(text)
    local typ=text:match("%f[%a](fort%a*)%f[%A]") or text:match("%f[%a](ref%a*)%f[%A]") or text:match("%f[%a](will)%f[%A]")
    return typ and ({fort="fortitude",ref="reflex",will="will",fortitude="fortitude",reflex="reflex"})[typ],
        tonumber(text:match("dc%s*(%d+)"))
end
local function terms(text,affliction)
    local list={}
    for amount,stat,suffix in text:gmatch("(%d+d?%d*[%+%-]?%d*)%s+(%a+)%s*(%a*)") do
        if ability[stat] then
            local kind=({damage="abilityDamage",drain="abilityDrain",penalty="abilityPenalty"})[suffix]
            if not kind and affliction and (suffix=="" or suffix=="and") then kind="abilityDamage" end
            if kind then
                local item={kind=kind,amount=tonumber(amount) or amount,ability=ability[stat]}
                if kind=="abilityPenalty" then
                    item.duration=duration(text)
                    if not item.duration then return {} end
                end
                list[#list+1]=item
            end
        end
    end
    return list
end
-- Inventory only. Save text in another component must not hide a
-- qualifying touch. The exact component must pass direct() at binding.
function hasLoss(fields)
    for _,field in ipairs({"melee","atk","fullatk","ranged"}) do
        if #terms(clean(fields[field]),false)>0 then return true end
    end
    return false
end
function direct(text)
    text=clean(text)
    local items=terms(text,false)
    if #items==0 then return end
    local sv,dc=save(text)
    if text:find("half") or text:find("partial") then return end
    if (sv or dc or text:find("save")) and not (sv and dc and text:find("negat")) then return end
    return {value="instant",name="Ability loss",items=items,save=sv,dc=dc}
end
local function parseAffliction(a,text)
    local method=text:match("%f[%a](injury)%f[%A]") or text:match("%f[%a](contact)%f[%A]")
    local rate,tail=text:match("frequency%s*:?%s*1%s*/%s*(%a+)([^;]*)")
    local frequency=interval(1,rate)
    local unit,period=(tail or ""):match("for%s+(%d+)%s+(%a+)")
    if tail and tail:find("for") and (not period or period:gsub("s$","")~=rate) then frequency=nil end
    a.attacks={}
    local delivery=text:match("([^;|]+)%s+"..(method or "injury")) or ""
    for _,name in ipairs({"bite","claw","sting","slam","gore","tentacle","talon","touch","tongue","spine"}) do
        if delivery:match("%f[%a]"..name.."s?%f[%A]") then a.attacks[name]=true end
    end
    local onset,u=text:match("onset%s*:?%s*([%dd+]+)%s+(%a+)")
    local cure=text:match("cure%s*:?%s*(%d+)%s+")
    local effect=text:match("%f[%a]effect%s*:?%s*([^;]+)") or ""
    local items=terms(effect,true)
    local incomplete=false
    for _,condition in ipairs({"sickened","staggered","nauseated","unconscious","blinded","paralyzed","fatigued"}) do
        if effect:find("%f[%a]"..condition.."%f[%A]") then
            if not duration(effect) then incomplete=true end
            items[#items+1]={kind="condition",name=condition:gsub("^%l",string.upper),duration=duration(effect)}
        end
    end
    local p={name=a.name,kind=a.id,method=method,save=a.save,baseDC=a.dc,frequency=frequency,
        onset=u and interval(onset,(u:gsub("s$",""))),checks=tonumber(unit),effects={failure=items},
        cure=cure and {successes=tonumber(cure),consecutive=text:find("consecutive")~=nil}}
    a.profile=p
    if incomplete or not (p.method and p.save and p.baseDC and frequency and p.cure and #items>0)
        or (text:find("onset") and not p.onset) or (p.kind=="poison" and not p.checks)
        or text:find("secondary") or text:find("initial damage") then
        a.reason="Check delivery, save, interval, duration, consequences and cure"
    end
end
local function describe(id,name,text,owner)
    local a={id=id,name=name,text=text,owner=owner or "review",duration=duration(text)}
    a.save,a.dc=save(text)
    a.uses=tonumber(text:match("(%d+)%s*/%s*day"))
    a.rounds=tonumber(text:match("(%d+)%s+rounds?%s*/%s*day"))
    a.range=tonumber(text:match("(%d+)[%s%-]*ft") or text:match("(%d+)[%s%-]*foot") or text:match("(%d+)%s*feet"))
    a.shape=text:match("(cone)") or text:match("(line)") or text:match("(burst)")
    a.action=text:match("(%a+) action")
    a.recharge=text:match("every%s+([%dd+]+)%s*round") or text:match("([%dd+]+)%s*rounds?%s+recharge")
    local count,sides,mod,kind=text:match("(%d+)d(%d+)([+%-]?%d*)%s*(%a+)")
    if count then
        a.dice=tonumber(count)
        a.sides=tonumber(sides)
        a.mod=tonumber(mod) or 0
        if ({fire=true,cold=true,electricity=true,acid=true,sonic=true,bludgeoning=true})[kind] then a.damageType=kind end
    end
    a.hd=tonumber(text:match("(%d+) hd"))
    a.limit=text:match("(%a+) or smaller")
    a.trigger=text:match("when ([^.;]+)")
    a.condition=text:match("(shaken)") or text:match("(panicked)") or text:match("(paralyzed)") or text:match("(petrified)")
    if id=="regen" or id=="fast" then
        a.amount=tonumber(text:match("(%d+)"))
        if id=="regen" then a.suppression=text:match("%d+%s*%(([^)]+)%)") end
    elseif id=="swallow" then
        a.ac=tonumber(text:match("ac%s*(%d+)"))
        a.cut=tonumber(text:match("(%d+)%s+hp"))
    elseif id=="gaze" then a.passive=true; a.active=true
    elseif id=="fear" then a.immunity=text:match("(%d+ hours?)") end
    if owner then return a end
    if id=="poison" or id=="disease" then
        a.owner="rider"
        parseAffliction(a,text)
    elseif id=="breath" then
        a.half=text:find("half")~=nil
        a.action=a.action or "standard"
        if not (a.range and (a.shape=="line" or a.shape=="cone") and a.save and a.dc and a.dice
            and a.dice<=50 and a.sides>=2 and a.damageType and (a.half or text:find("negat")))
            or text:find(" plus ") or (a.uses and a.recharge) then
            a.reason="Check area, typed damage, save result and costs"
        else a.owner="cast" end
    elseif id=="stunning" then
        a.action="declare"
        if a.uses and a.dc and (not a.save or a.save=="fortitude") then
            a.owner="declaration"
            a.link={value="instant",name=name,save="fortitude",dc=a.dc,tags={"stunning"},
                items={{kind="condition",name="Stunned",duration={amount=1,unit="round"}}}}
        else a.reason="Confirm daily uses and Fortitude DC" end
    elseif id=="web" then
        a.escape=tonumber(text:match("escape artist dc%s*(%d+)") or text:match("escape dc%s*(%d+)"))
        a.hp=tonumber(text:match("(%d+) hp"))
        a.hardness=tonumber(text:match("hardness (%d+)"))
        a.reason="Requires a printed ranged touch Web attack, daily uses and escape DC"
    elseif id=="rage" then
        a.reason="Verify classic pre-rage statistics and rounds per day"
        a.action="free"
    elseif id=="smite" then
        a.attack=tonumber(text:match("%+(%d+) attack"))
        a.damage=tonumber(text:match("%+(%d+) damage"))
        a.ac=tonumber(text:match("%+(%d+) deflection"))
        a.action="swift"
        a.reason="Verify printed attack, damage and deflection bonuses and target"
    elseif id=="fear" then a.reason="Review HD, trigger, fear tiers and immunity period"
    elseif id=="gaze" then a.reason="Choose active or passive gaze and resolve averting eyes"
    elseif id=="swallow" then
        local dice,dmg=text:match("%((%d+d%d+[%+%-]?%d*)%s+(%a+)")
        if dice and ({acid=true,fire=true,cold=true,bludgeoning=true})[dmg] and not text:find(" plus ") and a.ac and a.cut then
            a.internal=dice.." "..dmg
        end
        a.reason="Confirm bite hold, size, internal damage and manual escape"
    elseif id=="trample" then
        a.reason="GM must verify path and target defenses"
        a.action="full-round"
        a.limit="smaller"
        local dice,die,bonus=text:match("%((%d+)d(%d+)([+-]?%d*)")
        if dice and a.dc and (not a.save or a.save=="reflex") and not text:find(" plus ") then
            a.dice,a.sides,a.mod=tonumber(dice),tonumber(die),tonumber(bonus) or 0
            if a.dice>0 and a.dice<=50 and a.sides>=2 and a.sides<=100 then
                a.save,a.half,a.damageType="reflex",true,"bludgeoning"
                a.derived="PF1 Trample, one victim after movement and defensive choice"
            end
        end
    end
    return a
end

function energyReady()
    return PF1AutoDamageLinks and PF1AutoDamageLinks.energyDrainVersion==1
        and PF1ResourceManager and PF1ResourceManager.hasCapability
        and PF1ResourceManager.hasCapability("energyDrain")
end

-- Supply the printed, unscaled profile. Only the provider resolves hits.
function bindEnergy(step,text,profile)
    if not profile or not text:find("%f[%a]energy%s+drain%f[%A]") then return end
    step.energyDrain={levels=profile.levels,dc=profile.dc,criticalMultiplier=profile.criticalMultiplier}
    if not (step.damage and step.damage.clauses and step.damage.clauses[1]) then step.noWeaponDamage=true end
    return true
end
function energy(text)
    text=clean(text)
    local spec=text:match("%f[%a]energy drain%s*%([es][xu]%)%s*(%b())") or text:match("%f[%a]energy drain%s*(%b())")
    if not spec or text:find("energy drain.-energy drain") then return end
    local levels=tonumber(spec:match("^%(%s*(%d+)%s+levels?%f[%A]") or spec:match("^%(%s*(%d+)%s+negative levels?%f[%A]"))
    local dc=tonumber(spec:match("dc%s*(%d+)"))
    if not levels or levels<1 or not dc or dc<1 or spec:find("immediate") or spec:find("negates") then return end
    local fixed=spec:find("not doubled") or spec:find("does not double") or spec:find("no critical")
    if spec:find("crit") and not fixed then return end
    return {levels=levels,dc=dc,criticalMultiplier=fixed and 1 or 2}
end

function energyCount(step,verdict)
    local a=step.energyDrain
    if not a or not verdict or verdict.hit~=true then return 0 end
    return a.levels*(verdict.critical==true and a.criticalMultiplier or 1)
end

function scan(fields)
    local result={}
    local text=clean(table.concat({fields.specialattacks or "",fields.specialqualities or "",
        fields.defensiveabilities or "",fields.sq or "",fields.feats or "",fields.atk or "",
        fields.fullatk or "",fields.ranged or "",fields.melee or ""}," "))
    if text:find("%f[%a]energy drain%f[%A]") then
        local spec=energy(fields.specialattacks)
        local description=spec and (spec.levels.." per hit, DC "..spec.dc) or "check levels and DC"
        local entry={id="energy",name="Energy Drain",profile=spec,owner="routine"}
        if not spec or not energyReady() then
            entry.owner="review"
            entry.reason="GM only - "..description..", check Auto Damage 1.14 and Resource Manager 2.3"
        end
        result.energy=entry
    end
    local body=clean(fields.details)
    local spells=clean((fields.spells or "").." "..(fields.spelllike or ""))
    if text:find("%f[%a]sr%s+%d+") then text=text.." spell resistance "..text:match("%f[%a]sr%s+(%d+)") end
    for _,row in ipairs(families) do
        local id,name,owner=row[1],row[2],row[3]
        local word=name:lower()
        local pattern="%f[%a]"..word:gsub("%-","%%-").."%f[%A]"
        local start=text:find(pattern) or body:find(pattern)
        if start or (id=="sr" and tonumber(fields.sr or "") and tonumber(fields.sr)>0) then
            local chunk=text:match(pattern.."%s*%([es][xu]%)%s*%b()") or text:match(pattern.."%s*%b()")
                or text:match(pattern.."[^,;]*") or word
            if id=="smite" or id=="rage" or id=="stunning" or id=="web" then
                chunk=text:match(pattern.."%s*%d+%s*/day%s*%b()") or chunk
            end
            if id=="poison" or id=="disease" then
                local source=clean(fields.specialattacks)
                chunk=source:match(pattern.."[^|]-cure%s*:?%s*%d+[^;,]*") or chunk
            end
            local detail=body:match(pattern.."%s*%([es][xu]%)[^|]*") or body:match(pattern.."[^|]*")
            -- Do not borrow a later ability's save, duration or resource.
            if detail then
                local first,tail=detail:sub(1,#word),detail:sub(#word+1)
                tail=tail:gsub("^%s*%([es][xu]%)","")
                detail=first..tail:gsub("%s+[%a ]+%([es][xu]%).*$","")
                if id=="poison" or id=="disease" then
                    detail=detail:match("^.-cure%s*:?%s*%d+[^;%.]*") or detail
                end
            end
            local a=describe(id,name,chunk..(detail and " "..detail or ""),owner)
            if id=="poison" or id=="disease" then
                if not next(a.attacks) and not clean((fields.atk or "").." "..(fields.melee or "").." "..(fields.fullatk or "").." "..(fields.ranged or "")):find(pattern) and not detail then
                    a.reason="No attack association"
                end
                if detail and detail:find("dc%s*%d+.-dc%s*%d+") then a.reason="Review multiple save DCs" end
            end
            if id=="breath" and (text:find("breath weapon.-breath weapon") or
                a.recharge==nil and a.uses==nil and not a.text:find("at will")) then
                a.reason="Check multiple profiles or unspecified breath recovery"
            end
            if id=="rage" and (text:find("greater rage") or text:find("mighty rage")) then a.variant=true end
            if id=="sr" then a.amount=tonumber(fields.sr) or tonumber(chunk:match("%d+")) end
            if id=="web" then
                local attack=clean(table.concat({fields.ranged or "",fields.atk or "",fields.melee or ""}," "))
                local modifier=attack:match("%f[%a]web%s+([+-]%d+)%s+ranged%s+touch")
                if modifier and a.uses and a.escape and not a.recharge then
                    a.owner,a.reason,a.attack="weapon",nil,tonumber(modifier)
                    a.increment=tonumber(text:match("range increment%s*(%d+)")) or 10
                    a.maxRange=a.range or 50
                    if a.maxRange~=a.increment*5 then a.reason="Review nonstandard Web range" end
                    a.link={value="instant",name="Web DC "..a.escape,items={{kind="condition",name="Entangled"}}}
                end
            end
            result[id]=a
        elseif spells:find(pattern) then
            -- A spell named Poison supplies no evidence of a poisoned bite.
            result[id]={id=id,name=name,owner="spell",reason="Existing spell or spell-like entry only"}
        end
    end
    return result
end

function fromCT(node,original)
    local f={}
    if not original then
        local _,path=DB.getValue(node,"sourcelink","","")
        if path and path~="" then original=DB.findNode(path) end
    end
    for _,key in ipairs({"specialattacks","specialqualities","defensiveabilities","sr","feats","atk","fullatk",
        "melee","ranged","specialabilities","text","description","strength","dexterity","constitution","hd","babgrp"}) do
        local v=DB.getValue(node,key,"")
        if v=="" and original then v=DB.getValue(original,key,"") end
        f[key]=tostring(v)
    end
    local parts={f.specialabilities,f.text,f.description}
    for _,key in ipairs({"spells","spelllike"}) do
        local value=DB.getValue(node,key,"")
        if value=="" and original then value=DB.getValue(original,key,"") end
        f[key]=value
    end
    for _,list in ipairs({"abilitylist","specialabilitylist","abilities"}) do
        for _,entry in ipairs(DB.getChildList(original or node,list)) do
            parts[#parts+1]=DB.getValue(entry,"name","").." "..DB.getValue(entry,"description","")
        end
    end
    for _,row in ipairs(DB.getChildList(node,"attacks")) do f.melee=f.melee.." "..DB.getValue(row,"value","") end
    f.details=table.concat(parts,"|")
    local rows=scan(f)
    for _,id in ipairs({"poison","disease"}) do
        local a=rows[id]
        if a and a.profile then
            local family=DB.getValue(node,"mcmabilities."..id..".family","")
            if family=="" then family=DB.getValue(original or node,"name",""):gsub("%s+%d+$","") end
            family=clean(family):gsub("[^%a%d %-]","")
            if family~="" then a.profile.name=family.." "..a.name end
        end
    end
    return rows,f
end
