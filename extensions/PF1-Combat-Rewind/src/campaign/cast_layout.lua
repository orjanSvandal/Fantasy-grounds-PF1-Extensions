-- Measure the usable span separately from the zero-width column cursor.
local wrapped
function onLayoutSizeChanged()
    local width = getSize()
    local area = window.pf1at_target_setup
    local label = window.pf1rw_cast_label
    if not label or not window.pf1rw_setup or width <= 0 then return end
    local required = label.getSize() + 5 + window.pf1rw_cast.getSize() + 8 + window.pf1rw_setup.getSize()
    local narrow = area and area.isVisible() and width < area.getSize() + 10 + required or false
    if wrapped == narrow then return end
    wrapped = narrow
    -- A second line still consumes space in the native column above Attack.
    window.pf1_cast_tools.setAnchoredHeight(narrow and 50 or 23)
    label.setAnchor("left", "pf1_cast_tools", narrow and "left" or "right",
        narrow and "absolute" or "relative", 0)
    label.setAnchor("top", "pf1_cast_tools", "top", "absolute", narrow and 28 or 1)
end

function onInit()
    onLayoutSizeChanged()
end
