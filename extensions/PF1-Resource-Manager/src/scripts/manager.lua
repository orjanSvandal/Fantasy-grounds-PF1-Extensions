API_VERSION = 2
local features = {catalogSearch=true,immediateConsequences=true,afflictions=true,recharge=true,registeredResources=true,stateEvents=true,transactions=true,pools=true,native=true,actions=true,snapshots=true}
local pending, terminal, identities, held, listeners = {}, {}, {}, {}, {}
local busy, notifying, rewinding = false, false, false
local function failure(reason,id)
    return {ok=false,reason=tostring(reason):gsub("^.-%.lua:%d+: ",""),transactionId=id}
end
local function protected(fn,...)
    local ok,value = pcall(fn,...)
    if not ok then return failure(value) end
    return value
end
local function writable()
    if not Session.IsHost then return "Host required" end
    if isRewinding() then return "Rewind in progress" end
    if busy or notifying then return "Recursive resource write blocked" end
end
function hasCapability(name)
    if name=="energyDrain" then return DataCommon.isPFRPG() end
    if name=="aooTracking" then return Session.IsHost and Timer~=nil and type(Timer.start)=="function" and type(ActionAttack.notifyApplyAoO)=="function" end
    if name=="powerWords" then return (PF1StatEffects and PF1StatEffects.API_VERSION==1) or false end
    return features[name]==true
end
function newActionId() return RMStore.uid() end

local function bound(n,lo,hi) return math.max(lo,math.min(hi,n)) end
local function number(value,owner,ctx,dice,stack)
    local function lookup(key)
        local id = key:match("^[Rr][Ee][Ss]:(.+)$")
        if id then
            stack = stack or {values={},depth=0}
            if stack.values[id] then return stack.values[id] end
            stack.depth=stack.depth+1
            assert(stack.depth<=16,"Resource references too deep")
            assert(not stack[id], "Circular resource reference "..id)
            stack[id]=true
            local r = assert(RMStore.read(owner)[id],"Missing resource "..id)
            local maximum = number(r.maximum,owner,r.context or ctx,nil,stack)
            stack[id]=nil
            stack.depth=stack.depth-1
            assert(maximum>=r.minimum,"Referenced maximum below minimum")
            stack.values[id]=bound(r.current,r.minimum,maximum)
            return stack.values[id]
        end
        return assert(RM35.stat(owner,key,ctx),"Unknown statistic "..key)
    end
    return math.floor(RMFormula.evaluate(value,lookup,dice))
end

local function describe(owner,id,ctx)
    local r = assert(RMStore.read(owner)[id],"Missing resource "..tostring(id))
    local maximum = number(r.maximum,owner,ctx or r.context or {})
    assert(maximum>=r.minimum, r.name.." maximum below minimum")
    return r,bound(r.current,r.minimum,maximum),maximum
end

function getResource(owner,id,ctx)
    return protected(function()
        local r,value,maximum = describe(owner,id,ctx)
        return {ok=true,resource=RMStore.copy(r),value=value,maximum=maximum,
            available=math.max(0,value-r.minimum-(held[id] or 0))}
    end)
end
function hasResource(owner,id) return RMStore.read(owner)[id]~=nil end
function getResourceValue(owner,id,ctx) return getResource(owner,id,ctx) end
function getResourceMaximum(owner,id,ctx) return getResource(owner,id,ctx) end
function listResources(owner,ctx)
    local rows={}
    for id,r in pairs(RMStore.read(owner)) do
        local row=getResource(owner,id,ctx)
        row.resource=row.resource or RMStore.copy(r)
        rows[#rows+1]=row
    end
    table.sort(rows,function(a,b) return a.resource.id<b.resource.id end)
    return {ok=true,resources=rows}
end

function getNativeActionAvailability(owner,name)
    return protected(function()
        assert(Session.IsHost,"Host required")
        local n=RM35.native(owner,name)
        local available=math.max(0,n.value-(held[n.key] or 0))
        return {ok=true,available=available,value=n.value,maximum=n.maximum,
            reason=n.reason or (available==0 and "Reserved" or nil)}
    end)
end

local comparisons = {
    ["="]=function(a,b) return a==b end, [">"]=function(a,b) return a>b end,
    ["<"]=function(a,b) return a<b end, [">="]=function(a,b) return a>=b end,
    ["<="]=function(a,b) return a<=b end
}

-- Compute a shadow balance per resource. Requirements see the starting state.
-- All debits must be affordable without using any rewards from this request.
local permitted
local function plan(tx)
    local q=tx.request
    assert(RMPolicy.valid(q.identity),"Stale combatant")
    assert(type(q.operations)=="table" and #q.operations>0,"No operations")
    local rows,order,credits = {},{},{}
    for i,op in RMStore.ordered(q.operations) do
        local owner,kind = op.owner or q.owner, op.op
        local key,r,value,maximum,native
        if op.native then
            assert(kind=="require" or kind=="consume","Invalid native operation")
            native=RM35.native(owner,op.native)
            key,value,maximum=native.key,native.value,native.maximum
            r={name=op.native,minimum=0,id=op.native}
        else
            r,value,maximum=describe(owner,op.id,q.context)
            if kind=="consume" or kind=="require" then permitted(r,q.actor) end
            if kind=="consume" and r.managed then
                assert(not r.deadline,r.name.." is recharging")
                assert(not op.revision or op.revision==r.managed.revision,"Definition changed")
                if r.managed.spec.recharge then
                    assert((held[r.id] or 0)==(tx.holds[r.id] or 0),r.name.." recharge reserved")
                end
            end
            key=r.id
        end
        local row=rows[key]
        if not row then
            row={owner=owner,r=r,native=native,previous=value,value=value,maximum=maximum,
                debit=0,other=(held[key] or 0)-(tx.holds[key] or 0),key=key}
            rows[key]=row
            order[#order+1]=row
        end
        local cursor=0
        local function dice(n,sides)
            cursor=cursor+1
            local k=i..":"..cursor..":"..n.."d"..sides
            if not tx.rolls[k] then
                local total=0
                for j=1,n do total=total+math.random(sides) end
                tx.rolls[k]=total
            end
            return tx.rolls[k]
        end
        local formula=op.priced and r.managed.cost or op.amount
        if kind=="reset" then formula=r.initial or r.maximum end
        if kind=="set" then assert(formula~=nil,"Set needs a value") end
        local amount=number(formula or 1,owner,q.context or r.context or {},dice)
        local free=value-row.other
        -- Sibling phases are part of this same execution, not competing
        -- actions. Only requirements may count those held points.
        if kind=="require" and tx.siblings then
            for _,id in RMStore.ordered(tx.siblings) do
                local sibling=pending[id]
                if sibling then free=free+(sibling.holds[key] or 0) end
            end
        end
        if kind=="require" then
            local cmp=op.compare or ">="
            local test=assert(comparisons[cmp],"Unknown comparison")
            assert(test(free,amount),native and native.reason or
                (r.name.." requires "..cmp.." "..amount..", available "..free))
        elseif kind=="consume" then
            assert(amount>=0 and (not op.priced or amount>0),"Invalid cost")
            row.debit=row.debit+amount
            assert(row.debit<=free-r.minimum,native and native.reason or
                (r.name.." needs "..row.debit..", available "..(free-r.minimum)))
            row.value=row.value-amount
            row.write=true
            if native and amount>0 then
                row.native,row.r=native,r
                row.previous,row.value=value,value-row.debit
            end
        else
            assert(kind=="reset" or kind=="restore" or kind=="set","Unknown operation")
            assert(kind~="restore" or amount>=0,"Negative recovery")
            credits[#credits+1]={row=row,op=kind,amount=amount}
        end
    end
    for _,item in RMStore.ordered(credits) do
        local row=item.row
        local value=item.amount
        if item.op=="restore" then value=row.value+value end
        row.value=bound(value,row.r.minimum,row.maximum)
        assert(row.value>=row.r.minimum+row.other,row.r.name.." is reserved")
        row.write=true
    end
    return order
end

local notifications={}
local function detach(id)
    local entry=notifications[id]
    if not entry then return end
    notifications[id]=nil
    DB.removeHandler(entry.path,"onUpdate",entry.callback)
end

local function release(tx)
    detach(tx.id)
    for key,n in pairs(tx.holds) do
        held[key]=held[key]-n
        if held[key]==0 then held[key]=nil end
    end
    pending[tx.id]=nil
end
local function finish(tx,result)
    release(tx)
    result.transactionId,result.actionId=tx.id,tx.request.actionId
    terminal[tx.id]=RMStore.copy(result)
    return result
end
local function replay(id,cancelling)
    local r=RMStore.copy(terminal[id])
    if r then
        r.duplicate=true
        if (r.cancelled and not cancelling) or (r.committed and cancelling) then
            r.ok=false
            r.reason=r.reason or "Already committed"
        end
        return r
    end
    return failure("Unknown transaction",id)
end
-- Fail validation with the same IDs the caller would use for diagnostics.
local function prepare(request,reserve)
    assert(not (reserve and RMRewind and RMRewind.paused()),"Rewind decision pending")
    assert(type(request)=="table","Expected transaction")
    local q=RMStore.copy(request)
    if q.actor and not q.identity and reserve then q.identity=RMPolicy.identify(q.actor,true) end
    q.actionId=q.actionId or newActionId()
    assert(type(q.actionId)=="string" and q.actionId~="", "Missing action ID")
    if q.phase=="use" then assert(q.spend and q.durable,"Reserved use phase") end
    local key=#q.actionId..":"..q.actionId..(q.phase or "")
    local signature=RMStore.fingerprint({owner=q.owner,operations=q.operations,actor=q.actor,source=q.source,context=q.context})
    local saved=RMStore.extra().receipts[key]
    if saved then
        assert(saved.signature==signature,"Execution ID conflict")
        local result=RMStore.copy(saved.result)
        result.duplicate=true
        return result
    end
    local existing=identities[key]
    if existing then
        assert(identities["sig"..key]==signature,"Execution ID conflict")
        if not pending[existing] then return replay(existing) end
        return {ok=true,duplicate=true,reserved=true,transactionId=existing,actionId=q.actionId}
    end
    local tx={key=key,signature=signature,id=RMStore.uid(),request=q,rolls={},holds={}}
    local ok,rows=pcall(plan,tx)
    if not ok then
        local result=failure(rows,tx.id)
        result.actionId=q.actionId
        return result
    end
    if reserve then
        for _,row in RMStore.ordered(rows) do
            if row.debit>0 then
                tx.holds[row.key]=row.debit
                held[row.key]=(held[row.key] or 0)+row.debit
            end
        end
        pending[tx.id],identities[key]=tx,tx.id
        identities["sig"..key]=signature
        if Timer and Timer.start then
            local id=tx.id
            pcall(Timer.start,tonumber(q.timeout) or 180,function()
                if pending[id] then cancelTransaction(id,"Reservation expired") end
            end)
        end
    end
    return {ok=true,reserved=reserve,transactionId=tx.id,actionId=q.actionId}
end
function validateTransaction(q)
    if not Session.IsHost then return failure("Host required") end
    return protected(prepare,q,false)
end
function reserveTransaction(q)
    local err=writable()
    if err then return failure(err) end
    return protected(prepare,q,true)
end
function cancelTransaction(id,reason)
    local err=writable()
    if err then return failure(err,id) end
    local tx=pending[id]
    if not tx then return replay(id,true) end
    local result=finish(tx,{ok=true,cancelled=true,reason=reason or "Cancelled"})
    emitState("released",result)
    return result
end

local function apply(tx,rows)
    local changes,owners,undo = {},{},{}
    local q=tx.request
    local result={ok=true,committed=true,changes=changes,transactionId=tx.id,actionId=q.actionId}
    local receipts=RMStore.extra().receipts
    local function write()
        for _,row in RMStore.ordered(rows) do
            if row.write and (row.adjust or row.nextDeadline or row.previous~=row.value or (not row.native and row.r.current~=row.value)) then
                if row.native then
                    row.attempted=true
                    RM35.spend(row.native,row.debit)
                else
                    row.r.current=row.value
                    if row.nextDeadline or row.adjust then row.r.deadline=row.nextDeadline end
                    owners[row.owner]=true
                end
            end
        end
        if q.durable then receipts[tx.key]={signature=tx.signature,result=RMStore.copy(result),path=q.source,actor=q.actor,single=#q.operations==1 and q.operations[1].priced and q.operations[1].id or nil} end
        if q.durable or next(owners) then RMStore.save() end
    end
    for _,row in RMStore.ordered(rows) do
        if row.write then
            row.saved,row.oldDeadline=row.r.current,row.r.deadline
            local m=row.r.managed
            if row.debit>0 and m and m.spec.recharge then
                local sample=RMFormula.rounds(m.spec.recharge)
                local ref=q.identity or m.actor
                if not ref and RMStore.sheet(row.owner) then
                    local node=ActorManager.getCTNode(ActorManager.resolveActor(row.owner))
                    if node then ref=RMPolicy.identify(DB.getPath(node),true) end
                end
                row.nextDeadline={due=RMStore.extra().timeline.tick+sample,sample=sample,
                    actor=ref,restore=m.spec.recharge.restore,actionId=q.actionId}
            elseif q.adjust and row.r.id==q.adjust.id then
                row.adjust=true
                row.nextDeadline=q.adjust.deadline
            end
            if row.previous~=row.value or row.nextDeadline then
                changes[#changes+1]={id=row.r.id,name=row.r.name,owner=row.owner,
                    revision=m and m.revision,deadline=row.nextDeadline,previous=row.previous,value=row.value,delta=row.value-row.previous,
                    native=row.native~=nil,reason=q.reason or "Action",source=q.source,
                    transactionId=tx.id,actionId=q.actionId}
            end
        end
    end
    local first=changes[1] or {}
    result.previous,result.value=first.previous,first.value
    local ok,err=pcall(write)
    if not ok then
        receipts[tx.key]=nil
        for _,row in RMStore.ordered(rows) do
            if row.write then
                if row.native then
                    if row.attempted and not pcall(RM35.undo,row.native) then undo[#undo+1]=row.r.name end
                else row.r.current,row.r.deadline=row.saved,row.oldDeadline end
            end
        end
        if #undo>0 then err=tostring(err)..". Check native fields: "..table.concat(undo,", ") end
        error(err,0)
    end
    RMStore.publish(owners)
    return result
end
local function announce(result,q)
    local parts={}
    for _,e in RMStore.ordered(result.changes) do
        emitState("balance",e)
        parts[#parts+1]=e.name.." "..e.previous.." -> "..e.value
        for _,listener in pairs(listeners) do
            local ok,err=pcall(listener,RMStore.copy(e))
            if not ok then ChatManager.SystemMessage("Resource listener: "..tostring(err)) end
        end
    end
    if #parts>0 and not q.quiet then
        local text=(q.reason or "Resources").." | "..table.concat(parts,", ")
        local pc=RMStore.sheet(q.owner)
        if pc then text=DB.getValue(pc,"name","PC").." | "..text end
        Comm.addChatMessage({font="systemfont",text=text})
        if pc and DB.getOwner(pc) and DB.getOwner(pc)~="" then
            Comm.deliverChatMessage({font="systemfont",text=text},DB.getOwner(pc))
        end
    end
end
function commitTransaction(id,siblings)
    local err=writable()
    if err then return failure(err,id) end
    local tx=pending[id]
    if not tx then return replay(id) end
    if notifications[id] then return failure("Native notification pending",id) end
    if siblings then
        for _,other in RMStore.ordered(siblings) do
            if not pending[other] or pending[other].request.actionId~=tx.request.actionId or id==other then
                return failure("Invalid sibling phase",id)
            end
        end
        tx.siblings=siblings
    end
    busy=true
    local result=protected(function() return apply(tx,plan(tx)) end)
    busy=false
    finish(tx,result)
    if result.ok then
        notifying=true
        local ok,why=pcall(announce,result,tx.request)
        notifying=false
        if not ok then ChatManager.SystemMessage(tostring(why)) end
    end
    return result
end
function transact(q)
    local result=reserveTransaction(q)
    if not result.reserved or result.duplicate then return result end
    return commitTransaction(result.transactionId)
end
local function single(owner,id,op,amount,actionId)
    return transact({owner=owner,reason=op,actionId=actionId,operations={{id=id,op=op,amount=amount}}})
end
function consumeResource(owner,id,n,a) return single(owner,id,"consume",n,a) end
function restoreResource(owner,id,n,a) return single(owner,id,"restore",n,a) end
function setResource(owner,id,n,a) return single(owner,id,"set",n,a) end
function resetResource(owner,id,a) return single(owner,id,"reset",nil,a) end
function requestNativeAction(owner,name,actionId)
    return transact({owner=owner,actionId=actionId,operations={{native=name,op="consume"}}})
end
function registerResourceChangeListener(key,fn)
    if type(fn)~="function" then return failure("Expected listener") end
    listeners[key]=fn
    return {ok=true}
end
function unregisterResourceChangeListener(key)
    listeners[key]=nil
    return {ok=true}
end

local function edit(owner,id,spec,pool,remove,managed)
    assert(type(owner)=="string" and owner~="","Expected owner")
    if not pool then assert(RMStore.sheet(owner),"Expected PC") end
    assert(not remove or id,"Missing resource ID")
    local all=RMStore.all()
    local rows=all[owner] or {}
    local old=id and rows[id]
    if id then
        assert(old and old.pool==pool,"Missing resource or wrong resource type")
        assert(remove or not old.managed or managed,"Use updateResource for managed definitions")
        assert(not held[id],"Resource is reserved")
    else id=RMStore.uid() end
    local r
    if not remove then
        assert(type(spec.name)=="string" and spec.name:find("%S"),"Enter a name")
        local minimum=tonumber(spec.minimum or 0)
        assert(minimum and minimum==math.floor(minimum) and math.abs(minimum)<=1e9,"Invalid minimum")
        r={deadline=old and old.deadline,managed=managed,owner=owner,id=id,name=spec.name,description=spec.description or "",
            minimum=minimum,maximum=spec.maximum or 1,initial=spec.initial,
            context=pool and RMStore.copy(spec.context) or nil,
            boxes=spec.boxes==true,rules=RMStore.copy(spec.rules or {}),pool=pool,
            temporary=pool and spec.persistent~=true,association=pool and RMStore.copy(spec.association)}
        for _,rule in RMStore.ordered(r.rules) do
            assert(RMRecovery.events[rule.event],"Unknown recovery event")
            if rule.amount and rule.amount~="" then
                number(rule.amount,owner,spec.context or {},function(n) return n end)
            end
        end
    end
    all[owner]=rows
    rows[id]=r
    local ok,why=pcall(function()
        if r then
            local ctx=spec.context or {}
            local maximum=number(r.maximum,owner,ctx)
            assert(maximum>=r.minimum,"Maximum below minimum")
            local initial=number(r.initial or r.maximum,owner,ctx)
            r.current=bound((old and old.current) or initial,r.minimum,maximum)
        end
        RMStore.save()
    end)
    if not ok then rows[id]=old; error(why,0) end
    RMStore.publish({[owner]=true})
    return {ok=true,id=id,resource=RMStore.copy(r),previous=old and old.current,value=r and r.current}
end
local function modify(...)
    local why=writable()
    if why then return failure(why) end
    busy=true
    local result=protected(edit,...)
    busy=false
    return result
end
function saveResource(owner,id,spec) return modify(owner,id,spec,false,false) end
function deleteResource(owner,id) return modify(owner,id,nil,false,true) end
function createResourcePool(owner,spec) return modify(owner,nil,spec,true,false) end
function removeResourcePool(owner,id) return modify(owner,id,nil,true,true) end

function snapshot()
    if not Session.IsHost then return failure("Host required") end
    return {ok=true,state=RMStore.snapshot()}
end
function isRewinding()
    return rewinding or (Session.IsHost and PF1CombatRewind and PF1CombatRewind.isRestoring
        and PF1CombatRewind.isRestoring()) or false
end
function beginRewind()
    local err=writable()
    if err then return failure(err) end
    if RMAffliction and RMAffliction.busy() then return failure("Unresolved native work") end
    RMExecution.clear()
    for id in pairs(pending) do cancelTransaction(id,"Rewind") end
    rewinding=true
    return {ok=true}
end
function endRewind()
    rewinding=false
    return {ok=true}
end
function restoreSnapshot(data)
    if not Session.IsHost then return failure("Host required") end
    if RMAffliction and RMAffliction.busy() then return failure("Unresolved native work") end
    if not rewinding then
        local result=beginRewind()
        if not result.ok then return result end
    end
    local result=protected(function()
        assert(type(data)=="table" and (data.version==1 or (data.version==2 and data.state)) and type(data.records)=="table"
            and type(data.combat)=="table","Invalid snapshot")
        RMStore.replace(data)
        identities,terminal={},{}
        RMExecution.clear(true)
        if RMAffliction then RMAffliction.invalidate() end
        return {ok=true}
    end)
    endRewind()
    return result
end
function recover(owner,event,id) return RMRecovery.recover(owner,event,id) end

function beginAction(owner,operations,context) return RMExecution.begin(owner,operations,context) end
function actionDispatched(owner,id) return RMExecution.signal(owner,id,"success") end
function resolveResult(owner,id,index,target,outcome)
    return RMExecution.signal(owner,id,"result",index,target or "",outcome)
end
function cancelAction(owner,id) return RMExecution.signal(owner,id,"cancel") end

-- Optional asynchronous native tracking request, separate from synchronous
-- consumption. Keep a hold until a counter update or timeout. Neither is a
-- reliable acknowledgement of this particular native OOB message.
function requestAoOTracking(owner,actionId)
    local why=writable()
    if why then return failure(why) end
    if not Timer or not Timer.start then return failure("A notification timeout is required") end
    local r=reserveTransaction({owner=owner,actionId=actionId,timeout=15,
        operations={{op="consume",native="aoo"}}})
    if not r.reserved or r.duplicate then return r end
    local id=r.transactionId
    local function stop()
        detach(id)
        if pending[id] then cancelTransaction(id,"Native request hold released") end
    end
    local ok,err=pcall(function()
        local key=RM35.native(owner,"aoo").key
        for _,entry in pairs(notifications) do
            assert(entry.path~=key,"AoO notification already pending")
        end
        notifications[id]={path=key,callback=stop}
        DB.addHandler(key,"onUpdate",stop)
        assert(Timer.start(15,stop)~=false,"No timer for native request")
        RM35.notifyAoO(owner)
    end)
    if not ok then stop(); return failure(err,id) end
    return {ok=true,requested=true,actionId=r.actionId,transactionId=id}
end
local stateListeners={}
function subscribeState(key,fn)
    if not Session.IsHost or not key or type(fn)~="function" then return failure("Expected host listener") end
    stateListeners[key]=fn
    return {ok=true}
end
function unsubscribeState(key)
    stateListeners[key]=nil
    return {ok=true}
end
function emitState(kind,data)
    if isRewinding() or not Session.IsHost then return end
    local e=RMStore.copy(data)
    e.eventId,e.kind=RMStore.uid(),kind
    local old=notifying
    notifying=true
    for _,fn in pairs(stateListeners) do
        local ok,msg=pcall(fn,RMStore.copy(e))
        if not ok then ChatManager.SystemMessage(tostring(msg)) end
    end
    notifying=old
end
function writeError() return writable() end

local function canonical(owner)
    if type(owner)=="string" and owner:match("^combattracker%.") then return RMPolicy.owner(owner) end
    return owner
end
local function metadata(owner,key,spec,old)
    assert(type(key)=="string" and key:find("%S"),"Missing provider key")
    local actor
    if owner:match("^combattracker%.") then actor=RMPolicy.identify(owner,true)
    elseif not RMStore.sheet(owner) then assert(owner:match("^shared:.+") and spec.members,"Expected sheet, CT or shared pool") end
    local members={}
    for _,ct in RMStore.ordered(spec.members or {}) do members[ct]=RMPolicy.identify(ct,true) end
    if spec.recharge then
        RMFormula.rounds(spec.recharge,true)
        assert(not spec.recharge.restore or spec.recharge.restore=="reset","Unsupported recharge restore")
    end
    local phase=spec.spendAt or "declare"
    assert(({declare=true,dispatch=true,hit=true,miss=true,success=true,complete=true})[phase],"Unknown spending phase")
    assert(number(spec.cost or 1,owner,spec.context or {})>0,"Expected positive cost")
    return {key=key,revision=old and old.revision+1 or 1,spec=RMStore.copy(spec),actor=actor,
        members=members,phase=phase,cost=spec.cost or 1}
end
local function registered(owner,key,spec,id,revision)
    assert(type(spec)=="table","Missing definition")
    if owner:match("^combattracker%.") then RMPolicy.identify(owner,true) end
    owner=canonical(owner)
    local rows=RMStore.read(owner)
    local old
    if id then
        old=assert(rows[id] and rows[id].managed,"Unknown registration")
        assert(RMPolicy.valid(old.actor) and old.revision==revision,"Stale registration")
        key=old.key
        local merged=RMStore.copy(old.spec)
        for k,v in pairs(spec) do merged[k]=v end
        spec=merged
    else
        for rid,row in pairs(rows) do
            local m=row.managed
            if m and m.key==key then
                assert(RMPolicy.valid(m.actor),"Combatant replaced, review quarantined resource")
                local same=RMStore.fingerprint(spec)==RMStore.fingerprint(m.spec)
                return {ok=same,duplicate=same,conflict=not same,id=rid,owner=owner,revision=m.revision,
                    resource=RMStore.copy(row),reason=not same and "Definition conflict" or nil}
            end
        end
    end
    local m=metadata(owner,key,spec,old)
    local config=RMStore.copy(spec)
    config.persistent=true
    local result=modify(owner,id,config,not RMStore.sheet(owner),false,m)
    if result.ok then
        result.owner,result.revision=owner,m.revision
        emitState(id and "updated" or "registered",result)
    end
    return result
end
function registerResource(owner,key,spec)
    local why=writable()
    if why then return failure(why) end
    return protected(registered,owner,key,spec)
end
function updateResource(owner,id,patch,revision)
    local why=writable()
    if why then return failure(why) end
    return protected(registered,owner,nil,patch,id,revision)
end

permitted=function(r,actor)
    local m=r.managed
    if not m then return end
    assert(RMPolicy.valid(m.actor),"Stale combatant")
    if r.owner:match("^shared:") then
        assert(m.members[actor] and RMPolicy.valid(m.members[actor]),"Not a pool member")
    elseif actor then assert(canonical(actor)==r.owner,"Wrong actor") end
end
function getAvailability(owner,id,ctx)
    return protected(function()
        assert(Session.IsHost,"Host required")
        owner=canonical(owner)
        local r,value=describe(owner,id,ctx)
        permitted(r,ctx and ctx.actor)
        local result=getResource(owner,id,ctx)
        result.cost=number(r.managed and r.managed.cost or 1,owner,ctx or r.context or {})
        result.blockedUntil=r.deadline and r.deadline.due
        result.remaining=result.blockedUntil and math.max(0,result.blockedUntil-RMStore.extra().timeline.tick)
        result.ready=not r.deadline and result.cost>0 and result.available>=result.cost
            and not (r.managed and r.managed.spec.recharge and held[id])
        return result
    end)
end

function adjustRecharge(owner,id,change,revision)
    return protected(function()
        assert(Session.IsHost,"Host required")
        owner=canonical(owner)
        local r,value=describe(owner,id)
        assert(not held[id] and r.managed and r.managed.revision==revision,"Reserved or stale registration")
        local deadline
        if not change.clear then
            local n=RMFormula.rounds(change)
            deadline={due=RMStore.extra().timeline.tick+n,sample=n,actor=r.deadline and r.deadline.actor or r.managed.actor,
                restore=(r.managed.spec.recharge or {}).restore}
        end
        local result=transact({owner=owner,adjust={id=id,deadline=deadline},reason="Recharge",
            operations={{id=id,op=change.reset and "reset" or "set",amount=value}}})
        if result.ok then emitState("recharge",{owner=owner,id=id,deadline=deadline,revision=revision}) end
        return result
    end)
end

local function useRequest(q,preview)
    assert(Session.IsHost and type(q.actionId)=="string","Host execution ID required")
    local identity=preview and {owner=RMPolicy.owner(q.actor)} or RMPolicy.identify(q.actor,true)
    local ops=RMStore.copy(q.operations or {})
    local phase
    for _,use in RMStore.ordered(q.uses or {}) do
        local owner=canonical(use.owner or q.actor)
        local r=assert(RMStore.read(owner)[use.id],"Unknown resource")
        permitted(r,q.actor)
        local m=assert(r.managed,"Not registered")
        assert(not phase or phase==m.phase,"Use one payment phase per ticket")
        phase=m.phase
        ops[#ops+1]={owner=owner,id=r.id,revision=m.revision,op="consume",priced=true}
    end
    return {identity=not preview and identity or nil,actor=q.actor,owner=identity.owner,actionId=q.actionId,source=q.source,
        operations=ops,phase="use",spend=phase or "declare",durable=true,timeout=q.timeout,context=q.context}
end
function reserveUse(q)
    return protected(function()
        local request=useRequest(q)
        local result=reserveTransaction(request)
        result.ticket,result.phase=result.transactionId,request.spend
        return result
    end)
end
function commitUse(ticket,phase)
    local tx=pending[ticket]
    if tx and tx.request.spend~=phase then return failure("Wrong payment phase",ticket) end
    return commitTransaction(ticket)
end
function cancelUse(ticket) return cancelTransaction(ticket) end

function bindAction(ct,path,owner,id)
    return protected(function()
        local err=writable()
        if err then return failure(err) end
        local ref=RMPolicy.identify(ct,true)
        assert(path:sub(1,#ref.owner+1)==ref.owner.."." and DB.findNode(path),"Wrong action owner")
        owner=canonical(owner)
        local r=assert(RMStore.read(owner)[id],"Missing resource")
        permitted(r,ct)
        local bindings=RMStore.extra().bindings
        bindings[path]={identity=ref,owner=owner,id=id,revision=r.managed.revision}
        RMStore.save()
        DB.setValue(DB.findNode(path),"pf1rmbound","number",1)
        return {ok=true}
    end)
end

-- A prepaid dispatch is synchronous through the native actionRoll boundary.
-- Neither a client flag nor a copied roll can authorize bypassing the gate.
local launching
function dispatchPaid(ticket,path,fn)
    return protected(function()
        local why=writable()
        if why then return failure(why) end
        local state=RMStore.extra()
        local b=assert(state.bindings[path],"Unbound action")
        local payment=assert(terminal[ticket],"Unknown payment")
        local record=state.receipts[#payment.actionId..":"..payment.actionId.."use"]
        assert(record and record.result.transactionId==ticket and record.path==path and
            record.actor==b.identity.ct and record.single==b.id and RMPolicy.valid(b.identity)
            and not record.launched and not launching,"No matching unused payment")
        record.launched=true
        RMStore.save()
        local permit={path=path,id=payment.actionId}
        launching=permit
        local ok,msg=pcall(fn,payment.actionId)
        launching=nil
        assert(ok,msg)
        assert(permit.used,"Paid dispatch did not reach action gate. Review manually")
        return {ok=true,actionId=payment.actionId}
    end)
end
function takePermit(path)
    if launching and launching.path==path then
        assert(not launching.used,"Payment already used")
        launching.used=true
        return launching.id
    end
end

function defineAffliction(spec) return RMAffliction.define(spec) end
function listDefinitionChoices()
    if not Session.IsHost then return failure("Host required") end
    return {ok=true,definitions=RMCatalog.choices(RMStore.extra().catalog)}
end
function getDefinition(key)
    local p=RMAffliction.lookup(key)
    if not p then return failure("Host and executable definition required") end
    return {ok=true,definition=p}
end
function getReference(key)
    if not Session.IsHost then return failure("Host required") end
    return protected(RMCatalog.reference,key,RMStore.extra().catalog)
end
function searchDefinitions(query,offset,limit)
    if not Session.IsHost then return failure("Host required") end
    return protected(RMCatalog.search,query,offset,limit,RMStore.extra().catalog)
end
function matchDefinition(profile)
    if not Session.IsHost then return failure("Host required") end
    return protected(RMCatalog.match,profile,RMStore.extra().catalog)
end
function listDefinitions(campaignOnly) return RMAffliction.definitions(campaignOnly) end
-- One native save (optional) and an ordered consequence list. No persistent case.
function resolveImmediate(q,fn) return RMAffliction.expose(q,fn,true) end
function exposeAffliction(q,fn) return RMAffliction.expose(q,fn) end
function getAfflictions() return RMAffliction.inspect() end
function controlAffliction(id,op,value) return RMAffliction.control(id,op,value) end
function adjudicate(id,decision) return RMAffliction.adjudicate(id,decision) end

function validateUse(q)
    return protected(function() return validateTransaction(useRequest(q,true)) end)
end
function cancelNativeRequest(id) return RMAffliction.resolve(id,"cancelled") end
function exposeInjury(handle,key,overrides,fn)
    return protected(function()
        local ad=PF1AutoDamage
        local proof=assert(ad and ad.verifyInjury and ad.verifyInjury(handle),"Unverified injury")
        local def=assert(RMAffliction.lookup(key),"Unknown definition")
        assert(def.method=="injury" and (not overrides or not overrides.method),"Expected injury definition")
        return exposeAffliction({actionId="injury:"..proof.id..":"..key,source=proof.source,
            target=proof.target,key=key,overrides=overrides,verified=true},fn)
    end)
end

-- Automatic opt-in delivery. Finish exactly once, after the exposure and
-- its immediate consequences, or after a verified non-delivery.
function executeInjuryStep(source,target,step,full,key,fn)
    return protected(function()
        assert(Session.IsHost and PF1AutoDamage and PF1AutoDamage.verifyInjury,"Auto Damage injury API required")
        local done=false
        local function complete(result)
            if done then return end
            done=true
            if fn then fn(result) end
        end
        local id,why=PF1AutoDamage.executeNPCStep(source,target,step,full,function(_,problem,v)
            if problem or not v then return complete(failure(problem or "Unknown attack result")) end
            if not v.hit then return complete({ok=true,status="miss"}) end
            local status=v.injury and v.injury.status or "unknown"
            if status=="blocked" or status=="unrelated" then return complete({ok=true,status=status}) end
            if status~="injury" then return complete(failure(status.." injury")) end
            local receipt=exposeInjury(v.injury,key,nil,complete)
            if not receipt.ok then complete(receipt) end
        end)
        if not id then return failure(why) end
        return {ok=true,contextId=id}
    end)
end

function hasOutstandingWork()
    return busy or notifying or next(pending)~=nil or RMExecution.active() or RMAffliction.busy()
end

-- Called only inside Combat Rewind's suppressed restore / rollback window.
function restoreParticipant(data)
    if not Session.IsHost or not isRewinding() or hasOutstandingWork() then return false end
    RMStore.replace(data)
    identities,terminal={},{}
    RMExecution.clear(true)
    RMAffliction.invalidate()
    return true
end

function listReservations()
    if not Session.IsHost then return failure("Host required") end
    local holds={}
    for id,t in pairs(pending) do
        holds[#holds+1]={id=id,actionId=t.request.actionId,owner=t.request.owner,source=t.request.source}
    end
    return {ok=true,holds=holds}
end

-- Opt-in host preview for a single registered cost. Ordinary previews acquire
-- no hold. A preview identifier points to a server transaction, never a paid flag.
function reserveTargeting(path)
    return protected(function()
        local st=PF1SpellTargeting
        assert(Session.IsHost and st and st.attachExecution,"Spell Targeting preview API unavailable")
        local b=assert(RMStore.extra().bindings[path],"No managed binding")
        local node=assert(DB.findNode(path),"Missing action")
        assert(RMPolicy.valid(b.identity) and not next(RMBridge.links(node)),"Expected one live binding")
        local r=assert(RMStore.read(b.owner)[b.id],"Missing resource")
        assert(r.managed.revision==b.revision and (r.managed.phase=="declare" or r.managed.phase=="dispatch"),
            "Requires a current declaration or dispatch binding")
        local id=newActionId()
        local hold=reserveUse({actor=b.identity.ct,source=path,actionId=id,uses={{id=b.id,owner=b.owner}}})
        if not hold.reserved or hold.duplicate then return hold end
        local ok,attached=pcall(st.attachExecution,path,hold.ticket,function() cancelUse(hold.ticket) end,true)
        if not ok or not attached then
            cancelUse(hold.ticket)
            return failure("No compatible active preview")
        end
        pending[hold.ticket].targeting=true
        return hold
    end)
end
function acceptTargeting(ticket,path,b)
    local tx=pending[ticket]
    if not tx or not tx.targeting then return failure("Targeting reservation expired or cancelled") end
    local q=tx.request
    if q.source~=path or q.actor~=b.identity.ct or q.operations[1].id~=b.id then
        return failure("Targeting binding changed")
    end
    return commitUse(ticket,q.spend)
end

function getDrainEpoch() return RMDrain.generation() end
function applyNegativeLevels(q,fn) return RMAffliction.drain(q,fn) end
