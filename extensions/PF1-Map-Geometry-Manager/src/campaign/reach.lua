local watched = {}
function update()
    local node = getDatabaseNode()
    local ct = ActorManager.getCTNode(node)
    local _,base = ActorCommonManager.getSpaceReach(node)
    if ct then base = DB.getValue(ct,"reach",base) end
    base = base or GameSystem.getDistanceUnitsPerGrid()
    local config = MGNative.config(node)
    local high,low = MGRegistry.profile(config,base)
    local label = config.enabled and ("Effective "..high.."   Minimum "..low) or "Disabled"
    summary.setValue("Default "..base.."     "..label)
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
