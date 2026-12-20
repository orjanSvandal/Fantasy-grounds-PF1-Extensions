-- Host owns the decision, even when the operation originates on a client.
-- Only one unbound dialog can be open. A second conflict fails explicitly.
local serial,current,closing=0,nil,false
local function nextID()
    serial=serial+1
    return "teleport/"..serial
end
local function notify(fn,r)
    if fn and not pcall(fn,r) then MGGrid.count("listenerErrors") end
end
local function failure(why)
    return {type="teleport",status="failed",reason=why,tokens={},cost=0,override=false}
end
local function finish(job,r)
    if job.done then return end
    job.done=true
    if current==job then current=nil end
    if job.window then pcall(job.window.close); job.window=nil end
    r.operationID=job.id
    notify(job.callback,r)
end
local function stop(job,why,status)
    local r=job.review
    if r then
        local ok,value=pcall(MGTeleport.result,r,status or "failed",why)
        if ok then return finish(job,value) end
    end
    finish(job,failure(why))
end
local function same(p,q)
    if not p or not q then return p==q end
    return p.x==q.x and p.y==q.y and p.size==q.size
end
local function changed(old,new)
    if old.revision~=new.revision or old.epoch~=new.epoch or old.search~=new.search then return true end
    for i,t in ipairs(old.tokens) do
        local n=new.tokens[i]
        if not same(t.original,n.original) or not same(t.requested,n.requested) or not same(t.alternative,n.alternative)
            or t.name~=n.name or table.concat(t.conflicts,",")~=table.concat(n.conflicts,",") then return true end
    end
    return false
end
local function evaluate(job,choice)
    MGNative.pump()
    if job.done then return end
    local q=job.request
    if job.authorized and not job.authorized(q) then return stop(job,"ownership changed") end
    local r,err=MGTeleport.validate(q)
    if not r then return stop(job,err) end
    local m=MGRegistry.maps[r.map]
    if job.map and job.map~=m then return stop(job,"map changed") end
    job.map=m
    local function check(id)
        local a=m.actors[id]
        if not a or (job.keys[id] and job.keys[id]~=a.token) then return false end
        job.keys[id]=a.token
        return true
    end
    if not check(q.anchor) then return stop(job,"anchor changed") end
    for _,t in ipairs(r.tokens) do
        if not check(t.id) or MGTravel.busy(t.id) then return stop(job,"token changed or moving") end
    end
    local old=job.review
    job.review=r
    if old and changed(old,r) then
        job.window.present(r,true)
        return
    end
    if r.valid then choice="original" end
    if not choice then
        if current then return stop(job,"another teleport awaits confirmation") end
        current=job
        job.window=Interface.openWindow("pf1mg_teleport","")
        if not job.window then return stop(job,"GM window unavailable") end
        job.window.present(r,false)
        return
    end
    if (choice=="nearest" and not r.canPlace) or (choice=="force" and not r.canForce) then return end
    if current==job then current=nil end
    finish(job,MGTeleport.execute(r,choice))
end
local function run(job,choice)
    if job.done or job.running then return end
    job.running=true
    local ok,err=pcall(evaluate,job,choice)
    job.running=false
    if not ok then stop(job,tostring(err)) end
end
function decide(window,choice)
    local job=current
    if not Session.IsHost or not job or job.window~=window or job.running then return end
    if choice=="cancel" then return stop(job,"cancelled by GM","cancelled") end
    if choice=="force" or choice=="nearest" then run(job,choice) end
end
function closed(window)
    local job=current
    if job and job.window==window then
        job.window=nil
        stop(job,"window closed","cancelled")
    end
end
function removed(id,map)
    local job=current
    if job and ((id and job.keys[id]) or (map and job.map.id==map)) then stop(job,"token or map removed") end
end
local function start(q,callback,authorized,owner)
    local job={id=nextID(),request=q,callback=callback,keys={},authorized=authorized,owner=owner}
    run(job)
    return job.id
end

-- CoreRPG OOB handlers receive only a message table, not an authenticated
-- sender. Use native PC write ownership for the transient request inbox.
-- The private OOB reply is never an instruction to move a token.
local field,reply="pf1mg_teleport_request","pf1mg.teleport.result"
local installed,pending=false,{}
local function clientResult(id,r)
    local entry=pending[id]
    if not entry then return end
    pending[id]=nil
    r.operationID=id
    notify(entry.callback,r)
end
local function send(q,callback)
    if not installed then return nil,"client transport unavailable" end
    local ct=DB.findNode(q.anchor)
    local char=ct and ActorManager.getCreatureNode(ActorManager.resolveActor(ct))
    if not char or not DB.isOwner(char) or not DB.getPath(char):match("^charsheet%.") then
        return nil,"owned PC anchor required"
    end
    local preview,err=MGTeleport.calculate(q)
    if not preview then return nil,err end
    for _,entry in pairs(pending) do
        if entry.sheet==DB.getPath(char) then return nil,"request already pending" end
    end
    local id=nextID()
    local msg=Utility.encodeJSON({id=id,request=q,map=preview.map})
    if #msg>65536 then return nil,"request too large" end
    pending[id]={sheet=DB.getPath(char),callback=callback}
    local ok,value=pcall(DB.setValue,char,field,"string",msg)
    if not ok or value==false then clientResult(id,failure("could not send request")) end
    return id
end
local function sanitize(r)
    local out={type="teleport",status=r.status,cost=0,override=r.override,tokens={}}
    -- Never send conflict labels, occupants, proposed alternatives or maps.
    for i,t in ipairs(r.tokens) do
        out.tokens[i]={id=t.id,original=t.original,requested=t.requested,actual=t.actual,
            distance=t.distance,displacement=t.displacement,usedAlternative=t.usedAlternative}
    end
    return out
end
local function receive(node)
    local sheet=DB.getParent(node)
    local raw=DB.getValue(sheet,field,"")
    if type(raw)~="string" or raw=="" then return end
    DB.setValue(sheet,field,"string","")
    local owner=DB.getOwner(sheet)
    if not owner or owner=="" or #raw>65536 then return end
    local ok,msg=pcall(Utility.decodeJSON,raw)
    if not ok or type(msg)~="table" or type(msg.id)~="string" or not msg.id:match("^teleport/%d+$") then return end
    local function authorized(q)
        local a=MGRegistry.actors[q.anchor]
        if not a or a.map~=msg.map or DB.getPath(a.record)~=DB.getPath(sheet) or DB.getOwner(sheet)~=owner then return false end
        for _,id in ipairs(q.tokens) do
            local b=MGRegistry.actors[id]
            if not b or b.map~=a.map or not DB.getPath(b.record):match("^charsheet%.")
                or DB.getOwner(b.record)~=owner then return false end
        end
        return true
    end
    local q
    local function respond(r)
        local safe=failure("request failed")
        if q and authorized(q) then safe=sanitize(r) end
        Comm.deliverOOBMessage({type=reply,id=msg.id,data=Utility.encodeJSON(safe)},owner)
    end
    local parsed,value=pcall(MGTeleport.normalize,msg.request)
    if not parsed or not value then return respond(failure()) end
    q=value
    if not authorized(q) then return respond(failure()) end
    start(q,respond,authorized,owner)
end
function install()
    if installed or not (OOBManager and OOBManager.registerOOBMsgHandler and Utility and Utility.encodeJSON
        and Utility.decodeJSON and Comm and Comm.deliverOOBMessage) then return end
    installed=true
    if Session.IsHost then
        DB.addHandler("charsheet.*."..field,"onUpdate",receive)
        if User and User.addEventHandler then
            User.addEventHandler("onLogin",function(user,connected)
                if not connected and current and current.owner==user then stop(current,"owner disconnected") end
            end)
        end
    else
        OOBManager.registerOOBMsgHandler(reply,function(msg)
            if not pending[msg.id] or type(msg.data)~="string" then return end
            local ok,r=pcall(Utility.decodeJSON,msg.data)
            if not ok or type(r)~="table" or type(r.tokens)~="table" then r=failure("invalid response") end
            clientResult(msg.id,r)
        end)
    end
end
function request(input,callback)
    if closing then return nil,"session closing" end
    if callback~=nil and type(callback)~="function" then return nil,"invalid callback" end
    local q,why=MGTeleport.normalize(input)
    if not q then return nil,why end
    if Session.IsHost then return start(q,callback) end
    return send(q,callback)
end
function onClose()
    closing=true
    if current then stop(current,"session closing","cancelled") end
    for id in pairs(pending) do clientResult(id,failure("session closing")) end
end
