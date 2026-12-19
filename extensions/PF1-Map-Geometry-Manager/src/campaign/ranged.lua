-- A row-level hover also covers the individual iterative attack buttons.
function onHover(inside)
    if super and super.onHover then super.onHover(inside) end
    if inside then MGRanged.show(getDatabaseNode(),self)
    else MGRanged.hide(self) end
end
function onClose()
    MGRanged.hide(self)
    if super and super.onClose then super.onClose() end
end
