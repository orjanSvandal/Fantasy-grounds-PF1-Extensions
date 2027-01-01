-- Persistent serial work queue. Only the head may have an outstanding native
-- request. Missed intervals stay encoded as the next due date, even across reload.
local callbacks,drainCallbacks,pumping={},{},false
local function state() return RMStore.extra() end
local function api() return PF1ResourceManager end
local function fail(why) return {ok=false,reason=tostring(why)} end
local function mutate(fn,...)
    local why=api().writeError()
    if why then return fail(why) end
    local ok,result=pcall(fn,...)
    if not ok then return fail(result) end
    return result
end
local function positive(n)
    return type(n)=="number" and n>=1 and n<=1e9 and n==math.floor(n)
end
local function profile(spec)
    local p=RMStore.copy(spec)
    assert(type(p.key)=="string" and p.key:match("^[%w:_%-]+$"),"Invalid definition key")
    assert(type(p.name)=="string" and p.name:find("%S") and not p.name:find("[:;{}%[%]]"),"Invalid name")
    assert(({poison=true,disease=true,curse=true,custom=true})[p.kind],"Invalid kind")
    p.save=p.save or "fortitude"
    assert(({fortitude=true,reflex=true,will=true})[p.save] and positive(p.baseDC),"Invalid save or DC")
    p.frequency=p.frequency or {amount=1}
    p.frequency.unit=p.frequency.unit or "round"
    if p.onset then p.onset.unit=p.onset.unit or "round" end
    RMFormula.rounds(p.frequency,true)
    if p.onset then RMFormula.rounds(p.onset,true) end
    assert(not p.checks or positive(p.checks),"Invalid duration")
    assert(not p.extraChecks or positive(p.extraChecks) or p.extraChecks==0,"Invalid extra checks")
    assert(not p.cure or positive(p.cure.successes),"Invalid cure")
    assert(not p.stacking or ({independent=true,refresh=true,unique=true,["pf1-identical-poison"]=true})[p.stacking],"Invalid stacking")
    for _,tag in RMStore.ordered(p.tags or {}) do assert(tag:match("^[%w%-]+$"),"Invalid descriptor") end
    p.effects=p.effects or {}
    for phase,items in pairs(p.effects) do
        assert(({initial=true,failure=true,secondary=true,success=true,cure=true,expire=true,remove=true})[phase],"Unknown consequence phase")
        for _,item in RMStore.ordered(items) do RMConsequences.validate(item) end
    end
    return p
end

function onTabletopInit()
    if Session.IsHost then pump() end
end

function define(spec)
    return mutate(function()
        local p=profile(spec)
        assert(state().catalog[p.key] or not (RMCatalog and RMCatalog.contains(p.key)),"Packaged definition is immutable")
        state().catalog[p.key]=p
        RMStore.save()
        return {ok=true,key=p.key}
    end)
end
function lookup(key)
    if not Session.IsHost then return nil end
    local p=state().catalog[key]
    if p then return RMStore.copy(p) end
    if RMCatalog then return RMCatalog.get(key) end
end
function definitions(campaignOnly)
    if not Session.IsHost then return fail("Host required") end
    local list=campaignOnly~=true and RMCatalog and RMCatalog.list() or {}
    for key,p in pairs(state().catalog) do list[key]=RMStore.copy(p) end
    return {ok=true,definitions=list}
end
function inspect()
    if not Session.IsHost then return fail("Host required") end
    local s=state()
    return {ok=true,cases=RMStore.copy(s.cases),pending=RMStore.copy(s.pending),queue=RMStore.copy(s.queue)}
end
local function event(kind,w,c)
    RMPoison.refresh()
    RMStore.save()
    api().emitState(kind,{actionId=w.actionId,id=w.caseId,source=w.source,target=w.target,
        revision=c and c.revision,after=c,reason=w.review or w.status})
end
local function review(w,why)
    w.review=tostring(why)
    event("review",w)
    ChatManager.SystemMessage("Affliction "..w.id.." needs review: "..w.review)
end
local function finish(w,status)
    local s=state()
    local c=s.cases[w.caseId]
    if c and w.ending then
        if c.turnPoison and c.checked==s.timeline.tick then
            s.timeline.finished=s.timeline.finished or {}
            s.timeline.finished[c.id]={name=c.profile.name,target=c.target.ct,dc=c.dc,status=w.ending}
        end
        s.cases[c.id]=nil
    end
    local result={ok=true,actionId=w.actionId,id=w.caseId,status=status,outcome=w.outcome,components=w.applied}
    if w.exposure then s.receipts[(w.immediate and "instant:" or "delivery:")..w.actionId].result=result end
    s.pending=nil
    event(status,w,c)
    ChatManager.SystemMessage(w.profile.name.." | "..w.target.ct.." | "..status..
        (c and not c.level and (" | DC "..c.dc.." | saves "..c.successes.." | streak "..c.streak) or ""))
    local fn=callbacks[w.actionId]
    callbacks[w.actionId]=nil
    if fn then
        local ok,msg=pcall(fn,RMStore.copy(result))
        if not ok then ChatManager.SystemMessage(tostring(msg)) end
    end
end
local function append(w,phase)
    for _,v in RMStore.ordered(w.profile.effects[phase] or {}) do w.items[#w.items+1]=v end
end
local function settle(w)
    local s,p=state(),w.profile
    local c=s.cases[w.caseId]
    local success=w.outcome=="success"
    w.items,w.applied,w.index={}, {},1
    if w.exposure then
        if success then return finish(w,w.immune and "immune" or "resisted") end
        if w.immediate then
            append(w,"failure")
            w.status="applied"
            RMStore.save()
            return
        end
        if not c then
            c={id=w.caseId,profile=p,target=w.target,source=w.source,variant=w.variant,doses=0,dc=p.baseDC,
                remaining=p.checks,streak=0,successes=0,revision=0,deliveries={},failures=0,
                onset=p.onset and RMFormula.rounds(p.onset)}
            c.due=w.at+(c.onset or RMFormula.rounds(p.frequency))
            if RMPoison.managed(p) then
                c.turnPoison=true
                if w.turnAt then
                    c.firstWindow=true
                    c.due=math.min(c.due,w.turnAt)
                    c.release=OptionsManager.getOption("PF1RM_POISON")=="start"
                else c.firstTurn=true end
            end
            s.cases[c.id]=c
        end
        c.deliveries[#c.deliveries+1]={id=w.actionId,source=w.source,count=w.count}
        local applied=RMPolicy.acceptDose(c,w.count)
        if applied and not c.onset then
            append(w,p.effects.initial and "initial" or "failure")
            c.failures=c.failures+1
        end
        w.status="contracted"
    elseif w.ending then
        w.status=w.ending
    else
        if c.turnPoison then c.firstTurn,c.firstWindow,c.release,c.checked=nil,nil,nil,w.at end
        c.onset=nil
        if c.remaining then c.remaining=c.remaining-1 end
        if success then
            c.successes,c.streak=c.successes+1,c.streak+1
            append(w,"success")
            if p.cure and (p.cure.consecutive and c.streak or c.successes)>=p.cure.successes then w.ending="cure" end
        else
            c.streak=0
            local phase="failure"
            if c.failures==0 and p.effects.initial then phase="initial"
            elseif c.failures>0 and p.effects.secondary then phase="secondary" end
            append(w,phase)
            c.failures=c.failures+1
        end
        if c.remaining==0 then w.ending=w.ending or "expire" end
        if not w.ending then c.due=w.at+RMFormula.rounds(p.frequency) end
        w.status=w.ending or "progress"
    end
    if w.ending then append(w,w.ending) end
    c.revision=c.revision+1
    RMStore.save()
end

local function eligible(c,t)
    if c.level=="permanent" then return false end
    if c.turnPoison then return not c.suspended and RMPoison.ready(c,t) end
    return not c.suspended and (c.due<t.tick or (c.due==t.tick and
        ((t.turns or {})[c.target.ct] or c.profile.frequency.unit and c.profile.frequency.unit~="round" or t.bulk)))
end
local function selectWork()
    local s=state()
    local first=s.queue[1]
    local nextCase
    for _,c in pairs(s.cases) do
        if eligible(c,s.timeline) and (not first or c.due<=first.at)
            and (not nextCase or c.due<nextCase.due or (c.due==nextCase.due and c.id<nextCase.id)) then
            nextCase=c
        end
    end
    if nextCase then
        local c=nextCase
        if not RMPolicy.valid(c.target) then
            c.suspended=true
            event("suspended",{caseId=c.id,target=c.target},c)
            return true
        end
        s.pending={id=RMStore.uid(),caseId=c.id,target=c.target,source=c.source,profile=c.profile,
            dc=c.dc,at=c.due,actionId=RMStore.uid()}
    elseif first then
        local w=table.remove(s.queue,1)
        local active
        if w.drain then
            s.pending=w
            RMStore.save()
            return true
        end
        if w.profile.stacking~="independent" then
            for _,c in pairs(s.cases) do if w.variant==c.variant then active=c; break end end
        end
        w.caseId=active and active.id or RMStore.uid()
        w.dc=RMPolicy.exposureDC(w.profile,active,w.count)
        s.pending=w
    else return false end
    RMStore.save()
    return true
end
local function step()
    if RMRewind and RMRewind.paused() then return false end
    local w=state().pending
    if not w then return selectWork() end
    if w.drain then
        if EffectManager.isDelayedUpdate() then return false end
        local result=RMDrain.deliver(w)
        local fn=drainCallbacks[w.actionId]
        drainCallbacks[w.actionId]=nil
        if fn then
            local ok,why=pcall(fn,RMStore.copy(result))
            if not ok then ChatManager.SystemMessage(tostring(why)) end
        end
        return true
    end
    if w.items and w.items[w.index] and EffectManager.isDelayedUpdate() then return false end
    if w.review or w.request then return false end
    if not RMPolicy.valid(w.target) then
        if w.ending=="remove" then finish(w,"remove"); return true end
        review(w,"Target missing or replaced")
        return false
    end
    local level=state().cases[w.caseId]
    if level and level.level then
        if EffectManager.isDelayedUpdate() then return false end
        if not RMDrain.check(level) or w.outcome=="success" then
            RMDrain.remove(level)
            finish(w,"removed")
            return true
        elseif w.outcome=="failure" then
            level.level="permanent"
            level.revision=level.revision+1
            finish(w,"permanent")
            return true
        end
        if not RMPolicy.valid(w.source) then w.source=nil end
    end
    if w.source and not RMPolicy.valid(w.source) then
        review(w,"Source missing. Confirm unopposed source")
        return false
    end
    if w.items and not w.items[w.index] then finish(w,w.status)
    elseif not w.items and (w.outcome or w.ending) then settle(w)
    else
        w.request=RMStore.uid()
        RMStore.save()
        if w.items then RMConsequences.submit(w,w.items[w.index])
        else RMSaves.submit(w) end
    end
    return true
end
function pump()
    if pumping or api().writeError() then return end
    pumping=true
    local ok,msg=pcall(function()
        for i=1,256 do if not step() then return end end
        -- Yield long synchronous chains, never advance game time with a timer.
        if Timer and Timer.start then Timer.start(0.05,pump)
        else ChatManager.SystemMessage("Afflictions paused. Resume from the GM panel.") end
    end)
    pumping=false
    if not ok then
        if state().pending then review(state().pending,msg) else ChatManager.SystemMessage(tostring(msg)) end
    end
end

function advance(ct,delta)
    local t=state().timeline
    t.turns=t.turns or {}
    if ct then t.turns[ct]=true else t.bulk=delta and delta>1 or false end
    if next(state().cases) then RMStore.save() end
    pump()
end
function expose(q,fn,immediate)
    return mutate(function()
        local s=state()
        assert(type(q.actionId)=="string" and q.actionId~="","Missing delivery ID")
        local key=(immediate and "instant:" or "delivery:")..q.actionId
        local signature=RMStore.fingerprint(q)
        if s.receipts[key] then
            assert(s.receipts[key].signature==signature,"Conflicting delivery")
            return {ok=true,duplicate=true,result=RMStore.copy(s.receipts[key].result)}
        end
        local spec
        if immediate then
            assert(type(q.items)=="table" and #q.items>0 and #q.items<=16,"Missing or excessive consequences")
            assert((not q.save and not q.dc) or (q.save and q.dc),"Save and DC must be paired")
            spec={name=q.name,key="instant",kind="custom",stacking="independent",save=q.save,
                baseDC=q.dc or 1,effects={failure=q.items},tags=q.tags}
        else
            spec=assert(lookup(q.key),"Unknown or manual-only definition")
            for k,v in pairs(q.overrides or {}) do spec[k]=v end
        end
        local p=profile(spec)
        assert(q.verified==true,"Delivery must be verified by the host")
        local w={id=RMStore.uid(),actionId=q.actionId,target=RMPolicy.identify(q.target,true),
            source=q.source and RMPolicy.identify(q.source,true),profile=p,count=q.count or 1,exposure=true,at=s.timeline.tick}
        if immediate then
            w.immediate=true
            if not q.save then w.outcome="failure" end
        end
        assert(positive(w.count),"Invalid doses")
        RMPolicy.exposureDC(p,nil,w.count)
        local variant=RMStore.copy(p)
        variant.name,variant.key,variant.revision=nil,p.family or p.key,nil
        w.variant=RMStore.fingerprint({target=w.target,profile=variant})
        s.queue[#s.queue+1]=w
        s.receipts[key]={signature=signature}
        callbacks[q.actionId]=fn
        event("exposure",w)
        pump()
        return {ok=true,actionId=q.actionId,request=w.id,result=RMStore.copy(s.receipts[key].result)}
    end)
end

function drain(q,fn)
    return mutate(function()
        assert(not RMRewind.paused(),"Restore pending")
        return RMDrain.enqueue(q,function(key) drainCallbacks[key]=fn end)
    end)
end
function resolve(request,outcome,detail)
    return mutate(function()
        local w=state().pending
        assert(w and request and w.request==request and not w.review,"Stale result")
        assert(RMPolicy.valid(w.target),"Target replaced")
        if outcome=="cancelled" or outcome=="unknown" then
            review(w,detail or outcome)
            return {ok=true,review=true}
        end
        if w.items then
            assert(outcome=="applied" or outcome=="prevented" or outcome=="waived","Invalid component result")
            w.applied[w.index]={status=outcome,detail=detail}
            w.index=w.index+1
        else
            assert(outcome=="success" or outcome=="failure" or (w.exposure and outcome=="immune"),"Invalid save result")
            w.immune=outcome=="immune"
            w.outcome=w.immune and "success" or outcome
        end
        w.request=nil
        RMStore.save()
        pump()
        return {ok=true}
    end)
end
function adjudicate(id,decision)
    return mutate(function()
        local w=state().pending
        assert(w and w.id==id,"Stale occurrence")
        assert(not w.drain,"Resume the native effect batch")
        local c=state().cases[w.caseId]
        if c and c.level and decision=="remove" then RMDrain.remove(c) end
        if decision=="retry" and c and c.level and w.review and w.request then
            -- Retire the old request before dispatch. Late callbacks cannot settle the replacement.
            w.request,w.review=nil,nil
        elseif decision=="forget" and c and c.level and w.review then
            w.ending="forget"
            finish(w,"forgotten")
        elseif decision=="remove" then
            w.ending="remove"
            finish(w,"remove")
        elseif decision=="source" then
            assert(not w.request and w.source and not RMPolicy.valid(w.source),"Cannot detach source")
            w.source=nil
            local c=state().cases[w.caseId]
            if c then c.source=nil end
            w.review=nil
        elseif decision=="cancel" and w.exposure and not w.items then
            finish(w,"cancelled")
        else
            assert(w.request,"No outstanding result")
            local old=w.review
            w.review=nil
            local result=resolve(w.request,decision,"GM")
            if not result.ok then w.review=old end
            return result
        end
        RMStore.save()
        pump()
        return {ok=true}
    end)
end
function control(id,op,value)
    return mutate(function()
        local s=state()
        local c=assert(s.cases[id],"Unknown affliction")
        assert(not s.pending or s.pending.caseId~=id,"Resolve outstanding work first")
        if c.level then
            if op=="remove" then RMDrain.remove(c)
            elseif op=="forget" and c.suspended then s.cases[id]=nil
            elseif op=="permanent" then c.level="permanent"
            elseif op=="temporary" then c.level="temporary"
            elseif op=="resume" and RMPolicy.valid(c.target) and RMDrain.check(c) then
                c.suspended,c.problem=nil,nil
            else error("Invalid level adjustment") end
        elseif op=="cure" or op=="remove" or op=="expire" then
            assert(not s.pending,"Resolve outstanding work first")
            s.pending={id=RMStore.uid(),caseId=id,target=c.target,profile=c.profile,actionId=RMStore.uid(),ending=op}
        elseif op=="rebind" then
            c.target=RMPolicy.identify(value,true)
            c.suspended=nil
            local p=RMStore.copy(c.profile)
            p.name,p.key,p.revision=nil,p.family or p.key,nil
            c.variant=RMStore.fingerprint({target=c.target,profile=p})
        elseif op=="pause" then c.suspended=true
        elseif op=="resume" then c.suspended=nil
        elseif op=="now" and c.turnPoison then
            return RMPoison.request(c.target.owner,c.id)
        elseif op=="now" then
            c.suspended=nil
            c.due=math.min(c.due,s.timeline.tick)
            s.timeline.turns=s.timeline.turns or {}
            s.timeline.turns[c.target.ct]=true
        elseif (op=="dc" or op=="remaining" or op=="streak" or op=="successes") and
            (positive(value) or (value==0 and (op=="streak" or op=="successes"))) then c[op]=value
        else error("Invalid affliction adjustment") end
        event("adjust", {caseId=id,target=c.target},c)
        pump()
        return {ok=true}
    end)
end
function invalidate()
    callbacks,drainCallbacks={},{}
    RMDrain.invalidate()
    for _,c in pairs(state().cases) do
        if not c.level and RMPoison.managed(c.profile) then c.turnPoison=true end
    end
    RMPoison.refresh()
    local w=state().pending
    if w and w.request then review(w,"Unconfirmed native work. Adjudicate without replay.") end
end
function onInit()
    if Session.IsHost then
        invalidate()
        GameManager.addEventFunction("onEffectDelayedUpdateComplete",function()
            if state().pending then pump() end
        end)
    end
end
function busy() return pumping or (state().pending and state().pending.request~=nil) or false end
