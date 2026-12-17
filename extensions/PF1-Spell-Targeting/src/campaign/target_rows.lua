local fields

local function update()
    local action = window.getDatabaseNode()
    local visible = PF1SpellTargeting.isConfigured(action)
    if not visible then PF1SpellTargeting.hideRange(self) end
    setVisible(visible)
end

function onInit()
    local action = window.getDatabaseNode()
    if action then
        fields = { DB.getPath(action, "type"), DB.getPath(action, "pf1at.shape"), DB.getPath(action, "pf1rw_cast") }
        for _, field in ipairs(fields) do
            DB.addHandler(field, "onAdd", update)
            DB.addHandler(field, "onUpdate", update)
        end
    end
    update()
end

function onClose()
    PF1SpellTargeting.hideRange(self)
    for _, field in ipairs(fields or {}) do
        DB.removeHandler(field, "onAdd", update)
        DB.removeHandler(field, "onUpdate", update)
    end
end

function onHover(inside)
    if not inside then
        PF1SpellTargeting.hideRange(self)
        return
    end
    if not PF1SpellTargeting.hasNativeCasting() then
        setTooltipText("Cast. Click to open Area Targets.")
        return
    end
    local range = PF1SpellTargeting.showRange(window.getDatabaseNode(), self)
    setTooltipText(range and string.format("Casting range %g ft. Click to place the spell.", range)
        or "Cast. Hover to preview range on the open map in Top Down view.")
end

function onClickDown(button)
    return button == 1
end

function onClickRelease(button)
    if button ~= 1 then return false end
    local action = window.getDatabaseNode()
    if PF1SpellTargeting.hasNativeCasting() then
        PF1SpellTargeting.open(action)
    else
        local native = window.castbutton and window.castbutton.onButtonPress
        if not PF1SpellTargeting.openCompatibleCast(action, native) then
            PF1SpellTargeting.castNative(DB.getPath(action), nil, nil, native)
        end
    end
    return true
end

function onDragStart(button, x, y, drag)
    if button ~= 1 then return false end
    PF1SpellTargeting.hideRange(self)
    if not PF1SpellTargeting.hasNativeCasting() and window.castbutton and window.castbutton.onDragStart then
        return window.castbutton.onDragStart(button, x, y, drag)
    end
    return PF1SpellTargeting.castNative(DB.getPath(window.getDatabaseNode()), drag)
end
