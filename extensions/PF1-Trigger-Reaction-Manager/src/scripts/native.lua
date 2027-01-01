-- PFRPG inherits the 3.5E action managers. Capture the ruleset's own
-- comparison once and re-enter the normal result chain only on continuation.
local prepared,canSplit={},{}
local kinds={attack="attack",grapple="cmb",critconfirm="confirmation",misschance="concealment",
    skill="skill",ability="ability",init="initiative",cast="spell",clc="resistance",
    damage="damage",heal="healing",save="save",spellfailure="spell failure"}
local api
function catalog(a)
    local outcomes={hit=true,miss=true}
    for _,kind in pairs(kinds) do
        local phases={before=true,final=true}
        if kind=="attack" or kind=="cmb" then
            phases.beforeRoll=true
            phases.before={}
            phases.preliminary=outcomes
        elseif kind=="save" then phases.preliminary={success=true,failure=true}
        elseif kind=="damage" or kind=="healing" then phases.apply={}
        elseif kind~="confirmation" and kind~="concealment" then phases.rolled={} end
        if kind=="spell" then phases.before=nil; phases.rolled=nil; phases.casting={} end
        if kind=="cmb" and Session and Session.RulesetName=="3.5E" then phases.preliminary=nil end
        a.registerEvent(kind,phases)
    end
    -- Minion Commander registers the host phases at load order 1250.
    -- Clients only need the editor metadata.
    if Session and not Session.IsHost and MCMTurn then a.registerEvent("mcm_provoke",{stand={}}) end
    a.registerEvent("movement",{move=true,enter=true,leave=true,through=true})
    a.registerEvent("combat",{turnStart=true,turnEnd=true,roundStart=true,roundEnd=true})
    a.registerEvent("effect",{added=true,removed=true})
    a.registerEvent("health",{changed=true,status=true})
    a.registerEvent("manual",{test={hit=true,miss=true,success=true,failure=true,cancel=true}})
end

-- Keep the stored event IDs stable while the picker presents timings in
-- play order. Unknown provider phases fall back to their registered names.
local families={ability="Ability check",cmb="CMB",skill="Skill check",save="Saving throw",
    confirmation="Critical confirmation",concealment="Miss chance",resistance="Spell resistance"}
local timing={beforeRoll="Before rolling",before="Before rolling",rolled="After rolling, before resolution",
    preliminary="Provisional result",apply="Before applying to HP",final="After resolution",
    casting="As casting begins",move="After moving",enter="Enter reach",leave="Leave reach",
    through="Move through reach",turnStart="Turn starts",turnEnd="Turn ends",
    roundStart="Round starts",roundEnd="Round ends",added="Effect added",removed="Effect removed",
    changed="HP changes",status="Condition changes",test="Test event"}
local phaseOrder={beforeRoll=1,before=2,rolled=3,casting=3,preliminary=4,apply=4,final=5,
    roundStart=1,turnStart=2,turnEnd=3,roundEnd=4,move=1,enter=2,through=3,leave=4}
function triggerLabel(kind,phase,ops)
    local family=families[kind] or kind:gsub("^%l",string.upper)
    local when=timing[phase] or phase
    local flow=type(ops)=="table" and "Waits for reactions" or "Continues"
    if kind=="mcm_provoke" and phase=="stand" then
        family,when,flow="Minion","Stand up from Prone","Waits for reactions"
    elseif kind=="state" then
        when=phase=="before" and "Proposed change" or "Committed change"
    elseif kind=="attack" or kind=="cmb" then
        if phase=="before" then when="After rolling, before defence (Always)"
        elseif phase=="preliminary" then when="Hit or miss before chat" end
    elseif kind=="save" and phase=="preliminary" then when="Success or failure before effects"
    elseif kind=="movement" and phase=="leave" then flow="Only guided moves wait" end
    if phase=="final" and type(ops)~="table" then flow="Already resolved" end
    return family.." / "..when,flow,string.format("%s %02d %s",family,phaseOrder[phase] or 9,phase)
end

-- Installed before tabletop observers wrap the native result handler.
-- The replay branch is keyed by roll table, never by actor or last result.
function onInit()
    if not Session.IsHost or not ActionAttack or not ActionsManager or not ActionsManager.getResultHandler then return end
    if GameManager and GameManager.addEventFunction then
        GameManager.addEventFunction("onPF1AttackCheckResolved",function(...)
            if TRManager and TRManager.captureCheck then TRManager.captureCheck(...) end
        end)
    end
    for _,kind in TRSpace.ordered({"attack","grapple"}) do
        local previous=ActionsManager.getResultHandler(kind)
        if previous and (previous==ActionAttack.onAttack or previous==ActionAttack.onGrapple) then
            ActionsManager.registerResultHandler(kind,function(s,t,r,...)
                local message=prepared[r]
                if not message then return previous(s,t,r,...) end
                prepared[r]=nil
                ActionAttack.onAttackResolve(s,t,r,message)
                ActionAttack.onPostAttackResolve(s,t,r)
                GameManager.callEventFunctions("onAttackPostResolve",s,t,r)
            end)
            canSplit[kind]=true
        end
    end
end

-- Redirect just this native call's three delivery points. Restore every
-- wrapper before publishing an event, even when a third-party callback fails.
local function compare(s,t,r)
    local resolve,post,events=ActionAttack.onAttackResolve,ActionAttack.onPostAttackResolve,GameManager.callEventFunctions
    local message
    ActionAttack.onAttackResolve=function(source,target,roll,msg,...)
        if roll==r then message=msg; return end
        return resolve(source,target,roll,msg,...)
    end
    ActionAttack.onPostAttackResolve=function(source,target,roll,...)
        if roll~=r then return post(source,target,roll,...) end
    end
    GameManager.callEventFunctions=function(name,...)
        if name=="onAttackPostResolve" and ({...})[3]==r then return end
        return events(name,...)
    end
    local ok,why=pcall(ActionAttack.onAttack,s,t,r)
    ActionAttack.onAttackResolve,ActionAttack.onPostAttackResolve,GameManager.callEventFunctions=resolve,post,events
    if not ok then error(why) end
    return message
end

local function actor(v)
    if not v then return end
    local path=ActorManager.getCTNodeName(v)
    if not path or path=="" then path=ActorManager.getCreatureNodeName(v) end
    if path and path~="" then return path end
end
local function result(r)
    local aliases={half_success="success",none="success",half_failure="failure",crit="hit",fumble="miss",critsuccess="success",critfailure="failure"}
    return aliases[r.sResult] or r.sResult
end
local function context(kind,phase,s,t,r)
    local source,target=actor(s),actor(t)
    local targets={}
    if r.sTRTargets then
        for id in r.sTRTargets:gmatch("[^|]+") do targets[#targets+1]=id end
    elseif target then targets[1]=target end
    local e={event=kind,phase=phase,source=source,target=target,targets=targets,
        dice=r.aDice,total=r.nTotal,modifier=r.nMod,defense=r.nDefenseVal or r.nTarget,
        result=result(r),secret=r.bSecret or r.bTower,metadata=r,action=r.sTRAction,
        parent=TRManager.parentFor(r),ancestors=TRManager.ancestry(r)}
    if kind=="attack" or kind=="cmb" or kind=="confirmation" then
        e.attack=kind=="cmb" and "cmb" or (r.sRange=="R" and "ranged" or "melee")
        e.critical=r.bCritThreat and "threat" or (r.sResult=="crit" and "critical" or "normal")
    elseif kind=="skill" then e.skill=ActionCore.decodeLabelText(r.sDesc,"action_skill_tag")
    elseif kind=="save" then e.save=ActionSaveCore.decodeLabelText(r.sDesc)
    elseif kind=="spell" then e.level=tonumber((r.sActionPath or ""):match("%.levels%.level(%d+)%."))
    elseif kind=="damage" then
        e.types={}
        for _,clause in TRSpace.ordered(r.clauses or {}) do
            for name in (clause.dmgtype or ""):lower():gmatch("[^,%s]+") do e.types[name]=true end
        end
    end
    return e
end
local function notify(kind,phase,s,t,r)
    if not api.has(kind,phase) then return end
    local ok,err=pcall(function() api.publish(context(kind,phase,s,t,r)) end)
    if not ok then TRManager.report(err) end
end
local function allow(e,op)
    if not e.result or not e.target and e.event~="save" then return false end
    if e.event=="save" then return op=="success" or op=="failure" end
    -- A negated threat must not roll confirmation. A fumble cannot be
    -- promoted and a miss cannot bypass an outstanding concealment roll.
    return op=="miss" or (op=="hit" and e.metadata.sResult~="fumble" and (e.metadata.nMissChance or 0)==0)
end
local function override(e,r)
    if e.result==e.originalResult then return end
    r.sResult=e.result
    if e.event=="save" then
        TRManager.report("Reaction changed save to "..e.result)
        return
    end
    r.bCritThreat=false
    local messages={}
    for _,v in TRSpace.ordered(r.aMessages or {}) do
        if not v:match("HIT%]") and not v:match("MISS%]") and not v:match("CRITICAL") and not v:match("MISS CHANCE") then
            messages[#messages+1]=v
        end
    end
    messages[#messages+1]="["..e.result:upper().."] [REACTION]"
    r.aMessages=messages
end

local function canCompare(kind,t,r,links)
    return (links or api.has(kind,"preliminary")) and canSplit[r.sType] and t
        and (kind~="cmb" or DataCommon.isPFRPG())
        and not r.sPF1ACPath and not (r.sDesc or ""):find("[PF1AC ",1,true)
end

local waiting,minimumAC={},{}
-- A deferred State Before can outlive the native apply call. Final remains
-- a notification, but only for applications that actually ran.
local function final(result,kind,s,t,r)
    if not api.has(kind,"final") then return end
    if type(result)=="table" and type(result.pf1adOnApplied)=="function" then
        result.pf1adOnApplied(function() notify(kind,"final",s,t,r) end)
    else notify(kind,"final",s,t,r) end
end

local function gate(links,previous,kind,phase,s,t,r,...)
    if waiting[r] then return end
    waiting[r]=true
    local args={...}
    local count=select and select("#",...) or #args
    local expand=unpack or table.unpack
    local started,lease,message
    local targetId=actor(t)
    local data=PF1AutoDamageData
    local function discarded()
        if r.sPF1RMRequest and PF1ResourceManager and PF1ResourceManager.cancelNativeRequest then
            PF1ResourceManager.cancelNativeRequest(r.sPF1RMRequest)
        end
    end
    local function resume(e)
        if started then return end
        started=true
        if message then prepared[r]=message end
        local good,why=pcall(function()
            if lease and data.bindReaction and not data.bindReaction(lease,nil) then discarded(); return end
            if e and e.modified then override(e,r) end
            if (s and not DB.findNode(actor(s) or "")) or (t and not DB.findNode(targetId or "")) then
                if PF1AutoDamage and PF1AutoDamage.discardRoll then PF1AutoDamage.discardRoll(s,t,r,targetId) end
                discarded()
                TRManager.report("Actor removed, discarded pending "..kind)
                return
            end
            local result
            if expand and count>0 then result=previous(s,t,r,expand(args,1,count)) else result=previous(s,t,r) end
            if (kind~="attack" and kind~="cmb") or (kind=="cmb" and not DataCommon.isPFRPG()) then
                final(result,kind,s,t,r)
            end
        end)
        prepared[r],waiting[r],minimumAC[r]=nil,nil,nil
        if lease then data.release(lease) end
        if not good then discarded(); TRManager.report(why) end
    end
    -- One native roll and one Auto Damage lease span both decisions. The
    -- first pause is before comparison, so manual changes to AC still work.
    local function publish(stage,callback)
        if stage=="preliminary" and (kind=="attack" or kind=="cmb") then
            message=compare(s,t,r)
            if not message then error("Native comparison did not yield a message") end
        end
        local e=context(kind,stage,s,t,r)
        if stage=="before" then
            e.result,e.defense,e.critical=nil,nil,nil
            if not e.total and ActionsManager.total then e.total=ActionsManager.total(r) end
        end
        e.validate=allow
        r.sTRAction=e.action or api.id()
        e.action=r.sTRAction
        if links and stage=="preliminary" then TRExternal.includeAttack(e,links) end
        local id=api.publish(e,callback)
        if lease and data.bindReaction and not started and api.context(id) then data.bindReaction(lease,id) end
    end
    local function afterBefore(e)
        if started then return end
        if lease and data.bindReaction and not data.bindReaction(lease,nil) then return resume() end
        if e.minimumAC and t and kind=="attack" then minimumAC[r]=e.minimumAC end
        if e.abort or not canCompare(kind,t,r,links) then return resume() end
        if (s and not DB.findNode(actor(s) or "")) or not DB.findNode(actor(t) or "") then return resume() end
        publish("preliminary",resume)
    end
    local ok,err=pcall(function()
        if data and data.retain and data.rollKey and data.contextOf then lease=data.retain(data.contextOf(data.rollKey(r))) end
        if phase=="before" then
            publish(phase,function(e)
                local good,why=pcall(afterBefore,e)
                if not good then TRManager.report(why); resume() end
            end)
        else publish(phase,resume) end
    end)
    if not ok then TRManager.report(err); resume() end
end

local function wrap(module,key,handler)
    local old=module and module[key]
    if type(old)=="function" then module[key]=function(...) return handler(old,...) end end
end
local function attackKind(r)
    if r.sType=="grapple" or (r.sType=="attack" and ActionCore.isActionText(r.sDesc or "","action_cm_tag")) then return "cmb" end
    return kinds[r.sType]
end
function install(a)
    api=a
    -- The ruleset adds nDefEffectsBonus immediately after this call. Apply
    -- the floor to effective AC only for this exact suspended target roll.
    wrap(ActorManager35E,"getDefenseValue",function(old,s,t,r,...)
        local floor=minimumAC[r]
        if not floor then return old(s,t,r,...) end
        local ac,atk,def,miss=old(s,t,r,...)
        local bonus=r.nDefEffectsBonus or 0
        if r.nDefenseVal and floor>r.nDefenseVal+bonus then
            r.nDefenseVal=floor-bonus
            ac=r.nDefenseVal
        end
        return ac,atk,def,miss
    end)
    -- Preserve all actual targets before CoreRPG splits an each-target roll.
    if GameManager.addEventFunction then
        GameManager.addEventFunction("onActionPostTargeting",function(_,groups,rolls)
            if not groups or not rolls or #groups<2 then return end
            local ids
            for _,roll in TRSpace.ordered(rolls) do
                if api.available[kinds[roll.sType]] then
                    if not ids then
                        ids={}
                        for _,group in TRSpace.ordered(groups) do
                            for _,target in TRSpace.ordered(group) do ids[#ids+1]=actor(target) end
                        end
                    end
                    roll.sTRTargets=table.concat(ids,"|")
                end
            end
        end)
    end
    wrap(ActionsManager,"handleResolution",function(old,r,s,targets,...)
        local kind=kinds[r.sType]
        if kind and api.available[kind] and targets and #targets>1 then
            local ids={}
            for _,target in TRSpace.ordered(targets) do ids[#ids+1]=actor(target) end
            r.sTRTargets=table.concat(ids,"|")
        end
        return old(r,s,targets,...)
    end)
    wrap(ActionsManager,"roll",function(old,s,targets,r,...)
        local kind=kinds[r.sType]
        if r.sPF1ADContext then TRManager.tagRoll(r) end
        local phase="before"
        if kind=="attack" or kind=="cmb" then
            phase="beforeRoll"
            if api.has("attack",phase) or api.has("cmb",phase) then kind=attackKind(r) end
        end
        if kind and api.has(kind,phase) then
            r.sTRAction=api.id()
            local t=targets and (targets[1] or targets.sType and targets)
            notify(kind,phase,s,t,r)
        end
        return old(s,targets,r,...)
    end)
    wrap(ActionsManager,"resolveAction",function(old,s,t,r,...)
        local kind=kinds[r.sType]
        if not kind or kind=="damage" or kind=="healing" or (kind=="save" and r.nTarget) then
            return old(s,t,r,...)
        end
        if kind=="attack" or kind=="cmb" then
            local links=kind=="attack" and TRExternal and TRExternal.matchAttack(s,t,r)
            if not api.available.attack and not api.available.cmb and not links then return old(s,t,r,...) end
            kind=attackKind(r)
            if kind~="attack" then links=nil end
            if api.has(kind,"before") then
                return gate(links,old,kind,"before",s,t,r,...)
            end
            if canCompare(kind,t,r,links) then
                return gate(links,old,kind,"preliminary",s,t,r,...)
            end
            if kind=="cmb" and not DataCommon.isPFRPG() and api.has(kind,"final") then
                old(s,t,r,...)
                notify(kind,"final",s,t,r)
                return
            end
            return old(s,t,r,...)
        end
        local phase=kind=="spell" and "casting" or "rolled"
        if api.has(kind,phase) then return gate(nil,old,kind,phase,s,t,r,...) end
        if kind=="confirmation" or not api.has(kind,"final") then return old(s,t,r,...) end
        old(s,t,r,...)
        notify(kind,"final",s,t,r)
    end)
    -- ApplyAttack is reached through the native host OOB handler, including
    -- client rolls. It is too late to alter targeting or a client's links.
    wrap(ActionAttack,"applyAttack",function(old,s,t,r,...)
        old(s,t,r,...)
        notify(kinds[r.sType] or "attack","final",s,t,r)
    end)
    local function apply(old,s,t,r,...)
        local kind=kinds[r.sType] or "damage"
        local phase=kind=="save" and "preliminary" or "apply"
        if api.has(kind,phase) then return gate(nil,old,kind,phase,s,t,r,...) end
        if not api.has(kind,"final") then return old(s,t,r,...) end
        local result=old(s,t,r,...)
        final(result,kind,s,t,r)
    end
    wrap(ActionSave,"applySave",apply)
    wrap(ActionHealthD20,"apply",apply)
    wrap(ActorCommonManager,"restDefault",function(old,v,rest,...)
        local ok=old(v,rest,...)
        if ok and rest=="long" then
            local owner=TRRecords.owner(v)
            if owner then api.reset("day",owner) end
        end
        return ok
    end)
end
