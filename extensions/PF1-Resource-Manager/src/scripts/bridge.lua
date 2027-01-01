-- Only accept player commands written below an owned PC. Never accept an
-- owner, arbitrary transaction, native counter or pool supplied by a message.
local message="pf1rm_reply_v1"
local callbacks,processed={},{}
local function api() return PF1ResourceManager end
local function fail(reason) return {ok=false,reason=tostring(reason)} end
function report(reason) ChatManager.SystemMessage("Resources: "..tostring(reason)) end

function links(node)
    local text=DB.getValue(node,"pf1rmlinks","")
    if text=="" then return {} end
    return assert(Utility.decodeJSON(text),"Invalid resource links")
end

local function execute(owner,q)
    assert(type(q.path)=="string" and q.path:sub(1,#owner+1)==owner..".","Wrong action owner")
    local node=assert(DB.findNode(q.path),"Action deleted")
    assert(DB.getPath(node)==q.path,"Invalid action path")
    local weapon=q.path:match("%.weaponlist%.id%-%d+$")
    assert(weapon or q.path:match("%.actions%.id%-%d+$"),"Expected a spell or weapon")
    assert(#q.rolls>=1 and #q.rolls<=100 and #q.targets>=1 and #q.targets<=500,"Invalid action size")
    local channel=q.rolls[1]=="damage" and "damage" or (#q.rolls>1 and "full" or "single")
    local ops={}
    for _,op in RMStore.ordered(links(node)) do
        if not weapon or op.channel==channel or (op.channel=="attack" and channel~="damage") then
            assert(not op.owner and (op.native or not (RMStore.read(owner)[op.id] or {}).pool),
                "Invalid sheet resource")
            ops[#ops+1]=op
        end
    end
    local ctx={source=q.path,rolls=q.rolls,targets=q.targets,suppressed=q.suppressed}
    if q.execution then
        assert(type(q.execution)=="string" and #q.execution<=128,"Invalid preview ID")
        ctx.actionId="preview:"..owner..":"..q.execution
    end
    local binding=RMStore.extra().bindings[q.path]
    if binding or DB.getValue(node,"pf1rmbound",0)==1 then
        assert(binding and RMPolicy.valid(binding.identity),"Rebind copied or stale action")
        local r=assert(RMStore.read(binding.owner)[binding.id],"Resource removed")
        assert(r.managed.revision==binding.revision,"Rebind changed definition")
        if q.execution and q.previewHold then
            assert(#ops==0,"Preview binding changed")
            local result=api().acceptTargeting(q.execution,q.path,binding)
            assert(result.committed and not result.duplicate,result.reason or "Preview not paid")
            return {ok=true,paid=true,executionId=result.actionId}
        end
        local prepaid=api().takePermit(q.path)
        if prepaid then
            assert(#ops==0,"Paid dispatch requires a single managed binding")
            return {ok=true,paid=true,executionId=prepaid}
        end
        local phase=r.managed.phase
        ctx.actor,ctx.identity,ctx.durable=binding.identity.ct,binding.identity,true
        ops[#ops+1]={owner=binding.owner,id=r.id,op="consume",priced=true,revision=binding.revision,
            timing=(phase=="declare" or phase=="dispatch") and "before" or phase}
    end
    if #ops==0 then return {ok=true,unlinked=true} end
    if not weapon then
        ctx.casterLevel=DB.getValue(node,".......cl",0)
        ctx.spellLevel=DB.getValue(node,".....level",0)
    end
    local receipt=api().beginAction(owner,ops,ctx)
    if receipt.ok then
        -- Most links only have Before rows. Close these immediately so
        -- iterative attacks do not generate one network request per result.
        local observe=false
        for _,op in RMStore.ordered(ops) do
            if op.timing and op.timing~="before" then observe=true; break end
        end
        if not observe then
            api().cancelAction(owner,receipt.actionId)
            receipt.executionId=receipt.actionId
            receipt.actionId=nil
        end
    end
    return receipt
end

function handle(owner,q)
    assert(RMStore.sheet(owner) or (Session.IsHost and (q.cmd=="execute" or q.cmd=="signal") and RMPolicy.owner(owner)==owner),"Missing actor")
    if q.cmd=="poison" then return RMPoison.request(owner) end
    if q.cmd=="execute" then return execute(owner,q) end
    if q.cmd=="signal" then
        return RMExecution.signal(owner,q.actionId,q.event,q.index,q.target,q.outcome)
    end
    if q.cmd=="save" then
        q.spec.context=nil
        return api().saveResource(owner,q.id,q.spec)
    end
    local r=RMStore.read(owner)[q.id]
    assert(r and not r.pool,"Unknown PC resource")
    if q.cmd=="delete" then return api().deleteResource(owner,q.id) end
    if q.cmd=="manual" then return api().recover(owner,"manual",q.id) end
    if q.cmd=="reset" then return api().resetResource(owner,q.id) end
    if q.cmd=="plus" then return api().restoreResource(owner,q.id,1) end
    if q.cmd=="minus" then return api().consumeResource(owner,q.id,1) end
    if q.cmd=="set" then return api().setResource(owner,q.id,assert(tonumber(q.value),"Enter a number")) end
    return fail("Unknown command")
end
local function run(owner,q)
    local ok,r=pcall(handle,owner,q)
    if not ok then return fail(r) end
    return r
end
local function receive(node)
    local owner=DB.getPath(node):match("^(charsheet%.id%-%d+)%.pf1rminbox%.id%-%d+%.body$")
    local pc=RMStore.sheet(owner)
    local user=pc and DB.getOwner(pc)
    if not user or user=="" then return end
    local text=DB.getValue(node)
    if type(text)~="string" or #text>65536 then return end
    local ok,q=pcall(Utility.decodeJSON,text)
    if not ok or type(q)~="table" or type(q.nonce)~="string" or q.user~=user then return end
    local token=owner.."|"..user.."|"..q.nonce
    if processed[token] then return end
    processed[token]=true
    local r=run(owner,q)
    Comm.deliverOOBMessage({type=message,nonce=q.nonce,body=Utility.encodeJSON(r)},user)
    local box=DB.getParent(node)
    DB.deleteNode(box)
end
local function deliver(fn,r)
    if not r.ok then report(r.reason) end
    if fn then fn(r) end
end
function send(owner,q,fn)
    if Session.IsHost then return deliver(fn,run(owner,q)) end
    local pc=RMStore.sheet(owner)
    if not pc or not DB.isOwner(pc) then return deliver(fn,fail("PC owner required")) end
    local nonce=RMStore.uid().."_"..math.random(100000000).."_"..math.random(100000000)
    q.nonce,q.user=nonce,Session.UserName
    callbacks[nonce]={fn=fn,owner=owner}
    local box=DB.createChild(DB.createChild(pc,"pf1rminbox"))
    DB.setValue(box,"body","string",Utility.encodeJSON(q))
    if Timer and Timer.start then
        pcall(Timer.start,30,function()
            if callbacks[nonce] then
                callbacks[nonce]=nil
                report("No host reply. Check balances before retrying.")
            end
        end)
    end
end
function onInit()
    if Session.IsHost then
        DB.addHandler("charsheet.*.pf1rminbox.*.body","onUpdate",receive)
        DB.addHandler("charsheet.*.pf1rminbox.*","onChildAdded",function(_,node)
            if DB.getName(node)=="body" then receive(node) end
        end)
    else
        OOBManager.registerOOBMsgHandler(message,function(msg)
            local c=callbacks[msg.nonce]
            if not c then return end
            callbacks[msg.nonce]=nil
            local pc=RMStore.sheet(c.owner)
            if pc and DB.isOwner(pc) then deliver(c.fn,Utility.decodeJSON(msg.body)) end
        end)
    end
end

function open(node,class)
    local owner=DB.getPath(node):match("^(charsheet%.id%-%d+)")
    local pc=RMStore.sheet(owner)
    if not pc or (not Session.IsHost and not DB.isOwner(pc)) then return report("PC owner required") end
    Interface.openWindow(class,node)
end
