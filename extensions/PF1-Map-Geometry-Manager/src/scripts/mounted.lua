-- Host CT relationships and shared movement. Space is a native CT field.
local function node(id)
    if id and id~="" and DB and DB.findNode then return DB.findNode(id) end
end
local function value(id,key,default)
    local ct=node(id)
    if ct then return DB.getValue(ct,key,default) end
    return default
end
local function write(id,key,kind,v)
    local ct=node(id)
    if ct and DB.setValue and DB.getValue(ct,key,nil)~=v then DB.setValue(ct,key,kind,v) end
end
function partner(a) return a.mountID or a.riderID end
local function point(a) return MGGrid.point(a.x,a.y,a.size) end
function overlaps(a,b)
    return a.x<b.x+b.size and b.x<a.x+a.size and a.y<b.y+b.size and b.y<a.y+a.size
end
function group(a)
    if not partner(a) then return {a.id} end
    return {a.riderID or a.id,a.mountID or a.id}
end
local function redraw(m)
    if MGNative.ready then MGDebug.invalidate(m.id); MGOverlay.invalidate(m.id) end
end
-- Initiative Nanny 89148b5 reads source_name on an untargeted SHARETURN.
-- Its own skip and turn-end hooks dispatch both actors' callbacks.
local function nanny()
    return CombatManagerTF and CombatManagerTF.getEffect and CombatManagerTF.buildLinkedOverride
        and CombatManagerTF.isActorToSkipTurn and CombatManagerTF.onTurnEndEvent
end
local function ownedEffect(h,r)
    local ct=node(h)
    if not ct or not DB.getChildren then return end
    for _,e in pairs(DB.getChildren(ct,"effects") or {}) do
        if DB.getValue(e,"mg_share","")==r and DB.getValue(e,"label","")=="SHARETURN"
            and DB.getValue(e,"source_name","")==r then return e end
    end
end
local function removeEffect(h,r)
    local e=ownedEffect(h,r)
    if e then DB.deleteNode(e) end
end
local function share(r,h)
    local ct=node(h)
    if not ct or not nanny() then return false end
    local e=CombatManagerTF.getEffect(ct,{"SHARETURN","BEFORETURN","AFTERTURN","FIXINIT"})
    if e and e.sName=="SHARETURN" then
        local link=CombatManagerTF.buildLinkedOverride(e)
        return link and link.node and DB.getPath(link.node)==r or false
    end
    return false
end
local function syncInit(r,h)
    if node(r) and node(h) then write(h,"initresult","number",value(r,"initresult",0)) end
end
local function initiative(r,h)
    syncInit(r,h)
    if not nanny() then removeEffect(h,r); return end
    local ct=node(h)
    if not ct or not node(r) or ownedEffect(h,r) then return end
    local keys={"SHARETURN","AFTERTURN","BEFORETURN","FIXINIT"}
    if CombatManagerTF.getEffect(ct,keys) or CombatManagerTF.getEffect(node(r),keys) then return end
    if not EffectManager or not EffectManager.addEffectByTable or
        (EffectManager.isDelayedUpdate and EffectManager.isDelayedUpdate()) then return end
    local e=EffectManager.addEffectByTable(ct,{sName="SHARETURN",sSource=r,nDuration=0,bSkipAnnounce=true})
    if e then DB.setValue(e,"mg_share","string",r) end
end
function turn(a)
    local r,h=a.riderID or a.id,a.mountID or a.id
    local ok,shared=pcall(share,r,h)
    return {rider=r,mount=h,initiative=value(r,"initresult",0),linked=r~=h,
        sharedTurn=r~=h and ok and shared or false,active=value(r,"active",0)==1}
end
local function clear(r,h)
    local saved=value(r,"mg_saved_space",0)
    write(r,"mg_mounted","number",0)
    if value(h,"mg_rider","")==r then write(h,"mg_rider","string","") end
    if saved>0 then
        if value(r,"mg_recalculate",0)==1 and ActorCommonManager then
            -- A SIZE/SPACE effect may have produced exactly the mount's
            -- space. No CT field update fires in that case.
            ActorCommonManager.onSizeChanged(node(r))
            write(r,"mg_recalculate","number",0)
        else
            write(r,"space","number",saved)
        end
        write(r,"mg_saved_space","number",0)
    end
    removeEffect(h,r)
end
function detach(a,destination)
    local other=MGRegistry.actors[partner(a)]
    if not other then return end
    local r,h=a,other
    if a.riderID then r,h=other,a end
    r.mountID,h.riderID=nil,nil
    local ok=MGNative.align(r,h,function() clear(r.id,h.id) end,false,destination)
    redraw(MGRegistry.maps[r.map])
    return ok
end

-- Native SPACE uses the largest effect and adds ADDSPACE afterwards.
-- Override only the resulting CT field. Retain changes from native recalculation.
function spaceChanged(ct)
    local id=DB.getPath(ct)
    if MGNative.relocatingActor(id) then return true end
    local r=DB.getValue(ct,"mg_rider","")
    if r=="" then r=id end
    if value(r,"mg_mounted",0)~=1 then return false end
    local h=value(r,"mg_mount","")
    local size=value(h,"space",0)
    if size<=0 then return false end
    if id==r and value(r,"space",0)~=size then
        write(r,"mg_saved_space","number",value(r,"space",0))
        write(r,"mg_recalculate","number",0)
    end
    local rider,mount=MGRegistry.actors[r],MGRegistry.actors[h]
    if rider and rider.mountID==h and mount then
        if not MGNative.align(rider,mount,function() write(r,"space","number",size) end,true) then detach(rider) end
        redraw(MGRegistry.maps[mount.map])
        return true
    end
    write(r,"space","number",size)
    return false
end
function status(a)
    local selected=value(a.id,"mg_mount",a.selectedMount or "")
    return {id=a.id,mounted=a.mountID~=nil,mount=a.mountID,rider=a.riderID,
        selected=selected~="" and selected or nil,native=point(a),effective=MGGrid.point(a.x,a.y,a.size)}
end
local function applyChange(r,action,h,origin)
    if not Session.IsHost then return nil,"host only" end
    if not r or r.riderID then return nil,"Use the rider's sheet." end
    if (MGTravel.busy(r.id) and not ((action=="off" or action=="remove") and MGTravel.stateWaiting(r.id)))
        or MGNative.relocatingActor(r.id) then return nil,"movement in progress" end
    if action=="off" or action=="remove" then
        detach(r)
        if action=="remove" then
            r.selectedMount=nil
            write(r.id,"mg_mount","string","")
            write(r.id,"mg_mount_grant","string","")
        end
        return status(r)
    end
    if action~="select" and action~="on" then return nil,"invalid action" end
    h=h or MGRegistry.actors[status(r).selected]
    if not h or h==r or h.map~=r.map or h.mountID or (h.riderID and h.riderID~=r.id)
        or MGTravel.busy(h.id) or MGNative.relocatingActor(h.id) then return nil,"mount unavailable" end
    if action=="on" and not overlaps(r,h) then return nil,"Native footprints must overlap." end
    if r.mountID and r.mountID~=h.id then
        detach(r)
        if action=="on" and not overlaps(r,h) then return nil,"Dismounted rider must overlap the new mount." end
    end
    if origin~="restore" then
        write(r.id,"mg_mount_grant","string",origin=="owner" and "" or h.id)
    end
    r.selectedMount=h.id
    write(r.id,"mg_mount","string",h.id)
    if action=="on" and not r.mountID then
        if value(r.id,"mg_saved_space",0)<=0 then write(r.id,"mg_saved_space","number",r.space) end
        r.mountID,h.riderID=h.id,r.id
        if not MGNative.align(r,h,function() write(r.id,"space","number",h.space) end,true) then
            detach(r)
            return nil,"Unable to align tokens."
        end
        write(h.id,"mg_rider","string",r.id)
        write(r.id,"mg_mounted","number",1)
        local m=MGRegistry.maps[r.map]
        pcall(initiative,r.id,h.id)
        redraw(m)
    end
    return status(r)
end
function change(r,action,h,origin)
    if not MGState or not Session.IsHost or not r or origin=="restore" then return applyChange(r,action,h,origin) end
    local selected=h or MGRegistry.actors[value(r.id,"mg_mount","")]
    local b=MGState.capture(r,"mounted",nil,selected and selected.map==r.map and selected or nil)
    local result,why=applyChange(r,action,h,origin)
    if b then MGState.deliver(b) end
    return result,why
end
function restore(a)
    if partner(a) then return end
    local r=value(a.id,"mg_rider","")
    if r=="" then r=a.id end
    if value(r,"mg_mounted",0)~=1 then return end
    local h=value(r,"mg_mount","")
    local rider,mount=MGRegistry.actors[r],MGRegistry.actors[h]
    if h==r or not node(h) or not node(r) or value(h,"mg_rider","")~=r
        or value(r,"tokenrefnode","")~=value(h,"tokenrefnode","") then clear(r,h)
    elseif rider and mount and not change(rider,"on",mount,"restore") then clear(r,h) end
end
function checkMap(ct,id,map)
    local other=DB.getValue(ct,"mg_rider","")
    if other=="" and DB.getValue(ct,"mg_mounted",0)==1 then other=DB.getValue(ct,"mg_mount","") end
    if other~="" and (not map or value(other,"tokenrefnode","")~=map) then removed(id) end
end
function removed(id,deleted)
    local r=value(id,"mg_rider","")
    if r~="" then clear(r,id) end
    if value(id,"mg_mounted",0)==1 then clear(id,value(id,"mg_mount","")) end
    if deleted then
        for _,ct in pairs(CombatManager.getCombatantNodes()) do
            if DB.getValue(ct,"mg_mount","")==id then
                DB.setValue(ct,"mg_mount","string","")
                DB.setValue(ct,"mg_mount_grant","string","")
                local a=MGRegistry.actors[DB.getPath(ct)]
                if a then a.selectedMount=nil end
            end
        end
    end
end

-- Reconcile only committed teleports, after every write or rollback.
function reconcile(m,updates,teleport)
    local split={}
    if teleport then
        for id,p in pairs(updates) do
            local a=m.actors[id]
            local other=updates[partner(a)]
            if partner(a) and (not other or other.x~=p.x or other.y~=p.y)
                and (teleport~="partial" or p.x~=a.x or p.y~=a.y) then
                split[a.mountID or id]=true
            end
        end
    end
    MGRegistry.relocate(m,updates)
    local failed=false
    for id in pairs(split) do
        local h=m.actors[id]
        if not detach(h,updates[h.riderID]) then failed=true end
    end
    if failed then error("dismount placement failed") end
end

-- The mount owns one distance ledger. A mode changes the allowance,
-- never the amount already spent. Explicit allowances support double moves.
local function speeds(a)
    local modes={}
    if not a.record or not DB then return modes end
    local function read(k,d) return DB.getValue(a.record,k,d) end
    local text=tostring(read("speed.special",""))
    if a.pc then modes.land=tonumber(read("speed.final",read("speed.total",nil)))
    else text=tostring(read("speed","")).." "..text end
    modes.land=modes.land or tonumber(text:match("^%s*(%d+)"))
    for mode,n in text:lower():gmatch("(%a+)%s+(%d+)") do
        if mode=="fly" or mode=="swim" or mode=="climb" or mode=="burrow" or mode=="land" then modes[mode]=tonumber(n) end
    end
    return modes
end
function budget(a)
    local h=MGRegistry.actors[a.mountID or a.id]
    local modes=speeds(h)
    local mode=value(h.id,"mg_mode","land")
    if not modes[mode] then
        for _,name in ipairs({"land","fly","swim","climb","burrow"}) do
            if modes[name] then mode=name; break end
        end
    end
    local speed=modes[mode]
    local limit=value(h.id,"mg_allowance",-1)
    if limit<0 then limit=speed end
    local spent=value(h.id,"mg_spent",0)
    if not partner(a) then limit,spent=speed,0 end
    return {id=h.id,mode=mode,modes=modes,speed=speed,limit=limit,spent=spent,
        remaining=limit and math.max(0,limit-spent),actors=group(a)}
end
function reset(a,limit,mode)
    if not partner(a) or MGTravel.busy(a.id) then return nil,"no idle mounted group" end
    local id=a.mountID or a.id
    local b=budget(a)
    if mode and not b.modes[mode] then return nil,"unknown movement mode" end
    write(id,"mg_mode","string",mode or b.mode)
    write(id,"mg_allowance","number",limit or -1)
    write(id,"mg_spent","number",0)
    MGRegistry.touch(MGRegistry.maps[a.map])
    return budget(a)
end
function mode(a,name)
    local b=budget(a)
    if not partner(a) or MGTravel.busy(a.id) or not b.modes[name] then return nil,"mode unavailable" end
    write(b.id,"mg_mode","string",name)
    MGRegistry.touch(MGRegistry.maps[a.map])
    return budget(a)
end
function spend(a,cost)
    local id=a.mountID or a.id
    write(id,"mg_spent","number",value(id,"mg_spent",0)+cost)
end
function plans(a,opt)
    local b=budget(a)
    local out={}
    for k,v in pairs(opt) do out[k]=v end
    out.speed=b.remaining or b.speed or opt.speed
    if b.remaining then
        out.budget=math.min(opt.budget or b.remaining,b.remaining)
        out.maximum=math.min(opt.maximum or b.remaining,b.remaining)
    end
    return out
end
function overlapsFor(a)
    local out=MGGrid.occupants(MGRegistry.maps[a.map],a)
    out[a.id]=nil
    return out
end
function pairsOnMap(m,npcOnly)
    local out={}
    for id,a in pairs(m.actors) do
        if not npcOnly or not a.pc then
            for key,b in pairs(overlapsFor(a)) do
                if id<key and (not npcOnly or not b.pc) then
                    out[#out+1]={first=id,second=key,firstSize=a.size,secondSize=b.size}
                end
            end
        end
    end
    return out
end
function install()
    GameManager.addEventFunction("onActorSizeChanged",function(actor)
        local ct=ActorManager.getCTNode(actor)
        if ct and DB.getValue(ct,"mg_mounted",0)==1 then
            write(DB.getPath(ct),"mg_recalculate","number",1)
        end
    end)
    local function changed(field)
        local id=DB.getPath(DB.getParent(field))
        local r=value(id,"mg_rider","")
        if r=="" then r=id end
        if value(r,"mg_mounted",0)==1 then syncInit(r,value(r,"mg_mount","")) end
    end
    CombatManager.addAllCombatantFieldChangeHandler("initresult","onUpdate",changed)
    CombatManager.addAllCombatantFieldChangeHandler("active","onUpdate",function(field)
        local r=DB.getPath(DB.getParent(field))
        if value(r,"mg_mounted",0)==1 and value(r,"active",0)==1 then
            local h=value(r,"mg_mount","")
            write(h,"mg_spent","number",0)
            write(h,"mg_allowance","number",-1)
            if MGRegistry.actors[r] then MGRegistry.touch(MGRegistry.maps[MGRegistry.actors[r].map]) end
        end
    end)
    -- Reconcile persisted initiative links even before their image is opened.
    if CombatManager.getCombatantNodes then
        for _,ct in pairs(CombatManager.getCombatantNodes()) do
            if DB.getValue(ct,"mg_mounted",0)==1 then
                local r,h=DB.getPath(ct),DB.getValue(ct,"mg_mount","")
                if h==r or value(h,"mg_rider","")~=r or value(r,"tokenrefnode","")=="" or
                    value(r,"tokenrefnode","")~=value(h,"tokenrefnode","") then clear(r,h)
                else pcall(initiative,r,h) end
            end
        end
    end
    if DB.addHandler then DB.addHandler("charsheet.*.mg_mount_request","onUpdate",MGRide.request) end
end
