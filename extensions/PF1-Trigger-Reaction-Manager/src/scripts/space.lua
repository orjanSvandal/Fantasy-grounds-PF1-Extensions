-- Fantasy Grounds script environments may not expose Lua's global ipairs.
local function arrayNext(t, i)
    i = i + 1
    local value = t[i]
    if value ~= nil then return i, value end
end
function ordered(t)
    return arrayNext, t, 0
end

local registrations={}
local provider
function service()
    if PF1MapGeometry and PF1MapGeometry.version==1 then return PF1MapGeometry end
end
local function register(r,g)
    if not g then return end
    local actor=TRRecords.ct(r.owner)
    if not actor or actor=="" then return end
    local current=g.getActor(actor)
    local key="pf1tr."..r.id
    if current and (not current.registrations or not current.registrations[key]) then
        if g.registerReaction(actor,key,r.id,{index=true}) then r.registered=actor end
    end
end
-- Only active reach consumers need to reconcile off-map tokens and remaps.
local scheduled=false
local function schedule()
    if scheduled or not next(registrations) or not service() or not Timer or not Timer.start then return end
    scheduled=true
    Timer.start(3,function()
        scheduled=false
        if not PF1TR.api or not next(registrations) then return end
        local ok,why=pcall(sync)
        if not ok then TRManager.report(why); return end
        schedule()
    end)
end
function reach(r,ready)
    if not (r.event=="movement" and r.phase~="move" or r.range=="reach" or r.destination=="otherReach") then return end
    if ready then
        registrations[r.id]=r
        schedule()
        local ok,why=pcall(register,r,service())
        if not ok then TRManager.report(why) end
    else
        registrations[r.id]=nil
        if provider and r.registered then pcall(provider.unregisterReaction,r.registered,"pf1tr."..r.id) end
        r.registered=nil
    end
end
function abilityModifier(owner,key)
    if not key or not DataCommon.ability_ltos[key] then return end
    local actor=ActorManager.resolveActor(owner)
    local node=actor and ActorManager.getCreatureNode(actor)
    local field=node and (ActorManager.isPC(actor) and "abilities."..key..".score" or key)
    if not node or DB.getValue(node,field)==nil then return end
    return ActorManager35E.getAbilityBonus(actor,key)
end
function distance(r)
    local base=tonumber(r.base) or 0
    if r.range=="static" then return base end
    local node=DB.findNode(r.owner)
    local stat
    if r.range=="bab" then stat=DB.getValue(node,"attackbonus.base")
    elseif r.range=="level" then stat=DB.getValue(node,"level")
    elseif r.range=="ability" then stat=abilityModifier(r.owner,r.stat)
    elseif r.range=="ranks" then stat=TRRecords.ranks(r.owner,r.stat)
    elseif r.range=="caster" then
        -- Exact spell class row, e.g. spellset.id-00002.
        if (r.stat or ""):match("^%a+%.id%-%d+$") then stat=DB.getValue(node,r.stat..".cl") end
    end
    local rate=tonumber(r.rate)
    if not stat or not rate then return nil,"Missing statistic or multiplier" end
    return math.floor(base+stat*rate)
end
function required(r)
    return r.event=="movement" or r.sight or r.effect or (r.minimum or 0)>0 or r.range and r.range~="unlimited"
end
-- Step cells carry XY only. Keep Geo's actor dimensions and the height at
-- the relevant endpoint, even after the token has moved. Never edit Geo data.
local function stepThreats(g,map,mover,step,enter,cells,active,event)
    local body,err=g.squares(map,mover)
    if not body then return nil,err end
    local height=step[enter and "toHeight" or "fromHeight"]
    if step.members and event and event.id and event.id~=mover then height=nil end
    if body[1] and body[1].bodyHeight then
        local points={}
        for i,c in ordered(cells) do
            points[i]={x=c.x,y=c.y,elevation=height or body[1].elevation,bodyHeight=body[1].bodyHeight}
            -- On a committed inward step the mover now stands between the
            -- reactor and the departure cell. Exclude its own body from cover.
            if not enter then points[i].id=mover end
        end
        cells=points
    end
    -- Enter triggers retain their own faction filters.
    local opt={mover=mover,execution=step.execution or event and event.execution,index=step.index}
    if enter then opt.relevant=function() return true end end
    return g.threats(map,cells,active,opt)
end

function geometry(r,e,token)
    if not required(r) then return true end
    local g=service()
    if not g then return false,"Map & Geometry Manager v1 unavailable" end
    local owner=TRRecords.ct(r.owner)
    local a,why=g.getActor(owner)
    if not a then return false,why or "Owner not mapped" end
    if e.map and e.map~=a.map then return false,"Different maps" end
    local fresh,detail=g.freshness(a.map)
    if fresh~="valid" then return false,detail or fresh or "Map unavailable" end
    if e.event=="movement" and e.phase~="move" then
        if a.status~="valid" or not token and not a.registrations["pf1tr."..r.id] then return false,"Reach unavailable" end
    end
    if not r.sight and not r.effect and (r.minimum or 0)==0 and (not r.range or r.range=="unlimited") then return true end
    local endpoint=r.endpoint or "source"
    local dest,reason
    if endpoint=="location" then dest=e.location else dest,reason=resolveRole(endpoint,r,e) end
    if not dest and reason then return false,reason end
    -- A leave/through trigger refers to a departing footprint. The live
    -- mover can already be several squares beyond that step.
    if e.transition and endpoint=="source" and r.range=="reach" then dest=e.location end
    if not dest then return false,"Missing endpoint" end
    if type(dest)=="string" then dest=TRRecords.ct(dest)
    elseif not e.map then return false,"Location needs map" end
    -- Geo trace anchors can carry both internal pixels and public feet.
    if type(dest)=="table" and dest.elevation and dest.z then
        dest={x=dest.x,y=dest.y,size=dest.size,elevation=dest.elevation}
    end
    if r.range=="reach" then
        local hits,state
        if e.transition and (endpoint=="source" or endpoint=="location") then
            local enter=e.phase=="enter"
            local cells=e.transition[enter and "entered" or "departed"]
            if not cells then return false,"Missing movement footprint" end
            hits,state=stepThreats(g,a.map,e.source,e.transition,enter,cells,not token,e.metadata)
        else
            local cells,problem=g.squares(a.map,dest)
            if not cells then return false,problem end
            hits,state=g.threats(a.map,cells,not token)
        end
        if not hits or state~="valid" then return false,state or "Reach unavailable" end
        local match=hits[owner] and (token or hits[owner]["pf1tr."..r.id])
        if not match then return false,"Outside active reach or pending" end
    end
    if (r.minimum or 0)>0 or r.range and r.range~="unlimited" and r.range~="reach" then
        local d,err=g.measure(a.map,owner,dest,"distance")
        if not d then return false,err end
        if d<(r.minimum or 0) then return false,"Below minimum distance" end
        if r.range and r.range~="unlimited" and r.range~="reach" then
            local max,reason=distance(r)
            if not max or d>max then return false,reason or "Outside range" end
        end
    end
    for _,kind in ordered({"sight","effect"}) do
        if r[kind] then
            local pass,err=g.measure(a.map,owner,dest,kind)
            if not pass then return false,err or "Blocked "..kind end
        end
    end
    return true
end

-- Geometry 0.2 can hold an executor step before the token leaves its
-- footprint. Ordinary token drags only have a committed event.
local departures={}
-- Keep ordinary leave events separate from opportunity attacks. An empty
-- movementExposure is authoritative even when general exposure is populated.
local function visitMovement(hits,opportunity,visit)
    for actor,keys in pairs(hits or {}) do
        for key,id in pairs(keys) do
            local r=registrations[id]
            if r and key=="pf1tr."..id and r.event=="movement"
                and (opportunity==nil or opportunity==((r.costs.aoo or 0)>0)) then
                visit(actor,id,r)
            end
        end
    end
end
local function departuresFor(info,visit)
    visitMovement(info.exposure,false,visit)
    visitMovement(info.movementExposure,true,visit)
end
local function canMove(path)
    local mover=ActorManager.resolveActor(path)
    return mover and DB.findNode(path) and not (ActorHealthManager and ActorHealthManager.isDyingOrDead
        and ActorHealthManager.isDyingOrDead(mover))
end
-- Geometry emits a union for path safety and individual member records
-- for reactions. Process the latter serially under one movement lease.
local function movers(m)
    if not m.members then return {m.actor or m.id} end
    local ids={}
    for id in pairs(m.members) do ids[#ids+1]=id end
    table.sort(ids)
    return ids
end
local function beforeMovement(m,resume)
    local api=PF1TR.api
    if not api or not api.has("movement","leave") or m.freshness~="valid" or not m.transitionID then return end
    local batch={transition=m,handled={},queue={}}
    for _,id in ordered(movers(m)) do
        local member=m.members and m.members[id] or m
        local candidates={}
        departuresFor(member,function(actor,value,r)
            if r.phase=="leave" and actor~=id then candidates[value]=true end
        end)
        if next(candidates) then
            batch.handled[id]=candidates
            table.insert(batch.queue,{event="movement",phase="leave",source=id,map=m.map,location=m.from,
                candidates=candidates,metadata=m,transition=m})
        end
    end
    if #batch.queue==0 then return end
    departures[m.movementID]=batch
    local function advance()
        if departures[m.movementID]~=batch then return end
        if batch.current then
            local ok,alive=pcall(canMove,m.actor)
            if not ok or not alive then return resume(false,"Mover unavailable after reaction") end
        end
        batch.current=table.remove(batch.queue,1)
        if not batch.current then return resume(true) end
        api.publish(batch.current,advance)
    end
    advance()
    return "suspend"
end
local function movementStage(stage,id)
    if stage~="completed" and stage~="cancelled" and stage~="failed" and stage~="interrupted" then return end
    local batch=departures[id]
    local e=batch and batch.current
    departures[id]=nil
    if e and not e.finished and PF1TR.api then PF1TR.api.resume(e.id,"resume") end
end
local function committed(api,m,mover,prior)
    local function send(phase,candidates,location,transition)
        if api.has("movement",phase) and (not candidates or next(candidates)) then
            api.publish({event="movement",phase=phase,source=mover,map=m.map,location=location,
                candidates=candidates,metadata=m,transition=transition})
        end
    end
    send("move",nil,m.position)
    if not m.exact or m.freshness~="valid" then return end
    if not (api.has("movement","enter") or api.has("movement","leave") or api.has("movement","through")) then return end
    local seen={enter={},leave={},through={}}
    for _,step in ordered(m.transitions) do
        local member=step.members and step.members[mover]
        local sets={enter={},leave={},through={}}
        local g=service()
        if not g then return end
        for _,phase in ordered({"enter","leave"}) do
            if api.has("movement",phase) or api.has("movement","through") then
                local cells=phase=="enter" and step.entered or step.departed
                local function include(actor,id)
                    if actor==mover or step.members and step.members[actor] then return end
                    if phase=="leave" and seen.enter[id] and not seen.through[id] then
                        sets.through[id],seen.through[id]=true,true
                    end
                    if not seen[phase][id] then sets[phase][id],seen[phase][id]=true,true end
                end
                if phase=="leave" and (member or step.movementExposure) then
                    departuresFor(member or step,include)
                else
                    local hits,state=stepThreats(g,m.map,mover,step,phase=="enter",cells,true,m)
                    if not hits or state~="valid" then return end
                    if phase=="enter" then visitMovement(hits,nil,include)
                    else
                        -- Legacy events lack per-step exposure. Restrict the
                        -- event-wide permission to this qualified footprint.
                        visitMovement(hits,false,include)
                        visitMovement(hits,true,function(actor,id)
                            local allowed=m.movementExposure and m.movementExposure[actor]
                            if allowed and allowed["pf1tr."..id] then include(actor,id) end
                        end)
                    end
                end
            end
        end
        for id in pairs(prior or {}) do sets.leave[id]=nil end
        send("leave",sets.leave,step.from,step)
        send("enter",sets.enter,step.to,step)
        send("through",sets.through,step.from,step)
    end
end

function movement(m)
    local api=PF1TR.api
    local prior=departures[m.movementID]
    if prior and prior.transition.transitionID==m.transitionID then departures[m.movementID]=nil
    else prior=nil end
    if not api or not api.available.movement then return end
    if not m.members then return committed(api,m,m.id,prior and prior.handled[m.id]) end
    for _,id in ordered(movers(m)) do
        committed(api,m,id,prior and prior.handled[id])
    end
end

function disconnect()
    if not provider then return end
    pcall(provider.subscribe,"pf1tr.move",nil)
    if provider.beforeMovement then pcall(provider.beforeMovement,"pf1tr.leave",nil) end
    if provider.subscribeMovement then pcall(provider.subscribeMovement,"pf1tr.end",nil) end
    for id in pairs(departures) do
        if provider.cancelMovement then pcall(provider.cancelMovement,id,"Reaction manager closing") end
        movementStage("cancelled",id)
    end
    for _,r in pairs(registrations) do
        if r.registered then pcall(provider.unregisterReaction,r.registered,"pf1tr."..r.id) end
        r.registered=nil
    end
    provider=nil
end
function sync()
    local g=service()
    if provider~=g then
        disconnect()
        provider=g
        if g then
            g.subscribe("pf1tr.move",movement)
            if g.beforeMovement and g.subscribeMovement and g.cancelMovement then
                g.subscribeMovement("pf1tr.end",movementStage)
                g.beforeMovement("pf1tr.leave",beforeMovement)
            end
        end
    end
    if g then for _,r in pairs(registrations) do register(r,g) end end
    schedule()
end

-- Each lookup is a fresh host snapshot. Never use the retained selection.
function mountedAvailable()
    local g=service()
    return g~=nil and type(g.mountedStatus)=="function"
end
local bases={"owner","source","target"}
local labels={owner="Owner",source="Source",target="Target"}
local roles={}
for _,base in ordered(bases) do
    for _,kind in ordered({"mount","rider"}) do
        roles[base.."_"..kind]={base=base,kind=kind}
    end
end
local function basePath(base,r,e)
    if base=="owner" then return r.owner end
    if base=="source" or base=="target" then return e[base] end
end
local function status(base,r,e)
    if not Session.IsHost or not mountedAvailable() then return nil,"Needs Geometry mountedStatus on host" end
    local id=TRRecords.ct(basePath(base,r,e))
    if not id or not DB.findNode(id) then return nil,"Missing "..base end
    local ok,s=pcall(service().mountedStatus,id)
    if not ok or type(s)~="table" or s.id~=id then return nil,"No Geometry status for "..base end
    return s
end
function resolveRole(key,r,e)
    local role=roles[key]
    if not role then return basePath(key,r,e) end
    local s,why=status(role.base,r,e)
    if not s then return nil,why end
    local path=s[role.kind]
    if not path then return nil,"No active "..key,true end
    if not DB.findNode(path) then return nil,"Removed "..key end
    return path
end
function roleBase(key)
    return roles[key] and roles[key].base
end
function matchRole(filter,path,r,e)
    local positive=filter:gsub("^not_","")
    if not roles[positive] then return nil end
    local id=TRRecords.ct(path)
    if not id or not DB.findNode(id) then return false,"Missing filtered actor" end
    local related,why,absent=resolveRole(positive,r,e)
    if not related and not absent then return false,why end
    return (id==related)==(positive==filter),why
end
function addRoles(actors,r,e)
    if not mountedAvailable() then return end
    for _,base in ordered(bases) do
        local s=status(base,r,e)
        if s then
            for _,kind in ordered({"mount","rider"}) do
                local id=s[kind]
                if id and DB.findNode(id) then
                    actors[(base.."_"..kind):upper()]=ActorManager.resolveActor(id)
                end
            end
        end
    end
end

-- Retain the current saved value even when its provider is disabled.
function rolePicker(control,node,key,default,names,values,filter)
    if not control then return end
    local saved=DB.getValue(node,key,"")
    local available=mountedAvailable()
    local function append(value,label)
        if available or saved==value then
            names=names.."|"..(available and label or "Needs Geo")
            values=values.."|"..value
        end
    end
    for _,base in ordered(bases) do
        if base~=filter then
            for _,kind in ordered({"mount","rider"}) do
                local value=base.."_"..kind
                local label=labels[base].." "..kind
                append(value,label)
                if filter then append("not_"..value,"Not "..(base=="owner" and "my" or base=="source" and "src" or "tgt").." "..kind) end
            end
        end
    end
    control.initialize(names,values,default)
    control.refreshSourceData()
    control.refreshDisplay()
end

function canSelectOther()
    local g=service()
    return g and g.getActor and g.reach and g.nearby and g.getMap and g.attackEligibility
end

function visibleTarget(id)
    local node=DB.findNode(id)
    if not node or not ActorManager.isVisible(id) then return false end
    if CombatManager and CombatManager.getTokenFromCT then
        local token=CombatManager.getTokenFromCT(node)
        if not token or not token.isVisible then return false end
        local rendered,setting=token.isVisible()
        if not rendered or setting==false then return false end
    end
    return true
end

-- Covered enemies may be attackable even when they do not provoke.
local function attackable(g,owner,actor,reach,id)
    local q,err=g.attackEligibility(owner,id,
        {type="melee",min=reach.minimum,max=reach.effective,properties={range="M"}})
    if not q or not q.effective or not q.effective.cover then return false,err or "Melee eligibility unavailable" end
    if not q.geometry or q.geometry.inReach==nil then return false,"Requires Geometry 0.11.0 melee reach" end
    if not q.geometry.inReach then return false,"Outside melee reach" end
    if q.effective.cover=="total" then return false,"Total cover" end
    if g.measure and not g.measure(actor.map,owner,id,"effect") then return false,"Line of effect blocked" end
    return true
end

function otherTargets(r,e,origin)
    local ids={}
    if not Session.IsHost or not canSelectOther() then return ids,"Geometry reach unavailable" end
    local owner,original=TRRecords.ct(r.owner),TRRecords.ct(e.target)
    if not owner or not original then return ids,"Missing owner or affected CT actor" end
    if origin and not (origin.MELEE==true or origin.attackType=="melee") then return ids,"Source weapon is not melee" end
    local g=service()
    local actor,why=g.getActor(owner)
    if not actor then return ids,why or "Owner not on host map" end
    local reach,err=g.reach(owner,"raw")
    if not reach or reach.status~="valid" and reach.status~="pending" then
        return ids,"Owner reach: "..(err or reach and reach.status or "unavailable")
    end
    -- Even an unrelated moving creature can temporarily prevent the
    -- map-wide melee eligibility query. Never replace it with raw reach.
    if reach.status=="pending" or g.freshness and g.freshness(actor.map)=="pending" then
        e.reachPending=true
        return ids,"Geometry recalculating reach"
    end
    local selected=e.selectedTargets and e.selectedTargets[r.id]
    -- Include the inner ring and stacked actors. Leave one grid unit of
    -- latitude for Geo's second-diagonal exception in planar nearby().
    local map=g.getMap(actor.map)
    if not map or not map.units or not reach.effective then return ids,"Missing reach scale" end
    local nearby,problem=g.nearby(actor.map,owner,reach.effective+map.units)
    if not nearby then return ids,problem or "Nearby actors unavailable" end
    for id in pairs(nearby) do
        if id~=owner and id~=original and (not selected or selected==id) then
            if TRRecords.relation(owner,id)~="enemy" then why=why or "No hostile occupant"
            elseif not visibleTarget(id) then why=why or "Alternative not visible"
            elseif ActorHealthManager and ActorHealthManager.isDyingOrDead and ActorHealthManager.isDyingOrDead(id) then
                why=why or "Alternative dying or dead"
            else
                local pass,reason=attackable(g,owner,actor,reach,id)
                if pass then ids[#ids+1]=id else why=reason end
            end
        end
    end
    table.sort(ids)
    return ids,why
end

-- Only resolve an explicit CT request on the host. Map targeting writes
-- the same native target list. Never modify it or trust a client actor ID.
function selectedOther(r,e,ids)
    local owner=ActorManager.resolveActor(TRRecords.ct(r.owner))
    local selected
    if not owner then return end
    for _,actor in ordered(TargetingManager.getFullTargets(owner) or {}) do
        local id=ActorManager.getCTNodeName(actor)
        if id~=TRRecords.ct(e.target) then
            if not id or selected then return end
            selected=id
        end
    end
    for _,id in ordered(ids) do if id==selected then return id end end
end

-- The engine refreshes candidates immediately before reservation. Reserving
-- the last use can itself remove an NPC's indexed reach registration.
function otherTarget(r,e,actor)
    local id=e.selectedTargets and e.selectedTargets[r.id]
    if not id or ActorManager.getCTNodeName(actor)~=TRRecords.ct(r.owner) then return nil,"Missing reaction target" end
    for _,candidate in ordered(e.alternates[r.id] or {}) do
        if candidate==id and visibleTarget(id) then return ActorManager.resolveActor(id) end
    end
    return nil,"Reaction target no longer eligible"
end
