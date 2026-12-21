-- The image editor's point selection and Duplicate Selection as Walls are
-- native UI commands. Prefer the occluders imported with Wall Art. Only
-- attempt an image update after a round trip through an isolated record.
local scratchFile = "PF1-Wall-Draw-sight.xml"
local busy
local modes = { Wall = "", ["Sight only"] = "<allow_move />", ["Transparent barrier"] = "<allow_vision />" }

local function element(xml, tag)
    if xml:find("<" .. tag .. "%s*/%s*>") then return "" end
    return xml:match("<" .. tag .. "%f[%s>][^>]*>(.-)</" .. tag .. "%s*>")
end

local function stripOccluders(layer)
    return (layer:gsub("<occluders%f[%s/>][^>]-/%s*>", "")
        :gsub("<occluders%f[%s>][^>]*>.-</occluders%s*>", ""))
end

local function flag(xml, tag)
    local value = element(xml, tag)
    if value then value = value:lower():match("^%s*(.-)%s*$") end
    return value ~= nil and (value == "" or value == "on" or value == "true" or value == "1")
end

local function numbers(text)
    local list = {}
    for item in text:gmatch("[^,%s]+") do
        local value = tonumber(item)
        if not value or value ~= value or math.abs(value) == math.huge then return {} end
        list[#list + 1] = value
    end
    return list
end

local function indexLayers(image)
    local layers = {}
    local contents = element(image, "layers") or ""
    for layer in contents:gmatch("<layer%f[%s>][^>]*>.-</layer%s*>") do
        local attributes = stripOccluders(layer)
        local id = tonumber(element(attributes, "id"))
        if id then layers[id] = { xml = layer, fields = attributes, parent = tonumber(element(attributes, "parentid")) } end
    end
    return layers
end

local function matrix(fields)
    local value = element(fields, "matrix")
    if not value then
        local defaults = { position = 0, offset = 0, scale = 1, rotation = 0, angle = 0,
            x = 0, y = 0, offsetx = 0, offsety = 0, scalex = 1, scaley = 1 }
        for tag, default in pairs(defaults) do
            local text = element(fields, tag)
            if text then
                local parsed = numbers(text)
                if #parsed == 0 then return end
                for _, n in ipairs(parsed) do if n ~= default then return end end
            end
        end
        return { 1, 0, 0, 1, 0, 0 }
    end
    local m = numbers(value)
    if #m ~= 16 or m[4] ~= 0 or m[8] ~= 0 or m[12] ~= 0 or m[16] ~= 1 then return end
    return { m[1], m[5], m[2], m[6], m[13], m[14] }
end

local function imageTransform(layers, id, worldCoordinates)
    local a, b, c, d, x, y = 1, 0, 0, 1, 0, 0
    local layer, seen = layers[id], {}
    while layer do
        if seen[layer] or flag(layer.fields, "disablewalls") or flag(layer.fields, "disable_walls")
            or element(layer.fields, "usewalls") == "off" then return end
        seen[layer] = true
        if not worldCoordinates then
            local m = matrix(layer.fields)
            if not m then return end
            a, b, c, d, x, y = m[1]*a + m[2]*c, m[1]*b + m[2]*d, m[3]*a + m[4]*c, m[3]*b + m[4]*d,
                m[1]*x + m[2]*y + m[5], m[3]*x + m[4]*y + m[6]
        end
        layer = layers[layer.parent]
    end
    local determinant = a*d - b*c
    if math.abs(determinant) < 1e-9 then return end
    -- Image-layer matrices are Y-up. Paint points and tokens use Y down.
    return function(px, py)
        local dx, dy = px - x, -py - y
        return (d*dx - b*dy)/determinant, (a*dy - c*dx)/determinant
    end, function(px, py)
        return a*px + b*py + x, -(c*px + d*py + y)
    end
end

local function occluders(runs, toLayer, mode)
    local parts = { "<occluders>" }
    for i, run in ipairs(runs) do
        local x1, y1 = toLayer(run.x1, run.y1)
        local x2, y2 = toLayer(run.x2, run.y2)
        parts[#parts + 1] = string.format("<occluder><id>%d</id><points>%.6f,%.6f,%.6f,%.6f</points>%s</occluder>",
            i - 1, x1, y1, x2, y2, modes[mode])
    end
    parts[#parts + 1] = "</occluders>"
    return table.concat(parts)
end

local function at(ax, ay, bx, by)
    return math.abs(ax - bx) <= 0.25 and math.abs(ay - by) <= 0.25
end

local function matches(layers, id, runs, mode, worldCoordinates)
    local layer = layers[id]
    local _, toMap = imageTransform(layers, id, worldCoordinates)
    if not layer or not toMap then return false end
    local count = 0
    for row in (element(layer.xml, "occluders") or ""):gmatch("<occluder%f[%s>][^>]*>(.-)</occluder%s*>") do
        count = count + 1
        local run = runs[count]
        if not run or flag(row, "closed") or flag(row, "closedpolygon") or flag(row, "disabled")
            or flag(row, "open") or flag(row, "toggleable")
            or flag(row, "allow_move") ~= (mode == "Sight only")
            or flag(row, "allow_vision") ~= (mode == "Transparent barrier") then return false end
        local p = numbers(element(row, "points") or "")
        if #p ~= 4 then return false end
        local x1, y1 = toMap(p[1], p[2])
        local x2, y2 = toMap(p[3], p[4])
        if not ((at(x1, y1, run.x1, run.y1) and at(x2, y2, run.x2, run.y2))
            or (at(x1, y1, run.x2, run.y2) and at(x2, y2, run.x1, run.y1))) then return false end
    end
    return count == #runs
end

local function replaceLayer(image, layer, replacement)
    local from, to = image:find(layer.xml, 1, true)
    return image:sub(1, from - 1) .. replacement .. image:sub(to + 1)
end

local function comparable(xml)
    return (xml:gsub(">%s+<", "><"):match("^%s*(.-)%s*$"))
end

local function empty(text)
    return not text or text:gsub("^\239\187\191", ""):match("^%s*$") ~= nil
end

local function readExport(filename, source, field)
    File.saveTextFile(filename, "")
    if not empty(File.openTextFile(filename)) then return nil, "Cannot clear LoS file" end
    local ok, result = pcall(DB.export, filename, source, "pf1wd_snapshot")
    if not ok then
        if Debug and Debug.console then Debug.console("Wall Draw LoS - DB.export", result) end
        return nil, "Map export API error"
    end
    if result == false then return nil, "Map export refused" end
    local export = File.openTextFile(filename)
    if empty(export) then return nil, "Empty map export" end
    local root = export:match("<root%f[%s>][^>]*>")
    if not root then return nil, "Invalid map export" end
    local tag = field:gsub("([^%w_])", "%%%1")
    for opening, attributes, value, closing in export:gmatch("(<" .. tag .. "(%s+[^>]-)>)(.-)(</" .. tag .. "%s*>)") do
        if attributes:find("%f[%w]type%s*=%s*['\"]image['\"]") then
            return { root = root, opening = opening, value = value, closing = closing }
        end
    end
    return nil, "Image missing in export"
end

local function imageExport(filename, record, field)
    local snapshot, reason = readExport(filename, DB.getPath(record), field)
    if snapshot or reason == "Cannot clear LoS file" then return snapshot, reason end
    -- Spell Targeting passes the live node. Keep the module qualifier on
    -- the record, even when a campaign image has the same numeric ID.
    local retry, retryReason = readExport(filename, record, field)
    if not retry and Debug and Debug.console then
        Debug.console("Wall Draw LoS - export by path", reason, "by node", retryReason)
    end
    return retry, reason
end

local function importImage(filename, record, field, imageValue)
    local text = field.root .. field.opening .. imageValue .. field.closing .. "</root>"
    File.saveTextFile(filename, text)
    local saved = File.openTextFile(filename)
    if not saved or saved:gsub("^\239\187\191", ""):gsub("\r\n", "\n"):gsub("%s+$", "")
        ~= text:gsub("\r\n", "\n") then return false end
    return DB.import(filename, DB.getPath(record)) ~= false
end

function available()
    return not busy and Session.IsHost and DB.export and DB.getPath and DB.getParent
        and File and File.getCampaignFolder and File.saveTextFile and File.openTextFile
end

function isBusy()
    return busy == true
end

-- Both placement and removal need the live image, including module overrides.
-- With no runs this is a read-only check of a single batch of deleted IDs.
local function inspect(map, ids, runs, mode)
    if not available() then return false, "LoS API unavailable" end
    local folder, record = File.getCampaignFolder(), DB.getParent(map)
    -- image.id-00010.image@Module has an <image> field in the export.
    local path = DB.getPath(map)
    local field = (path:match("^[^@]+") or ""):match("([^.]+)$")
    if not record or not field or not folder or folder == "" then return false, "Map unavailable" end
    local filename = folder .. "/" .. scratchFile
    if not empty(File.openTextFile(filename)) then return false, "LoS file in use" end
    busy = true
    local original, stage, copy, attempted, retrySingle
    local reason = "LoS file API error"
    local ok, applied = pcall(function()
        local snapshot, failure = imageExport(filename, record, field)
        if not snapshot then
            reason = failure
            if not path:find("@", 1, true) or not DB.createChildAndCopy or not DB.deleteNode
                or failure == "Cannot clear LoS file" then return false end
            -- A module record may not export directly. Use a temporary
            -- campaign copy only to verify layers already placed by FG.
            local root = DB.findNode("pf1walldraw")
            if not root then return false end
            copy = DB.createChildAndCopy(root, record)
            if not copy then return false end
            snapshot = imageExport(filename, copy, field)
            if not snapshot then return false end
        end
        original = snapshot
        local layers = indexLayers(original.value)
        if not runs then
            if not next(layers) then reason = "No layers in export"; return false end
            local remaining = {}
            for _, id in ipairs(ids) do
                if layers[id] then remaining[#remaining + 1] = id end
            end
            return remaining
        end
        reason = "Unknown map format"
        local major, minor = original.root:match("%f[%w]version%s*=%s*['\"](%d+)%.(%d+)")
        -- Before 4.6, FG exported occluders in world coordinates. We can
        -- verify these assets, but only rewrite known layer-local formats.
        local legacy = major and (tonumber(major) < 4 or (tonumber(major) == 4 and tonumber(minor) < 6))
        if #ids == #runs then
            local verified = true
            for i, layerId in ipairs(ids) do
                if not matches(layers, layerId, { runs[i] }, mode, legacy) then verified = false; break end
            end
            if verified then return true end
        end
        -- Copying an image can omit live data such as linked tokens.
        -- Never import a copy or a saved moduledb file over the live map.
        if copy then reason = "Module LoS unverified"; return false end
        if not major or legacy then return false end
        if #ids ~= 1 then
            reason, retrySingle = "Asset LoS mismatch", true
            return false
        end
        reason = "Map import unavailable"
        if not DB.import or not DB.createChild or not DB.deleteNode or (DB.isReadOnly and DB.isReadOnly(map)) then
            return false
        end
        local root = DB.findNode("pf1walldraw")
        if not root then return false end
        reason = "LoS layer unavailable"
        local id = ids[1]
        local layer = layers[id]
        local kind = layer and element(layer.fields, "type")
        if kind ~= "image" and kind ~= "paint" then return false end
        local toLayer = imageTransform(layers, id)
        if not toLayer then return false end
        local unstamped = comparable(replaceLayer(original.value, layer, layer.fields))
        local changedLayer = layer.fields:gsub("</layer%s*>$", function(close)
            return occluders(runs, toLayer, mode) .. close
        end)
        local updated = replaceLayer(original.value, layer, changedLayer)
        local function verify(snapshot)
            if not snapshot then return false end
            local exportedLayers = indexLayers(snapshot.value)
            local added = exportedLayers[id]
            return added and comparable(replaceLayer(snapshot.value, added, added.fields)) == unstamped
                and matches(exportedLayers, id, runs, mode)
        end
        reason = "LoS staging failed"
        stage = DB.createChild(root)
        if not stage or not importImage(filename, stage, original, updated) then return false end
        reason = "LoS staging mismatch"
        if not verify(imageExport(filename, stage, field)) then return false end
        reason = "Map changed during export"
        local current = imageExport(filename, record, field)
        if not current or comparable(current.value) ~= comparable(original.value) then return false end
        reason = "LoS update failed"
        attempted = true
        return importImage(filename, record, original, updated) and verify(imageExport(filename, record, field))
    end)
    if attempted and not (ok and applied) then
        pcall(function()
            local current = imageExport(filename, record, field)
            if not current or comparable(current.value) ~= comparable(original.value) then
                importImage(filename, record, original, original.value)
            end
        end)
    end
    if stage then pcall(DB.deleteNode, stage) end
    if copy then pcall(DB.deleteNode, copy) end
    pcall(File.saveTextFile, filename, "")
    busy = nil
    if ok and applied then return applied end
    if not ok and Debug and Debug.console then Debug.console("Wall Draw LoS - " .. reason, applied) end
    return false, reason, retrySingle
end

function remaining(map, ids)
    return inspect(map, ids)
end

-- Several IDs mean one asset per straight run. A single layer can also
-- hold the entire wall when the engine omits or misaligns asset metadata.
function write(map, ids, runs, mode)
    if not runs or not modes[mode] then return false, "LoS API unavailable" end
    if type(ids) == "number" then ids = { ids } end
    return inspect(map, ids, runs, mode)
end
