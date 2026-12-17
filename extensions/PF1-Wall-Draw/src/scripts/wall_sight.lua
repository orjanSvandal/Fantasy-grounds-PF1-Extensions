-- The image editor's point selection and Duplicate Selection as Walls are
-- native UI commands. Write the equivalent open occluders to a layer created
-- by Image.addLayer, after checking a round trip through an isolated record.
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

local function imageTransform(layers, id)
    local a, b, c, d, x, y = 1, 0, 0, 1, 0, 0
    local layer, seen = layers[id], {}
    while layer do
        if seen[layer] or flag(layer.fields, "disablewalls") or flag(layer.fields, "disable_walls")
            or element(layer.fields, "usewalls") == "off" then return end
        seen[layer] = true
        local m = matrix(layer.fields)
        if not m then return end
        a, b, c, d, x, y = m[1]*a + m[2]*c, m[1]*b + m[2]*d, m[3]*a + m[4]*c, m[3]*b + m[4]*d,
            m[1]*x + m[2]*y + m[5], m[3]*x + m[4]*y + m[6]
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

local function matches(layer, runs, toMap, mode)
    local count = 0
    for row in (element(layer.xml, "occluders") or ""):gmatch("<occluder%f[%s>][^>]*>(.-)</occluder%s*>") do
        count = count + 1
        local run = runs[count]
        if not run or flag(row, "closed") or flag(row, "closedpolygon")
            or flag(row, "allow_move") ~= (mode == "Sight only")
            or flag(row, "allow_vision") ~= (mode == "Transparent barrier") then return false end
        local p = numbers(element(row, "points") or "")
        if #p ~= 4 then return false end
        local x1, y1 = toMap(p[1], p[2])
        local x2, y2 = toMap(p[3], p[4])
        if math.abs(x1 - run.x1) > 0.25 or math.abs(y1 - run.y1) > 0.25
            or math.abs(x2 - run.x2) > 0.25 or math.abs(y2 - run.y2) > 0.25 then return false end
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

local function imageExport(filename, record, field)
    File.saveTextFile(filename, "")
    if not empty(File.openTextFile(filename)) then return end
    if DB.export(filename, record) == false then return end
    local export = File.openTextFile(filename)
    if not export then return end
    local root = export:match("<root%f[%s>][^>]*>")
    local tag = field:gsub("([^%w_])", "%%%1")
    for opening, attributes, value, closing in export:gmatch("(<" .. tag .. "(%s+[^>]-)>)(.-)(</" .. tag .. "%s*>)") do
        if root and attributes:find("%f[%w]type%s*=%s*['\"]image['\"]") then
            return { root = root, opening = opening, value = value, closing = closing }
        end
    end
end

local function importImage(filename, record, field, imageValue)
    local text = field.root .. field.opening .. imageValue .. field.closing .. "</root>"
    File.saveTextFile(filename, text)
    if File.openTextFile(filename) ~= text then return false end
    return DB.import(filename, record) ~= false
end

function available()
    return not busy and Session.IsHost and DB.export and DB.import and DB.getName and DB.getParent
        and DB.createChild and DB.deleteNode and File and File.getCampaignFolder and File.saveTextFile and File.openTextFile
end

function write(map, id, runs, mode)
    if not available() or not modes[mode] or (DB.isReadOnly and DB.isReadOnly(map)) then return false end
    local folder, record, field = File.getCampaignFolder(), DB.getParent(map), DB.getName(map)
    local root = DB.findNode("pf1walldraw")
    if not root or not record or not field or not folder or folder == "" then return false end
    local filename = folder .. "/" .. scratchFile
    if not empty(File.openTextFile(filename)) then return false end
    busy = true
    local original, stage, attempted
    local ok, applied = pcall(function()
        original = imageExport(filename, record, field)
        if not original then return false end
        local major, minor = original.root:match("%f[%w]version%s*=%s*['\"](%d+)%.(%d+)")
        if not major or tonumber(major) < 4 or (tonumber(major) == 4 and tonumber(minor) < 6) then return false end
        local layers = indexLayers(original.value)
        local layer = layers[id]
        if not layer or element(layer.fields, "type") ~= "image" then return false end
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
            local _, toMap = imageTransform(exportedLayers, id)
            return added and toMap and comparable(replaceLayer(snapshot.value, added, added.fields)) == unstamped
                and matches(added, runs, toMap, mode)
        end
        stage = DB.createChild(root)
        if not stage or not importImage(filename, stage, original, updated)
            or not verify(imageExport(filename, stage, field)) then return false end
        local current = imageExport(filename, record, field)
        if not current or comparable(current.value) ~= comparable(original.value) then return false end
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
    pcall(File.saveTextFile, filename, "")
    busy = nil
    return ok and applied == true
end
