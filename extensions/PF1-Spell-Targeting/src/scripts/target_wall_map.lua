-- Fantasy Grounds documents DB.export and File, but does not expose the
-- engine's movement collision test to ruleset scripts. Keep interpretation
-- of the exported image record confined to this script.
local snapshotName = "pf1at_wall_snapshot"
local snapshotFile = "PF1-Spell-Targeting-snapshot.xml"
local losOff = "Map Line of Sight is off."
local noGeometry = "No LoS geometry in image export."

function isUnobstructed(reason)
    return reason == losOff or reason == noGeometry
end

local function element(xml, name)
    local start = "<" .. name .. "%f[%s/>]"
    if xml:find(start .. "[^>]-/%s*>") then return "" end
    return xml:match(start .. "[^>]*>(.-)</" .. name .. "%s*>")
end

local function flag(xml, name)
    local value = element(xml, name)
    if value == nil then return nil end
    value = value:lower():match("^%s*(.-)%s*$")
    if value == "" or value == "on" or value == "true" or value == "1" then return true end
    if value == "off" or value == "false" or value == "0" then return false end
end

local function numbers(text)
    local values = {}
    for item in text:gmatch("[^,%s]+") do
        local value = tonumber(item)
        if not value or value ~= value or math.abs(value) == math.huge then return end
        values[#values + 1] = value
    end
    return values
end

local defaults = { position = 0, offset = 0, scale = 1, rotation = 0, angle = 0,
    x = 0, y = 0, offsetx = 0, offsety = 0, scalex = 1, scaley = 1 }

local function layerMatrix(xml)
    local value = element(xml, "matrix")
    if value then
        local m = numbers(value)
        if not m or #m ~= 16 or m[4] ~= 0 or m[8] ~= 0 or m[12] ~= 0 or m[16] ~= 1 then return false end
        -- The affine matrix stores the X and Y basis vectors followed by
        -- the translation. Only its XY projection is needed for map walls.
        return { a = m[1], b = m[5], c = m[2], d = m[6], x = m[13], y = m[14] }
    end
    for key, default in pairs(defaults) do
        local field = element(xml, key)
        if field then
            local values = numbers(field)
            if not values or #values == 0 then return false end
            for _, item in ipairs(values) do if item ~= default then return false end end
        end
    end
end

local function layerInfo(xml)
    local attributes = xml:gsub("<occluders[^>]*>.-</occluders%s*>", "")
        :gsub("<lights[^>]*>.-</lights%s*>", ""):gsub("<tokens[^>]*>.-</tokens%s*>", "")
    return { id = tonumber(element(attributes, "id")), parent = tonumber(element(attributes, "parentid")),
        wallsOff = flag(attributes, "disablewalls") or flag(attributes, "disable_walls") or flag(attributes, "usewalls") == false,
        matrix = layerMatrix(attributes), geometry = element(xml, "occluders") }
end

local function appendSegment(map, ax, ay, bx, by)
    if ax == bx and ay == by then return false end
    -- FG stores occluders in native, Y-up space. Apply the layer matrices
    -- in that space first, then convert to Lua's Y-down token coordinates.
    ay, by = -ay, -by
    map.segments[#map.segments + 1] = { ax = ax, ay = ay, bx = bx, by = by,
        left = math.min(ax, bx), right = math.max(ax, bx), top = math.min(ay, by), bottom = math.max(ay, by) }
    return true
end

local function addOccluder(map, xml, matrices)
    -- The "closed" flag joins the last point to the first. It has no bearing
    -- on whether a door is currently open. Allow Vision by itself still
    -- blocks movement, as a closed window does.
    local toggle = flag(xml, "toggleable") or flag(xml, "door") or flag(xml, "window")
    local state = (element(xml, "state") or ""):lower():match("^%s*(.-)%s*$")
    local open = flag(xml, "open") or flag(xml, "inactive") or flag(xml, "disabled") or flag(xml, "off")
        or flag(xml, "active") == false or flag(xml, "enabled") == false or state == "open" or state == "inactive"
    if toggle then
        map.toggles = map.toggles + 1
        if open then map.open = map.open + 1 end
    end
    if open or flag(xml, "allow_move") or flag(xml, "allow_movement") or flag(xml, "terrain")
        or flag(xml, "pit") or flag(xml, "shadowcaster") then return true end

    local points = element(xml, "points")
    local data = points and numbers(points)
    if not data or #data < 4 or #data % 2 ~= 0 then return false end
    if matrices then
        for i = 1, #data, 2 do
            local x, y = data[i], data[i + 1]
            for _, m in ipairs(matrices) do x, y = m.a*x + m.b*y + m.x, m.c*x + m.d*y + m.y end
            data[i], data[i + 1] = x, y
        end
    end
    local start = #map.segments
    for i = 3, #data, 2 do
        appendSegment(map, data[i - 2], data[i - 1], data[i], data[i + 1])
    end
    if (flag(xml, "closed") or flag(xml, "closedpolygon")) and #data > 4 then
        appendSegment(map, data[#data - 1], data[#data], data[1], data[2])
    end
    if #map.segments == start then return false end
    map.blockers = map.blockers + 1
    return true
end

local function readGeometry(map, geometry, matrices)
    local hasOccluders = false
    for row in geometry:gmatch("<occluder%f[%s>][^>]*>(.-)</occluder%s*>") do
        hasOccluders = true
        if not addOccluder(map, row, matrices) then return false end
    end
    -- An explicit empty occluder list is valid. An unknown nonempty shape
    -- format must not be interpreted as a map that has no barriers.
    return hasOccluders or not geometry:find("%S")
end

local function matricesFor(layer, byId, localCoordinates)
    local matrices, seen = {}, {}
    while layer do
        if layer.wallsOff then return false end
        if seen[layer] then return nil, "Unrecognized LoS layer hierarchy." end
        seen[layer] = true
        if localCoordinates then
            if layer.matrix == false then return nil, "Unrecognized LoS layer transform." end
            if layer.matrix then matrices[#matrices + 1] = layer.matrix end
        end
        layer = byId[layer.parent]
    end
    return matrices
end

local function readImage(image, xml)
    if flag(image, "uselos") == false then return nil, losOff end
    -- Current Fantasy Grounds stores occluders relative to their layers.
    -- A record saved before 4.6 already uses world coordinates.
    local major, minor = (xml:match("<root%f[%s>][^>]*>") or ""):match("%f[%w]version%s*=%s*['\"](%d+)%.(%d+)")
    local localCoordinates = not major or tonumber(major) > 4 or (tonumber(major) == 4 and tonumber(minor) >= 6)
    local map = { segments = {}, blockers = 0, toggles = 0, open = 0, transformed = 0 }
    local layerData = element(image, "layers") or ""
    local layers, byId = {}, {}
    for layer in layerData:gmatch("<layer%f[%s>][^>]*>(.-)</layer%s*>") do
        local info = layerInfo(layer)
        layers[#layers + 1] = info
        if info.id then byId[info.id] = info end
    end
    local hasGeometry = false
    local loose = element(image:gsub("<layers[^>]*>.-</layers%s*>", ""), "occluders")
    if loose then
        hasGeometry = true
        if not readGeometry(map, loose) then return nil, "Unrecognized LoS geometry." end
    end
    for _, layer in ipairs(layers) do
        if layer.geometry then
            hasGeometry = true
            if layer.geometry:find("%S") then
                local matrices, reason = matricesFor(layer, byId, localCoordinates)
                if matrices == nil then return nil, reason end
                if matrices then
                    if #matrices > 0 then map.transformed = map.transformed + 1 end
                    if not readGeometry(map, layer.geometry, matrices) then return nil, "Unrecognized LoS geometry." end
                end
            end
        end
    end
    if not hasGeometry then return nil, noGeometry end
    return map
end

local function imageType(attributes)
    return attributes:find("%f[%w]type%s*=%s*['\"]image['\"]") ~= nil
end

function parse(xml, field)
    if type(xml) ~= "string" or xml == "" then return nil, "Image export was empty." end
    local tag = (type(field) == "string" and field or "image"):gsub("([^%w_])", "%%%1")
    local contents = element(xml, snapshotName) or xml
    for attributes, image in contents:gmatch("<" .. tag .. "(%s+[^>]-)>(.-)</" .. tag .. "%s*>") do
        if imageType(attributes) then return readImage(image, xml) end
    end
    return nil, "Image data missing from export."
end

local function empty(text)
    return not text or text:gsub("^\239\187\191", ""):match("^%s*$") ~= nil
end

local function exportImage(path, record, field, readImageExport)
    local old = File.openTextFile(path)
    if not empty(old) and not old:find("<" .. snapshotName .. "%f[%s>]") then
        return nil, "Snapshot filename already in use."
    end
    -- Export the parent record so the XML includes the typed image field.
    -- The temporary file is separate from the campaign's saved data.
    File.saveTextFile(path, "")
    if not empty(File.openTextFile(path)) then return nil, "Could not clear previous image export." end
    local exported = pcall(DB.export, path, record, snapshotName)
    local read, xml = pcall(File.openTextFile, path)
    local cleared = pcall(File.saveTextFile, path, "")
    if not (exported and read and cleared and empty(File.openTextFile(path))) then
        return nil, "Could not read or clear image export."
    end
    return (readImageExport or parse)(xml, field)
end

-- A bitmap asset can carry native occluders in its metadata. Confirm the
-- engine imported their type and transformed endpoints on the live map.
function checkWallLayers(imageNode, expected, mode)
    if not (Session.IsHost and File and File.getCampaignFolder and File.openTextFile and File.saveTextFile
        and DB.getParent and DB.export) then return false end
    local folder, record = File.getCampaignFolder(), DB.getParent(imageNode)
    if not folder or folder == "" or not record then return false end
    local field = (DB.getPath(imageNode):match("^[^@]+") or ""):match("([^.]+)$") or "image"
    local function check(xml, name)
        local contents = element(xml, snapshotName) or xml
        local image
        for attributes, value in contents:gmatch("<" .. name .. "(%s+[^>]-)>(.-)</" .. name .. "%s*>") do
            if imageType(attributes) then image = value; break end
        end
        if not image then return false end
        local layers, byId = element(image, "layers") or "", {}
        for layer in layers:gmatch("<layer%f[%s>][^>]*>(.-)</layer%s*>") do
            local info = layerInfo(layer)
            if info.id then byId[info.id] = info end
        end
        for id, band in pairs(expected) do
            local layer = byId[id]
            local geometry = layer and layer.geometry
            local row = geometry and geometry:match("<occluder%f[%s>][^>]*>(.-)</occluder%s*>")
            if not row then return false end
            local moves, visible = flag(row, "allow_move") == true, flag(row, "allow_vision") == true
            if moves ~= (mode == "Sight only") or visible ~= (mode == "Transparent barrier") then return false end
            local data = numbers(element(row, "points") or "")
            local matrices = matricesFor(layer, byId, true)
            if not matrices or not data or #data ~= 4 then return false end
            local function at(i, x, y)
                local ax, ay = data[i], data[i + 1]
                for _, m in ipairs(matrices) do ax, ay = m.a*ax + m.b*ay + m.x, m.c*ax + m.d*ay + m.y end
                local tolerance = math.max(0.75, band.length/128)
                return math.abs(ax - x) <= tolerance and math.abs(-ay - y) <= tolerance
            end
            if not ((at(1, band.x1, band.y1) and at(3, band.x2, band.y2))
                or (at(3, band.x1, band.y1) and at(1, band.x2, band.y2))) then return false end
        end
        return true
    end
    return exportImage(folder .. "/" .. snapshotFile, record, field, check)
end

local function findImage(xml, path)
    -- Match the exact database path, including the image list or reference
    -- branch. Different image lists can reuse the same id-00001 record name.
    local names, depth, matched, content = { "root" }, 0, 0, nil
    for name in path:gmatch("[^.]+") do names[#names + 1] = name end
    for first, close, name, attributes, last in xml:gmatch("()<(/?)([%a_][%w_.-]*)([^>]*)>()") do
        if close == "/" then
            if content and depth == #names and matched == depth then return xml:sub(content, first - 1) end
            depth = depth - 1
            matched = math.min(depth, matched)
        elseif not attributes:match("/%s*$") then
            depth = depth + 1
            if matched == depth - 1 and names[depth] == name then
                matched = depth
                if depth == #names and imageType(attributes) then content = last end
            end
        end
    end
end

local function savedImage(folder, imagePath)
    local path, module = imagePath:match("^([^@]+)@(.+)$")
    local file = "db.xml"
    if module then
        if module:find('[/\\:*?"<>|]') then return end
        file = "moduledb/" .. module .. ".xml"
    end
    local ok, xml = pcall(File.openTextFile, folder .. "/" .. file)
    if not ok or type(xml) ~= "string" then return end
    local image = findImage(xml, path or imagePath)
    if image then return readImage(image, xml) end
end

function capture(imageNode)
    if not (Session and Session.IsHost and DB and File and File.getCampaignFolder and File.openTextFile) then
        return nil, "Map file API unavailable."
    end
    local folder = File.getCampaignFolder()
    if not imageNode or not folder or folder == "" then return nil, "Map record unavailable." end
    local imagePath = DB.getPath(imageNode)
    local field = (imagePath:match("^[^@]+") or ""):match("([^.]+)$") or "image"
    local record = DB.getParent and DB.getParent(imageNode)
    local reason = "Live image export unavailable."
    if record and DB.export and File.saveTextFile then
        local ok, live, detail = pcall(exportImage, folder .. "/" .. snapshotFile, record, field)
        if ok and live then live.source = "live"; return live end
        reason = ok and detail or "Could not export the live image."
        if reason == losOff then return nil, reason end
    end
    -- If the host cannot export the live map, consult only this exact image
    -- field in the saved campaign or saved module overrides. This read-only
    -- fallback can lag current edits and door state, so identify it in the HUD.
    local saved, savedReason = savedImage(folder, imagePath)
    if saved then saved.source, saved.liveError = "saved", reason; return saved end
    return nil, savedReason or reason
end
