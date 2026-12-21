local wallRoot = "pf1walldraw.walls"
local pick, ready, writingProxy
local removing, proxyTokens = {}, {}

local function tell(message)
    Comm.addChatMessage({ font = "systemfont", text = "Wall Draw — " .. message })
end

local function findWall(path)
    if type(path) == "string" and path:match("^pf1walldraw%.walls%.[^.]+$") then return DB.findNode(path) end
end

local function number(node, field, value)
    return DB.getValue(node, field, value or 0)
end

local function manualWall(wall)
    return number(wall, "manual_map") == 1
end

local function section(wall, column, level)
    local node = DB.getChild(wall, "columns.c" .. column)
    return node, node and DB.getChild(node, "panels.p" .. level)
end

local function sharedHP(wall)
    if number(wall, "shared_hp") == 1 then return number(wall, "pool_hp") end
end

local function columns(wall)
    local list, collapsed, levels = {}, sharedHP(wall) == 0, number(wall, "levels")
    for index = 1, number(wall, "columns_count") do
        local node = section(wall, index, 1)
        local row = { x = number(node, "x"), y = number(node, "y"),
            col = number(node, "col"), row = number(node, "row"),
            points = PF1WallDrawGeometry.decodePath(DB.getValue(node, "path", "")) }
        for level = 1, levels do
            local panel = DB.getChild(node, "panels.p" .. level)
            local intact = not collapsed and number(panel, "hp") > 0
            if not intact then row.breached = true end
            if level == 1 then row.baseIntact = intact end
        end
        list[index] = row
    end
    return list
end

local function sightLayers(wall)
    local layers = {}
    for id in DB.getValue(wall, "sight_layers", ""):gmatch("%d+") do layers[#layers + 1] = tonumber(id) end
    local guide = number(wall, "sight_guide", -1)
    if guide >= 0 then layers[#layers + 1] = guide end
    return layers
end

local function sightChanged(map)
    if Session.IsHost and GameManager and GameManager.callEventFunctions then
        local ok, err = pcall(GameManager.callEventFunctions, "onPF1WallDrawSightChanged", DB.getPath(map))
        if not ok and Debug and Debug.console then Debug.console("Wall Draw LoS - refresh", err) end
    end
end

local function clearSight(wall, map, replacing)
    local hadNative = DB.getValue(wall, "sight_layers", "") ~= ""
    local remaining = PF1WallDrawRender.eraseSight(map, sightLayers(wall))
    if hadNative and not replacing and #remaining == 0 then
        local first = section(wall, 1, 1)
        if first then
            local points = PF1WallDrawGeometry.decodePath(DB.getValue(first, "path", ""))
            remaining = PF1WallDrawRender.refreshClearedSight(map, points and points[1] or {
                x = number(first, "x"), y = number(first, "y"),
            }, number(wall, "grid"))
        end
    end
    DB.setValue(wall, "sight_layers", "string", table.concat(remaining, " "))
    DB.setValue(wall, "sight_guide", "number", -1)
    if #remaining == 0 then return true end
    DB.setValue(wall, "sight_status", "string", "Retry")
    DB.setValue(wall, "sight_detail", "string", "LoS cleanup incomplete")
    if Debug and Debug.console then Debug.console("Wall Draw LoS - retained layer IDs", table.concat(remaining, " ")) end
    return nil, "Could not clear the old LoS. Retry Redraw or Remove wall."
end

local function updateSight(wall, map, name, rows, size, grid, mode)
    -- A replacement snapshot must never include the previous blockers.
    local render = PF1WallDrawRender
    local runs = mode ~= "Off" and render.sightRuns(rows, size) or {}
    local cleared, reason = clearSight(wall, map, #runs > 0)
    if not cleared then return nil, reason end
    local ids, points, status, detail = {}, -1, "Off", ""
    if mode ~= "Off" then
        if #runs == 0 then
            status = "Clear"
        else
            local native, failed, reason = render.nativeSight(map, "LoS - " .. name, runs, grid, mode)
            if native then
                ids, status = native, "Native"
            else
                ids = failed or {}
                detail = reason or ""
                local layer = render.wallPointsLayer(map, name .. " - Wall points", runs)
                points, status = layer or -1, layer and "Manual" or "Unavailable"
                if Debug and Debug.console then
                    Debug.console("Wall Draw LoS", detail, status, mode, #runs .. " segments")
                end
            end
        end
    end
    if status ~= "Native" and #ids > 0 then status = "Retry" end
    DB.setValue(wall, "sight_layers", "string", table.concat(ids, " "))
    DB.setValue(wall, "sight_guide", "number", points)
    DB.setValue(wall, "sight_status", "string", status)
    DB.setValue(wall, "sight_detail", "string", detail)
    return true
end

local function redraw(wall)
    local map = DB.findNode(DB.getValue(wall, "map", ""))
    if not map then return nil, "The wall's map is unavailable." end
    local name = DB.getValue(wall, "name", "Wall")
    local spell = name:gsub("%s+%([%d%.]+ ft%)$", "")
    local preset = PF1WallDrawProfiles.presetFor(spell)
    local style = DB.getValue(wall, "render_style", preset.style)
    local rows = columns(wall)
    local size, grid = number(wall, "size"), number(wall, "grid")
    local mode = DB.getValue(wall, "sight_mode", preset.sight or "Off")
    local layer, reason = PF1WallDrawRender.redraw(map, number(wall, "layer", -1), name,
        rows, size, grid, number(wall, "thickness"), style, manualWall(wall))
    if not layer then return nil, reason end
    DB.setValue(wall, "layer", "number", layer)
    local notify = mode ~= "Off" or #sightLayers(wall) > 0
    local ok, detail = updateSight(wall, map, name, rows, size, grid, mode)
    if notify then sightChanged(map) end
    return ok, detail
end

local function proxyOf(wall)
    local path = DB.getValue(wall, "proxy", "")
    if path == "" then return end
    local ct = DB.findNode(path)
    if ct and DB.getValue(ct, "pf1wd_wall", "") == DB.getPath(wall) then return ct end
end

local function mapMarker(wall)
    local id = number(wall, "map_marker", -1)
    if id < 0 or not Token or not Token.getToken then return end
    local token = Token.getToken(DB.getValue(wall, "map", ""), id)
    if token and token.getName and token.getName() == DB.getValue(wall, "name", "") then return token end
end

local function ensureSkipTurn(ct)
    for _, effect in ipairs(DB.getChildList(ct, "effects")) do
        if DB.getValue(effect, "label", ""):upper():match("^%s*SKIPTURN%s*$") then
            if number(effect, "duration") ~= 0 then DB.setValue(effect, "duration", "number", 0) end
            if number(effect, "isactive", 1) ~= 1 then DB.setValue(effect, "isactive", "number", 1) end
            return
        end
    end
    EffectManager.addEffectByTable(ct, { sName = "SKIPTURN", nDuration = 0, bSkipAnnounce = true })
end

local function syncWallName(ct)
    local name = DB.getValue(ct, "name", "Wall")
    if DB.getValue(ct, "nonid_name", "") ~= name then DB.setValue(ct, "nonid_name", "string", name) end
end

local function sizeProxy(wall, ct, token, created)
    if not token or not token.setScale then return end
    local current = token.getScale and token.getScale()
    local saved, version = number(ct, "pf1wd_token_scale"), number(ct, "pf1wd_scale_version")
    local map = DB.findNode(DB.getValue(wall, "map", ""))
    local scale = PF1SpellTargetMarkers.gridScale(map, token, number(wall, "grid"))
    if not scale then
        -- Older wall proxies stored a fraction of the automatically scaled token.
        if created or saved <= 0 then
            scale = (current and current > 0 and current or 1)/3
        elseif version < 3 then
            local previousWidth = version < 2 and 0.1 or math.sqrt(0.1)
            scale = saved/(3*previousWidth)
        else
            scale = saved
        end
    end
    if saved ~= scale or version < 3 then
        DB.setValue(ct, "pf1wd_token_scale", "number", scale)
        DB.setValue(ct, "pf1wd_scale_version", "number", 3)
    end
    if not current or math.abs(current - scale) > 0.000001 then token.setScale(scale) end
end

local function refreshProxyAppearance(wall)
    local ct = proxyOf(wall)
    if not ct then return end
    ensureSkipTurn(ct)
    syncWallName(ct)
    sizeProxy(wall, ct, CombatManager.getTokenFromCT(ct))
end

local function hardnessLabel(value)
    return string.format("RESIST: %.0f all", value)
end

local function syncHardness(wall, ct, value)
    local old = number(wall, "hardness")
    local legacy = number(ct, "pf1wd_hardness_synced") == 0 and old > 0 and number(wall, "manual_damage") == 0
    local previous = legacy and hardnessLabel(old)
    local label = hardnessLabel(value)
    local owned, legacyEffect, matching
    for _, effect in ipairs(DB.getChildList(ct, "effects")) do
        local name = DB.getValue(effect, "label", "")
        if number(effect, "pf1wd_hardness") == 1 then
            owned = effect
        elseif number(effect, "duration") == 0 then
            -- Adopt the exact effect the old release put on this proxy.
            if name == previous then legacyEffect = effect end
            if name == label and number(effect, "isactive", 1) == 1 then matching = effect end
        end
    end
    owned = owned or legacyEffect
    if owned then
        if value == 0 or (matching and matching ~= owned) then
            DB.deleteNode(owned)
        else
            DB.setValue(owned, "label", "string", label)
            DB.setValue(owned, "isactive", "number", 1)
            DB.setValue(owned, "pf1wd_hardness", "number", 1)
        end
    elseif value > 0 and not matching then
        EffectManager.addEffectByTable(ct, { sName = label, nDuration = 0, bSkipAnnounce = true })
        for _, effect in ipairs(DB.getChildList(ct, "effects")) do
            if DB.getValue(effect, "label", "") == label and number(effect, "duration") == 0
                and number(effect, "isactive", 1) == 1 then
                DB.setValue(effect, "pf1wd_hardness", "number", 1)
                owned = effect
                break
            end
        end
        if not owned then return nil, "Fantasy Grounds could not add the wall's resistance effect." end
    end
    DB.setValue(ct, "pf1wd_hardness_synced", "number", 1)
    return true
end

function setHardness(path, value)
    local wall = ready and Session.IsHost and findWall(path)
    if not wall then return nil, "The wall is unavailable." end
    if manualWall(wall) then return nil, "Use the wall's manual breach controls." end
    if type(value) ~= "number" or not (value >= 0 and value < math.huge) or value % 1 ~= 0 then
        return nil, "Enter a non-negative whole number for hardness."
    end
    local ct = proxyOf(wall)
    if ct then
        local ok, reason = syncHardness(wall, ct, value)
        if not ok then return nil, reason end
    end
    DB.setValue(wall, "hardness", "number", value)
    return true
end

local function removeProxy(wall, deletingToken)
    local ct = proxyOf(wall)
    if not ct then return end
    local token = CombatManager.getTokenFromCT(ct)
    if token and deletingToken then
        TokenManager.linkToken(ct, nil)
    elseif token then
        token.delete()
    end
    DB.deleteNode(ct)
end

local function ensureProxy(wall, map, x, y)
    local ct = proxyOf(wall)
    if not ct then
        local name = DB.getValue(wall, "name", "Wall")
        local prototype = UtilityManager.resolveDisplayToken("", name)
        if not prototype or prototype == "" then return nil, "No wall marker token is available." end
        ct = CombatManager.createCombatantNode()
        if not ct then return nil, "Could not create a Combat Tracker entry for the wall." end
        DB.setValue(ct, "pf1wd_wall", "string", DB.getPath(wall))
        DB.setValue(wall, "proxy", "string", DB.getPath(ct))
        DB.setValue(ct, "name", "string", name)
        DB.setValue(ct, "link", "windowreference", "npc", "")
        DB.setValue(ct, "type", "string", "object")
        DB.setValue(ct, "friendfoe", "string", "neutral")
        DB.setValue(ct, "token", "token", prototype)
        DB.setValue(ct, "tokenvis", "number", 1)
        DB.setValue(ct, "space", "number", 5)
        DB.setValue(ct, "reach", "number", 0)
    end
    syncWallName(ct)
    ensureSkipTurn(ct)
    if number(ct, "pf1wd_hardness_synced") == 0 then
        local ok, reason = syncHardness(wall, ct, number(wall, "hardness"))
        if not ok then return nil, reason end
    end
    local token = CombatManager.getTokenFromCT(ct)
    local created = not token
    if created then
        token = CombatManager.addTokenFromCT(map, ct, x, y)
        if not token then return nil, "Could not place the wall's damage token." end
        local ok, result = pcall(TokenManager.linkToken, ct, token)
        if not ok or result == false then
            token.delete()
            return nil, "Could not link the wall's damage token."
        end
        if token.setName then token.setName(DB.getValue(wall, "name", "Wall")) end
        if token.setPublicEdit then token.setPublicEdit(false) end
        if TokenManager.updateVisibility then TokenManager.updateVisibility(ct) end
    end
    proxyTokens[DB.getPath(wall)] = token.getId()
    return ct, token, created
end

local function writeHealth(ct, maxhp, remaining)
    -- Loading another panel into the proxy must not be interpreted as damage.
    writingProxy = true
    local ok, reason = pcall(function()
        DB.setValue(ct, "hp", "number", maxhp)
        DB.setValue(ct, "hptotal", "number", maxhp)
        DB.setValue(ct, "wounds", "number", maxhp - remaining)
    end)
    writingProxy = nil
    if not ok then error(reason, 0) end
end

local function positionMapMarker(wall, map, image, x, y, z)
    local token = mapMarker(wall)
    if token then
        token.setPosition(x, y)
        if token.setHeight then token.setHeight(z) end
        local scale = token.setScale and PF1SpellTargetMarkers.gridScale(map, token, number(wall, "grid"))
        if scale then token.setScale(scale) end
        return true
    end
    if not image then return true end
    local container = image.getDatabaseNode and image.getDatabaseNode()
    if not container or DB.getPath(container) ~= DB.getPath(map) then return nil, "Open this wall's map." end
    local created, reason = PF1SpellTargetMarkers.placeMapMarker(image, DB.getValue(wall, "name", "Wall"), { x = x, y = y, z = z })
    if not created then return nil, reason end
    DB.setValue(wall, "map_marker", "number", created.getId())
    return true
end

function selectPanel(path, columnIndex, level, image)
    local wall = ready and Session.IsHost and findWall(path)
    if not wall or not columnIndex or not level or columnIndex % 1 ~= 0 or level % 1 ~= 0 or columnIndex < 1 or level < 1
        or columnIndex > number(wall, "columns_count") or level > number(wall, "levels") then
        return nil, "Choose a valid wall column and level."
    end
    local column, panel = section(wall, columnIndex, level)
    local map = DB.findNode(DB.getValue(wall, "map", ""))
    if not map or not panel then return nil, "The map or wall section is unavailable." end
    local x, y = number(column, "x"), number(column, "y")
    if manualWall(wall) then
        local placed, reason = positionMapMarker(wall, map, image, x, y, number(panel, "z"))
        if not placed then return nil, reason end
        DB.setValue(wall, "selected_column", "number", columnIndex)
        DB.setValue(wall, "selected_level", "number", level)
        return true
    end
    local ct, token, created = ensureProxy(wall, map, x, y)
    if not ct then return nil, token end
    DB.setValue(wall, "selected_column", "number", columnIndex)
    DB.setValue(wall, "selected_level", "number", level)
    writeHealth(ct, number(wall, "maxhp"), sharedHP(wall) or number(panel, "hp"))
    token.setPosition(x, y)
    if token.setHeight then token.setHeight(number(panel, "z")) end
    sizeProxy(wall, ct, token, created)
    return true
end

local function storeHP(wall, panel, hp)
    local wasIntact = number(panel, "hp") > 0
    DB.setValue(panel, "hp", "number", hp)
    if wasIntact ~= (hp > 0) then return redraw(wall) end
    return true
end

local function storeSharedHP(wall, hp)
    local wasIntact = sharedHP(wall) > 0
    DB.setValue(wall, "pool_hp", "number", hp)
    if wasIntact ~= (hp > 0) then return redraw(wall) end
    return true
end

local function onWounds(field)
    if writingProxy or not Session.IsHost then return end
    local ct = DB.getParent(field)
    local path = ct and DB.getValue(ct, "pf1wd_wall", "")
    local wall = path and not removing[path] and findWall(path)
    if not wall or DB.getValue(wall, "proxy", "") ~= DB.getPath(ct) or number(wall, "manual_damage") == 1 then return end
    local _, panel = section(wall, number(wall, "selected_column"), number(wall, "selected_level"))
    if not panel then return end
    local maxhp = number(wall, "maxhp")
    local hp = math.min(maxhp, math.max(0, maxhp - number(ct, "wounds")))
    local saved, reason
    if sharedHP(wall) ~= nil then saved, reason = storeSharedHP(wall, hp)
    else saved, reason = storeHP(wall, panel, hp) end
    local dialog = Interface.findWindow("pf1wd_manage", "")
    if dialog then dialog.refresh() end
    if not saved then tell(reason) end
end

function panelState(path)
    local wall = ready and Session.IsHost and findWall(path)
    if not wall then return end
    local column, level = number(wall, "selected_column"), number(wall, "selected_level")
    local _, panel = section(wall, column, level)
    if not panel then return end
    local pool = sharedHP(wall)
    return { name = DB.getValue(wall, "name", ""), map = DB.getValue(wall, "map", ""),
        columns = number(wall, "columns_count"), levels = number(wall, "levels"), column = column, level = level,
        hp = pool or number(panel, "hp"), maxhp = number(wall, "maxhp"), hardness = number(wall, "hardness"),
        usesSharedHP = pool ~= nil, breached = pool == 0 or number(panel, "hp") == 0,
        breakDC = number(wall, "break_dc"), thickness = PF1WallDrawProfiles.displayThickness(number(wall, "thickness")),
        manualDamage = number(wall, "manual_damage") == 1, manual = manualWall(wall),
        thicknessUnit = DB.getValue(wall, "map_unit", "in"), sight = DB.getValue(wall, "sight_status", ""),
        sightDetail = DB.getValue(wall, "sight_detail", "") }
end

function changePanel(path, restore, image)
    local wall = ready and Session.IsHost and findWall(path)
    if not wall then return nil, "The wall is unavailable." end
    local column, level = number(wall, "selected_column"), number(wall, "selected_level")
    local _, panel = section(wall, column, level)
    if not panel then return nil, "Choose a section first." end
    local hp = restore and number(wall, "maxhp") or 0
    local ok, reason
    if restore and sharedHP(wall) == 0 then
        DB.setValue(panel, "hp", "number", hp)
        ok, reason = storeSharedHP(wall, hp)
    else ok, reason = storeHP(wall, panel, hp) end
    local synced, syncReason = selectPanel(path, column, level, image)
    return ok and synced, reason or syncReason
end

function redrawWall(path)
    local wall = ready and Session.IsHost and findWall(path)
    if wall then
        refreshProxyAppearance(wall)
        return redraw(wall)
    end
end

local function removeOwned(wall, source)
    local map = DB.findNode(DB.getValue(wall, "map", ""))
    if not map then return nil, "Open the wall's map before removing it." end
    local cleared, reason = clearSight(wall, map)
    local erased = cleared and PF1WallDrawRender.erase(map, number(wall, "layer", -1))
    sightChanged(map)
    if not cleared then return nil, reason end
    if not erased then return nil, "Could not remove the wall graphics." end
    DB.setValue(wall, "layer", "number", -1)
    if manualWall(wall) then
        local token = not source and mapMarker(wall)
        if token then token.delete() end
    elseif source ~= "tracker" then
        removeProxy(wall, source == "token")
    end
    DB.deleteNode(wall)
    return true
end

local function removeManaged(path, source)
    local wall = ready and Session.IsHost and findWall(path)
    if not wall or removing[path] then return end
    removing[path] = true
    local ok, removed, reason = pcall(removeOwned, wall, source)
    removing[path] = nil
    if source or (ok and removed) then proxyTokens[path] = nil end
    if not ok then
        if Debug and Debug.console then Debug.console("Wall Draw removal", removed) end
        return nil, "Could not finish wall cleanup. Retry Remove wall."
    end
    return removed, reason
end

function removeWall(path)
    return removeManaged(path)
end

function wallsOnMap(mapPath)
    local paths = {}
    local root = ready and Session.IsHost and DB.findNode(wallRoot)
    if not root then return paths end
    for _, wall in ipairs(DB.getChildList(root)) do
        if DB.getValue(wall, "map", "") == mapPath then paths[#paths + 1] = DB.getPath(wall) end
    end
    table.sort(paths)
    return paths
end

function openWall(path, image)
    local wall = ready and Session.IsHost and findWall(path)
    if not wall then return end
    refreshProxyAppearance(wall)
    local dialog = Interface.openWindow("pf1wd_manage", "")
    if dialog then dialog.loadWall(path, image) end
end

function openOnMap(image)
    local map = image.getDatabaseNode()
    local paths = map and wallsOnMap(DB.getPath(map))
    if paths and paths[1] then openWall(paths[1], image)
    else tell("Use Draw Wall to place a wall on this map.") end
end

function stopPicking()
    if not pick then return end
    local input = pick.input
    pick = nil
    input.setVisible(false)
end

function startPicking(path, level, onPick, image)
    stopPicking()
    local wall = ready and Session.IsHost and findWall(path)
    if not wall then return nil, "The wall is unavailable." end
    local window
    if image and image.getDatabaseNode then
        local container = image.getDatabaseNode()
        if container and DB.getPath(container) == DB.getValue(wall, "map", "") then window = image.window end
    end
    if not window then
        local ct = not manualWall(wall) and proxyOf(wall)
        local token = ct and CombatManager.getTokenFromCT(ct) or mapMarker(wall)
        if not token then return nil, "Open the wall's map and choose Walls." end
        image, window = ImageManager.getImageControl(token, true)
    end
    if image and (not window or not window.pf1wd_map_input) then window = image.window end
    if not window or not window.pf1wd_map_input then return nil, "Open the wall's regular map window." end
    if PF1SpellTargeting.active(window.pf1at_map_capture) then return nil, "Finish the current spell placement first." end
    pick = { path = path, input = window.pf1wd_map_input, image = image, level = level, result = onPick }
    pick.input.setVisible(true)
    return true
end

function pickAt(input, x, y)
    local active = pick
    if not active or input ~= active.input then return false end
    local camera = PF1SpellTargetPreview.view(active.image, input)
    local wall = findWall(active.path)
    if not camera or not wall then stopPicking(); return true end
    local point = PF1SpellTargetPreview.toMap(camera, x, y)
    local column = PF1WallDrawGeometry.columnAt(columns(wall), number(wall, "size"), point.x, point.y)
    if not column then active.result(nil, "Click a wall column on the map."); return true end
    stopPicking()
    active.result(selectPanel(active.path, column, active.level, active.image))
    return true
end

function mapClosed(input)
    if pick and input == pick.input then pick = nil end
end

local function writeColumn(list, index, data, hp)
    local column = DB.createChild(list, "c" .. index)
    local panels = DB.createChild(column, "panels")
    for _, field in ipairs({ "x", "y", "col", "row" }) do DB.setValue(column, field, "number", data[field]) end
    if data.points then DB.setValue(column, "path", "string", PF1WallDrawGeometry.encodePath(data.points)) end
    for level, block in ipairs(data.panels) do
        local panel = DB.createChild(panels, "p" .. level)
        DB.setValue(panel, "z", "number", block.z)
        DB.setValue(panel, "hp", "number", hp)
    end
end

local function createWall(layout, profile, name, manual)
    local map = DB.findNode(layout.map)
    if not map or #layout.blocks == 0 or #layout.blocks > profile.count then return nil, "The placement is unavailable." end
    local blocks = PF1WallDrawGeometry.readColumns(layout.blocks)
    for _, column in ipairs(blocks) do
        if #column.panels ~= profile.levels then return nil, "The placement contains an incomplete wall column." end
    end
    local root = DB.createNode(wallRoot)
    local wall = root and DB.createChild(root)
    if not wall then return nil, "Could not create a campaign record for the wall." end
    local path = DB.getPath(wall)
    local ok, created, reason = pcall(function()
        DB.setValue(wall, "name", "string", string.format("%s (%g %s)", name, profile.height, manual and manual.unit or "ft"))
        DB.setValue(wall, "map", "string", layout.map)
        if manual then
            DB.setValue(wall, "manual_map", "number", 1)
            DB.setValue(wall, "map_unit", "string", manual.unit)
        end
        DB.setValue(wall, "render_style", "string", profile.style)
        DB.setValue(wall, "sight_mode", "string", profile.sight)
        local values = { height = profile.height, thickness = profile.thickness, maxhp = profile.hp,
            hardness = profile.hardness, break_dc = profile.breakDC, levels = profile.levels,
            manual_damage = profile.manualDamage and 1 or 0,
            shared_hp = profile.sharedHP and 1 or 0, pool_hp = profile.sharedHP and profile.hp or 0,
            columns_count = #blocks, size = layout.blockSize, grid = layout.grid, layer = -1 }
        for field, value in pairs(values) do DB.setValue(wall, field, "number", value) end
        local list = DB.createChild(wall, "columns")
        for index, column in ipairs(blocks) do writeColumn(list, index, column, profile.hp) end
        local drawn, message = redraw(wall)
        if not drawn then return nil, message end
        return selectPanel(path, 1, 1, manual and manual.image)
    end)
    if not ok or not created then
        if not ok and Debug and Debug.console then Debug.console("Wall Draw", created) end
        local cleaned, removed = pcall(removeWall, path)
        if not cleaned or not removed then return nil, "The wall could not be completed. Check Walls to remove the partial record." end
        return nil, reason or "Fantasy Grounds could not create the wall."
    end
    -- Opening the editor is optional after a successful map commit.
    pcall(openWall, path, manual and manual.image)
    return true
end

local function canPaintWalls()
    return Image and Image.addLayer and Image.addLayerPaintStroke and Image.deleteLayer
end

local function openSetup(name, casterLevel, fields, preset, begin, save, manual)
    stopPicking()
    local previous = Interface.findWindow("pf1wd_setup", "")
    if previous and previous.close then previous.close() end
    local dialog = Interface.openWindow("pf1wd_setup", "")
    if not dialog then return nil, "Could not open wall placement." end
    dialog.beginSetup(name, casterLevel, fields, preset, function(profile)
        local title = profile.name or name
        local geometry = { shape = profile.form == "Circle" and "circle" or "line",
            multiple = profile.form == "Shapable", elevation = profile.form ~= "Circle", partialHeight = true,
            size = profile.radius or profile.length,
            trace = function(area, side) return PF1WallDrawGeometry.trace(profile, area, side) end }
        local function finish(layout) return createWall(layout, profile, title, manual) end
        if manual then return begin(profile.size, profile.height, profile.count, finish, geometry, title) end
        return begin(profile.size, profile.height, profile.count, finish, geometry)
    end, save, manual)
    return true
end

local function offerPlacement(action, begin)
    if not Session.IsHost then return nil, "The GM places walls on the map." end
    if not canPaintWalls() or not CombatManager or not CombatManager.createCombatantNode or not CombatManager.addTokenFromCT
        or not UtilityManager or not UtilityManager.resolveDisplayToken
        or not EffectManager or not EffectManager.addEffectByTable or not TokenManager or not TokenManager.linkToken then
        return nil, "This Fantasy Grounds build is missing the wall paint or Combat Tracker API."
    end
    local spell = DB.getChild(action, "...")
    local name = spell and DB.getValue(spell, "name", "Wall") or "Wall"
    name = name:gsub("%s*%b[]", ""):match("^%s*(.-)%s*$")
    if name == "" then name = "Wall" end
    local group = DB.getChild(action, ".......")
    local casterLevel = group and number(group, "cl") or 0
    local info = PF1SpellTargetSuggestions.readInformation(spell)
    local description = spell and DB.getValue(spell, "description", "") or ""
    local profiles = PF1WallDrawProfiles
    local preset = profiles.presetFor(name, info.effect or info.area or info.targets, description)
    local fields = profiles.readSettings(spell, preset, casterLevel)
    local path = spell and DB.getPath(spell)
    local function save(fieldsToSave)
        local node = path and DB.findNode(path)
        if not node or (DB.isReadOnly and DB.isReadOnly(node)) then return nil, "Copy the spell to an editable sheet to save it." end
        profiles.saveSettings(node, fieldsToSave)
        return true
    end
    return openSetup(name, casterLevel, fields, preset, begin, path and save)
end

function openManual(window)
    if not ready or not Session.IsHost then return nil, "The GM places walls with Wall Draw." end
    if not canPaintWalls() then return nil, "This Fantasy Grounds build does not expose the wall paint API." end
    local context, reason = PF1SpellTargeting.manualMapContext(window)
    if not context then return nil, reason end
    if PF1SpellTargeting.active(window.pf1at_map_capture) then return nil, "Finish the current map placement first." end
    if not context.image.addToken or not Token or not Token.getToken or not UtilityManager or not UtilityManager.resolveDisplayToken then
        return nil, "This map does not support wall marker tokens."
    end
    local profiles = PF1WallDrawProfiles
    local preset = profiles.manualPreset(context.units)
    local key = "pf1walldraw.manual." .. context.unit:lower():gsub("[^%w]", "_")
    local node = DB.findNode(key)
    local fields = profiles.readSettings(node, preset, 0)
    local manual = { image = context.image, unit = context.unit,
        style = node and DB.getValue(node, "style", preset.style) or preset.style }
    local name = node and DB.getValue(node, "name", "Wall") or "Wall"
    local function begin(size, height, count, commit, geometry, title)
        return PF1SpellTargeting.startManualWall(window, title, size, height, count, commit, geometry)
    end
    local function save(settings)
        local record = DB.createNode(key)
        if not record then return nil, "Could not save this wall setup." end
        DB.setValue(record, "name", "string", settings.name)
        DB.setValue(record, "style", "string", settings.style)
        profiles.saveSettings(record, settings)
        return true
    end
    return openSetup(name, 0, fields, preset, begin, save, manual)
end

local function onDoubleClick(token)
    local ct = CombatManager and CombatManager.getCTFromToken and CombatManager.getCTFromToken(token)
    local path = ct and DB.getValue(ct, "pf1wd_wall", "")
    if path and findWall(path) then openWall(path); return true end
    if ct or not token.getContainerNode or not token.getId then return end
    local map = token.getContainerNode()
    if not map then return end
    for _, wallPath in ipairs(wallsOnMap(DB.getPath(map))) do
        local wall = findWall(wallPath)
        if manualWall(wall) and number(wall, "map_marker", -1) == token.getId() and mapMarker(wall) then
            openWall(wallPath)
            return true
        end
    end
end

local function removeFromEvent(path, source)
    local _, reason = removeManaged(path, source)
    if reason then tell(reason) end
    local dialog = Interface and Interface.findWindow and Interface.findWindow("pf1wd_manage", "")
    if dialog and dialog.refresh then dialog.refresh() end
end

-- CoreRPG unlinks the token from its CT record during onDelete. The cached
-- id is only a hint: require the original map and reciprocal CT link too.
local function onTokenDelete(token)
    if not Session.IsHost or PF1WallDrawSight.isBusy() then return end
    local map = token.getContainerNode()
    if not map then return end
    local mapPath, id = DB.getPath(map), tonumber(token.getId())
    if not id or id < 0 then return end
    for _, path in ipairs(wallsOnMap(mapPath)) do
        local wall = not removing[path] and findWall(path)
        if wall and manualWall(wall) then
            if number(wall, "map_marker", -1) == id and token.getName
                and token.getName() == DB.getValue(wall, "name", "") then
                DB.setValue(wall, "map_marker", "number", -1)
                return removeFromEvent(path, "token")
            end
        elseif wall and proxyTokens[path] == id then
            local ct = proxyOf(wall)
            if ct then
                local linked = DB.getValue(ct, "tokenrefnode", "")
                local ref = DB.getValue(ct, "tokenrefid", "")
                local unlinked = linked == "" and ref == "" and token.getName
                    and token.getName() == DB.getValue(wall, "name", "")
                if unlinked or (linked == mapPath and tonumber(ref) == id) then
                    return removeFromEvent(path, "token")
                end
            end
        end
    end
end

-- CoreRPG clears wounds before deleting a combatant. Detach the wall first
-- so the reset cannot restore a breached section during tracker cleanup.
local function onPreDeleteCombatant(ct)
    local path = DB.getValue(ct, "pf1wd_wall", "")
    local wall = Session.IsHost and not removing[path] and findWall(path)
    if wall and not manualWall(wall) and DB.getValue(wall, "proxy", "") == DB.getPath(ct) then
        DB.setValue(wall, "proxy", "string", "")
        removeFromEvent(path, "tracker")
    end
end

function isReady()
    return ready
end

function onTabletopInit()
    if ready then return end
    if not PF1SpellTargeting or (PF1SpellTargeting.wallPlacementApiVersion or 0) < 7
        or not PF1SpellTargeting.registerWallPlacementProvider then
        if Session.IsHost then tell("Enable PF1 Spell Targeting 1.22.0 or later.") end
        return
    end
    ready = PF1SpellTargeting.registerWallPlacementProvider(offerPlacement, PF1WallDrawProfiles.matchesSpell)
    if ready and Session.IsHost then
        if Token and Token.addEventHandler then
            Token.addEventHandler("onDoubleClick", onDoubleClick)
            Token.addEventHandler("onDelete", onTokenDelete)
        end
        if not PF1SpellTargeting.hasNativeCasting() then return end
        if CombatManager and CombatManager.setCustomPreDeleteCombatantHandler then
            CombatManager.setCustomPreDeleteCombatantHandler(onPreDeleteCombatant)
        end
        DB.addHandler("combattracker.list.*.wounds", "onUpdate", onWounds)
        local root = DB.findNode(wallRoot)
        if root then
            for _, wall in ipairs(DB.getChildList(root)) do
                local ct = proxyOf(wall)
                if ct then
                    if DB.getValue(ct, "tokenrefnode", "") == DB.getValue(wall, "map", "") then
                        proxyTokens[DB.getPath(wall)] = tonumber(DB.getValue(ct, "tokenrefid", ""))
                    end
                    if EffectManager and EffectManager.addEffectByTable then
                        ensureSkipTurn(ct)
                        sizeProxy(wall, ct, CombatManager.getTokenFromCT(ct))
                    end
                end
            end
        end
    end
end
