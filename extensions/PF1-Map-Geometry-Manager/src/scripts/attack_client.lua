-- CoreRPG modifies player rolls locally. Ask once for all target/roll
-- pairs before entering its synchronous modifier lock. Never hold the lock
-- over a network request. Resume through the original actionRoll exactly once.
local request,reply="pf1mg.attack.ask","pf1mg.attack.reply"
local pending,serial={},0
local original,wrapper
local resolving={}
local function tokenInfo(id,client)
    local ct=DB.findNode(id)
    local t=ct and CombatManager.getTokenFromCT(ct)
    if not t or not t.isVisible or not ActorManager.isVisible(id) then return end
    local rendered,setting=t.isVisible()
    if setting==false or (client and not rendered) then return end
    local x,y=t.getPosition()
    return {id=id,token=tostring(t.getId()),x=x,y=y,z=t.getHeight and t.getHeight() or 0}
end
local function matches(p,client)
    local v=tokenInfo(p.id,client)
    return v and v.x==p.x and v.y==p.y and v.z==p.z and v.token==p.token
end
local function decisions(q,sheet)
    if #q.attacks*#q.targets>512 then return end
    local a=MGRegistry.actors[q.source.id]
    if not a or DB.getPath(a.record)~=sheet or not matches(q.source,false) then return end
    local out={}
    for _,p in ipairs(q.targets) do
        if matches(p,false) then
            local rows={}
            out[p.id]=rows
            for i,opt in ipairs(q.attacks) do
                if opt.type=="melee" or opt.type=="ranged" then
                    -- No client-provided positions, partner lists or reach overrides.
                    rows[i]=MGAttack.decision(a.id,p.id,{type=opt.type,properties=opt.properties}) or {}
                else rows[i]={} end
            end
        end
    end
    return out
end
local function answer(q)
    if not Session.IsHost or type(q.sheet)~="string" or not q.sheet:match("^charsheet%.id%-%d+$") then return end
    local sheet=DB.findNode(q.sheet)
    local owner=sheet and DB.getOwner(sheet)
    if not owner or owner=="" then return end
    local ok,results=pcall(decisions,q,q.sheet)
    Comm.deliverOOBMessage({type=reply,data=Utility.encodeJSON({id=q.id,results=ok and results or nil})},owner)
end
local function finish(id,results)
    local job=pending[id]
    if not job then return end
    pending[id]=nil
    if job.stop then job.stop() end
    -- Only scalar correlation IDs cross CoreRPG's per-target deep copy.
    if type(results)=="table" then
        resolving[id]={query=job.q,results=results}
        for i,r in ipairs(job.rolls) do
            if job.q.attacks[i].type then
                r.nMGRequest,r.nMGIndex=id,i
            end
        end
    end
    local ok,value=pcall(original,job.source,job.groups,job.rolls)
    resolving[id]=nil
    if not ok then error(value) end
    return value
end
function take(source,target,r,kind)
    local advice,index=resolving[r.nMGRequest],r.nMGIndex
    r.nMGRequest,r.nMGIndex=nil,nil
    if not advice then return end
    local q=advice.query
    if q.source.id~=source or q.attacks[index].type~=kind or not matches(q.source,true) then return end
    local rows=advice.results[target]
    local d=rows and rows[index]
    if type(d)~="table" then return end
    for _,p in ipairs(q.targets) do
        if p.id==target and matches(p,true) then
            if Session.RulesetName=="5E" then
                return {key=(d.key=="DEF_COVER" or d.key=="DEF_SCOVER") and d.key or nil,
                    advantage=kind=="melee" and d.advantage==true}
            end
            return {key=(d.key=="DEF_COVER" or d.key=="DEF_PCOVER") and d.key or nil,
                pbs=kind=="ranged" and d.pbs==true,pbsDamage=kind=="ranged" and d.pbsDamage==true or nil,
                flank=kind=="melee" and d.flank==true,
                touch=kind=="ranged" and d.touch==true,
                outside=kind=="ranged" and d.outside==true,
                penalty=kind=="ranged" and type(d.penalty)=="number" and d.penalty<0
                    and d.penalty%1==0 and d.penalty or nil}
        end
    end
end
local function prepare(s,targets,rolls)
    if not s or not rolls or (rolls.sDragType~="attack" and rolls.sDragType~="damage") or not MGAttack.active() then return end
    local char=ActorManager.getCreatureNode(s)
    if not char or not DB.isOwner(char) then return end
    local sheet=DB.getPath(char)
    if not sheet:match("^charsheet%.id%-%d+$") then return end
    local source=tokenInfo(ActorManager.getCTNodeName(s),true)
    if not source then return end
    local groups=targets
    if not groups then
        if not ModifierStack.getTargeting() then return end
        groups=ActionsManager.getTargeting(s,nil,rolls.sDragType,rolls)
    elseif #groups==0 then groups={{targets}} end
    local q={source=source,sheet=sheet,targets={},attacks={}}
    local seen={}
    for _,group in ipairs(groups) do
        if #group==1 or rolls.sDragType=="damage" then
            for _,target in ipairs(group) do
                local id=ActorManager.getCTNodeName(target)
                local p=tokenInfo(id,true)
                if p and not seen[id] then q.targets[#q.targets+1]=p; seen[id]=true end
            end
        end
    end
    if #q.targets==0 then return end
    local any=false
    for i,r in ipairs(rolls) do
        q.attacks[i]=MGAttack.describe(r) or {}
        if q.attacks[i].type then any=true end
    end
    if not any or #q.attacks*#q.targets>512 then return end
    serial=serial+1
    q.id=serial
    local data=Utility.encodeJSON(q)
    if #data>65536 then return end
    return {source=s,groups=groups,rolls=UtilityManager.copyDeep(rolls),q=q,data=data}
end
local function dispatch(s,targets,rolls,...)
    local ok,job=pcall(prepare,s,targets,rolls)
    if not ok or not job then return original(s,targets,rolls,...) end
    local id=job.q.id
    pending[id]=job
    job.stop=MGMoveClock.after(3000,function() finish(id) end)
    local sent,value=pcall(Comm.deliverOOBMessage,{type=request,data=job.data},"")
    if not sent or value==false then return finish(id) end
end
function install()
    if not MGStartup.usesD20Bindings() and Session.RulesetName~="5E" then return end
    if not (OOBManager and OOBManager.registerOOBMsgHandler and Utility and Utility.encodeJSON and Utility.decodeJSON and Comm and Comm.deliverOOBMessage) then return end
    local host=Session.IsHost
    if not host and (wrapper or not ActionsManager or not ActionsManager.actionRoll) then return end
    OOBManager.registerOOBMsgHandler(host and request or reply,function(msg)
        if type(msg.data)~="string" or #msg.data>65536 then return end
        local ok,q=pcall(Utility.decodeJSON,msg.data)
        if ok and type(q)=="table" and type(q.id)=="number" then
            if host then answer(q) else finish(q.id,q.results) end
        end
    end)
    if host then return end
    original,wrapper=ActionsManager.actionRoll,dispatch
    ActionsManager.actionRoll=wrapper
    Comm.registerSlashHandler("mgattackresume",function()
        for id=1,serial do if pending[id] then return finish(id) end end
    end)
end
function onClose()
    pending,resolving={},{}
    if wrapper and ActionsManager.actionRoll==wrapper then ActionsManager.actionRoll=original end
end
