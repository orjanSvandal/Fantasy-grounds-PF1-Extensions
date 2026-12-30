-- Optional State Change v1 producer. Trigger Manager loads after Geometry.
-- Resolve the host API lazily, including in timerless sessions.
local serial=0
local function service()
    if MGStartup and MGStartup.portable() then return end
    local tr=Session.IsHost and PF1TR and PF1TR.version==1 and PF1TR.api
    local st=tr and tr.state
    if st and st.version==1 and st.interested and st.publish and st.suppressed
        and TRState and TRState.registerProperty then return st,tr end
end

function restore(fn)
    local st=service()
    if st and st.suppress then return st.suppress(fn) end
    return fn()
end

-- Cover only the synchronous engine write. Explicit publication happens
-- after the write and linked reconciliation, never inside this scope.
function writePosition(a,x,y)
    local st=service()
    if st and st.write and st.interested("position","after") then
        return st.write(a.id,"position",function() return a.instance.setPosition(x,y) end)
    end
    return a.instance.setPosition(x,y)
end

function parent(context)
    local st,tr=service()
    if not st then return end
    local p=type(context)=="table" and context.stateParent
    if type(p)=="string" and tr.context and tr.context(p) then return p end
    if tr.executing then return tr.executing() end
end

local function position(m,a)
    return {x=a.x,y=a.y,elevation=MGRegistry.elevation(m,a)}
end
local function roles(id)
    local r=PF1MapGeometry.mountedStatus(id)
    if r then return {mounted=r.mounted,hasRider=r.rider~=nil,mount=r.mount,rider=r.rider} end
end
local function member(b,a)
    if not a or b.old[a.id] then return end
    local row={token=a.token,partner=MGMounted.partner(a),size=a.size}
    b.old[a.id]=row
    b.ids[#b.ids+1]=a.id
    if b.position and not b.st.suppressed(a.id,"position") then row.position=position(b.map,a) end
    if b.mounted and not b.st.suppressed(a.id,"mounted") then row.roles=roles(a.id) end
end
local function include(b,a)
    if a then
        member(b,a)
        member(b,b.map.actors[MGMounted.partner(a)])
    end
end

-- Only actual mutation boundaries call this. No historical baseline is
-- retained between observations, including across rewinds and map hydration.
function capture(a,kind,event,extra,liveParent)
    local st=service()
    if not st or not a or st.suppressed() then return end
    local m=MGRegistry.maps[a.map]
    if not m then return end
    local proposal=kind=="proposal"
    local phase=proposal and "before" or "after"
    local pos=st.interested("position",phase)
    local mount=(kind=="mounted" or kind=="teleport" or kind=="resize") and st.interested("mounted","after")
    local reach=not proposal and st.interested("reach","after")
    if not proposal and (reach or m.stateReach) then MGRegistry.watchReach(m,reach) end
    if not pos and not mount and not reach then return end
    serial=serial+1
    local move=event and event.movementID
    local step=event and event.transitionID
    local op=move or "geo/"..serial
    local b={st=st,map=m,ids={},old={},phase=phase,kind=event and event.type or kind,
        position=pos,mounted=mount,action=op,move=move,step=step,index=event and event.index,
        key=op.."/"..(step or "commit"),parent=liveParent or parent(event and event.context)}
    local context=event and event.context
    if type(context)=="table" then
        local source=context.stateSource
        if type(source)=="string" and MGRegistry.actors[source] then b.source=source end
        if type(context.originEvent)=="string" then b.origin=context.originEvent end
        if type(context.parentAction)=="string" then b.parentAction=context.parentAction end
    end
    include(b,a)
    if kind=="teleport" and extra then
        for i=1,#extra do include(b,m.actors[extra[i].id]) end
    elseif extra then include(b,extra) end
    if reach then b.edges=MGRegistry.relations(m,b.ids) end
    table.sort(b.ids)
    return b
end

local function keys(exposure)
    if not exposure then return end
    local out={}
    for actor,regs in pairs(exposure) do
        local flags={}
        for key in pairs(regs) do flags[key]=true end
        out[actor]=flags
    end
    return out
end
local function envelope(b,a,category,old,new,event)
    local previous=b.old[a.id]
    local p=previous and previous.position
    local now=position(b.map,a)
    local size=a.size
    local footprint=MGGrid.point(now.x,now.y,size)
    local data={actor=a.id,token=a.token,map=a.map,movementID=b.move,transitionID=b.step,
        operation=b.action,index=b.index,type=b.kind,partner=MGMounted.partner(a),
        previousPartner=previous and previous.partner,elevation=now.elevation,
        native=footprint,effective=footprint,exact=b.kind~="manual"}
    if p then data.previous=MGGrid.point(p.x,p.y,previous.size) end
    if event then
        data.exact=event.exact~=false
        local info=event.members and event.members[a.id] or event
        data.exposure=keys(info.exposure)
        data.movementExposure=keys(info.movementExposure)
        data.conditionalExposure=keys(info.conditionalExposure)
    end
    local c={producer="pf1geo",category=category,phase=b.phase,target=a.id,
        key=b.key.."/"..a.id,action=b.action,map=a.map,location=footprint,
        mechanism=b.kind,context=data,before=old,source=b.source,
        originEvent=b.origin,parentAction=b.parentAction}
    if b.phase=="before" then
        c.proposed=new
        data.destination=MGGrid.point(new.x,new.y,size)
    else c.after=new end
    return c
end
local function collect(b,event)
    local out={}
    local function append(c)
        if b.st.suppressed(c.target,c.category) then return end
        for key,value in pairs(c.after or c.proposed) do
            if c.before[key]~=value and b.st.interested(c.category,c.phase,key) then
                out[#out+1]=c
                return
            end
        end
        for key in pairs(c.unknown or {}) do
            if b.st.interested(c.category,c.phase,key) then out[#out+1]=c; return end
        end
    end
    for i=1,#b.ids do
        local id=b.ids[i]
        local a,row=b.map.actors[id],b.old[id]
        if a and row.token==a.token then
            if row.position then
                local old,new=row.position,position(b.map,a)
                if b.phase=="before" then new.x,new.y=event.to.x,event.to.y end
                if old.x~=new.x or old.y~=new.y or old.elevation~=new.elevation then
                    append(envelope(b,a,"position",old,new,event))
                end
            end
            if row.roles then
                local old,new=row.roles,roles(id)
                if new and (old.mount~=new.mount or old.rider~=new.rider) then
                    local c=envelope(b,a,"mounted",old,new)
                    for _,field in pairs({"mount","rider"}) do
                        if old[field]~=new[field] and (not old[field] or not new[field]) then
                            c.unknown=c.unknown or {}
                            c.unknown[field]="no linked actor at one endpoint"
                        end
                    end
                    append(c)
                end
            end
        end
    end
    local current=b.edges and MGRegistry.relations(b.map,b.ids)
    if current then
        local function difference(left,right,inside)
            for key,pair in pairs(left) do
                local a=b.map.actors[pair.target]
                local owner=b.map.actors[pair.owner]
                if not right[key] and a and owner and owner.status~="unsupported" then
                    local c=envelope(b,a,"reach",{inside=not inside},{inside=inside})
                    if event then c.context.exact=event.exact~=false end
                    c.context.reachOwner=owner.id
                    c.context.reachTarget=a.id
                    c.key=c.key.."/"..owner.id
                    c.actors={[owner.id]={before={reachOwner=true},after={reachOwner=true}}}
                    append(c)
                end
            end
        end
        difference(b.edges,current,false)
        difference(current,b.edges,true)
    end
    return out
end

-- Freeze all members before publishing the first. The callback owns progress,
-- including when it fires inside publish. Iterate inline batches without recursion.
function freeze(b,event)
    if b then b.rows=collect(b,event) end
end
function deliver(b,event,done)
    if not b then return end
    local rows=b.rows or collect(b,event)
    if #rows==0 then return end
    local index=0
    local function advance()
        while index<#rows do
            index=index+1
            local c=rows[index]
            if b.phase=="before" then
                if not MGTravel.stateWaiting(c.target,b.move) then return done(false,"Movement ended") end
                local a=MGRegistry.actors[c.target]
                local old=b.old[c.target]
                if not a or a.map~=b.map.id or a.token~=old.token or a.size~=old.size
                    or a.x~=old.position.x or a.y~=old.position.y or MGMounted.partner(a)~=old.partner
                    or MGRegistry.elevation(b.map,a)~=old.position.elevation then
                    return done(false,"State proposal changed")
                end
            end
            local tr=PF1TR and PF1TR.api
            if b.parent and tr and tr.context and tr.context(b.parent) then c.parent=b.parent
            else c.originEvent=c.originEvent or b.parent end
            local inline,used,accepted=true,false,true
            local function complete(status)
                if used then return end
                used=true
                accepted=status=="continue" or b.phase=="after"
                if not inline then
                    if accepted then advance() else done(false,"State proposal cancelled") end
                end
            end
            local ok,id,why=pcall(b.st.publish,c,done and complete or nil)
            inline=false
            if not ok or not id then
                used=true
                if done then return done(false,tostring(why or id or "State publication rejected")) end
                MGGrid.count("listenerErrors")
            elseif done then
                if not used then return end
                if not accepted then return done(false,"State proposal cancelled") end
            end
        end
        if done then done(true) end
    end
    advance()
    return "suspend"
end

function wantsBefore()
    local st=service()
    return st and st.interested("position","before") and not st.suppressed()
end
local function before(event,resume)
    local a=MGRegistry.actors[event.id]
    local b=capture(a,"proposal",event,nil,MGTravel.stateParent(event.id))
    if not b then return end
    freeze(b,event)
    if #b.rows==0 then return end
    MGTravel.markState(event.id,event.movementID,true)
    local inline,reason=true,nil
    local decision=deliver(b,event,function(ok,why)
        MGTravel.markState(event.id,event.movementID,false)
        if inline and not ok then reason=why or "State proposal rejected"
        else resume(ok,why) end
    end)
    inline=false
    if reason then return false,reason end
    return decision
end
local hooked
function onTabletopInit()
    if not MGStartup.usesD20Bindings() then return end
    if not PF1TR or PF1TR.version~=1 or not TRState or type(TRState.registerProperty)~="function" then return end
    local add=TRState.registerProperty
    for _,phase in pairs({"before","after"}) do
        add("position",nil,"Any position",phase)
        add("position","x","Grid X",phase)
        add("position","y","Grid Y",phase)
    end
    add("position","elevation","Elevation","after")
    add("reach","inside","Inside reach","after")
    add("mounted",nil,"Any mounted relationship","after")
    for key,label in pairs({mounted="Mounted",hasRider="Has rider",mount="Mount identity",rider="Rider identity"}) do
        add("mounted",key,label,"after")
    end
    if Session.IsHost then
        PF1MapGeometry.beforeMovement("pf1geo.state",before)
        hooked=true
    end
end
function onClose()
    if hooked and PF1MapGeometry then PF1MapGeometry.beforeMovement("pf1geo.state",nil) end
    hooked=nil
end
