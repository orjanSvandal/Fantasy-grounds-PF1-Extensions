local function drawWall(control)
    if not Session.IsHost then return end
    local image = WindowManager.callOuterWindowFunction(control.window, "getImage")
    local opened, reason = PF1WallDraw.openManual(image and image.window)
    if not opened then Comm.addChatMessage({ font = "systemfont", text = reason }) end
end

local function manageWalls(control)
    if not Session.IsHost or not PF1WallDraw.isReady() then return end
    local image = WindowManager.callOuterWindowFunction(control.window, "getImage")
    if image and image.window and not PF1SpellTargeting.active(image.window.pf1at_map_capture) then
        PF1WallDraw.openOnMap(image)
    end
end

function onTabletopInit()
    if not ToolbarManager or not ToolbarManager.registerButton then return end
    ToolbarManager.registerButton("pf1wd_draw_wall", {
        sType = "action", sIcon = "pf1wd_tool_draw_wall", sTooltipRes = "pf1wd_tooltip_draw_wall",
        bHostVisibleOnly = true, fnActivate = drawWall,
    })
    ToolbarManager.registerButton("pf1wd_manage_walls", {
        sType = "action", sIcon = "pf1wd_tool_manage_walls", sTooltipRes = "pf1wd_tooltip_manage_walls",
        bHostVisibleOnly = true, fnActivate = manageWalls,
    })
end
