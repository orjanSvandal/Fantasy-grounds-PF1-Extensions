-- PC adapters only. Native construction supplies the base ability contribution.
local ordered = ipairs or function(t) return PF1AutoDamageRecords.ordered(t) end
local fields = {"role","pa","aim","pamult","offmult","sneak","dice","distance","base","ability","precision","manual","included","penalty","firearm"}

function pf()
    return DataCommon and DataCommon.isPFRPG and DataCommon.isPFRPG()
end

local cycle={auto="on",on="next",next="off",off="auto"}
function cycleSneak(sheet)
    if not pf() or not sheet or DB.isReadOnly(sheet) or not (Session.IsHost or DB.isOwner(sheet)) then return end
    if PF1AutoDamageLinks and PF1AutoDamageLinks.restoring() then return end
    local mode=PF1AutoDamageMechanics.sneakMode(sheet)
    DB.setValue(sheet,"pf1ad_combat.sneakmode","string",cycle[mode])
end

function settings(node)
    local result={}
    if node then
        for _,key in ordered(fields) do
            local value=DB.getValue(node,key,"")
            if value~="" and value~="inherit" then result[key]=value end
        end
    end
    return result
end

local function overlay(base,extra)
    local result={}
    for k,v in pairs(base) do result[k]=v end
    for k,v in pairs(extra or {}) do result[k]=v end
    return result
end

function weapon(source,path)
    if not source or not ActorManager.isPC(source) or not path then return end
    local sheet=ActorManager.getCreatureNode(source)
    if not sheet or path:match("^(.-)%.weaponlist%.[^.]+$")~=DB.getPath(sheet) then return end
    local node=DB.findNode(path)
    if node then return node,sheet end
end

local function geometry(source,target,mode,roll)
    local geo=PF1MapGeometry
    if not Session.IsHost or not geo or geo.version~=1 or not geo.attackEligibility then return {} end
    local result=geo.attackEligibility(source,target,{type=mode,properties={
        range=roll.sRange or roll.sPF1ADRange,description=roll.sDesc or "",
        full=(roll.sDesc or ""):find("[FULL]",1,true)~=nil,
        touch=(roll.sDesc or ""):find("[TOUCH]",1,true)~=nil}})
    if not result or result.errors and #result.errors>0 then return {} end
    local g={flanking=result.effective.flanking}
    if mode=="ranged" and geo.measure then g.distance=geo.measure(result.map,source,target,"distance") end
    return g
end

local function profile(source,target,path,step,roll,hit)
    local node,sheet=weapon(source,path)
    if roll.sType=="grapple" and not node then
        sheet=ActorManager.getCreatureNode(source)
        node=sheet
    end
    if not node or (roll.sType~="grapple" and DB.getValue(node,"type",0)==2) then return end
    local config=DB.getChild(node,"pf1ad_offense")
    local modern=DB.getValue(sheet,"pf1ad_combat.modern",0)==1
    if not modern and not config and not step and (not EffectManager or not EffectManager.hasTextOrTag) then return end
    local spec=overlay(settings(config),step and step.settings)
    local range=roll.sRange or roll.sPF1ADRange
    if roll.sType=="grapple" and range~="R" then range="M" end
    local mode=range=="M" and "melee" or range=="R" and "ranged"
    if not mode then return end
    local dice=DB.getValue(sheet,"pf1ad_combat.dice","")
    local limit=tonumber(DB.getValue(sheet,"pf1ad_combat.distance","")) or 30
    local category=DB.getValue(sheet,"pf1ad_combat.category","both")
    local enabled=hit and dice~="" and (category=="both" or category==mode)
    if not modern then
        enabled=hit and (spec.sneak or DB.getValue(sheet,"pf1ad_combat.sneak","off"))=="on"
        dice=spec.dice or dice
        limit=tonumber(spec.distance) or limit
    end
    if step and step.settings.sneak then enabled=hit and step.settings.sneak=="on" end
    if spec.manual=="force" then enabled=hit elseif spec.manual=="skip" then enabled=false end
    if mode=="melee" and step and step.settings.pamult then spec.offmult=step.settings.pamult end
    local parsed=PF1AutoDamageOffense.precision(dice)
    local facts=PF1AutoDamageMechanics.snapshot(source,target,{mode=mode,tags=roll.tActionTags,precision=enabled,opportunity=roll.bOpportunity}) or {}
    if not modern and not config and not step and not facts.powerAttack and not facts.deadlyAim then return end
    local firearm=spec.firearm=="yes"
    if mode=="ranged" and Session.IsHost and PF1MapGeometry and PF1MapGeometry.rangedWeapon then
        local info=PF1MapGeometry.rangedWeapon(DB.getValue(node,"name",""),source)
        firearm=firearm or info and info.firearm
    end
    local input={ruleset="PFRPG",source=PF1AutoDamageData.actorId(source),target=PF1AutoDamageData.actorId(target),
        facts=facts,settings=spec,actor={bab=DB.getValue(sheet,"attackbonus.base",0)},
        attack={mode=mode,maneuver=roll.sType=="grapple",firearm=firearm,touch=(roll.sDesc or ""):find("[TOUCH]",1,true)~=nil},
        geometry=enabled and geometry(source,target,mode,roll) or {},
        sneakAttack={available=true,requested=enabled,manual=spec.manual=="force",
            dice=parsed,maxRange=limit,unlimited=modern and limit==0}}
    PF1AutoDamageOffense.configure(input,source,target,sheet,node,roll,hit)
    return input
end

local function baseIndex(clauses,spec)
    if tonumber(spec.base) then return tonumber(spec.base) end
    for i,c in ordered(clauses or {}) do
        local kind=(c.dmgtype or ""):lower()
        if not kind:find("precision") and not kind:find("critical") then return i end
    end
    return 1
end

local function evaluate(input,spec,clauses,abilityBonus)
    local scale=tonumber(spec.offmult) or (input.attack.mode=="melee" and tonumber(spec.pamult)) or 1
    local attack=overlay(input.attack,{abilityMultiplier=tonumber(spec.ability),role=spec.role or "mainhand",powerAttackApplicable=scale>0 and spec.pa~="off",
        deadlyAimApplicable=not input.attack.maneuver and scale>0 and spec.aim~="off",powerAttackMultiplier=scale,deadlyAimMultiplier=scale})
    local damage={clauses=clauses,base=baseIndex(clauses,spec),precisionApplicable=spec.precision~="off"}
    if abilityBonus then
        local base=clauses[damage.base]
        damage.abilityBonus,damage.nativeMultiplier,damage.cap=abilityBonus,base.statmult,base.statmax
    end
    return PF1AutoDamageMechanics.evaluate(overlay(input,{attack=attack,damage=damage}))
end

function note(label,value)
    return " ["..label..": "..string.format("%+d",value).."]"
end

local function report(input,result,amount,record,damage)
    local melee=input.attack.mode=="melee"
    local feat=melee and result.mechanics.powerAttack or result.mechanics.deadlyAim
    if feat.active then
        -- Only this part of the dedicated tag is also in native EFFECTS.
        local share=(damage and feat.representedDamage or feat.representedAttack) or 0
        if record and share~=0 then
            record.nPF1ADReported=share
            amount=amount+share
        end
        return note(melee and "PA" or "DA",amount)
    end
    return ""
end

-- Apply once, on the per-target copy, before the native modifier stage.
function modify(source,target,roll,path,step)
    local routineText=""
    if step and (roll.sType=="attack" or roll.sType=="grapple") then
        if (step.common or 0)~=0 then routineText=note("Common ATK",step.common) end
        local delta=(step.offset or 0)+(step.modifier or 0)-(step.common or 0)
        if delta~=0 then routineText=routineText..note("Attack Adjustment",delta) end
        roll.sDesc=(roll.sDesc or "")..routineText
    end
    if not pf() then return end
    local input=profile(source,target,path,step,roll,false)
    if not input then return end
    local result=evaluate(input,input.settings)
    local adjustment=input.settings.penalty=="yes" and result.mechanics.haste.additionalAttackModifier or result.attack.modifier
    if roll.sType=="damage" then
        local base=roll.clauses and roll.clauses[baseIndex(roll.clauses,input.settings)]
        if not base or roll.bSpell or roll.bOngoing then return end
        adjustment=input.settings.included=="yes" and 0 or result.damage.modifier
        base.modifier=(base.modifier or 0)+adjustment
    end
    local text=""
    if roll.sType=="attack" or roll.sType=="grapple" then
        local haste=result.mechanics.haste.additionalAttackModifier
        if haste~=0 then text=note("Haste",haste) end
        local key=input.attack.mode=="melee" and "powerAttack" or "deadlyAim"
        if result.mechanics[key].active then
            PF1AutoDamageOffense.commitUses(source,input.actor.bonuses and input.actor.bonuses[key],roll)
        end
        text=text..report(input,result,adjustment-haste,roll,false)
    else text=report(input,result,adjustment,roll,true) end
    roll.sDesc=(roll.sDesc or "")..text
    roll.nMod=(roll.nMod or 0)+adjustment
end

-- Inspect the configured weapon damage without rolling or dispatching a link.
-- A non-damage link, disabled row or precision-excluded extra cannot spend Next.
local function qualifies(ticket,input)
    local function check(route,settings)
        if not route then return false end
        if route.kind=="links" then
            for i in ordered(route.links) do
                local dest=PF1AutoDamageLinks.nextRoute({route=route},i,true)
                if dest and dest.kind=="damage" and dest.path==ticket.producer and check(dest,settings) then
                    return true
                end
            end
            return false
        end
        if route.kind~="damage" or not route.path or not route.path:match("%.weaponlist%.[^.]+$") then return false end
        local node=weapon(ticket.source,route.path)
        if not node then return false end
        local _,action=CharManager.getWeaponDamageRollStructures(node)
        return action and action.clauses and evaluate(input,overlay(input.settings,settings),action.clauses).damage.precision~=nil
    end
    if ticket.step and ticket.step.damageRows then
        for _,row in ordered(ticket.step.damageRows) do
            if not row.extra and check(row.route,row.settings) then return true end
        end
        return false
    end
    return check(ticket.route)
end

local function claim(source)
    local sheet=ActorManager.getCreatureNode(source)
    if not sheet or not (Session.IsHost or DB.isOwner(sheet))
        or PF1AutoDamageMechanics.sneakMode(sheet)~="next" then return false end
    DB.setValue(sheet,"pf1ad_combat.sneakmode","string","auto")
    return PF1AutoDamageMechanics.sneakMode(sheet)=="auto"
end

function entitlement(ticket)
    if ticket.sneakClaimed then return ticket.sneakClaimed end
    if not pf() or not ticket.producer or not ticket.openingRoll or ticket.openingRoll.sType=="grapple" then return end
    local input=profile(ticket.source,ticket.target,ticket.producer,ticket.step,ticket.openingRoll,true)
    if input and input.facts.sneakMode=="next" then
        -- Claim before resolved listeners, prompts or the next target can run.
        -- All damage children retain the same hit snapshot and precisionSpent flag.
        if qualifies(ticket,input) then
            if claim(ticket.source) then ticket.sneakClaimed=input
            else input.sneakAttack.requested=false end
        else
            -- Roll & Link can select a weapon only after rolling. A skipped
            -- outcome must not consume Next or use another hit's claim.
            input.pendingNext=true
        end
    end
    return input
end

function adjustDamage(ticket,damage)
    local row=ticket.row or {}
    local input=ticket.offense
    local spec=overlay(input and input.settings or ticket.step and ticket.step.settings or {},row.settings)
    if input and input.attack.mode=="melee" and row.settings and row.settings.pamult then spec.offmult=row.settings.pamult end
    local clauses=damage.clauses
    local index=baseIndex(clauses,spec)
    local base=clauses[index]
    if not base then error("Missing base damage clause") end
    local bonus,mult,ability=row.modifier or 0,tonumber(spec.ability)
    if mult and mult~=(base.statmult or 1) then
        if not base.stat or base.stat=="" then error("Selected clause has no native ability") end
        ability=ActorManager35E.getAbilityBonus(ticket.source,base.stat)
    end
    if input then
        -- Keep the hit's opening and activation, but don't add a second
        -- precision clause if a reaction has since supplied one.
        local now=PF1AutoDamageMechanics.snapshot(ticket.source,ticket.target,
            {mode=input.attack.mode,tags=damage.tActionTags,precision=input.sneakAttack.requested})
        local facts=overlay(input.facts,{})
        if now then
            facts.represented=now.represented
            facts.precision=facts.precision or now.precision
            if now.noPrecision then facts.noPrecision=true end
        end
        local result=evaluate(overlay(input,{facts=facts}),spec,clauses,ability)
        bonus=bonus+(spec.included=="yes" and (result.damage.abilityAdjustment or 0) or result.damage.modifier)
        if ticket.combined then
            local item=result.mechanics[input.attack.mode=="melee" and "powerAttack" or "deadlyAim"]
            if item.active and spec.included~="yes" then bonus=bonus+item.representedDamage end
        end
        local amount=bonus-(row.modifier or 0)-(result.damage.abilityAdjustment or 0)
        local text=report(input,result,amount,not ticket.combined and damage,true)
        if ticket.summary and text~="" then
            ticket.summary.amount=(ticket.summary.amount or 0)+amount+(damage.nPF1ADReported or 0)
            ticket.summary.label=input.attack.mode=="melee" and "PA" or "DA"
            text=""
        end
        if result.damage.precision and not input.precisionSpent
            and (not input.pendingNext or claim(ticket.source)) then
            clauses[#clauses+1]=result.damage.precision
            input.precisionSpent=true
            text=text.." [Sneak Attack: "..input.sneakAttack.dice.text.."]"
        end
        if text~="" then
            damage.tAddText=damage.tAddText or {}
            table.insert(damage.tAddText,text)
        end
    elseif ability then
        bonus=bonus+PF1AutoDamageMechanics.abilityAdjustment(ability,base.statmult,mult,base.statmax)
    end
    if mult then base.statmult=mult end
    base.modifier=(base.modifier or 0)+bonus
    return index
end

-- Native CT effects are the sole activation state. Remove only a standalone
-- marker. Never delete a compound or third-party effect from the sheet UI.
function toggle(source,tag)
    if not pf() or (tag~="POWERATTACK" and tag~="DEADLYAIM") then return end
    local ct=ActorManager.getCTNode(source)
    if not ct then return PF1AutoDamage.tell("Add this character to the tracker first.") end
    local sheet=ActorManager.getCreatureNode(source)
    if not Session.IsHost and not DB.isOwner(sheet) then return end
    for _,node in ordered(DB.getChildList(ct,"effects")) do
        if DB.getValue(node,"label",""):upper()==tag then
            return EffectManager.notifyRemoveEffect(source,node)
        end
    end
    local label=tag=="POWERATTACK" and "Power Attack" or "Deadly Aim"
    if EffectManager.hasTextOrTag(source,label,{bIgnoreExpire=true}) or EffectManager.hasTextOrTag(source,tag,{bIgnoreExpire=true}) then
        return PF1AutoDamage.tell("Manage the existing "..label.." effect in the tracker.")
    end
    EffectManager.notifyAddEffect(source,{sName=tag,bPF1ADKeep=true,nDuration=1,nInit=DB.getValue(ct,"initresult",0),sSource=DB.getPath(ct)})
end

function open(node)
    if not node or DB.isReadOnly(node) then return end
    local sheet=DB.getChild(node,"...")
    if not sheet or not DB.getPath(sheet):match("^charsheet%.[^.]+$") then return end
    local w=Interface.openWindow("pf1ad_combat","")
    if w then w.loadWeapon(sheet,node) end
end

function valid(key,v)
    if v=="" then return true end
    if key=="dice" then
        local a,b=v:match("^(%d+)d(%d+)$")
        return a and tonumber(a)>0 and tonumber(a)<=50 and tonumber(b)>1 and tonumber(b)<=100
    end
    local n=tonumber(v)
    if not n then return false end
    if key=="pamult" then return n>=0 and n<=10 and n*2%1==0 end
    if key=="ability" or key=="offmult" then return n>=0 and n<=10 and v:match("^%d*%.?%d?%d?$")~=nil end
    if key=="distance" then return n>=0 and n<=10000 end
    if key=="modifier" or key=="common" or key=="offset" then return n%1==0 and math.abs(n)<=100 end
    return n%1==0 and n>=1 and n<=20
end
