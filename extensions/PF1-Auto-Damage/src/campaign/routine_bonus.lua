-- A bonus is an unbound display. Resolve the saved component again on use.
local record,selection
function bind(node,key)
    record,selection=node,key
end
function onDoubleClick()
    if not selection then return false end
    PF1AutoDamageUI.run(record,nil,selection)
    return true
end
function onDragStart(button,x,y,draginfo)
    if not selection then return false end
    return PF1AutoDamage.dragRoutine(record,draginfo,selection)
end
