-- The ruleset reads cover keys in modAttack, before rolling. Do not touch
-- result handlers, defence comparison or confirmation.
local coverOption,flankOption="PF1MG_COVER","PF1MG_FLANK"
local rangeOption,touchOption="PF1MG_RANGE","PF1MG_FIREARM"
local keys={partial="DEF_PCOVER",cover="DEF_COVER",soft="DEF_COVER"}
local previous,wrapped,previousDamage
local previousTargets,targetsInstalled
local optionsRegistered
local function registerOptions()
    if optionsRegistered then return end
    local five=Session.RulesetName=="5E"
    if five then coverOption,flankOption="MG5_COVER","MG5_FLANK" end
    local choices={[coverOption]="Automatic Cover",[flankOption]="Automatic Flanking"}
    if not five then
        choices[rangeOption],choices[touchOption]="Automatic Range Penalties","Automatic Firearm Touch Attacks"
    end
    for key,label in pairs(choices) do
        OptionsManager.registerOptionData({sKey=key,sGroup="Map & Geometry Manager",sLabel=label,
            bLocal=false,sType="option_entry_cycler",
            tCustom={labels="None|All|Enemy Only|Ally Only",values="none|all|foe|friend",default=five and "none" or "all"}})
    end
    optionsRegistered=true
end
function onInit()
    if MGStartup.usesD20Bindings() or (Session and Session.RulesetName=="5E") then registerOptions() end
end
local function enabled(key,faction)
    local v=OptionsManager.getOption(key)
    return v=="all" or ((v=="foe" or v=="friend") and (not faction or v==faction))
end
function active()
    if enabled(coverOption) or enabled(flankOption) then return true end
    return MGStartup.usesD20Bindings() and (enabled(rangeOption) or (enabled(touchOption) and DataCommon.isPFRPG()))
end

function describe(r)
    if Session.RulesetName=="5E" then return MGFive.describe(r) end
    if r and r.sType=="damage" and r.sRange=="R" and not r.bSpell and not r.bOngoing
        and not r.sPF1ADTicketId and not r.sMGPBSLink and not r.sMGPBSApplied and enabled(rangeOption) and Session.RulesetName=="PFRPG" then
        return {type="ranged",properties={damage=true}}
    end
    if not r or r.sType~="attack" or r.sMGApplied or not r.sDesc then return end
    if ActionCore.isActionText(r.sDesc,"action_cm_tag") then return end
    local range=r.sRange
    if not range or range=="" then range=ActionAttackCore.decodeRangeText(r.sDesc) end
    if range~="M" and range~="R" then return end
    local label
    if range=="R" and not r.bSpell and (enabled(rangeOption) or enabled(touchOption)) then
        label=r.sLabel
        if not label or label=="" then label=ActionAttackCore.decodeLabelText(r.sDesc) end
    end
    local increment=Session.IsHost and tonumber(r.rangeincrement or r.rangeIncrement) or nil
    return {type=range=="M" and "melee" or "ranged",increment=increment,properties={range=range,spell=r.bSpell==true,description=r.sDesc,weapon=label,
        full=r.sDesc:find("[FULL]",1,true)~=nil,touch=r.sDesc:find("[TOUCH]",1,true)~=nil}}
end

local function current(a)
    if not a or MGNative.relocatingActor(a.id) then return false end
    if a.instance then
        local x,y=a.instance.getPosition()
        if x~=a.px or y~=a.py then return false end
    end
    return true
end

-- Only send per-roll decisions to the rolling machine. Never
-- include obstruction type, source of soft cover, partners or map records.
local function supplied(a,component)
    if not DB or not DB.findNode or not DB.getValue or not (DB.getChildList or DB.getChildren) then return false end
    local ct=DB.findNode(a.id)
    if not ct then return false end
    for _,effect in pairs((DB.getChildList or DB.getChildren)(ct,"effects") or {}) do
        local label=DB.getValue(effect,"label","")
        if MGWeapons.pointBlankName(label) and DB.getValue(effect,"isactive",1)==1
            and label:upper():match("%f[%a]"..component.."%s*:") then return true end
    end
    return false
end

function decision(source,target,attack)
    if not Session.IsHost or not attack then return end
    local a,t=MGRegistry.actors[source],MGRegistry.actors[target]
    if not current(a) or not current(t) or a.map~=t.map then return end
    local damage=attack.properties and attack.properties.damage
    local cover=not damage and enabled(coverOption,a.faction)
    local flank=attack.type=="melee" and enabled(flankOption,a.faction)
    if Session.RulesetName=="5E" then return MGFive.decision(a,t,attack,cover,flank) end
    local d,eligibility={}
    if cover or flank then
        local result=MGEligibility.evaluate(source,target,attack)
        if result then
            eligibility=result
            local effective=result.effective
            if cover and effective.cover=="total" then
                Comm.addChatMessage({font="systemfont",text="[MG] Total cover: "..a.name.." -> "..t.name..". Attack continues."})
            end
            d.key=cover and keys[effective.cover] or nil
            d.flank=flank and effective.flanking or false
        end
    end
    if attack.type~="ranged" then return d end
    local range=enabled(rangeOption,a.faction)
    local touch=enabled(touchOption,a.faction) and DataCommon.isPFRPG()
    local label=attack.properties and attack.properties.weapon
    local pbs
    if eligibility then pbs=eligibility.effective.pointBlankShot end
    if not damage and type(label)=="string" and (range or touch) then
        -- Resolve on the host from the attacker's own sheet, never a supplied DB path.
        local ok,r=pcall(MGWeapons.evaluate,a,t,{name=label,increment=attack.increment},{},eligibility)
        if ok and r then
            pbs=r.pointBlankShot
            d.outside=r.inRange==false and (range or r.weapon.touchIncrements>0)
            d.touch=touch and r.touch
            if range and not d.outside and r.penalty<0 then d.penalty=r.penalty end
        end
    end
    if range and Session.RulesetName=="PFRPG" and not (attack.properties and attack.properties.spell) then
        if pbs==nil and MGWeapons.hasPointBlank(a) then
            pbs=MGGrid.rangedDistance(MGRegistry.maps[a.map],a,t)<=30
        end
        if pbs then
            d.pbs=not damage and not supplied(a,"ATK")
            d.pbsDamage=not supplied(a,"DMG")
        end
    end
    return d
end

local function lookup(s,t,r)
    if not s or not t or not active() then return end
    local attack=describe(r)
    if not attack then return end
    local source,target=ActorManager.getCTNodeName(s),ActorManager.getCTNodeName(t)
    if Session.IsHost then return decision(source,target,attack) end
    return MGAttackClient.take(source,target,r,attack.type)
end

local function apply(s,t,r,...)
    local ok,d=pcall(lookup,s,t,r)
    if r and r.nMGRequest then r.nMGRequest,r.nMGIndex=nil,nil end
    if ok and d and type(d.pbsDamage)=="boolean" then
        -- Carry both yes and no on this specific per-target roll. No last-hit queue.
        r.sMGPBSSource,r.sMGPBSTarget=ActorManager.getCTNodeName(s),ActorManager.getCTNodeName(t)
        r.sMGPBSLink=d.pbsDamage and "yes" or "no"
    end
    if not ok or not d or not (d.advantage or d.pbs or d.key or d.flank or d.touch or d.penalty or d.outside) then
        return previous(s,t,r,...)
    end
    -- Do not displace a different manual selection in the native exclusion
    -- set. The native boolean key itself handles an identical selection.
    local mm=ModifierManager
    local key=d.key
    local added=false
    if key and mm and mm.getRawKey and mm.setKey then
        for _,k in ipairs({"DEF_COVER","DEF_PCOVER","DEF_SCOVER"}) do
            if k~=key and mm.getRawKey(k) then key=nil; break end
        end
        if key then
            added=not mm.getRawKey(key)
            mm.setKey(key,true)
        end
    end
    -- Use the same roll-local tag emitted by native ActionAttack.getRoll
    -- for rAction.touch. modAttack also checks it before adding ATT_TCH.
    if d.touch and not r.sDesc:find("[TOUCH]",1,true) then
        r.sDesc=r.sDesc.." [TOUCH]"
    end
    if d.advantage then r.bADV=true end
    local success,value=pcall(previous,s,t,r,...)
    if added then mm.setKey(key,false) end
    if not success then error(value) end
    if added then r.sDesc=r.sDesc.." [Auto Cover]" end
    if d.advantage then r.sDesc=r.sDesc.." [Flanking ADV]" end
    if d.flank then
        DiceRollManager.addRollEffectDiceMod(s,r,{},2)
        r.sDesc=r.sDesc.." [Flanke +2]"
    end
    if d.pbs and not r.sMGPBSApplied and not MGWeapons.pointBlankName(r.sDesc) then
        DiceRollManager.addRollEffectDiceMod(s,r,{},1)
        r.sDesc=r.sDesc.." [Point-Blank Shot +1]"
        r.sMGPBSApplied="1"
    end
    if d.outside then
        r.sDesc=r.sDesc.." [Beyond maximum range]"
    elseif d.penalty and not r.sMGRangeApplied and not r.nRangePenalty
        and not r.sDesc:upper():match("%[RANGE%s+%-?%d+%]") then
        DiceRollManager.addRollEffectDiceMod(s,r,{},d.penalty)
        r.sDesc=r.sDesc.." [RANGE "..d.penalty.."]"
    end
    r.sMGApplied="1"
    return value
end
-- Called only for a known weapon damage child, never inferred by timing
-- or matching labels. A mismatch must not fall through to a fresh range check.
function linkDamage(source,target,opening,roll,bases)
    if not roll or roll.sType~="damage" or roll.bSpell or roll.sRange=="M" or roll.bOngoing then return false end
    roll.sMGPBSLink,roll.sMGPBSBases="no",nil
    if not (opening and opening.sType=="attack" and opening.sMGPBSLink=="yes" and source and target) then return false end
    local a,b=ActorManager.getCTNodeName(source),ActorManager.getCTNodeName(target)
    if not a or not b or a~=opening.sMGPBSSource or b~=opening.sMGPBSTarget then return false end
    if bases then
        local ids={}
        local last=0
        for i=1,#bases do
            local id=bases[i]
            if type(id)~="number" or id%1~=0 or id<=last then return false end
            last=id
            ids[i]=tostring(id)
        end
        if last==0 then return false end
        roll.sMGPBSBases=table.concat(ids,",")
    end
    roll.sMGPBSSource,roll.sMGPBSTarget,roll.sMGPBSLink=a,b,"yes"
    return true
end

local function addDamage(s,t,r)
    if not s or not t or not r or r.sType~="damage" or r.bSpell or r.bOngoing or r.sMGPBSApplied
        or r.sRange=="M" or not r.sDesc or MGWeapons.pointBlankName(r.sDesc) then return end
    if r.sMGPBSLink then
        if r.sMGPBSLink~="yes" or r.sMGPBSSource~=ActorManager.getCTNodeName(s)
            or r.sMGPBSTarget~=ActorManager.getCTNodeName(t) then return end
    else
        if r.sRange~="R" or r.sPF1ADTicketId or r.sDesc:find("%[PF1AD [DS] ") then return end
        local d=lookup(s,t,r)
        if not d or not d.pbsDamage then return end
    end
    -- CoreRPG decodes sClauseData before multiplying critical clauses.
    local clauses=r.clauses
    if r.sClauseData then clauses=UtilityManager.decodeStringToTable(r.sClauseData) end
    if not clauses or not clauses[1] then return end
    local count,last=0,0
    for index in (r.sMGPBSBases or "1"):gmatch("%d+") do
        local i=tonumber(index)
        local base=clauses[i]
        if i>last and base and not (base.dmgtype or ""):lower():find("precision",1,true) then
            base.modifier=(base.modifier or 0)+1
            count,last=count+1,i
        end
    end
    if count==0 then return end
    if r.sClauseData then r.sClauseData=UtilityManager.encodeTableToString(clauses) end
    r.clauses=clauses
    r.nMod=(r.nMod or 0)+count
    r.sDesc=r.sDesc.." [Point-Blank Shot +"..count.."]"
    r.sMGPBSApplied="1"
end
local function applyDamage(s,t,r,...)
    local ok=pcall(addDamage,s,t,r)
    if not ok then MGGrid.count("damageErrors") end
    if r then r.nMGRequest,r.nMGIndex=nil,nil end
    return previousDamage(s,t,r,...)
end

-- CoreRPG supplies nil to the modifier for a shared "all" damage
-- group. Only split a ranged weapon group that actually needs PBS.
local function needsIndividual(s,group,rolls)
    if #group<2 or not s or not enabled(rangeOption) then return false end
    local source=ActorManager.getCTNodeName(s)
    for _,r in ipairs(rolls) do
        local attack=describe(r)
        if attack and attack.properties.damage then
            for _,t in ipairs(group) do
                local target=ActorManager.getCTNodeName(t)
                local d
                if Session.IsHost then d=decision(source,target,attack)
                else
                    local ref={nMGRequest=r.nMGRequest,nMGIndex=r.nMGIndex}
                    d=MGAttackClient.take(source,target,ref,"ranged")
                end
                if d and d.pbsDamage then return true end
            end
        end
    end
    return false
end
local function damageTargets(s,groups,rolls)
    if previousTargets then groups=previousTargets(s,groups,rolls) or {} end
    local out
    for i,group in ipairs(groups) do
        if #group>1 then
            local ok,split=pcall(needsIndividual,s,group,rolls)
            if ok and split then
                if not out then
                    out={}
                    for j=1,i-1 do out[j]=groups[j] end
                end
                for _,t in ipairs(group) do out[#out+1]={t} end
            elseif out then out[#out+1]=group end
        elseif out then out[#out+1]=group end
    end
    return out or groups
end

function onTabletopInit()
    if wrapped or not (MGStartup.usesD20Bindings() or (Session and Session.RulesetName=="5E")) then return end
    registerOptions() -- Session may have been unavailable during onInit.
    if not ActionsManager or not ActionsManager.getModHandler or not ActionsManager.registerModHandler then return end
    previous=ActionsManager.getModHandler("attack")
    if not previous then return end
    wrapped=apply
    ActionsManager.registerModHandler("attack",wrapped)
    if Session.RulesetName=="PFRPG" then
        local ok,handler=pcall(ActionsManager.getModHandler,"damage")
        if ok and handler and handler~=previous and handler~=wrapped then
            previousDamage=handler
            ActionsManager.registerModHandler("damage",applyDamage)
            if ActionsManager.getTargetingHandler and ActionsManager.registerTargetingHandler
                and ActionsManager.unregisterTargetingHandler then
                previousTargets=ActionsManager.getTargetingHandler("damage")
                ActionsManager.registerTargetingHandler("damage",damageTargets)
                targetsInstalled=true
            end
        end
    end
    MGAttackClient.install()
end
function onClose()
    if targetsInstalled and ActionsManager.getTargetingHandler("damage")==damageTargets then
        if previousTargets then ActionsManager.registerTargetingHandler("damage",previousTargets)
        else ActionsManager.unregisterTargetingHandler("damage") end
    end
    if previousDamage and ActionsManager.getModHandler("damage")==applyDamage then
        ActionsManager.registerModHandler("damage",previousDamage)
    end
    if wrapped and ActionsManager.getModHandler("attack")==wrapped then
        ActionsManager.registerModHandler("attack",previous)
    end
end
