-- The compact action window can preview range without replacing the native
-- button's tooltip, click, or drag handlers.
function onHover(inside)
    if super and super.onHover then super.onHover(inside) end
    if inside then
        local action = getDatabaseNode()
        if PF1SpellTargeting.isConfigured(action) then PF1SpellTargeting.showRange(action, self) end
    else
        PF1SpellTargeting.hideRange(self)
    end
end

function onClose()
    PF1SpellTargeting.hideRange(self)
    if super and super.onClose then super.onClose() end
end
