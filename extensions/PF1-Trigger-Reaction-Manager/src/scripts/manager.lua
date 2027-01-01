local api,env
local parents={}
local function size(t)
    local n=0
    for _ in pairs(t) do n=n+1 end
    return n
end
function report(msg)
    Comm.addChatMessage({font="systemfont",text="Reactions | "..tostring(msg)})
end
function capabilities()
    return {host=Session.IsHost,links=PF1AutoDamage and PF1AutoDamage.executeLink and PF1AutoDamage.enabled() or false,
        checks=PF1AttackChecks~=nil,geometry=TRSpace.service()~=nil,
        mounted=TRSpace.mountedAvailable(),powerWords=TRConditions and TRConditions.hasPowerWords() or false}
end
function parentFor(roll)
    if not next(parents) then return end
    local data=PF1AutoDamageData
    if data and data.rollKey and data.contextOf then
        local key=roll and (roll.sPF1ADContext or data.contextOf(data.rollKey(roll))) or data.getActiveContext()
        local id=parents[key]
        if id and api.context(id) then return id end
    end
end
-- Preserve ancestry for native OOB callbacks that arrive after the link's
-- last lease. Only opaque IDs cross the dice boundary.
local trails,slots,cursor={},{},0
function tagRoll(roll)
    local parent=parentFor(roll)
    local e=parent and api.context(parent)
    if not e or not e.job then return end
    local trail={}
    for id in pairs(e.ancestors or {}) do trail[id]=true end
    trail[e.job.r.id]=true
    cursor=cursor%2048+1
    if slots[cursor] then trails[slots[cursor]]=nil end
    local key=api.id()
    slots[cursor],trails[key],roll.sTRTrail=key,trail,key
    if (e.job.r.costs.aoo or 0)>0 and roll.sType=="attack" then
        -- Native post-resolution sends another AoO receipt for Shift.
        -- The manager already charged the CT at this link's start.
        roll.bOpportunity=false
    end
end
function ancestry(roll)
    return trails[roll.sTRTrail]
end
function executor(r)
    return r.executor and r.executor~="" and r.executor or r.owner
end
local function record(path,value)
    return path.."."..value:gsub("^%a+:","")
end
function unavailable(r)
    if r.external then
        if not r.draft then return TRExternal.problem(r) end
        return
    end
    if r.event=="mcm_provoke" and r.phase=="stand" and not (PF1TR.catalog.mcm_provoke and PF1TR.catalog.mcm_provoke.stand) then return "Needs Minion stand event" end
    if r.event=="state" then
        if r.category=="condition" and not r.property then return "Enter a condition name" end
        if r.phase=="before" and r.category=="health" and not TRState.hasProducer() then return "Before needs Auto Damage 1.6" end
        for _,c in TRSpace.ordered(r.conditions or {}) do
            if c.kind=="powerwords_state" and not TRState.hasHistory() then return "Needs Power Words 2.2" end
        end
    end
    if r.destination=="otherReach" and not TRSpace.canSelectOther() then return "Needs Geometry for alternate target" end
    if r.link=="@attack" then
        if not capabilities().links or not PF1AutoDamage.repeatAttack then return "Needs Auto Damage attack replay" end
        return
    end
    if r.afterrecord then
        if not TRState.hasHistory() or not PF1AutoDamageAfter or not PF1AutoDamageAfter.stateRoutes then
            return "Using legacy After Damage compatibility"
        end
        return
    end
    if TRSpace.required(r) and not TRSpace.service() then return "Needs Map & Geometry v1" end
    if not r.link or r.link=="" then return "Manual resolution" end
    if not capabilities().links then return "Manual (Auto Damage 1.5 unavailable)" end
    local node=DB.findNode(record(executor(r),r.link))
    if not node then return "Missing action link" end
    if not PF1AttackChecks and DB.getValue(node,"pf1attackcheck.rollmode","standard")~="standard" then
        return "Manual (needs Skill Checks)"
    end
end
function targets(r,e,actor)
    local dest=r.destination or "source"
    if dest=="none" then return {false} end
    if dest=="manual" then return TargetingManager.getFullTargets(actor) or {} end
    local paths=e.targets
    if dest~="original" then paths={ (TRSpace.resolveRole(dest,r,e)) } end
    local list={}
    for _,path in TRSpace.ordered(paths or {}) do
        local target=ActorManager.resolveActor(path)
        if not target or not ActorManager.hasCT(target) then return {} end
        list[#list+1]=target
    end
    return list
end
-- Observe the designated Skill Checks record before Auto Damage releases
-- its context. Never use a chain's latest roll as the defensive value.
function captureCheck(_,_,check)
    if not next(parents) or not check or not check.roll then return end
    local id=parentFor(check.roll)
    local e=id and api.context(id)
    local job=e and e.job
    if job and job.defenseProducer and job.defenseProducer==check.sRecordPath then
        job.checkTotal=tonumber(check.roll.nTotal)
    end
end
local function execute(r,e,job,begin,done)
    if r.external then
        local child
        local function start(context)
            if context and (type(context)~="string" or context=="" or parents[context]) then return false end
            if not begin() then return false end
            if context then child=context; parents[context]=e.id end
            return true
        end
        return TRExternal.execute(r,e,job,start,function(value,err)
            if child and parents[child]==e.id then parents[child]=nil end
            return done(value,err)
        end)
    end
    if r.afterrecord then
        if not begin() then return "After Damage reservation failed" end
        e.approvedRoute=r.id
        done()
        return
    end
    local problem=unavailable(r)
    if problem then
        if r.link=="@attack" or r.destination=="otherReach" and not TRSpace.canSelectOther() then return problem end
        if problem=="Missing action link" or TRSpace.required(r) and not TRSpace.service() then return problem end
        job.manual=true
        job.begin=begin
        job.reason=problem
        -- An explicit Yes starts an intentionally manual action. A broken
        -- integration or automatic entry still needs the GM's consent.
        if not r.auto and (not r.link or r.link=="") and not begin() then
            return done(nil,"Manual reaction could not start")
        end
        TRPrompt.openManual(e,job)
        return
    end
    local who=executor(r)
    -- A player-controlled record is never authority to launch another
    -- character's action. A GM can grant an exact record pair explicitly.
    if who~=r.owner and DB.getValue("pf1trdata.grants."..TRRecords.key(r.id)..".actor","")~=who.."/"..r.link then
        return "GM grant required. /trallow "..r.id
    end
    local actor=ActorManager.resolveActor(who)
    if not actor or not ActorManager.hasCT(actor) then return "Executor unavailable" end
    local list
    if r.destination=="otherReach" then
        local target,why=TRSpace.otherTarget(r,e,actor)
        if not target then return why end
        list={target}
    else list=targets(r,e,actor) end
    if #list==0 then return "No reaction target. For manual targeting select CT targets before confirming." end
    if #list>1 and r.mode and r.mode~="none" then return "Overrides require exactly one target" end
    local producer=record(who,r.producer and r.producer~="" and r.producer or r.link)
    if r.mode=="defense" then job.defenseProducer=producer end
    local remaining=#list
    local issue
    local function completed(value,id,why)
        parents[id]=nil
        remaining=remaining-1
        issue=issue or why
        if remaining==0 then
            if r.mode and r.mode~="none" and not value then issue=issue or "Designated action returned no verdict" end
            if job.defenseProducer and not issue then
                value=job.checkTotal
                if not value then issue="Designated check returned no defensive total" end
            end
            done(value,issue)
        end
    end
    for _,target in TRSpace.ordered(list) do
        local options={secret=e.secret,producer=producer,parent=e.id,opportunity=(r.costs.aoo or 0)>0,
            seed={actor=TRRecords.ct(e.source) or e.source,kind=e.event,total=e.originalTotal,dice=e.dice},
            begin=function(id)
                if not job.started and not begin() then return false end
                parents[id]=e.id
                return true
            end}
        local id,why
        if r.link=="@attack" then
            local origin,weaponKey=TRState.repeatable(r,e)
            if not origin or not target then return "No source weapon reference" end
            -- Reservation already excludes competing uses. Bind ancestry
            -- before native callbacks, charge only on accepted dispatch.
            if not r.producer or r.producer=="" then options.producer=origin.weaponPath end
            local pending,early
            options.begin=function(key)
                if e.job~=job or job.returned or pending then return false end
                pending=key
                parents[key]=e.id
                return true
            end
            id,why=PF1AutoDamage.repeatAttack(actor,target,origin.autoDamage,weaponKey,options,function(value,key,problem)
                if job.started then completed(value,key,problem)
                else early={value=value,key=key,problem=problem} end
            end)
            if not id and pending then parents[pending]=nil end
            if id and not job.started and not begin() then
                parents[id]=nil
                return "Repeat attack reservation lost"
            end
            if early then completed(early.value,early.key,early.problem) end
        else id,why=PF1AutoDamage.executeLink(actor,target or nil,r.link,options,completed) end
        if not id then
            if not job.started then return why end
            completed(nil,"",why)
        end
    end
end

-- Both the GM dialog and legacy chat commands use this same job check.
function manualAction(id,key,action)
    if not Session.IsHost then return false end
    local e=api.context(id)
    local job=e and e.job
    if not job or not job.manual or job.key~=key or job.returned then return false end
    if action=="skip" then return api.resume(id,"abort") end
    if action=="start" then
        if job.started then return true end
        if not api.eligible(job.r,e,job.token) or not job.begin() then
            api.resume(id,"abort")
            report("Usage or actor unavailable")
            return false
        end
        TRPrompt.refreshManual(key)
        return true
    end
    if not job.started then return false end
    if action~="success" and action~="failure" and action~="hit" and action~="miss" and action~="unchanged" then return false end
    return api.submit(id,key,action)
end

local commands="trhelp trdebug trstatus trreactions trpending trcontext trresume trdecline trabort trcancel trreset trstats trtest trmanage trprompt trbegin trresult trallow trsync trdeny trdenyall trdenyplayer traway trstate"
local function command(cmd,text)
    local id,arg=(text or ""):match("^%s*(%S*)%s*(%S*)")
    if cmd=="trhelp" then return report("/"..commands:gsub(" "," /")) end
    if cmd=="trmanage" then
        local actor=ActorManager.getActiveActor()
        local path=actor and TRRecords.owner(actor)
        if path and ActorManager.isOwner(actor) then Interface.openWindow("pf1tr_list",path)
        else report("Activate an owned character or GM combatant first") end
        return
    end
    if not Session.IsHost then return report("GM only") end
    local player=(text or ""):match("^%s*(.-)%s*$")
    if cmd=="trstate" then
        local key="pf1tr.state.test"
        if id=="off" then api.remove(key); return report("State test off") end
        local actor=ActorManager.getActiveActor()
        local owner=actor and TRRecords.owner(actor)
        if not owner or not TRRecords.ct(owner) or id=="" or id=="condition" and arg=="" then
            return report("Activate a CT actor and use /trstate CATEGORY [PROPERTY], e.g. /trstate health hp")
        end
        api.register({id=key,name="State test",owner=owner,event="state",phase="after",category=id,
            property=arg~="" and arg or nil,enabled=true,target="self",destination="none"})
        return report("Watching "..owner.." "..id.." "..arg.." until /trstate off")
    elseif cmd=="trdeny" then
        if id=="" or not tonumber(arg) then return report("/trdeny PROMPT ROW (see /trpending)") end
        return report(api.declinePlayers(nil,id,tonumber(arg)).." declined")
    elseif cmd=="trdenyall" then return report(api.declinePlayers().." declined")
    elseif cmd=="trdenyplayer" then
        if player=="" then return report("/trdenyplayer PLAYER") end
        return report(api.declinePlayers(player).." declined")
    elseif cmd=="traway" then
        local state,name=player:match("^(%S+)%s+(.+)$")
        if state~="on" and state~="off" then return report("/traway on|off PLAYER") end
        api.setAway(name,state=="on")
        return report("Auto-decline "..state.." for "..name)
    elseif cmd=="trdebug" then env.debug=id=="on" and report or nil; report(env.debug and "Debug on" or "Debug off")
    elseif cmd=="trstatus" then
        report(size(api.saved).." saved, "..size(api.enabled).." enabled, "..size(api.pending()).." pending")
        for k,v in pairs(capabilities()) do report(k.." = "..tostring(v)) end
    elseif cmd=="trreactions" then
        for key,r in pairs(api.saved) do
            local _,why=api.usage(r)
            report(key.." "..r.name.." "..r.event.."/"..r.phase.." "..(r.ready and "ready" or "inactive").." "..why.." "..(unavailable(r) or ""))
        end
    elseif cmd=="trstats" then
        if id=="reset" then api.statsReset() end
        for k,v in pairs(api.stats) do report(k.." "..v) end
    elseif cmd=="trpending" or cmd=="trcontext" then
        report(size(api.pending()).." pending")
        for key,e in pairs(api.pending()) do
            if id=="" or id==key then
                report(key.." "..e.event.."/"..e.phase.." "..(e.source or "-").." -> "..(e.target or "-")..
                    " parent "..(e.parent or "-").." total "..tostring(e.total).." vs "..tostring(e.defense)..
                    " "..(e.originalResult or "-").." -> "..(e.result or "-").." children "..size(e.children)..
                    " running "..(e.job and e.job.r.name or "-"))
                if e.event=="state" then
                    local h=api.state.history(key)
                    if h then
                        local endpoint=h.after or h.proposed
                        for field in pairs(h.changed) do
                            report(h.category.."."..field.." "..tostring(h.before[field]).." -> "..tostring(endpoint[field]))
                        end
                    end
                end
                for _,p in pairs(e.prompts) do
                    report("Prompt "..p.key.." for "..(p.user~="" and p.user or "GM"))
                    if p.user~="" then
                        for i,r in TRSpace.ordered(p.rows) do
                            report("/trdeny "..p.key.." "..i.."   "..(r.name or r.id))
                        end
                    end
                end
                for rid,state in pairs(e.seen) do report(rid.." "..state) end
            end
        end
    elseif cmd=="trprompt" then TRPrompt.inspect(id)
    elseif cmd=="trreset" then
        if not api.saved[id] then return report("Specify a reaction ID from /trreactions") end
        for _,k in TRSpace.ordered({"day","round","turn","once"}) do if arg=="" or k==arg then api.reset(k,nil,id) end end
    elseif cmd=="trallow" then
        local r=api.saved[id]
        if r then
            DB.setValue("pf1trdata.grants."..TRRecords.key(id)..".actor","string",arg=="off" and "" or executor(r).."/"..r.link)
            report("Updated cross-actor grant for "..id)
        end
    elseif cmd=="trtest" then
        local actor=ActorManager.getActiveActor()
        local target=actor and TargetingManager.getFullTargets(actor)[1]
        api.publish({event="manual",phase="test",source=actor and ActorManager.getCTNodeName(actor),
            target=target and ActorManager.getCTNodeName(target),result=id~="" and id or "hit",total=tonumber(arg) or 24,
            defense=20,validate=function() return true end},function(e) report("Test "..e.id.." final "..(e.cancelled and "cancelled" or e.result)) end)
    elseif cmd=="trsync" then TRSpace.sync()
    elseif cmd=="trbegin" or cmd=="trresult" then
        local e=api.context(id)
        local job=e and e.job
        if not job or not job.manual then return report("No manual reaction waiting") end
        local action=cmd=="trbegin" and "start" or arg
        if cmd=="trresult" and (not job.started or action=="skip" or action=="start") then
            return report("Start first, then return success, failure, hit, miss or unchanged")
        end
        if not manualAction(id,job.key,action) then report("Manual action unavailable or invalid result") end
    else
        local ok,why=api.resume(id,cmd:sub(3))
        if not ok then report(why or "Unknown context") end
    end
end
function onTabletopInit()
    env={error=report,present=TRRecords.present,status=TRRecords.status,relation=TRRecords.relation,live=TRRecords.live,enable=TRRecords.enable,
        count=TRRecords.count,spend=TRRecords.spend,reset=TRRecords.reset,aoo=TRRecords.aoo,useAoO=TRRecords.useAoO,
        user=TRPrompt.user,save=TRPrompt.save,prompt=TRPrompt.offer,close=TRPrompt.close,closeManual=TRPrompt.closeManual,
        reach=TRSpace.reach,geometry=TRSpace.geometry,execute=execute}
    api=PF1TR.new(env)
    api.capabilities=capabilities
    api.resolveRole=TRSpace.resolveRole
    api.mountedCombat=TRRecords.mountedCombat
    api.opportunity=TRRecords.opportunity
    TRNative.catalog(api)
    if not Session.IsHost then api.registerEvent("state",{before={cancel=true},after={}}) end
    TRRecords.conditions(api)
    for kind,label in pairs(TRState.factLabels()) do
        api.registerCondition(kind,{label=label,events={state=true},test=TRState.evidence,reportErrors=true})
    end
    -- Clients need picker metadata too. The host installs the actual
    -- evaluator after the State API exists, even without Timer.
    api.registerCondition("powerwords_state",{label="Power Words State",events={state=true},
        available=TRState.hasHistory,reportErrors=true,test=function() return nil,"Requires Power Words State v1" end})
    PF1TR.catalog=api.events
    PF1TR.conditions=api.conditions
    for name in commands:gmatch("%S+") do
        local cmd=name
        Comm.registerSlashHandler(cmd,function(_,text) command(cmd,text) end,"Trigger & Reaction Manager")
    end
    TRPrompt.install()
    if not Session.IsHost then return end
    PF1TR.api=api
    env.stateActor=TRRecords.ct
    TRState.install(api,env)
    if TRExternal then TRExternal.install(api,env) end
    api.afterDamageRule=TRRecords.afterDamageRule
    if TRState.hasHistory() and PF1StatHistory and PF1StatHistory.register then PF1StatHistory.register() end
    TRStateDB.install(api,env)
    TRRecords.install(api)
    TRNative.install(api)
    if PF1ResourceManager and PF1ResourceManager.API_VERSION==2 then
        PF1ResourceManager.subscribeState("pf1tr",function(event)
            if event.kind=="balance" or event.kind=="recharge" or event.kind=="updated" or event.kind=="released" then
                for _,r in pairs(api.saved) do if r.resourceUse then api.refresh(r) end end
            end
        end)
    end
    api.subscribe("pf1tr.cleanup",function(stage,e)
        if stage=="finished" and next(parents) then
            for key,id in pairs(parents) do if id==e.id then parents[key]=nil end end
        end
    end)
    local ok,why=pcall(TRSpace.sync)
    if not ok then report(why) end
end
function onTabletopClose()
    if not PF1TR.api then return end
    for id in pairs(api.saved) do api.remove(id) end
    TRSpace.disconnect()
    PF1TR.api=nil
end
