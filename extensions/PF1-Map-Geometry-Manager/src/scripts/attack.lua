-- The ruleset reads cover keys in modAttack, before rolling. Do not touch
-- result handlers, defence comparison, confirmation or damage routing.
local coverOption,flankOption="PF1MG_COVER","PF1MG_FLANK"
local keys={partial="DEF_PCOVER",cover="DEF_COVER",soft="DEF_COVER"}
local previous,wrapped
function onInit()
    for key,label in pairs({[coverOption]="Automatic Cover",[flankOption]="Automatic Flanking"}) do
        OptionsManager.registerOptionData({sKey=key,sGroup="Map & Geometry Manager",sLabel=label,
            bLocal=false,sType="option_entry_cycler",
            tCustom={labels="None|All|Enemy Only|Ally Only",values="none|all|foe|friend",default="none"}})
    end
end
local function enabled(key,faction)
    local v=OptionsManager.getOption(key)
    return v=="all" or ((v=="foe" or v=="friend") and (not faction or v==faction))
end
function active() return enabled(coverOption) or enabled(flankOption) end

function describe(r)
    if not r or r.sType~="attack" or r.sMGApplied or not r.sDesc then return end
    if ActionCore.isActionText(r.sDesc,"action_cm_tag") then return end
    local range=r.sRange
    if not range or range=="" then range=ActionAttackCore.decodeRangeText(r.sDesc) end
    if range~="M" and range~="R" then return end
    return {type=range=="M" and "melee" or "ranged",properties={range=range,description=r.sDesc,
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

-- Return only a native key and a boolean to the rolling machine. Never
-- include obstruction type, source of soft cover, partners or map records.
function decision(source,target,attack)
    if not Session.IsHost or not attack then return end
    local a,t=MGRegistry.actors[source],MGRegistry.actors[target]
    if not current(a) or not current(t) or a.map~=t.map then return end
    local cover=enabled(coverOption,a.faction)
    local flank=attack.type=="melee" and enabled(flankOption,a.faction)
    if not cover and not flank then return end
    local result=MGEligibility.evaluate(source,target,attack)
    if not result then return end
    local effective=result.effective
    if cover and effective.cover=="total" then
        Comm.addChatMessage({font="systemfont",text="[MG] Total cover: "..a.name.." -> "..t.name..". Attack continues."})
    end
    return {key=cover and keys[effective.cover] or nil,flank=flank and effective.flanking or false}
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
    if not ok or not d or (not d.key and not d.flank) then return previous(s,t,r,...) end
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
    local success,value=pcall(previous,s,t,r,...)
    if added then mm.setKey(key,false) end
    if not success then error(value) end
    if added then r.sDesc=r.sDesc.." [Auto Cover]" end
    if d.flank then
        DiceRollManager.addRollEffectDiceMod(s,r,{},2)
        r.sDesc=r.sDesc.." [Flanke +2]"
    end
    r.sMGApplied="1"
    return value
end
function onTabletopInit()
    if wrapped or not ActionsManager or not ActionsManager.getModHandler then return end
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
