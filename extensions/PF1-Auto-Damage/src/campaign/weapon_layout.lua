-- Both providers share the bottom-right cursor. Reserve a second line only
-- when the visible left and right stacks would meet.
local previous
function reflow()
    local width=getSize()
    if width<=0 or not window.pf1ad_settings then return end
    local function span(c)
        return c and c.isVisible() and c.getSize()+6 or 0
    end
    local toggles=span(window.pf1ad_pa)+span(window.pf1ad_da)
    local sneak=span(window.pf1ad_sneak)
    local resources=span(window.pf1rm_open)
    local commands=span(window.pf1ad_add)+span(window.pf1ad_settings)
    local splitLeft=toggles+sneak>width+6
    local splitRight=resources+commands>width+6
    local lines=1
    if toggles+sneak>0 and toggles+sneak+commands+resources>width+6 then lines=2 end
    if splitLeft then lines=lines+1 end
    if splitRight then lines=lines+1 end
    local key=lines*4+(splitLeft and 2 or 0)+(splitRight and 1 or 0)
    if previous==key then return end
    previous=key
    window.pf1ad_weapon_row.setAnchoredHeight(20+26*(lines-1))
    local sa=window.pf1ad_sneak
    sa.setAnchor("left","pf1ad_left",splitLeft and "left" or "right",splitLeft and "absolute" or "relative",0)
    sa.setAnchor("top","pf1ad_left","top","absolute",splitLeft and 26 or 0)
    local add=window.pf1ad_add
    add.setAnchor("right","pf1ad_right",splitRight and "right" or "left",splitRight and "absolute" or "relative",0)
    add.setAnchor("top","pf1ad_right","top","absolute",splitRight and -26 or 0)
end
function onInit() reflow() end
function onLayoutSizeChanged() reflow() end
