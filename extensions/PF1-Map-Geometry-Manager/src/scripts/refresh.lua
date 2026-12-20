-- HOLD POINT: Automatic LOS geometry and door state change detection is deferred pending suitable native Fantasy Grounds API support.
-- This temporary control is the only toolbar adapter. Both entry points
-- delegate to MGNative.refresh, which owns the snapshot lifecycle.
function activate(control)
    if not Session.IsHost then return end
    local image=WindowManager.callOuterWindowFunction(control.window,"getImage")
    if not image then return end
    local id=DB.getPath(image.getDatabaseNode())
    MGNative.refresh(id)
    local m=MGRegistry.maps[id]
    local result=m and not m.problem and "Map geometry refreshed." or "Geometry unavailable. Check /mgstatus."
    Comm.addChatMessage({font="systemfont",text="[MG] "..result})
    image.setFocus()
end
function onInit()
    if Session.IsHost and ToolbarManager then
        ToolbarManager.registerButton("pf1mg_refresh",{sType="action",sIcon="button_toolbar_refresh",
            sTooltipRes="pf1mg_refresh_tip",fnActivate=activate})
    end
end
