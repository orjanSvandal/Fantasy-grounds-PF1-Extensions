-- A batch is one native dispatch (including all iterative attacks). Enumerate
-- possible result slots up front so even conditional costs must be affordable.
local live,seen={},{}
local function api() return PF1ResourceManager end
local timings={before=true,success=true,hit=true,miss=true,after=true,complete=true}
local scopes={action=true,full=true,attack=true,target=true,result=true}
local function fail(reason) return {ok=false,reason=tostring(reason)} end
local function slot(i,target) return i.."|"..target end

local function units(scope,ctx,when)
    local result,keys={},{}
    for i,kind in RMStore.ordered(ctx.rolls) do
        for _,target in RMStore.ordered(ctx.targets) do
            local key="all"
            local attack=kind=="attack" or kind=="grapple"
            if scope=="attack" then
                key=attack and tostring(i) or nil
            elseif scope=="target" then key=target~="" and target or nil
            elseif scope=="result" then key=slot(i,target) end
            if scope=="result" and (when=="hit" or when=="miss") and not attack then key=nil end
            if kind=="castsave" and (ctx.suppressed or {})[target] then key=nil end
            if key and not keys[key] then
                keys[key]=true
                result[#result+1]=key
            end
        end
    end
    return result
end

local function build(a,operations)
    local ctx=a.context
    local index={}
    assert(#ctx.rolls>0 and #ctx.targets>0,"Empty result layout")
    for i in RMStore.ordered(ctx.rolls) do
        for _,target in RMStore.ordered(ctx.targets) do
            if ctx.rolls[i]~="castsave" or not (ctx.suppressed or {})[target] then a.waiting[slot(i,target)]=true end
        end
    end
    for _,op in RMStore.ordered(operations) do
        local when,scope=op.timing or "before",op.scope or "action"
        assert(timings[when] and scopes[scope],"Invalid timing or scope")
        assert(op.op~="require" or when=="before","Requirements must run before dispatch")
        local slots=units(scope,ctx,when)
        if op.op=="require" then
            assert(#slots>0,"Requirement has no applicable roll or target")
        end
        if #slots>0 and op.native=="aoo" and op.op=="consume" then a.aoo=true end
        for _,key in RMStore.ordered(slots) do
            local phase=when
            if when=="hit" or when=="miss" or when=="after" then
                phase=when..":"..scope..":"..key
            end
            if not index[phase] then
                local group={order=#a.groups+1,timing=when,scope=scope,key=key,phase=phase,operations={}}
                index[phase]=group
                a.groups[#a.groups+1]=group
            end
            local ops=index[phase].operations
            ops[#ops+1]=op
        end
    end
end

local function release(a)
    live[a.id]=nil
    for _,group in RMStore.ordered(a.groups) do
        if group.tx then api().cancelTransaction(group.tx) end
    end
end
function clear(reset)
    if reset then seen={} end
    for _,a in pairs(live) do release(a) end
end
local function settle(a,when,i,target)
    local result={ok=true,actionId=a.id,changes={}}
    for _,g in RMStore.ordered(a.groups) do
        if g.tx and g.timing==when and (not i or g.scope=="action" or g.scope=="full"
            or (g.scope=="target" and g.key==target)
            or (g.scope=="attack" and g.key==tostring(i))
            or (g.scope=="result" and g.key==slot(i,target))) then
            local siblings={}
            if when=="before" then
                for _,other in RMStore.ordered(a.groups) do
                    if other~=g and other.tx then siblings[#siblings+1]=other.tx end
                end
            end
            local receipt=api().commitTransaction(g.tx,siblings)
            g.tx=nil
            if not receipt.committed then return receipt end
            result.transactionId=receipt.transactionId
            for _,change in RMStore.ordered(receipt.changes) do result.changes[#result.changes+1]=change end
        end
    end
    return result
end

function begin(owner,operations,context)
    if not Session.IsHost or api().isRewinding() then return fail("Host unavailable") end
    local ctx=RMStore.copy(context or {})
    local id=ctx.actionId or api().newActionId()
    if seen[id] then return fail("Action already submitted") end
    seen[id]=true
    ctx.targets=ctx.targets or {""}
    ctx.rolls=ctx.rolls or {"action"}
    local a={id=id,owner=owner,context=ctx,groups={},waiting={}}
    local ok,err=pcall(build,a,operations)
    if not ok then return fail(err) end
    -- Check all requirements against the same pre-action balance, before
    -- conditional holds reduce availability.
    table.sort(a.groups,function(x,y)
        if (x.timing=="before")~=(y.timing=="before") then return x.timing=="before" end
        return x.order<y.order
    end)
    for _,g in RMStore.ordered(a.groups) do
        local r=api().reserveTransaction({owner=owner,actionId=id,phase="native:"..g.phase,
            actor=ctx.actor,identity=ctx.identity,durable=ctx.durable,source=ctx.source,reason=g.timing,operations=g.operations,context={actor=ctx.actor,casterLevel=ctx.casterLevel,spellLevel=ctx.spellLevel,variables=ctx.variables},
            timeout=ctx.timeout})
        if not r.reserved or r.duplicate then
            release(a)
            if r.duplicate then return fail("Duplicate phase") end
            return r
        end
        g.tx=r.transactionId
    end
    live[id]=a
    local r=settle(a,"before")
    if not r.ok then release(a); return r end
    r.aoo=a.aoo
    if Timer and Timer.start then
        pcall(Timer.start,ctx.timeout or 180,function() if live[id]==a then release(a) end end)
    end
    return r
end

local function complete(a,result)
    if not result.ok then release(a); return result end
    if a.dispatched and not next(a.waiting) then
        local done=settle(a,"complete")
        release(a)
        if not done.ok then return done end
        result.complete=true
        for _,change in RMStore.ordered(done.changes) do result.changes[#result.changes+1]=change end
    end
    return result
end
function signal(owner,id,event,i,target,outcome)
    local a=live[id]
    if not a and seen[id] then return {ok=true,duplicate=true,actionId=id} end
    if not a or a.owner~=owner then return fail("No matching active action") end
    if event=="cancel" then release(a); return {ok=true,cancelled=true,actionId=id} end
    if event=="success" then
        a.dispatched=true
        return complete(a,settle(a,"success"))
    end
    if event~="result" or type(i)~="number" or type(target)~="string" then return fail("Invalid result") end
    local k=slot(i,target)
    if not a.waiting[k] then return {ok=true,duplicate=true,actionId=id} end
    a.waiting[k]=nil
    local r=settle(a,"after",i,target)
    if r.ok and (outcome=="hit" or outcome=="miss") then
        local qualified=settle(a,outcome,i,target)
        if not qualified.ok then return complete(a,qualified) end
        for _,change in RMStore.ordered(qualified.changes) do r.changes[#r.changes+1]=change end
    end
    return complete(a,r)
end
function active() return next(live)~=nil end
