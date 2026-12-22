local ct,watched,otherPath
local function watchOther(path)
    if path==otherPath then return end
    if otherPath then DB.removeHandler(otherPath,"onChildUpdate",update) end
    otherPath=path
    if path then DB.addHandler(path,"onChildUpdate",update) end
end
function update()
    local rider=DB.getValue(ct,"mg_rider","")
    local id=rider~="" and rider or DB.getValue(ct,"mg_mount","")
    local other=id~="" and DB.findNode(id)
    watchOther(other and id or nil)
    local on=DB.getValue(ct,"mg_mounted",0)==1
    title.setValue((rider~="" and "Mount   " or "Rider   ")..ActorManager.getDisplayName(ct))
    local role=rider~="" and "Carrying   " or (on and "Mounted on   " or "Selected mount   ")
    summary.setValue(role..(other and ActorManager.getDisplayName(other) or "None"))
    toggle.setValue(on and 1 or 0)
    pick.setVisible(rider=="")
    toggle.setVisible(rider=="")
    reset.setVisible(Session.IsHost and on)
    cycle.setVisible(Session.IsHost and on)
    hint.setValue(rider~="" and "Open the rider's sheet to dismount." or "Select one map token, then click Select Mount.")
    if Session.IsHost and on then
        local b=PF1MapGeometry.mountedMovement(ct)
        if b then hint.setValue("Shared move   "..b.spent.." used   "..(b.remaining or "?").." left   "..b.mode) end
    end
    notice.setValue("")
end
local function nextMode()
    local b,why=PF1MapGeometry.mountedMovement(ct)
    if not b then return nil,why end
    local names={}
    for name in pairs(b.modes) do names[#names+1]=name end
    table.sort(names)
    for i,name in ipairs(names) do
        if b.mode==name then return PF1MapGeometry.setMountedMode(ct,names[i%#names+1]) end
    end
    return nil,"No recognized movement speed."
end
function applyMount(action)
    local target
    if action=="toggle" then action=DB.getValue(ct,"mg_mounted",0)==1 and "off" or "on" end
    update()
    if action=="select" then
        target=MGRide.selected()
        if not target then notice.setValue("Select one Combat Tracker token on the map."); return end
    end
    if Session.IsHost then
        local result,why
        if action=="reset" then result,why=PF1MapGeometry.resetMountedMovement(ct)
        elseif action=="mode" then result,why=nextMode()
        else result,why=PF1MapGeometry.setMount(ct,action,target) end
        update()
        if not result then notice.setValue(why) end
    else
        local sheet=ActorManager.getCreatureNode(ActorManager.resolveActor(ct))
        if sheet and DB.isOwner(sheet) and DB.getPath(sheet):match("^charsheet%.") then
            DB.setValue(sheet,"mg_mount_request","string",DB.getPath(ct).."|"..action.."|"..(target or ""))
        end
    end
end
function onInit()
    ct=getDatabaseNode()
    watched=DB.getPath(ct)
    DB.addHandler(watched,"onChildUpdate",update)
    update()
end
function onClose()
    watchOther(nil)
    DB.removeHandler(watched,"onChildUpdate",update)
end
