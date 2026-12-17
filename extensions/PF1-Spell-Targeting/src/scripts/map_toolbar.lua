local function openAreaTargets(control)
    if not Session.IsHost or not PF1SpellTargeting.showMapLauncher() then return end
    local image = WindowManager.callOuterWindowFunction(control.window, "getImage")
    local opened, reason = PF1SpellTargeting.configureMap(image and image.window)
    if not opened then Comm.addChatMessage({ font = "systemfont", text = reason }) end
end

function onTabletopInit()
    if not ToolbarManager or not ToolbarManager.registerButton then return end
    ToolbarManager.registerButton("pf1at_area_targets", {
        sType = "action", sIcon = "pf1at_tool_area_targets", sTooltipRes = "pf1at_tooltip_area_targets",
        bHostVisibleOnly = true, fnActivate = openAreaTargets,
    })
end
