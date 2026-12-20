-- A row-level hover also covers the individual iterative attack buttons.
local function invalidate()
    MGRanged.hide(self)
end
local listening=false
local function listen(add)
    if listening==add then return end
    local node=getDatabaseNode()
    if not node or not DB.addHandler or not DB.removeHandler then return end
    listening=add
    local handler=add and DB.addHandler or DB.removeHandler
    handler(node,"onChildUpdate",invalidate)
    local char=DB.getChild(node,"...")
    if char then handler(DB.getPath(char,"speed"),"onChildUpdate",invalidate) end
end
function onHover(inside)
    listen(inside)
    if super and super.onHover then super.onHover(inside) end
    if inside then MGRanged.show(getDatabaseNode(),self)
    else MGRanged.hide(self) end
end
function onClose()
    listen(false)
    MGRanged.hide(self)
    if super and super.onClose then super.onClose() end
end
