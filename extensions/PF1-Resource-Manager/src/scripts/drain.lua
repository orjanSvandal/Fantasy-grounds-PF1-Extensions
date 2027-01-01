-- One native effect per level. Its unique label survives CT subtree recreation.
local epoch,changing
local function state() return RMStore.extra() end
function invalidate() epoch=nil end
function generation()
    if not Session.IsHost then return end
    epoch=epoch or RMStore.uid()
    return epoch
end
local function required(s)
    assert(type(s)=="string" and s:find("%S") and #s<=512,"Missing or invalid execution identifier")
    return s
end
function enqueue(q,callback)
    assert(DataCommon.isPFRPG(),"Energy Drain requires PFRPG")
    local s=state()
    local id=required(q.deliveryId)
    local key="drain:"..id
    local signature=RMStore.copy(q)
    signature.epoch=nil
    signature=RMStore.fingerprint(signature)
    local prior=s.receipts[key]
    if prior then
        assert(prior.signature==signature,"Conflicting delivery")
        return {ok=true,duplicate=true,receiptId=key,result=RMStore.copy(prior.result)}
    end
    assert(q.epoch==generation(),"Stale Energy Drain epoch")
    local p=q.profile
    assert(p.kind=="energyDrain" and (p.save or "fortitude")=="fortitude","Expected Fortitude Energy Drain")
    assert(type(p.levels)=="number" and p.levels>=1 and p.levels<=100 and p.levels%1==0,"Expected final level count (1-100)")
    assert(type(p.dc)=="number" and p.dc>=1 and p.dc%1==0,"Invalid DC")
    local delay=p.delay or {amount=24,unit="hour"}
    assert(type(delay.amount)=="number" and delay.amount%1==0 and delay.amount>0,"Expected fixed delay")
    assert(type(q.verdict.hit)=="boolean","Final hit verdict required")
    local w={id=RMStore.uid(),actionId=key,drain=true,deliveryId=id,contextId=required(q.contextId),
        attackId=required(q.attackId),ability=p.name and required(p.name) or "Energy Drain",
        source=RMPolicy.identify(q.source,true),target=RMPolicy.identify(q.target,true),
        levels=p.levels,dc=p.dc,delay=RMFormula.rounds(delay,true),verdict=RMStore.copy(q.verdict),
        at=s.timeline.tick,levelIds={}}
    s.receipts[key]={signature=signature}
    table.insert(s.queue,w)
    callback(key)
    RMStore.save()
    RMAffliction.pump()
    return {ok=true,receiptId=key,result=RMStore.copy(s.receipts[key].result)}
end

local function immune(w,actor)
    local data={bIgnoreExpire=true,rTarget=ActorManager.resolveActor(w.source.ct),tActionTags={"energydrain","negative"}}
    if w.verdict.protected==true or EffectManager.hasText(actor,"Death Ward",data) then return true end
    for _,comp in RMStore.ordered(EffectManager.getCompsDataByTag(actor,"IMMUNE",data)) do
        for _,tag in RMStore.ordered(comp.remainder or {}) do
            local key=tag:lower():gsub("[^a-z]","")
            if key=="energydrain" or key=="negativeenergy" or key=="negativelevels" or key=="negativelevel" then return true end
        end
    end
    local kind=DB.getValue(DB.findNode(w.target.ct),"type",""):lower()
    return kind:match("%f[%a]undead%f[%A]") or kind:match("%f[%a]construct%f[%A]")
end
local function apply(w)
    if not w.verdict.hit or w.verdict.cancelled then return "cancelled","No final hit" end
    assert(RMPolicy.valid(w.source) and RMPolicy.valid(w.target),"Combatant replaced")
    local actor=ActorManager.resolveActor(w.target.ct)
    if immune(w,actor) then return "immune","Energy Drain protection" end
    for i=#w.levelIds+1,w.levels do
        local id=RMStore.uid()
        local label="Energy Drain "..id.."; NLVL: 1"
        local c={id=id,level="temporary",source=w.source,target=w.target,deliveryId=w.deliveryId,
            contextId=w.contextId,attackId=w.attackId,ability=w.ability,dc=w.dc,applied=w.at,
            due=w.at+w.delay,revision=1,levelIndex=i,label=label,
            profile={name="Energy Drain",kind="energydrain",save="fortitude",baseDC=w.dc,
                tags={"negative"},frequency={amount=1,unit="day"},effects={}}}
        -- Journal before the native call. Never retry an unconfirmed add.
        w.installing=id
        RMStore.save()
        local node=assert(EffectManager.addEffectByTable(actor,{sName="STACK; "..label,
            nDuration=0,nInit=0,sSource=w.source.ct,nGMOnly=0}),"Native level not confirmed")
        c.effect=DB.getPath(node)
        c.label=DB.getValue(node,"label",label)
        assert(c.label:find(id,1,true) and c.label:match("NLVL:%s*1$"),"Unexpected native level label")
        state().cases[id]=c
        table.insert(w.levelIds,id)
        w.installing=nil
        RMStore.save()
    end
    return "applied"
end
function deliver(w)
    local ok,status,why
    if w.installing then why="Interrupted native add "..w.installing..". Inspect CT before correcting."
    else ok,status,why=pcall(apply,w) end
    if not ok then why=tostring(why or status); status="error" end
    local result={ok=status~="error",receiptId=w.actionId,deliveryId=w.deliveryId,
        contextId=w.contextId,attackId=w.attackId,status=status,levelIds=w.levelIds,reason=why}
    state().receipts[w.actionId].result=result
    state().pending=nil
    RMStore.save()
    PF1ResourceManager.emitState("energyDrain",result)
    ChatManager.SystemMessage("Energy Drain | "..w.target.ct.." | "..status.." | "..#w.levelIds..
        " levels"..(why and (" | "..why) or "")..(#w.levelIds>0 and
        " | GM: check HD death, -5 current/max HP per level and source temporary HP." or ""))
    return result
end

local function locate(c)
    local ct=DB.findNode(c.target.ct)
    local found
    for _,node in RMStore.ordered(DB.getChildList(ct,"effects")) do
        local label=DB.getValue(node,"label","")
        if label==c.label then
            if found then return nil,"Duplicate level identity" end
            found=node
        elseif DB.getPath(node)==c.effect or label:find(c.id..";",1,true) then
            return nil,"Edited or replaced level"
        end
    end
    if found then c.effect=DB.getPath(found) end
    return found
end
function remove(c)
    assert(RMPolicy.valid(c.target),"Target replaced")
    local node,why=locate(c)
    assert(not why,why)
    if node then
        assert(not EffectManager.isDelayedUpdate(),"Native effects busy")
        changing=true
        local ok,msg=pcall(EffectManager.removeEffectByNode,c.target.ct,node)
        changing=false
        assert(ok,msg)
        assert(not locate(c),"Level removal not confirmed")
    end
    state().cases[c.id]=nil
end
function check(c)
    local node,why=locate(c)
    assert(not why,why)
    return node
end
function reconcile()
    if changing or not Session.IsHost or PF1ResourceManager.isRewinding() or RMRewind.paused() then return end
    local s=state()
    local dirty=false
    for id,c in pairs(s.cases) do
        if c.level and not RMPolicy.valid(c.target) then
            c.suspended,c.problem,dirty=true,"Missing or replaced combatant",true
        elseif c.level then
            local node,why=locate(c)
            if not node then
                if why then c.suspended=true; c.problem=why
                else
                    s.cases[id]=nil
                    if s.pending and s.pending.caseId==id then s.pending=nil end
                end
                dirty=true
            end
        end
    end
    if dirty then
        RMStore.save()
        PF1ResourceManager.emitState("levelReconciled",{})
        RMAffliction.pump()
    end
end
function onInit()
    if Session.IsHost then DB.addHandler("combattracker.list.*.effects","onChildDeleted",reconcile) end
end
function onTabletopInit()
    if Session.IsHost then reconcile() end
end
