-- PC adapters only. Native construction supplies the base ability contribution.
local ordered = ipairs or function(t) return PF1AutoDamageRecords.ordered(t) end
local fields = {"role","pa","aim","pamult","sneak","dice","distance","base","ability","precision","manual","included","penalty","firearm"}

function pf()
    return DataCommon and DataCommon.isPFRPG and DataCommon.isPFRPG()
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
    if node and DB.getValue(node,"type",0)~=2 then return node,sheet end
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
    if not node then return end
    local config=DB.getChild(node,"pf1ad_offense")
    if not config and not step then return end
    local spec=overlay(settings(config),step and step.settings)
    local range=roll.sRange or roll.sPF1ADRange
    local mode=range=="M" and "melee" or range=="R" and "ranged"
    if not mode then return end
    local enabled=hit and (spec.sneak or DB.getValue(sheet,"pf1ad_combat.sneak","off"))=="on"
    if spec.manual=="force" then enabled=hit elseif spec.manual=="skip" then enabled=false end
    local count,sides=tostring(spec.dice or DB.getValue(sheet,"pf1ad_combat.dice","")):match("^(%d+)[dD](%d+)$")
    local facts=PF1AutoDamageMechanics.snapshot(source,target,{mode=mode,tags=roll.tActionTags,precision=enabled,opportunity=roll.bOpportunity}) or {}
    return {ruleset="PFRPG",source=PF1AutoDamageData.actorId(source),target=PF1AutoDamageData.actorId(target),
        facts=facts,settings=spec,actor={bab=DB.getValue(sheet,"attackbonus.base",0)},
        attack={mode=mode,firearm=spec.firearm=="yes",touch=(roll.sDesc or ""):find("[TOUCH]",1,true)~=nil},
        geometry=enabled and geometry(source,target,mode,roll) or {},
        sneakAttack={available=true,requested=enabled,manual=spec.manual=="force",
            dice={count=tonumber(count),sides=tonumber(sides)},
            maxRange=tonumber(spec.distance or DB.getValue(sheet,"pf1ad_combat.distance","")) or 30}}
end

local function evaluate(input,spec,clauses,abilityBonus)
    local attack=overlay(input.attack,{abilityMultiplier=tonumber(spec.ability),role=spec.role or "mainhand",powerAttackApplicable=spec.pa~="off",
        deadlyAimApplicable=spec.aim~="off",powerAttackMultiplier=tonumber(spec.pamult) or 1})
    local damage={clauses=clauses,base=tonumber(spec.base) or 1,precisionApplicable=spec.precision~="off"}
    if abilityBonus then
        local base=clauses[damage.base]
        damage.abilityBonus,damage.nativeMultiplier,damage.cap=abilityBonus,base.statmult,base.statmax
    end
    return PF1AutoDamageMechanics.evaluate(overlay(input,{attack=attack,damage=damage}))
end

-- Apply once, on the per-target copy, before the native modifier stage.
function modify(source,target,roll,path,step)
    if not pf() then return end
    local input=profile(source,target,path,step,roll,false)
    if not input then return end
    local result=evaluate(input,input.settings)
    local adjustment=input.settings.penalty=="yes" and result.mechanics.haste.additionalAttackModifier or result.attack.modifier
    if roll.sType=="damage" then
        local base=roll.clauses and roll.clauses[tonumber(input.settings.base) or 1]
        if not base or roll.bSpell or roll.bOngoing then return end
        adjustment=input.settings.included=="yes" and 0 or result.damage.modifier
        base.modifier=(base.modifier or 0)+adjustment
    end
    roll.nMod=(roll.nMod or 0)+adjustment
end

function entitlement(ticket)
    if pf() and ticket.producer and ticket.openingRoll then
        return profile(ticket.source,ticket.target,ticket.producer,ticket.step,ticket.openingRoll,true)
    end
end

function adjustDamage(ticket,damage)
    local row=ticket.row or {}
    local input=ticket.offense
    local spec=overlay(input and input.settings or ticket.step and ticket.step.settings or {},row.settings)
    local clauses=damage.clauses
    local base=clauses[tonumber(spec.base) or 1]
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
        end
        local result=evaluate(overlay(input,{facts=facts}),spec,clauses,ability)
        bonus=bonus+(spec.included=="yes" and (result.damage.abilityAdjustment or 0) or result.damage.modifier)
        if result.damage.precision and not input.precisionSpent then
            clauses[#clauses+1]=result.damage.precision
            input.precisionSpent=true
        end
    elseif ability then
        bonus=bonus+PF1AutoDamageMechanics.abilityAdjustment(ability,base.statmult,mult,base.statmax)
    end
    if mult then base.statmult=mult end
    base.modifier=(base.modifier or 0)+bonus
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
    EffectManager.notifyAddEffect(source,{sName=tag,nDuration=1,nInit=DB.getValue(ct,"initresult",0),sSource=DB.getPath(ct)})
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
    if key=="ability" or key=="pamult" then return n>=0 and n<=10 and n*2%1==0 end
    if key=="distance" then return n>=0 and n<=10000 end
    if key=="modifier" or key=="offset" then return n%1==0 and math.abs(n)<=100 end
    return n%1==0 and n>=1 and n<=20
end
