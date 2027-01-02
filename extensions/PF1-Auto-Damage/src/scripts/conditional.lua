-- Auto Damage owns saved route identities. TRExternal owns the decisions.
local function each(list) return PF1AutoDamageRecords.ordered(list) end
local adapter,editor
local pending,occurrences,ancestry={},{},{}
local function current()
    if adapter and adapter==TRExternal and adapter.version==1 then return adapter end
end
local function latched(row) return row.conditional or row.triggerId end
local function valid(id)
    return type(id)=="string" and #id<=64 and id:match("^[%w%-]+$")
end
local function scope(node,stage)
    return DB.getPath(node)..":"..stage
end
local function allowed(n,owner)
    local actor=DB.findNode(owner)
    return n and actor and not DB.isReadOnly(n) and not DB.isReadOnly(actor)
        and (Session.IsHost or ActorManager.isOwner(actor))
end
-- NPC rows are actor-wide. Bind only a unique native component. Iteratives
-- and repeated attacks within that component intentionally share the binding.
local function componentMode(node,label)
    if not label or label=="" then return end
    local actor=ActorManager.resolveActor(node)
    if not actor then return end
    local mode
    for _,line in each(PF1AutoDamageRecords.attackLines(actor)) do
        for _,routine in each(PF1AutoDamageRecords.npcChoices(actor,line)) do
            local found
            for _,step in each(routine.steps) do
                local a=step.attack
                if a.label==label and a.order==1 then
                    if found or (mode and a.range~=mode) then return end
                    found,mode=true,a.range
                end
            end
        end
    end
    return mode
end
local function identity(node,stage,row)
    if not valid(row.linkId) or row.linkScope~=scope(node,stage) then return end
    local path=DB.getPath(node)
    local owner=path:match("^(charsheet%.[^.]+)") or path:match("^(combattracker%.list%.[^.]+)")
    local kind=PF1AutoDamageRecords.recordKind(node)
    if not owner or not kind or kind=="effect" then return end
    local origin=path:sub(#owner+2)
    if kind=="npc" then
        if not row.attack or row.attack=="" or not row.componentMode then return end
        origin="attack:"..row.componentMode..":"..row.attack
    end
    if (stage=="after" and kind=="cast") or (stage=="hit" and kind=="damage") then return end
    local mode=stage=="after" and "damage" or kind=="cast" and "cast" or "hit"
    return {owner=owner,origin=origin,stage=mode,provider="pf1ad",linkId=row.linkId}
end
-- Cache only actor-wide ID collisions. Never cache permission or trigger
-- readiness. The exact saved row is re-read on every check and dispatch.
local duplicates={}
local function dirty(node)
    local path=DB.getPath(node)
    local owner=path:match("^(charsheet%.[^.]+)") or path:match("^(combattracker%.list%.[^.]+)")
    if owner then duplicates[owner]=nil end
end
local function ambiguous(x)
    if not duplicates[x.owner] then
        local seen,bad={},{}
        local actor=DB.findNode(x.owner)
        if not actor then return true end
        PF1AutoDamageRecords.visitLinkSources(actor,function(node)
            for _,stage in each({"hit","after"}) do
                if DB.getValue(node,"pf1ad_links_"..stage,"")~="" then
                    for _,row in each(PF1AutoDamageLinks.get(node,stage)) do
                        if valid(row.linkId) and row.linkScope==scope(node,stage) then
                            if seen[row.linkId] then bad[row.linkId]=true end
                            seen[row.linkId]=true
                        end
                    end
                end
            end
        end)
        duplicates[x.owner]=bad
    end
    return duplicates[x.owner][x.linkId]
end
local function locate(x)
    if x.provider~="pf1ad" or not valid(x.linkId) then return end
    local path=x.origin:match("^attack:") and x.owner or x.owner.."."..x.origin
    local node=DB.findNode(path)
    if not node or DB.getPath(node)~=path then return end
    local stage=x.stage=="damage" and "after" or "hit"
    local rows=PF1AutoDamageLinks.get(node,stage)
    local match
    for _,row in each(rows) do
        if row.linkId==x.linkId then
            local ref=identity(node,stage,row)
            if match or not ref or ref.owner~=x.owner or ref.origin~=x.origin or ref.stage~=x.stage then return end
            match=row
        end
    end
    if match and not ambiguous(x) then
        for _,other in each(PF1AutoDamageLinks.get(node,stage=="after" and "hit" or "after")) do
            if other.linkId==x.linkId then return end
        end
        return match,node,rows,stage
    end
end
local function write(node,stage,rows)
    DB.setValue(node,"pf1ad_links_"..stage,"string",Utility.encodeJSON(rows))
end
local function notify(x)
    if editor then editor(x) end
end
function observe(fn) editor=fn end
local function bind(x,id)
    local row,n,rows,stage=locate(x)
    if not current() or not row or not allowed(n,x.owner) or row.disabled or row.value=="off"
        or (row.triggerId and row.triggerId~=id) or PF1AutoDamageLinks.restoring() then return false,"Save a valid enabled link first" end
    if x.origin:match("^attack:") and componentMode(n,row.attack)~=row.componentMode then
        return false,"Choose a unique live NPC attack first"
    end
    row.conditional,row.triggerId=true,id
    write(n,stage,rows)
    local saved=locate(x)
    notify(x)
    return saved and saved.conditional and saved.triggerId==id or false
end
local function check(x,id)
    local row,n,_,stage=locate(x)
    if not current() or not row or row.conditional~=true or not id or row.triggerId~=id or row.disabled or row.value=="off" then
        return false,"Link missing, disabled or no longer bound"
    end
    if row.componentMode and componentMode(n,row.attack)~=row.componentMode then return false,"Ambiguous NPC attack" end
    if row.value=="affliction" and not PF1AutoDamageLinks.manager() then return false,"Resource Manager unavailable" end
    if not (row.value=="" and x.origin:match("^attack:")) and
        not PF1AutoDamageLinks.resolveRow({origin=DB.getPath(n),stage=stage},row) then return false,"Destination missing" end
    return true
end
function describe(node,stage,row)
    if not latched(row) then return "Always" end
    local x=identity(node,stage,row)
    local info=x and current() and adapter.status(x)
    if not info or info.id~=row.triggerId or not info.active then return "Conditional",info and info.problem or "Conditional link blocked. Check Reactions or reopen to repair." end
    return "Conditional"
end
function configure(node,stage,row,title)
    if not current() then return nil,"Trigger & Reaction Manager 0.3.0 required. Conditional links stay blocked." end
    local x=identity(node,stage,row)
    if not x or not locate(x) then return nil,"Save first. NPCs require one specific attack on the tracker." end
    if row.disabled or row.value=="off" then return nil,"Enable and save an action first." end
    x.label=title
    return adapter.open(x,not latched(row) or not adapter.status(x))
end
function reset(node,stage,row)
    local x=identity(node,stage,row)
    local saved,n,rows,key
    if x then saved,n,rows,key=locate(x) end
    if not saved or not allowed(n,x.owner) or not latched(saved) or saved.triggerId~=row.triggerId then return nil,"Save or reload the link first" end
    if current() and adapter.status(x) and not adapter.delete(x) then return nil,"Cannot remove trigger" end
    saved.conditional,saved.triggerId=nil,nil
    -- Retire the ID even if TR is absent, so an orphan can never bind again.
    saved.linkId=nil
    return PF1AutoDamageLinks.save(n,{[key]=rows})
end
local function fresh(row,n,stage)
    row.linkId=string.format("l-%06x%06x%06x%06x",math.random(0,16777215),math.random(0,16777215),math.random(0,16777215),math.random(0,16777215))
    row.linkScope=scope(n,stage)
    if latched(row) then row.conditional,row.triggerId=true,nil end
end
function reconcile(n,stage,rows)
    dirty(n)
    local old,removed={},{}
    for _,row in each(PF1AutoDamageLinks.get(n,stage)) do
        if row.linkId then
            if old[row.linkId] then return nil,"Duplicate Action Link ID" end
            old[row.linkId]=row
        end
    end
    local seen={}
    for _,r in each(rows) do
        local prior=old[r.linkId]
        if PF1AutoDamageRecords.recordKind(n)=="npc" then r.componentMode=componentMode(n,r.attack) end
        if r.linkId and seen[r.linkId] and r.linkScope==scope(n,stage) then return nil,"Duplicate Action Link ID" end
        if not prior or r.linkScope~=scope(n,stage) or prior.linkScope~=r.linkScope or not valid(r.linkId) then
            fresh(r,n,stage)
        elseif prior.attack~=r.attack or prior.componentMode~=r.componentMode then
            if latched(prior) then r.conditional=true end
            fresh(r,n,stage)
        elseif prior.triggerId~=r.triggerId or prior.conditional~=r.conditional then
            return nil,"Action Link mode changed. Reopen before saving."
        end
        seen[r.linkId]=true
    end
    for id,r in pairs(old) do
        if not seen[id] and latched(r) then
            local x=identity(n,stage,r)
            if x then removed[#removed+1]=x end
        end
    end
    return removed
end
function remove(refs)
    if current() and not PF1AutoDamageLinks.restoring() then
        for _,x in each(refs) do adapter.delete(x) end
    end
end
function deleting(node,stage)
    if not current() or PF1AutoDamageLinks.restoring() then return end
    for _,r in each(PF1AutoDamageLinks.get(node,stage)) do
        local x=latched(r) and identity(node,stage,r)
        if x then adapter.delete(x) end
    end
end

-- Only host-launched native jobs can issue tickets. The public payload never
-- contains routes, mutable actor objects or a callable continuation.
local function live(o)
    return current() and occurrences[o.key]==o and PF1AutoDamageData.isActive(o.context)
        and not PF1AutoDamageLinks.restoring() and PF1AutoDamage.enabled()
end
local function recipients(group)
    local ids,actors,seen={},{},{}
    local function add(v)
        if not v then return end
        if v[1] then for _,t in each(v) do add(t) end
        else
            local id=PF1AutoDamageRecords.actorKey(v)
            if id~="" and not seen[id] then
                ids[#ids+1],actors[#actors+1],seen[id]=id,v,true
            end
        end
    end
    add(group)
    return ids,actors
end
local function health(actor,snapshot)
    local h=snapshot or PF1AutoDamageAfter.health(actor)
    if h then return {hp=h.max-h.wounds,max=h.max,temp=h.temp,wounds=h.wounds,nonlethal=h.nonlethal} end
end
local function recipient(o,target,phase)
    local id=PF1AutoDamageRecords.actorKey(target)
    return o.key.."|"..phase.."|"..id,id
end
local function prepare(o,t,phase,info)
    if not live(o) then return end
    local key,id=recipient(o,t.target,phase)
    if not DB.findNode(id) or not DB.findNode(o.sourceId) then return end
    if o.sent[key] or not o.targets[id] then return end
    o.sent[key]=true
    local ids,rows={},{}
    local origin,owner
    for _,row in each(o.route.links) do
        if (not row.componentMode or o.route.component and o.route.component.attack
            and o.route.component.attack.range==row.componentMode) and latched(row) and not (o.claimed[id] and o.claimed[id][row.linkId]) and not row.disabled and (not t.saved or row.onSaveSuccess)
            and (not row.attack or row.attack=="" or row.attack==o.route.attack) then
            local ref=identity(o.node,o.route.stage,row)
            if ref and ref.stage==o.stage and row.triggerId then
                owner,origin=ref.owner,ref.origin
                ids[#ids+1]=row.linkId
                rows[row.linkId]=row
            end
        end
    end
    if not origin then return end
    local b=info or {}
    b.provider,b.origin,b.owner,b.links="pf1ad",origin,owner,ids
    b.stage,b.phase,b.action=o.stage,phase,o.action
    b.source,b.target,b.targets=o.sourceId,id,o.ids
    b.secret=not not (t.secret or t.tower or o.secret or CombatManager.isCTHidden(DB.findNode(id))
        or CombatManager.isCTHidden(DB.findNode(o.sourceId)))
    if not (o.stage=="damage" and phase=="final") then b.before=b.before or health(t.target) end
    b.parent,b.ancestors=PF1AutoDamageData.reaction(o.context),ancestry[o.context]
    pending[key]={o=o,t=t,rows=rows,owner=owner,origin=origin,used={}}
    return b,key
end
local function publish(o,t,phase,info,resume)
    local prepared,b,key=pcall(prepare,o,t,phase,info)
    if not prepared then PF1AutoDamage.tell("Conditional link blocked: "..tostring(b)) end
    if not prepared or not b then return resume() end
    local lease=PF1AutoDamageData.retain(o.context)
    local called
    local function finish()
        if called then return end
        called=true
        pending[key]=nil
        PF1AutoDamageData.bindReaction(lease,nil)
        local ok,why=true
        if occurrences[o.key]==o and PF1AutoDamageData.isActive(o.context) and not PF1AutoDamageLinks.restoring() then
            ok,why=pcall(resume)
        end
        PF1AutoDamageData.release(lease)
        if not ok then PF1AutoDamage.tell(tostring(why)); PF1AutoDamageData.cancel(o.context) end
    end
    local ok,id,why=pcall(adapter.publish,b,finish)
    if not ok or not id then
        PF1AutoDamage.tell("Conditional link skipped: "..tostring(why or id))
        finish()
    elseif not called then PF1AutoDamageData.bindReaction(lease,id) end
end
local function dispatch(x,b,begin,done)
    if not Session.IsHost then return "Host only" end
    local p=pending[b.stage.."|"..b.action.."|"..b.phase.."|"..b.target]
    local o=p and p.o
    local row=p and p.rows[x.linkId]
    if not row or not live(o) or not b.eventId or not b.ancestors or p.used[x.linkId] or x.owner~=p.owner or x.origin~=p.origin
        or b.source~=o.sourceId or not DB.findNode(b.source) or not DB.findNode(b.target)
        or PF1AutoDamageRecords.actorKey(o.source)~=b.source or PF1AutoDamageRecords.actorKey(p.t.target)~=b.target
        or not b.ancestors[row.triggerId] then return "Expired or disabled Action Link" end
    local source=ActorManager.resolveActor(DB.findNode(b.source))
    local owner=source and (ActorManager.isPC(source) and ActorManager.getCreatureNodeName(source) or b.source)
    if owner~=x.owner then return "Source changed" end
    local saved=locate(x)
    if not saved then return "Action Link removed" end
    for k,v in pairs(row) do if saved[k]~=v then return "Action Link changed" end end
    for k,v in pairs(saved) do if row[k]~=v then return "Action Link changed" end end
    local state=current().status(x)
    if not state or not state.active or state.phase~=b.phase or state.id~=row.triggerId then return "Action Link changed" end
    local route=PF1AutoDamageLinks.resolveRow(o.route,row)
    if not route then return "Missing action" end
    if route.kind=="effect" and not (ActionEffect and ActionEffect.getRoll and SpellManager and SpellManager.getSpellAction)
        or route.kind=="cast" and not (SpellManager and SpellManager.onSpellAction) then return "Native action unavailable" end
    if route.path and not PF1AttackChecks and DB.getValue(DB.findNode(route.path),"pf1attackcheck.rollmode","standard")~="standard" then
        return "Skill Checks required"
    end
    if route.kind=="affliction" then route.once=o.key..":"..x.linkId end
    local ticket=p.t
    if not ticket.chain or not PF1AutoDamageRecords.addToChain(ticket.chain,PF1AutoDamageRecords.chainKind(route) or "damage",route.path)
        or PF1AutoDamageRecords.loopAction(route) or not PF1AutoDamageData.linkBudget(o.context) then return "Invalid or recursive Action Link" end
    p.used[x.linkId]=true
    o.claimed[b.target]=o.claimed[b.target] or {}
    o.claimed[b.target][x.linkId]=true
    return PF1AutoDamage.executeConditional(o.source,ticket,route,o.route,b,function(id)
        if not live(o) or not begin(id) then return false end
        ancestry[id]=b.ancestors
        local unsubscribe=PF1AutoDamageData.onContextClosed(o.context,function(_,problem)
            if problem then PF1AutoDamageData.cancel(id) end
        end)
        PF1AutoDamageData.onContextClosed(id,function()
            ancestry[id]=nil
            if unsubscribe then unsubscribe() end
        end)
        return true
    end,done)
end
local function attack(s,t,r)
    if not Session.IsHost or r.sType~="attack" then return end
    local o=occurrences["hit|"..(PF1AutoDamageData.rollKey(r) or "")]
    if not o or o.sourceId~=PF1AutoDamageRecords.actorKey(s) or PF1AutoDamage.skillCheckPath(r) then return end
    local chain=PF1AutoDamageRecords.addToChain(PF1AutoDamageAfter.chain(r.sDesc),"attack",o.path or o.route.origin,true)
    if not chain then return end
    local targetId=PF1AutoDamageRecords.actorKey(t)
    local ticket={target=t,chain=chain,opening=r,secret=r.bSecret,tower=r.bTower,
        step=o.step,receipt={hit=true},cause={action=o.action,attackRoll=o.action,weaponPath=o.path}}
    local batch=prepare(o,ticket,"preliminary")
    if batch then
        o.openings[targetId]=ticket
        return {action=batch.action,origin=batch.origin,links=batch.links,targets=batch.targets,before=batch.before}
    end
end

function launch(source,targets,roll,key,context,originalTargets)
    if not current() or not Session.IsHost or not PF1AutoDamage.enabled() or PF1AutoDamageLinks.restoring() then return end
    if roll.sType=="attack" and (roll.bSpell or PF1AutoDamage.skillCheckPath(roll)) then return end
    if not PF1AutoDamageData.isActive(context) or PF1AutoDamageData.contextOf(key)~=context then return end
    local stage,route,path,step,action
    if roll.sType=="attack" then
        stage="hit"
        route,path,step=PF1AutoDamage.conditionalRoute(source,roll)
    elseif roll.sType=="cast" then
        local gate=PF1AutoDamageCasts.read(roll.sDesc)
        if not gate then return end
        stage,path,action="cast",gate.path,gate.id
        route=PF1AutoDamageRecords.characterRoute(source,path)
    elseif roll.sType=="damage" or roll.sType=="spdamage" then
        stage="damage"
        path=PF1AutoDamageAfter.origin(roll)
        if path then route=PF1AutoDamageRecords.afterDamageRoute(source,path) end
        if not route and not ActorManager.isPC(source) then
            local _,comp=PF1AutoDamageData.damageOrigin(key,PF1AutoDamageData.actorId(source))
            comp=comp or PF1AutoDamage.conditionalComponent(source,roll)
            if comp then route=PF1AutoDamageLinks.npc(source,nil,comp,nil,"after") end
        end
    end
    if not route or not route.conditional or not route.origin then return end
    local node=DB.findNode((route.origin:gsub("%.external$","")))
    if not node then return end
    local owner=ActorManager.isPC(source) and ActorManager.getCreatureNodeName(source) or PF1AutoDamageRecords.actorKey(source)
    local sourcePath=DB.getPath(node)
    if not owner or owner=="" or (sourcePath~=owner and sourcePath:sub(1,#owner+1)~=owner..".") then return end
    local ids,actors=recipients(targets)
    if not ids[1] then return end
    action=action or key
    local k=stage.."|"..action
    local o=occurrences[k]
    if o and (o.context~=context or o.sourceId~=PF1AutoDamageRecords.actorKey(source) or o.path~=path) then return end
    if not o then
        local all=originalTargets and recipients(originalTargets) or ids
        o={key=k,node=node,path=path,source=source,sourceId=PF1AutoDamageRecords.actorKey(source),stage=stage,
            step=step,action=action,context=context,route=route,ids=all,targets={},sent={},claimed={},openings={},secret=roll.bSecret or roll.bTower,
            location=type(roll.location)=="table" and {x=tonumber(roll.location.x),y=tonumber(roll.location.y),z=tonumber(roll.location.z)} or nil,
            map=type(roll.map)=="string" and roll.map or nil}
        occurrences[k]=o
        PF1AutoDamageData.onContextClosed(context,function()
            if occurrences[k]==o then occurrences[k]=nil end
            for id in pairs(o.sent) do pending[id]=nil end
        end)
    end
    for _,id in each(ids) do
        o.targets[id]=true
    end
    if stage~="damage" then return end
    local chain=PF1AutoDamageRecords.addToChain(PF1AutoDamageAfter.chain(roll.sDesc),"damage",route.origin,true)
    if not chain then return end
    return function(resume)
        local i=0
        local function advance()
            i=i+1
            if not actors[i] then
                if not DB.findNode(o.sourceId) then return PF1AutoDamageData.cancel(context) end
                for _,targetId in each(ids) do
                    if not DB.findNode(targetId) then return PF1AutoDamageData.cancel(context) end
                end
                return resume()
            end
            publish(o,{target=actors[i],chain=chain},"before",{},advance)
        end
        advance()
    end
end
function snapshot(stage,action,target)
    local o=action and occurrences[stage.."|"..action]
    if o and live(o) and o.targets[PF1AutoDamageRecords.actorKey(target)] then return o end
end
function cast(o,gate,target,chain,resume)
    local t={target=target,chain=chain,secret=gate.hidden,tower=gate.tower,critical=gate.phases.a=="critical",
        saved=gate.phases.s=="save-success",receipt={hit=gate.phases.a~=nil},cause=gate.cause or {action=o.action,spellPath=o.path}}
    publish(o,t,"final",{critical=t.critical,level=tonumber(o.path:match("%.levels%.level(%d+)%.")),
        location=o.location,map=o.map,result=gate.phases.s or gate.phases.a or gate.phases.cast,
        context={attack=gate.phases.a,sr=gate.phases.r,save=gate.phases.s}},resume)
end
function damage(frame,phase,resume)
    local o=frame.external
    local roll=frame.roll
    local b={total=tonumber(roll.nTotal),modifier=tonumber(roll.nMod),dice=PF1AutoDamageData.diceResults(roll.aDice)}
    local receipt={hit=frame.receipt.hit}
    b.types={}
    for _,clause in each(roll.clauses or {}) do
        for name in (clause.dmgtype or ""):lower():gmatch("[^,%s]+") do b.types[name]=true end
    end
    b.attack=frame.ticket and frame.ticket.cause and frame.ticket.cause.attackType
    b.critical=roll.bCritical and "critical" or "normal"
    if phase=="final" then
        local before=frame.commit and frame.commit.before or frame.before
        b.before=before and health(frame.target,before)
        b.after=frame.settled and health(frame.target,frame.settled)
        b.context=PF1AutoDamageRecords.copy(frame.values)
        if not frame.settled then b.context.DAMAGEAPPLIED=nil end
        receipt.damage,receipt.injury=true,frame.evidence
    end
    publish(o,{target=frame.target,chain=frame.chain,secret=frame.secret,receipt=receipt,evidenceContext=frame.context},phase,b,resume)
end
function busy()
    for _ in pairs(occurrences) do return true end
    return false
end
function invalidate()
    local previous=occurrences
    pending,occurrences,ancestry,duplicates={},{},{},{}
    for _,o in pairs(previous) do
        if PF1AutoDamageData.isActive(o.context) then PF1AutoDamageData.cancel(o.context) end
    end
end
local function deleted(node)
    deleting(node,"hit")
    deleting(node,"after")
end
local watched={}
function onTabletopInit()
    if adapter or not TRExternal or TRExternal.version~=1 or not TRExternal.register then return end
    if not TRExternal.register("pf1ad",{bind=bind,check=check,attack=attack,dispatch=dispatch,
        changed=function(x,id)
            local row=locate(x)
            if row and row.triggerId==id then notify(x) end
        end}) then return end
    adapter=TRExternal
    local function watch(path,event,callback)
        DB.addHandler(path,event,callback)
        watched[#watched+1]={path,event,callback}
    end
    for _,owner in each({"charsheet.*","combattracker.list.*"}) do
        watch(owner,"onDelete",dirty)
        for _,suffix in each({"",".weaponlist.*",".*.*.levels.*.spells.*.actions.*"}) do
            local path=owner..suffix
            if Session.IsHost and suffix~="" then watch(path,"onDelete",deleted) end
            for _,stage in each({"hit","after"}) do
                for _,event in each({"onAdd","onUpdate","onDelete"}) do
                    watch(path..".pf1ad_links_"..stage,event,dirty)
                end
            end
        end
    end
end
function onClose()
    if adapter then adapter.unregister("pf1ad") end
    for _,w in each(watched) do DB.removeHandler(w[1],w[2],w[3]) end
    adapter,watched,editor=nil,{},nil
    invalidate()
end
