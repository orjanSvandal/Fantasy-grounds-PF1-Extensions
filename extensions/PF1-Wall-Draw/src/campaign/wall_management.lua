local wallPath, state, picking, confirming, mapImage

local function stopPicking()
    PF1WallDraw.stopPicking()
    picking = nil
    pickButton.setText("Pick on map", "Pick on map")
end

function onClose()
    PF1WallDraw.stopPicking()
end

function refresh()
    state = PF1WallDraw.panelState(wallPath)
    if not state then return close() end
    local walls = PF1WallDraw.wallsOnMap(state.map)
    previousWall.setVisible(#walls > 1)
    nextWall.setVisible(#walls > 1)
    title.setValue(state.name)
    local durability = state.manualDamage and "Manual breaches"
        or string.format("%d / %d %s HP", state.hp, state.maxhp, state.usesSharedHP and "wall" or "section")
    if state.breakDC > 0 then durability = durability .. string.format("  |  Break DC %g", state.breakDC) end
    if state.thickness > 0 then durability = durability .. string.format("  |  %g %s thick", state.thickness, state.thicknessUnit) end
    health.setValue(durability)
    hardnessAmount.setValue(tostring(state.hardness))
    hardnessAmount.setVisible(not state.manual)
    hardnessAmountLabel.setVisible(not state.manual)
    hardnessButton.setVisible(not state.manual)
    currentPanel.setValue(string.format("Active panel  Column %d of %d  |  Level %d of %d%s",
        state.column, state.columns, state.level, state.levels, state.breached and "  |  Breached" or ""))
    local detail = state.sightDetail ~= "" and state.sightDetail .. ". " or ""
    local sight = { Guide = "Use Redraw to update this wall's line of sight.",
        Manual = detail .. "Paint > Select all Wall points, then Duplicate Selection As Walls.",
        Retry = detail .. "Some LoS layers could not be removed. Try Redraw.",
        Unavailable = detail .. "Could not create LoS or a points guide. Try Redraw." }
    message.setValue(sight[state.sight] or (state.manualDamage and "Use Breach panel or Restore panel to edit this section."
        or (state.usesSharedHP and "Drop a resolved damage roll on the token to damage the whole wall."
            or "Drop a resolved damage roll on the wall token to damage this panel.")))
    column.setValue(tostring(state.column))
    level.setValue(tostring(state.level))
    confirming = nil
    removeButton.setText("Remove wall", "Remove wall")
end

function loadWall(path, image)
    stopPicking()
    wallPath, mapImage = path, image
    refresh()
end

function shiftWall(delta)
    local list = PF1WallDraw.wallsOnMap(state.map)
    for index, path in ipairs(list) do
        if path == wallPath then return loadWall(list[(index - 1 + delta) % #list + 1], mapImage) end
    end
end

local function enteredLevel()
    local n = tonumber(level.getValue())
    if n and n == math.floor(n) and n >= 1 and n <= state.levels then return n end
    message.setValue(string.format("Enter a level from 1 to %d. Level 1 is the base of the wall.", state.levels))
end

function activate()
    if not state then return end
    stopPicking()
    local n = tonumber(column.getValue())
    local z = enteredLevel()
    if not z then return end
    if not n or n ~= math.floor(n) or n < 1 or n > state.columns then
        return message.setValue(string.format("Enter a column from 1 to %d.", state.columns))
    end
    local ok, reason = PF1WallDraw.selectPanel(wallPath, n, z, mapImage)
    if ok then refresh() else message.setValue(reason) end
end

function pickColumn()
    if picking then stopPicking(); return refresh() end
    if not state then return end
    local z = enteredLevel()
    if not z then return end
    local opened, reason = PF1WallDraw.startPicking(wallPath, z, function(ok, detail)
        if ok then stopPicking(); refresh()
        else message.setValue(detail or "Could not select the section.") end
    end, mapImage)
    if not opened then return message.setValue(reason) end
    picking = true
    pickButton.setText("Cancel pick", "Cancel pick")
    message.setValue(string.format("Click the wall column on the map. Level %d will be selected.", z))
end

function applyBreach(restore)
    stopPicking()
    local ok, reason = PF1WallDraw.changePanel(wallPath, restore, mapImage)
    refresh()
    if not ok then message.setValue(reason or "Could not update the panel.") end
end

function applyHardness()
    stopPicking()
    local ok, reason = PF1WallDraw.setHardness(wallPath, tonumber(hardnessAmount.getValue()))
    if ok then refresh() end
    message.setValue(ok and "Wall hardness updated." or reason)
end

function redraw()
    local ok, reason = PF1WallDraw.redrawWall(wallPath)
    if ok then refresh() else message.setValue(reason or "The wall is unavailable.") end
end

function remove()
    stopPicking()
    if not confirming then
        confirming = true
        removeButton.setText("Confirm remove", "Confirm remove")
        return message.setValue("Confirm removal of this wall and its Combat Tracker entry.")
    end
    local ok, reason = PF1WallDraw.removeWall(wallPath)
    if ok then close() else message.setValue(reason or "Could not remove the wall.") end
end
