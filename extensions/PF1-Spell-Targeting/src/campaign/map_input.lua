-- A normal window control receives local pointer coordinates. The image
-- control itself can consume clicks before its script sees them.
local placedOnPress

function onClose()
    PF1SpellTargeting.stop(self, true)
end

function onHoverUpdate(x, y)
    PF1SpellTargeting.motion(self, x, y)
end

function onWheel(notches)
    if Input.isControlPressed and Input.isControlPressed() then return false end
    return PF1SpellTargeting.scrollHeight(self, notches)
end

function onClickDown(button, x, y)
    if button ~= 1 or not PF1SpellTargeting.active(self) then return false end
    window.pf1at_map_keys.setFocus()
    -- A small mouse movement can turn a press into a drag without delivering
    -- onClickRelease. Lock caster corners and token-based line endpoints on press.
    placedOnPress = PF1SpellTargeting.pressPlacement(self, x, y, Input.isShiftPressed())
    return true
end

function onClickRelease(button, x, y)
    if button ~= 1 then return false end
    if placedOnPress then placedOnPress = nil; return true end
    return PF1SpellTargeting.click(self, x, y, Input.isShiftPressed())
end

function onDragStart(button, x, y, drag)
    if button == 1 then return PF1SpellTargeting.dragStart(self, x, y, drag) end
    return false
end

function onDrag(button, x, y, drag)
    if button == 1 and drag.getType() == "pf1at_placement" then
        PF1SpellTargeting.motion(self, x, y)
        return true
    end
    return false
end

function onDrop(x, y, drag)
    return PF1SpellTargeting.drop(self, x, y, drag)
end

function onDragEnd()
    PF1SpellTargeting.dragEnd(self)
end
