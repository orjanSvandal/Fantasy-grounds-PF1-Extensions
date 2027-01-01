-- Host or local read-only adapter. Only snapshot touches FG. Evaluation
-- accepts detached facts so a planner can reuse them at many positions.
version = 1
local ordered = ipairs or function(t) return PF1AutoDamageRecords.ordered(t) end

local function nativeContributions(source, filter, facts)
    local q = EffectQueryManager
    if not q or not q.getEffectsDataByTag then return end
    -- Only attribute a simple labelled pair. A matching number on an
    -- unrelated effect isn't evidence of a feat.
    for _, tag in ordered({"ATK","DMG"}) do
        for _, effect in ordered(q.getEffectsDataByTag(source, tag, filter)) do
            local label = (effect.sLabel or ""):lower()
            local key = label:match("^power%s*attack%s*;") and "powerAttack"
                or label:match("^deadly%s*aim%s*;") and "deadlyAim"
                or (label:match("^haste%s*;") or label:match("^pf1adhaste%s*;")) and "haste"
            if key and effect.nActive == 1 then
                local item = facts.represented[key] or {}
                facts.represented[key] = item
                local field = tag == "ATK" and "attack" or "damage"
                local raw = label:match(";%s*" .. tag:lower() .. ":%s*([^;]+)")
                local amount = raw and tonumber(raw:match("^([+-]?%d+)%s*[%a%s]*$"))
                local _,matches = label:gsub(";%s*" .. tag:lower() .. ":", "")
                if item[field] or matches~=1 or not amount or label:find(";%s*ift?%s*:") then item.ambiguous = true end
                item[field] = amount
            end
        end
    end
end

-- The optional mode is part of the detached hit snapshot. Prediction never
-- consumes it, and NPCs and older callers continue to default to Auto.
function sneakMode(sheet)
    local value=sheet and DB.getValue(sheet,"pf1ad_combat.sneakmode","auto")
    if value=="next" or value=="on" or value=="off" then return value end
    return "auto"
end

function snapshot(source, target, opt)
    opt = opt or {}
    local q = EffectManager
    if not source or not q or not q.hasTextOrTag then return nil, "missing_effect_queries" end
    local melee = opt.mode == "melee"
    local filter = ActionCore and ActionCore.buildEffectFilter and ActionCore.buildEffectFilter({sRange=melee and "M" or "R",bOpportunity=opt.opportunity})
        or {melee and "melee" or "ranged","weapon"}
    local a = {bIgnoreExpire=true,rTarget=target,tFilter=filter,tActionTags=opt.tags}
    local b = {bIgnoreExpire=true,rTarget=source,tFilter=filter,tActionTags=opt.tags}
    local function has(tag) return q.hasTextOrTag(source,tag,a) end
    local f = {powerAttack=has("POWERATTACK") or has("Power Attack"),
        deadlyAim=has("DEADLYAIM") or has("Deadly Aim"),
        haste=has("Haste") or has("PF1ADHASTE"), represented={}}
    nativeContributions(source,a,f)
    if opt.precision and ActorManager and ActorManager.isPC and ActorManager.isPC(source) then
        f.sneakMode=sneakMode(ActorManager.getCreatureNode(source))
    end
    if not target or not opt.precision then return f end
    if not q.getBonusData or not q.getCompsDataByTag or not q.hasCondition or not q.getMaxMod then return f end
    local function dst(tag) return q.hasTextOrTag(target,tag,b) end
    local function condition(name) return q.hasCondition(target,name,b) end
    local function src(name) return q.hasCondition(source,name,a) end
    local ct=ActorManager and ActorManager.getCTNode and ActorManager.getCTNode(target)
    local traits=ct and (DB.getValue(ct,"specialqualities","").." "..DB.getValue(ct,"type","")):lower() or ""
    local function ability(name)
        return dst(name) or traits:find(name:lower(),1,true)~=nil or (ActorManager35E and ActorManager35E.hasSpecialAbility and ActorManager35E.hasSpecialAbility(target,name))
    end
    local blind = condition("Blinded")
    local blindFight = ActorManager35E and ActorManager35E.hasFeat and ActorManager35E.hasFeat(target,"Blind-Fight")
    local unseen = (src("Invisible") or blind) and not (melee and blindFight)
    f.noFlank = ability("Improved Uncanny Dodge") or ability("Cannot be flanked") or false
    local uncanny = ability("Uncanny Dodge") or ability("Improved Uncanny Dodge")
    f.denied = condition("Stunned") or condition("Cowering") or blind or condition("Pinned")
        or condition("Running") or condition("Climbing") or dst("@CA") or has("CA")
        or (not uncanny and (unseen or condition("Flat-Footed") or condition("Flatfooted"))) or false
    -- getKey consumes one-shot keys, even under a lock (on unlock). Older
    -- rulesets without a raw getter can only report effect-based concealment.
    local key = ModifierManager and ModifierManager.getRawKey
    f.conceal = math.max((q.getMaxMod(target,"VCONC",b) or 0)/100,(q.getMaxMod(source,"@VCONC",a) or 0)/100,
        (dst("TCONC") or condition("Invisible") or src("Blinded") or dst("Displacement") or key and key("DEF_TCONC")) and .5
        or (dst("CONC") or dst("Blur") or key and key("DEF_CONC")) and .2 or 0)
    f.noPrecision = ability("Immune to precision") or traits:find("immune:%s*precision")~=nil
        or traits:find("ooze")~=nil or traits:find("swarm")~=nil
    for _,comp in ordered(q.getCompsDataByTag(target,"IMMUNE",b)) do
        for _,kind in ordered(comp.remainder or {}) do
            if kind:lower()=="precision" or kind:lower()=="all" then f.noPrecision=true end
        end
    end
    for _,data in ordered({q.getBonusData(source,"DMG",a), (q.getBonusData(target,"@DMG",b))}) do
        for kind in pairs(data) do if kind:find("precision") then f.precision=true end end
    end
    if EffectQueryManager and EffectQueryManager.getEffectsDataByTag then
        for _,e in ordered(EffectQueryManager.getEffectsDataByTag(source,"DMG",a)) do
            if e.nActive==1 and e.sLabel:lower():match("sneak attack[^;]*;%s*dmg:") then f.precision=true end
        end
    end
    return f
end

local function reject(item,reason,status)
    item.status,item.reason,item.eligible = status or "ineligible",reason,false
    return item
end

local function precision(input, f, attack)
    local s, g, dmg = input.sneakAttack or {}, input.geometry or {}, input.damage or {}
    local mode=f.sneakMode or s.mode or "auto"
    local item = {scope="hit",active=false,mode=mode}
    if mode=="off" then return reject(item,"disabled") end
    if not s.requested or not s.available or dmg.precisionApplicable==false then return reject(item,"disabled") end
    local dice = s.dice
    if type(dice)~="table" or type(dice.count)~="number" or type(dice.sides)~="number" or dice.count%1~=0 or dice.sides%1~=0
        or dice.count<0 or dice.count==0 and (tonumber(dice.modifier) or 0)<=0 or dice.count>50 or dice.sides<2 or dice.sides>100 then return reject(item,"missing_dice","unknown") end
    if f.noPrecision then return reject(item,"precision_immunity") end
    if (f.conceal or 0)>0 then return reject(item,"concealment") end
    if f.noPrecision==nil or f.conceal==nil then return reject(item,"missing_defenses","unknown") end
    local ranged = attack.mode=="ranged"
    if ranged and not s.unlimited then
        if s.maxRange~=nil and (type(s.maxRange)~="number" or s.maxRange<0) then return reject(item,"invalid_range","unknown") end
        if type(g.distance)~="number" or g.distance<0 or g.freshness and g.freshness~="valid" then return reject(item,"unknown_distance","unknown") end
        if g.distance>(s.maxRange or 30) then return reject(item,"out_of_range") end
    end
    if not (mode=="on" or mode=="next" or s.manual or f.denied or g.denied) then
        if not ranged and (g.flanking==nil or g.freshness and g.freshness~="valid") then return reject(item,"missing_geometry","unknown") end
        if ranged or not g.flanking or f.noFlank or g.noFlank then return reject(item,"no_opening") end
    end
    local clauses = dmg.clauses or {}
    local base = clauses[dmg.base or 1]
    if not base or f.precision or dmg.existingPrecision or dmg.ambiguousPrecision then
        return reject(item,"ambiguous_precision","ambiguous")
    end
    local kind = base.dmgtype or ""
    for _,clause in ordered(clauses) do
        local k = (clause.dmgtype or ""):lower()
        if k:find("precision") or k:find("sneak%s*attack") or clause~=base and #(clause.dice or {})>0 and (k=="" or k==kind:lower()) then
            return reject(item,"ambiguous_precision","ambiguous")
        end
    end
    local terms = {}
    for i=1,dice.count do terms[i]="d"..dice.sides end
    item.clause={dice=terms,modifier=tonumber(dice.modifier) or 0,mult=1,dmgtype=(kind~="" and kind.."," or "").."precision"}
    item.status,item.active,item.eligible="eligible",true,true
    return item
end

local function haste(f)
    local represented = (f.represented or {}).haste or {}
    local item = {active=f.haste==true,scope="routine",attack=f.haste and 1 or 0,
        representedAttack=represented.attack or 0}
    if represented.ambiguous then item.status,item.reason="ambiguous","conflicting_effect"
    elseif f.haste==nil then item.status,item.reason="unknown","missing_effects"
    else item.status=item.active and "active" or "inactive" end
    item.additionalAttackModifier = item.active and not represented.attack and not represented.ambiguous and 1 or 0
    return item
end

function evaluateRoutine(input)
    if type(input)~="table" or input.ruleset~="PFRPG" then return nil,"unsupported_ruleset" end
    local h = haste(input.facts or {})
    local grants = {}
    if h.active and input.routine and input.routine.full then
        grants[1]={key="haste",group="haste-equivalent",count=1,scope="routine",
            fullAttackOnly=true,highestAttackBonus=true,duplicateFirstOnlyRows=false}
    end
    return {haste=h,grants=grants}
end

local function feat(input,key,mode)
    local a, actor, f = input.attack,input.actor or {},input.facts or {}
    local request = (actor.requested or {})[key]
    if request==nil then request=f[key] end
    local item = {requested=request==true,available=(actor.available or {})[key],active=false,scope="attack"}
    if a.mode~=mode then return reject(item,"not_applicable") end
    local rep = (f.represented or {})[key] or {}
    if rep.ambiguous then return reject(item,"conflicting_effect","ambiguous") end
    item.representedAttack,item.representedDamage=rep.attack or 0,rep.damage or 0
    local excluded=a[key.."Multiplier"]==0 or a[key.."Applicable"]==false or a.touch and not (mode=="ranged" and a.firearm)
    if excluded or not request or item.available==false then
        if (excluded or request==false) and (rep.attack or rep.damage) then item.attack,item.damage=0,0 end
        return reject(item,excluded and "not_applicable" or "disabled")
    end
    local bab = actor.bab
    if type(bab)~="number" or bab%1~=0 or bab<1 then return reject(item,"missing_bab","unknown") end
    local scale = mode=="ranged" and (a.deadlyAimMultiplier or 1) or a.powerAttackMultiplier
    local p = 1+math.floor(bab/4)
    if type(scale)~="number" or scale<0 or scale>10 then
        return reject(item,"invalid_multiplier","unknown")
    end
    local data=(actor.bonuses or {})[key] or {}
    if data.invalid then return reject(item,"invalid_formula","unknown") end
    item.status,item.active,item.eligible="eligible",true,true
    item.attack=(data.attack or -p)+(data.attackExtra or 0)
    item.damage=math.floor(((data.damage or 2*p)+(data.scaled or 0))*scale)+(data.flat or 0)
    item.multiplier=scale
    return item
end

-- The native clause already includes its printed ability. Apply only
-- the difference, preserving the cap and unscaled negative bonuses.
function abilityAdjustment(bonus,original,mult,cap)
    if cap and cap>0 then bonus=math.min(bonus,cap) end
    if bonus<=0 or not mult then return 0 end
    return math.floor(bonus*mult)-math.floor(bonus*(original or 1))
end

function evaluate(input)
    if type(input)~="table" or input.ruleset~="PFRPG" then return nil,"unsupported_ruleset" end
    local a,f = input.attack or {},input.facts or {}
    if a.mode~="melee" and a.mode~="ranged" then return nil,"missing_attack_mode" end
    local h = haste(f)
    local m = {haste=h,powerAttack=feat(input,"powerAttack","melee"),
        deadlyAim=feat(input,"deadlyAim","ranged"),sneakAttack=precision(input,f,a)}
    local result = {attack={modifier=h.additionalAttackModifier},damage={modifier=0,precision=m.sneakAttack.clause},
        mechanics=m,missing={},warnings={}}
    if h.status=="ambiguous" then table.insert(result.warnings,h.reason) end
    for _,item in ordered({m.powerAttack,m.deadlyAim,m.sneakAttack}) do
        if item.status=="unknown" then table.insert(result.missing,item.reason)
        elseif item.status=="ambiguous" then table.insert(result.warnings,item.reason)
        elseif item.attack then
            result.attack.modifier=result.attack.modifier+item.attack-item.representedAttack
            result.damage.modifier=result.damage.modifier+item.damage-item.representedDamage
        end
    end
    local damage=input.damage or {}
    if a.abilityMultiplier~=nil and (type(a.abilityMultiplier)~="number" or a.abilityMultiplier<0
        or a.abilityMultiplier>10) then
        table.insert(result.missing,"invalid_ability_multiplier")
    elseif damage.abilityBonus and a.abilityMultiplier~=nil then
        local delta=abilityAdjustment(damage.abilityBonus,damage.nativeMultiplier,a.abilityMultiplier,damage.cap)
        result.damage.abilityAdjustment=delta
        result.damage.modifier=result.damage.modifier+delta
    end
    if input.extraDamage then
        local action=PF1AutoDamageRecords.copy(damage)
        local base=action.clauses and action.clauses[damage.base or 1]
        if not base or (damage.base or 1)~=1 then return nil,"missing_weapon_base" end
        base.modifier=(base.modifier or 0)+result.damage.modifier
        if result.damage.precision then table.insert(action.clauses,result.damage.precision) end
        local apps,why=damageApplications({damage=action,offense=m,extraDamage=input.extraDamage})
        if not apps then return nil,why end
        result.damage.applications=apps
    end
    return result
end

-- Detached expansion of an already adjusted NPC component. A repeat uses
-- the same weapon, never the first arrow's once-per-hit precision.
extraDamageVersion=1

function appendDamage(base,extra,critical)
    for _,clause in ordered(extra.clauses) do
        if not critical then clause.mult=1 end
        table.insert(base.clauses,clause)
    end
end

function damageApplications(step)
    local copy=PF1AutoDamageRecords.copy
    if type(step)~="table" then return nil,"invalid_damage" end
    local primary=step.damage
    local extras=step.extraDamage or {}
    if not (type(primary)=="table" and type(primary.clauses)=="table" and type(primary.clauses[1])=="table") or type(extras)~="table" or #extras>39 then
        return nil,"invalid_damage"
    end
    for k in pairs(extras) do
        if type(k)~="number" or k%1~=0 or k<1 or k>#extras then return nil,"invalid_damage_link" end
    end
    local first={damage=copy(primary),weaponBases={1},critical=true,offense=copy(step.offense)}
    local list={first}
    for i=1,#extras do
        local link=extras[i]
        if type(link)~="table" or (link.application and link.application~="combined" and link.application~="separate")
            or (link.critical~=nil and type(link.critical)~="boolean") then return nil,"invalid_damage_link" end
        local weapon=link.damage==nil
        if link.damage~=nil and link.weaponDamage~=nil then return nil,"ambiguous_damage_link" end
        local action=copy(link.damage or link.weaponDamage or primary)
        if type(action)~="table" or type(action.clauses)~="table" or type(action.clauses[1])~="table" then return nil,"invalid_damage_link" end
        if weapon then
            if action.bSpell or action.bOngoing or (action.range and primary.range and action.range~=primary.range) then
                return nil,"incompatible_weapon_damage"
            end
            local keep={}
            for _,clause in ordered(action.clauses) do
                if not (clause.dmgtype or ""):lower():find("precision",1,true) then table.insert(keep,clause) end
            end
            if not keep[1] then return nil,"missing_weapon_damage" end
            action.clauses=keep
        end
        local combined=link.application=="combined"
        -- Native numerical feat effects fire once per application. Repeat
        -- their represented share only for weapons inside the same roll.
        if (combined and weapon) or (not combined and not weapon) then
            for _,key in ordered({"deadlyAim","powerAttack"}) do
                local item=step.offense and step.offense[key]
                if item and item.active then
                    local base=action.clauses[1]
                    base.modifier=(base.modifier or 0)+(weapon and 1 or -1)*(item.representedDamage or 0)
                end
            end
        end
        if combined then
            if weapon then table.insert(first.weaponBases,#first.damage.clauses+1) end
            appendDamage(first.damage,action,link.critical)
        else
            list[#list+1]={damage=action,critical=link.critical==true,weaponBases=weapon and {1} or {},
                offense=weapon and copy(step.offense) or nil}
        end
    end
    return list
end
