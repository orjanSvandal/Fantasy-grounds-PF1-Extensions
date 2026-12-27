-- The ruleset reads cover keys in modAttack, before rolling. Do not touch
-- result handlers, defence comparison, confirmation or damage routing.
local coverOption,flankOption="PF1MG_COVER","PF1MG_FLANK"
local rangeOption,touchOption="PF1MG_RANGE","PF1MG_FIREARM"
local keys={partial="DEF_PCOVER",cover="DEF_COVER",soft="DEF_COVER"}
local previous,wrapped
local optionsRegistered
local function registerOptions()
    if optionsRegistered then return end
    for key,label in pairs({[coverOption]="Automatic Cover",[flankOption]="Automatic Flanking",
        [rangeOption]="Automatic Range Penalties",[touchOption]="Automatic Firearm Touch Attacks"}) do
        OptionsManager.registerOptionData({sKey=key,sGroup="Map & Geometry Manager",sLabel=label,
            bLocal=false,sType="option_entry_cycler",
            tCustom={labels="None|All|Enemy Only|Ally Only",values="none|all|foe|friend",default="none"}})
    end
    optionsRegistered=true
end
function onInit()
    if MGStartup.usesD20Bindings() then registerOptions() end
end
local function enabled(key,faction)
    local v=OptionsManager.getOption(key)
    return v=="all" or ((v=="foe" or v=="friend") and (not faction or v==faction))
end
function active() return enabled(coverOption) or enabled(flankOption) or enabled(rangeOption)
    or (enabled(touchOption) and DataCommon.isPFRPG()) end

function describe(r)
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
    return {type=range=="M" and "melee" or "ranged",increment=increment,properties={range=range,description=r.sDesc,weapon=label,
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
function decision(source,target,attack)
    if not Session.IsHost or not attack then return end
    local a,t=MGRegistry.actors[source],MGRegistry.actors[target]
    if not current(a) or not current(t) or a.map~=t.map then return end
    local cover=enabled(coverOption,a.faction)
    local flank=attack.type=="melee" and enabled(flankOption,a.faction)
    local d={}
    if cover or flank then
        local result=MGEligibility.evaluate(source,target,attack)
        if result then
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
    if type(label)=="string" and (range or touch) then
        -- Resolve on the host from the attacker's own sheet, never a supplied DB path.
        local ok,r=pcall(MGWeapons.evaluate,a,t,{name=label,increment=attack.increment},{})
        if ok and r then
            d.outside=r.inRange==false and (range or r.weapon.touchIncrements>0)
            d.touch=touch and r.touch
            if range and not d.outside and r.penalty<0 then d.penalty=r.penalty end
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
    if not ok or not d or not (d.key or d.flank or d.touch or d.penalty or d.outside) then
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
    local success,value=pcall(previous,s,t,r,...)
    if added then mm.setKey(key,false) end
    if not success then error(value) end
    if added then r.sDesc=r.sDesc.." [Auto Cover]" end
    if d.flank then
        DiceRollManager.addRollEffectDiceMod(s,r,{},2)
        r.sDesc=r.sDesc.." [Flanke +2]"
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
function onTabletopInit()
    if wrapped or not MGStartup.usesD20Bindings() then return end
    registerOptions() -- Session may have been unavailable during onInit.
    if not ActionsManager or not ActionsManager.getModHandler or not ActionsManager.registerModHandler then return end
    previous=ActionsManager.getModHandler("attack")
    if not previous then return end
    wrapped=apply
    ActionsManager.registerModHandler("attack",wrapped)
    MGAttackClient.install()
end
function onClose()
    if wrapped and ActionsManager.getModHandler("attack")==wrapped then
        ActionsManager.registerModHandler("attack",previous)
    end
end
