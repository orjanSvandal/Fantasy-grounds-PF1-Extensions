-- External Action Links v1. Providers own the route and its durable latch.
-- A database row alone never authorizes execution.
version=1
local providers={}
local stages={
    hit={event="attack",default="preliminary",preliminary=true},
    damage={event="damage",default="final",before=true,apply=true,final=true},
    cast={event="spell",default="final",final=true}
}
local function text(x) return type(x)=="string" and x:find("%S")~=nil end
local function identifier(x) return text(x) and #x<=64 and x:match("^[%w%-]+$") end
local function valid(x)
    return type(x)=="table" and identifier(x.provider) and identifier(x.linkId)
        and text(x.owner) and (x.owner:match("^charsheet%.[^.]+$") or x.owner:match("^combattracker%.list%.[^.]+$"))
        and text(x.origin) and (not x.label or type(x.label)=="string") and stages[x.stage]
end
local function key(x) return "trx_"..x.provider.."_"..x.linkId end
local function path(x) return x.owner..".pf1tr."..key(x) end
local function same(a,b)
    return a and b and a.provider==b.provider and a.owner==b.owner and a.linkId==b.linkId
        and a.origin==b.origin and a.stage==b.stage
end
local function writable(x)
    if not valid(x) then return false end
    local n=DB.findNode(x.owner)
    return n and (Session.IsHost or ActorManager.isOwner(n))
end
function register(name,p)
    if not identifier(name) or type(p)~="table" or type(p.check)~="function"
        or type(p.bind)~="function" or type(p.dispatch)~="function" then return false end
    providers[name]=p
    return true
end
function unregister(name) providers[name]=nil end

local function ref(node)
    local x={}
    for _,k in TRSpace.ordered({"provider","owner","origin","linkId","stage","label"}) do
        x[k]=DB.getValue(node,"ext_"..k,"")
    end
    if x.label=="" then x.label=x.origin end
    return x
end
function read(node,r)
    r.external=ref(node)
    r.committed=DB.getValue(node,"ext_saved",0)==1
end
local function compatible(r)
    local x=r.external
    local s=valid(x)
    return s and r.id==path(x) and r.committed and r.event==s.event
        and s[r.phase]==true and r.source=="self" and r.mode=="none"
        and r.link=="" and r.destination=="target"
        and (x.stage~="hit" or r.outcome=="hit")
end
function problem(r)
    if not compatible(r) then return "Invalid or copied Action Link" end
    local p=providers[r.external.provider]
    if not p then return "Action Link provider unavailable" end
    local ok,pass,why=pcall(p.check,r.external,r.id)
    if not ok or pass~=true then return ok and why or "Action Link unavailable" end
end
local function lookup(x)
    if not valid(x) then return nil,"Invalid reference" end
    local node=DB.findNode(path(x))
    if not node then return nil,"Missing trigger" end
    local r=TRRecords.readReaction(node)
    if not same(x,r.external) then return nil,"Different owner or origin" end
    return r
end
function status(x)
    local r,err=lookup(x)
    if not r then return nil,err end
    local why=problem(r)
    return {id=r.id,enabled=r.enabled,phase=r.phase,event=r.event,
        active=r.enabled and not why,problem=why}
end
function enable(x,on)
    if not writable(x) or type(on)~="boolean" then return false end
    local r=lookup(x)
    if not r or not compatible(r) then return false end
    DB.setValue(DB.findNode(r.id),"enabled","number",on and 1 or 0)
    return true
end
function delete(x)
    if not writable(x) or not lookup(x) then return false end
    DB.deleteNode(DB.findNode(path(x)))
    return not DB.findNode(path(x))
end
-- Called by the host's existing record observers. No notifications from
-- initial scans, incomplete copies, foreign actor copies or restoration.
function changed(old,r)
    local row=r or old
    local x=row and row.external
    if not valid(x) or not row.committed or row.id~=path(x) or PF1TR.api.state.suppressed() then return end
    local p=providers[x.provider]
    if not p or not p.changed then return end
    local kind=not r and "deleted" or (not old or not old.committed) and "saved"
        or old.enabled~=r.enabled and (r.enabled and "enabled" or "disabled") or "modified"
    local ok,err=pcall(p.changed,x,row.id,kind)
    if not ok then TRManager.report(tostring(err)) end
end

-- Draft nodes sit outside the watched/listed pf1tr collection.
local function draft(x)
    if not writable(x) or not providers[x.provider] then return nil,"Provider or ownership unavailable" end
    if DB.findNode(path(x)) then return nil,"Trigger already exists" end
    local root=DB.createChild(DB.findNode(x.owner),"pf1trdraft")
    local stale=DB.getChild(root,key(x))
    if stale then
        if Interface.findWindow("pf1tr_edit",stale) then return nil,"Draft already open" end
        DB.deleteNode(stale)
    end
    local n=DB.createChild(root,key(x))
    local s=stages[x.stage]
    local fields={name="Linked Action — "..(x.label or x.origin),event=s.event,phase=s.default,
        source="self",target="all",destination="target",enabled=1,auto=1}
    if x.stage=="hit" then fields.outcome="hit" end
    for _,k in TRSpace.ordered({"provider","owner","origin","linkId","stage","label"}) do
        fields["ext_"..k]=x[k]
    end
    for k,v in pairs(fields) do DB.setValue(n,k,type(v),v) end
    return n
end
function save(n)
    local x=ref(n)
    if not writable(x) or DB.getPath(n)~=x.owner..".pf1trdraft."..key(x)
        or DB.findNode(path(x)) then return nil,"Invalid or duplicate draft" end
    local p=providers[x.provider]
    if not p then return nil,"Provider unavailable" end
    local id=path(x)
    local ok,bound,why=pcall(p.bind,x,id)
    if not ok or bound~=true then return nil,why or "Cannot bind Action Link" end
    local row=DB.createChild(DB.createChild(DB.findNode(x.owner),"pf1tr"),key(x))
    DB.copyNode(n,row)
    DB.setValue(row,"ext_saved","number",1)
    return id
end
function create(x)
    local n,why=draft(x)
    if not n then return nil,why end
    local id,err=save(n)
    DB.deleteNode(n)
    return id,err
end
function open(x,new)
    if not writable(x) then return nil,"Ownership required" end
    local n,err
    if new then n,err=draft(x)
    else
        local r
        r,err=lookup(x)
        if r then n=DB.findNode(r.id) end
    end
    if not n then return nil,err end
    local ok,w=pcall(Interface.openWindow,"pf1tr_edit",n)
    if ok and w then return w end
    if new then DB.deleteNode(n) end
    return nil,"Editor unavailable"
end

-- Only this adapter can issue a batch. Native notifications with the same
-- event/phase cannot consume it or dispatch a second copy of a linked row.
local api,env
local batches,live,hits={},{},{}
function install(a,services)
    api,env=a,services
    batches,live,hits={},{},{}
    env.linkReady=function(r,ready)
        if r.external.stage~="hit" then return end
        local rows=hits[r.owner] or {}
        rows[r.id]=ready and r.external.provider or nil
        hits[r.owner]=next(rows) and rows or nil
    end
    a.subscribe("pf1tr.external",function(stage,e)
        local b=batches[e]
        if stage=="finished" and b then
            batches[e],live[b.receipt]=nil,nil
            env.releaseState(e.id)
        end
    end)
end
function eligible(r,e)
    if api.state.suppressed() then return false,"Restoring" end
    local b=batches[e]
    if not b or e.linkRows[r.id]~=r then return false,"Unbound action" end
    if TRRecords.ct(r.owner)~=e.source or not DB.findNode(e.target) then return false,"Actor unavailable" end
    local why=problem(r)
    if why then return false,why end
    return true
end
function execute(r,e,job,begin,done)
    local b=batches[e]
    if not b then return "Expired Action Link" end
    local p=providers[b.provider]
    local payload=env.copyAction(b,0)
    payload.receipt=nil
    payload.result=e.result
    payload.eventId=e.id
    payload.parent=e.parent
    payload.ancestors=env.copyAction(e.ancestors,0)
    payload.ancestors[r.id]=true
    return p.dispatch(r.external,payload,begin,done)
end
local function prepare(input)
    local b=env.copyAction(input,0)
    if type(b)~="table" or type(b.links)~="table" or not text(b.action)
        or (b.ancestors and type(b.ancestors)~="table") or (b.context and type(b.context)~="table")
        or (b.parent and not api.context(b.parent))
        or (b.before and type(b.before)~="table") or (b.after and type(b.after)~="table")
        or (b.actors and type(b.actors)~="table") or (b.targets and type(b.targets)~="table")
        or not text(b.source) or not text(b.target) or not text(b.origin)
        or not identifier(b.provider) or not providers[b.provider] or not stages[b.stage]
        or stages[b.stage][b.phase]~=true or not text(b.owner)
        or TRRecords.ct(b.owner)~=b.source or not DB.findNode(b.source) or not DB.findNode(b.target)
        or (b.stage=="hit" and b.result~="hit" and b.result~="miss") then
        return nil,"Invalid Action Link batch"
    end
    local targets=b.targets or {b.target}
    local found=false
    for _,id in TRSpace.ordered(targets) do
        if not text(id) then return nil,"Invalid target list" end
        if id==b.target then found=true end
    end
    if not found then return nil,"Recipient missing from target list" end
    b.targets=targets
    local candidates,owners={},{}
    for _,linkId in TRSpace.ordered(b.links) do
        local x={provider=b.provider,owner=b.owner,origin=b.origin,stage=b.stage,linkId=linkId}
        if not valid(x) then return nil,"Invalid Action Link identity" end
        local id=path(x)
        local r=api.saved[id]
        if r and r.ready and same(r.external,x) and compatible(r) and r.phase==b.phase then
            candidates[id],owners[id]=r,b.source
        end
    end
    -- The engine's bounded receipt ring covers duplicate delivery. Distinct
    -- attack swings and damage applications must have distinct action IDs.
    local parts={"external"}
    for _,v in TRSpace.ordered({b.provider,b.stage,b.source,b.origin,b.action,b.target}) do
        parts[#parts+1]=#v..":"..v
    end
    b.receipt=table.concat(parts,"/").."/"..b.phase
    if b.phase=="before" then b.total,b.dice,b.modifier=nil,nil,nil end
    local e={id=api.id(),linkRows=candidates,candidates=candidates,
        event=stages[b.stage].event,phase=b.phase,action=b.action,parent=b.parent or api.executing(),
        source=b.source,target=b.target,targets=targets,secret=b.secret~=false,ancestors=b.ancestors,
        result=b.result,attack=b.attack,critical=b.critical,types=b.types,level=b.level,
        total=b.total,modifier=b.modifier,dice=b.dice,defense=b.defense,map=b.map,location=b.location}
    local final=b.phase=="final"
    if not final then
        b.after,b.actors=nil,nil
        if b.context then b.context.DAMAGEAPPLIED,b.context.HPBEFORE,b.context.HPAFTER=nil,nil,nil end
    end
    local h={id=e.id,phase=final and "after" or "before",source=b.source,target=b.target,
        producer=b.provider,action=b.action,context=b.context,total=b.total,modifier=b.modifier,
        before=b.before,after=b.after,actors=b.actors}
    return e,b,h,owners
end
local function attach(e,b,h,owners)
    if live[b.receipt] or not env.claimLink(b.receipt) then return false end
    -- If an editor changes timing mid-application, don't offer the same
    -- link again at a later phase of that application.
    if b.stage=="damage" then
        local prefix=b.receipt:match("^(.*)/")
        for id in pairs(e.linkRows) do
            if not env.claimLink(prefix.."/row/"..id) then e.linkRows[id]=nil end
        end
    end
    live[b.receipt],batches[e]=true,b
    h.id=e.id
    env.attachAction(e.id,h,owners)
    return true
end

-- Optional native resolver. Only inspect actors with ready On Hit links.
-- Merge them into the same preliminary queue as defences and parries.
function matchAttack(s,t,roll)
    if not next(hits) or not s or not t then return end
    local ok,owner=pcall(TRRecords.owner,s)
    if not ok then return end
    local rows=hits[owner]
    if not rows then return end
    local checked,match={}
    for _,name in pairs(rows) do
        local p=providers[name]
        if not checked[name] and p and p.attack then
            checked[name]=true
            local ok,input=pcall(p.attack,s,t,roll)
            if not ok then env.error(tostring(input))
            elseif type(input)=="table" then
                if match then env.error("Ambiguous Action Link origin"); return end
                match={owner=owner,provider=name,stage="hit",phase="preliminary",
                    origin=input.origin,action=input.action,links=input.links,targets=input.targets,
                    context=input.context,before=input.before}
            end
        end
    end
    return match
end
function includeAttack(e,input)
    for _,k in TRSpace.ordered({"source","target","result","attack","critical","total","modifier","defense","secret"}) do
        input[k]=e[k]
    end
    input.targets=input.targets or e.targets
    local ok,prepared,b,h,owners=pcall(prepare,input)
    if not ok or not prepared then env.error(tostring(ok and b or prepared)); return end
    e.id=e.id or prepared.id
    if attach(e,b,h,owners) then e.linkRows=prepared.linkRows end
end

function publish(input,resume)
    if not Session.IsHost or not api or api~=PF1TR.api or type(resume)~="function" then
        return nil,"Host and continuation required"
    end
    local ok,e,b,h,owners=pcall(prepare,input)
    if not ok then return nil,tostring(e) end
    if not e then return nil,b end
    if not attach(e,b,h,owners) then return nil,"Duplicate event" end
    local id,err=api.publish(e,function() resume() end)
    if not id then
        batches[e],live[b.receipt]=nil,nil
        env.releaseState(e.id)
    end
    return id,err
end
