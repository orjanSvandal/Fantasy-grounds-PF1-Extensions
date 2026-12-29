-- The full row advances the header's vertical stack. Its two point anchors
-- advance inward independently, even when only one toggle is visible.
local wrapped
function reflow()
    local width = getSize()
    if width <= 0 or not window.pf1ad_settings then return end
    local left = 0
    if window.pf1ad_pa.isVisible() then left = window.pf1ad_pa.getSize() + 4 end
    if window.pf1ad_da.isVisible() then left = left + window.pf1ad_da.getSize() + 4 end
    local right = window.pf1ad_add.getSize()
    if window.pf1ad_settings.isVisible() then right = right + 4 + window.pf1ad_settings.getSize() end
    local narrow = left > 0 and width < left + right
    if wrapped == narrow then return end
    wrapped = narrow
    setAnchoredHeight(narrow and 44 or 20)
    window.pf1ad_right.setAnchor("top", "pf1ad_weapon_row", "top", "absolute", narrow and 24 or 0)
end

function onLayoutSizeChanged()
    reflow()
end
