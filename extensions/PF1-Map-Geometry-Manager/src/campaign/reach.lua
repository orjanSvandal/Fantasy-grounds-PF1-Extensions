local watched = {}
function update()
    local node = getDatabaseNode()
    local ct = ActorManager.getCTNode(node)
    local _,base = ActorCommonManager.getSpaceReach(node)
    if ct then base = DB.getValue(ct,"reach",base) end
    base = base or GameSystem.getDistanceUnitsPerGrid()
    local config = MGNative.config(node)
    local values,unused,maxima={mg_value1,mg_value2},{unused1,unused2},{max1,max2}
    for i=1,2 do
        local p=config[i]
        local editable=p.mode=="add" or p.mode=="static"
        values[i].setVisible(editable)
        unused[i].setVisible(not editable)
        local limit=MGRegistry.profile(config,base,i)
        maxima[i].setValue(tostring(limit))
    end
    local high,low = MGRegistry.profile(config,base)
    summary.setValue("Profile "..config.active.."     Base "..base.."     Minimum "..low.."     Effective "..high)
    local message=""
    if not config.enabled then message="Reach is disabled for both profiles."
    elseif low>high then message="No reach. Lower Minimum or increase the maximum."
    elseif high==0 then message="No reach. The active maximum is zero."
    elseif config[config.active].mode=="" then message="Default uses base reach. Value is ignored." end
    warning.setValue(message)
end
function onInit()
    local node = getDatabaseNode()
    for _,field in ipairs(MGNative.fields) do watched[#watched+1]=DB.getPath(node,field) end
    watched[#watched+1]=DB.getPath(node,"size")
    local ct=ActorManager.getCTNode(node)
    if ct then watched[#watched+1]=DB.getPath(ct,"reach") end
    for _,path in ipairs(watched) do DB.addHandler(path,"onUpdate",update) end
    update()
end
function onClose()
    for _,path in ipairs(watched) do DB.removeHandler(path,"onUpdate",update) end
end
