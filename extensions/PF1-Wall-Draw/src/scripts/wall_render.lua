-- The wall record owns its artwork layer. Fantasy Grounds draws and shares
-- that layer with the image, including after a map is closed and reopened.
local materials = {
    stone = { base = "#FF493D33", blocks = { "#FFC5B59D", "#FF9C8A77", "#FFB2A28D", "#FFD2C4B2" } },
    bone = { base = "#FF57473A", blocks = { "#FFEDE3C8", "#FFD5C3A1", "#FFF8F0DD" } },
    metal = { base = "#FF322F36", blocks = { "#FFABB4BF", "#FF78838E", "#FFC7CFD5" } },
    ice = { base = "#FF3579A5", blocks = { "#FF97E7FA", "#FFC5F3FF", "#FF6FB6E1" } },
    plants = { base = "#FF40351D", blocks = { "#FFA2AF58", "#FF6C883E", "#FF88984D" } },
    force = { base = "#DC1C51A1", body = "#BA37C4FF", center = "#FFF0FDFF" },
    fire = { base = "#F9AD311D", body = "#F8F87419", center = "#FFFFD267" },
}

local artPack = "PF1 Wall Art"
local textures = {
    stone = "stone", iron = "iron", clockwork = "clockwork", bone = "bone", ice = "ice", brine = "brine",
    thorns = "thorns", lava = "lava", rampart = "rampart", flesh = "flesh", rubble = "rubble", holy_ice = "holy_ice",
    fire = "fire", force = "force", light = "light", split = "split", silver = "silver", mist = "mist", nausea = "nausea",
    sound = "sound", suppression = "suppression", blindness = "blindness", ectoplasm = "ectoplasm", blades = "blades",
    night = "night", wind = "wind", scintillating = "scintillating", prismatic = "prismatic",
    shield = "stone", earth = "rubble", campfire = "fire", illusion = "stone", unholy_ice = "ice", augmenting = "force",
}
local tints = { shield = "FFC9E0FF", earth = "FFF1CE9F", campfire = "FFFFAA66", illusion = "94C3B4FF",
    unholy_ice = "FFD994F9", augmenting = "A6D5FF91", wind = "A9DDF2FF", silver = "CDFFFFFF",
    mist = "BBDDE6FF", nausea = "CAFFFFFF", sound = "B8EEFFFF", blindness = "C7FFFFFF",
    force = "D8FFFFFF", scintillating = "CAFFFFFF", suppression = "D0FFFFFF" }
local palettes = { iron = "metal", clockwork = "metal", silver = "force", holy_ice = "ice", unholy_ice = "ice",
    brine = "ice", lava = "fire", campfire = "fire", thorns = "plants", nausea = "plants", ectoplasm = "plants",
    blades = "metal", night = "metal", flesh = "bone", light = "force", split = "force", mist = "ice", wind = "ice",
    augmenting = "force", sound = "force", blindness = "force", prismatic = "force", suppression = "force",
    scintillating = "force" }
local function availableArt(file)
    if not file then return end
    local asset = "images/walls/" .. file .. "@" .. artPack
    if Module and Module.getModuleInfo then
        local ok, module = pcall(Module.getModuleInfo, artPack)
        if ok and module then return asset end
    end
    -- Image Assets modules may be visible in Assets without a library entry.
    if Interface and Interface.getAssetSize then
        local ok, w, h = pcall(Interface.getAssetSize, asset)
        if ok and w and h and w > 0 and h > 0 then return asset end
    end
end

function erase(map, layer)
    if layer < 0 then return true end
    -- Use the full image path just like CoreRPG's death marker cleanup.
    local ok, result = pcall(Image.deleteLayer, DB.getPath(map), layer)
    if not ok then ok, result = pcall(Image.deleteLayer, map, layer) end
    return ok and result ~= false
end

local function strokeAdded(result)
    return result and (type(result) ~= "number" or result >= 0)
end

local function fillPolygon(map, layer, path, color)
    -- Closed fills work even when no image brush is available.
    path[#path + 1] = { x = path[1].x, y = path[1].y }
    local id = Image.addLayerPaintStroke(map, layer, { path = path, fill = { color = color } })
    return strokeAdded(id)
end

local function fillBand(map, layer, band, from, to, width, color, offset)
    local dx, dy = band.x2 - band.x1, band.y2 - band.y1
    local length = math.sqrt(dx*dx + dy*dy)
    if length < 0.000001 then return true end
    local nx, ny = -dy/length, dx/length
    local ox, oy = nx*width/2, ny*width/2
    local tx, ty = nx*(offset or 0), ny*(offset or 0)
    local x1, y1 = band.x1 + dx*from + tx, band.y1 + dy*from + ty
    local x2, y2 = band.x1 + dx*to + tx, band.y1 + dy*to + ty
    return fillPolygon(map, layer, { { x = x1 + ox, y = y1 + oy }, { x = x2 + ox, y = y2 + oy },
        { x = x2 - ox, y = y2 - oy }, { x = x1 - ox, y = y1 - oy } }, color)
end

local function layerTransform(band, length, width, grid, asset, tint)
    -- Positions are in map pixels (Y down), but stamp angles rotate in
    -- Fantasy Grounds' Y-up convention. Otherwise diagonals are mirrored.
    local dx, dy = band.x2 - band.x1, band.y1 - band.y2
    local angle = dx == 0 and (dy > 0 and 90 or 270)
        or (math.deg(math.atan(dy/dx)) + (dx < 0 and 180 or 0)) % 360
    -- The artwork is a horizontal strip. Stamps use map-pixel centers and
    -- width and height measured in grid squares.
    return {
        asset = asset, x = (band.x1 + band.x2)/2, y = (band.y1 + band.y2)/2,
        w = length/grid, h = width/grid, angle = angle, color = tint,
    }
end

local function stampBand(mapPath, layer, band, length, width, grid, asset, tint)
    if length < 0.000001 then return true end
    local data = layerTransform(band, length, width, grid, asset, tint or "FFFFFFFF")
    local ok, result = pcall(Image.addLayerPaintStamp, mapPath, layer, data)
    return ok and result ~= false and (type(result) ~= "number" or result >= 0)
end

-- Each entry gives a fragment's along-wall and outward positions followed by
-- its half length and depth. Fixed offsets keep debris stable across redraws.
local fragments = {
    { -0.29, -0.16, 0.090, 0.071 }, { -0.04, -0.20, 0.133, 0.081 },
    {  0.28, -0.09, 0.060, 0.045 }, { -0.32,  0.13, 0.072, 0.055 },
    { -0.08,  0.25, 0.055, 0.039 }, {  0.17,  0.15, 0.116, 0.083 },
}

local function paintDebris(map, layer, band, size, width, grid, material)
    local column = band.column
    local dx, dy = band.x2 - band.x1, band.y2 - band.y1
    local along = size
    if column.points then
        local a, b = column.points[1], column.points[#column.points]
        local chord = math.sqrt((b.x - a.x)^2 + (b.y - a.y)^2)
        if chord > 0.000001 then dx, dy, along = b.x - a.x, b.y - a.y, math.min(size, chord) end
    end
    local length = math.sqrt(dx^2 + dy^2)
    if length < 0.000001 then return true end
    local ux, uy = dx/length, dy/length
    local across = math.min(grid, size)
    local colors = material.blocks or { material.body, material.center }
    local function point(x, y)
        return { x = column.x + x*ux - y*uy, y = column.y + x*uy + y*ux }
    end
    for i, fragment in ipairs(fragments) do
        local x = fragment[1]*along
        -- Keep all vertices past the edge of the old wall footprint so
        -- the entire lane through a breached base remains free of paint.
        local edge = fragment[2] < 0 and -width/2 or width/2
        local y = edge + fragment[2]*across
        local radius, depth = fragment[3]*along, fragment[4]*across
        local back, crown = point(x - radius, y), point(x - 0.17*radius, y - depth)
        local tip, foot = point(x + radius, y - 0.35*depth), point(x + 0.49*radius, y + depth)
        local chip, face = point(x - 0.61*radius, y + 0.59*depth), point(x + 0.10*radius, y + 0.28*depth)
        local light = colors[(i - 1) % #colors + 1]
        if not fillPolygon(map, layer, { back, crown, tip, foot, chip }, material.base)
            or not fillPolygon(map, layer, { back, crown, tip, face }, light) then return false end
    end
    return true
end

local function paint(map, layer, bands, size, width, material, grid, asset, tint)
    local masonry = material.blocks
    local mapPath = asset and DB.getPath(map)
    local debris = {}
    for index, band in ipairs(bands) do
        local column = band.column
        if column.breached and not debris[column] then
            if not paintDebris(map, layer, band, size, width, grid, material) then return false end
            debris[column] = true
        end
        if column.baseIntact then
            local dx, dy = band.x2 - band.x1, band.y2 - band.y1
            local length = math.sqrt(dx*dx + dy*dy)
            local pieces = math.max(1, math.floor(4*length/size + 0.5))
            -- Keep a visible base coat under the transparent edge of the art.
            if not fillBand(map, layer, band, 0, 1, width, material.base) then return false end
            if not (asset and stampBand(mapPath, layer, band, length, width, grid, asset, tint)) then
                if masonry then
                    for course = 0, 1 do
                        for i = 0, pieces + course - 1 do
                            local from = math.max(0, (i - 0.5*course + 0.065)/pieces)
                            local to = math.min(1, (i - 0.5*course + 0.935)/pieces)
                            local color = masonry[(i + index + course - 1) % #masonry + 1]
                            if not fillBand(map, layer, band, from, to, width*0.40, color, (course - 0.5)*width*0.46) then
                                return false
                            end
                        end
                    end
                elseif not fillBand(map, layer, band, 0, 1, width*0.76, material.body)
                    or not fillBand(map, layer, band, 0, 1, width*0.17, material.center) then return false end
            end
        end
    end
    return true
end

function redraw(map, previous, name, columns, size, grid, thickness, style, mapThickness)
    if size <= 0 or grid <= 0 then return nil, "The saved wall has no usable map scale." end
    local bands = PF1WallDrawGeometry.sectionBands(columns, size)
    if #bands == 0 then
        if erase(map, previous) then return -1 end
        return nil, "Could not clear the wall graphics."
    end
    local units = Image.getDistanceBaseUnits and Image.getDistanceBaseUnits(map)
    if not units or units <= 0 then units = 5 end
    -- Spell records use inches and manual walls use the map's distance unit.
    local thicknessUnits = PF1WallDrawProfiles.displayThickness(thickness)/(mapThickness and 1 or 12)
    local width = math.max(0.30, thicknessUnits/units)*grid
    local opened, layer = pcall(Image.addLayer, map, "paint", { name = name })
    if not opened or type(layer) ~= "number" or layer < 0 then return nil, "Fantasy Grounds could not add a wall paint layer." end
    local texture = textures[style] and (textures[style] .. "_wall_v2.png")
    local asset = Image.addLayerPaintStamp and availableArt(texture)
    local ok, drawn = pcall(paint, map, layer, bands, size, width, materials[palettes[style] or style] or materials.stone,
        grid, asset, tints[style])
    if not ok or not drawn or not erase(map, previous) then
        erase(map, layer)
        return nil, "Could not update the wall graphics. Try Redraw."
    end
    return layer
end

-- These endpoints follow the centre of the placed wall artwork. Keep each
-- straight run independent so the editor cannot close a bend across its ends.
function sightRuns(columns, size)
    local runs, previous = {}, nil
    for _, band in ipairs(PF1WallDrawGeometry.sectionBands(columns, size)) do
        if not band.column.baseIntact then
            previous = nil
        else
            local dx, dy = band.x2 - band.x1, band.y2 - band.y1
            if dx*dx + dy*dy > 1e-12 then
                local extend = false
                if previous and (previous.x2 - band.x1)^2 + (previous.y2 - band.y1)^2 <= 1e-12 then
                    local ax, ay = previous.x2 - previous.x1, previous.y2 - previous.y1
                    extend = (ax*dy - ay*dx)^2 <= 1e-10*(ax*ax + ay*ay) and ax*dx + ay*dy > 0
                end
                if extend then
                    previous.x2, previous.y2 = band.x2, band.y2
                else
                    previous = { x1 = band.x1, y1 = band.y1, x2 = band.x2, y2 = band.y2 }
                    runs[#runs + 1] = previous
                end
            end
        end
    end
    return runs
end

local function paintWallPoints(map, layer, runs)
    local stroke = { asset = availableArt("force_wall_strip.png"), w = 0.04, h = 0.04, color = "#CFE6BF5C" }
    for _, run in ipairs(runs) do
        local path = { { x = run.x1, y = run.y1 }, { x = run.x2, y = run.y2 } }
        local id = Image.addLayerPaintStroke(map, layer, { path = path, stroke = stroke })
        if not strokeAdded(id) then return false end
    end
    return true
end

function wallPointsLayer(map, name, runs)
    local opened, layer = pcall(Image.addLayer, map, "paint", { name = name })
    if not opened or type(layer) ~= "number" or layer < 0 then return nil end
    local ok, drawn = pcall(paintWallPoints, map, layer, runs)
    if not ok or not drawn then
        erase(map, layer)
        return nil
    end
    return layer
end

function eraseSight(map, ids)
    if #ids == 0 then return {} end
    local remaining, removed = {}, {}
    for i = #ids, 1, -1 do
        local id = ids[i]
        if removed[id] == nil then
            removed[id] = erase(map, id)
            if not removed[id] then remaining[#remaining + 1] = id end
        end
    end
    -- A successful call alone does not guarantee an empty layer list.
    -- Never drop a failed ID on the strength of a partial module copy.
    local ok, present, reason = pcall(PF1WallDrawSight.remaining, map, ids)
    if ok and present then
        for _, id in ipairs(present) do
            if removed[id] then
                remaining[#remaining + 1] = id
                removed[id] = false
            end
        end
    elseif Debug and Debug.console then
        Debug.console("Wall Draw LoS - cleanup check unavailable", reason or present)
    end
    return remaining
end

-- Deletion can leave the open image blocking movement even after the
-- exported layers are clean. Try the image insertion step of a redraw,
-- using one pixel of ordinary artwork with no occluders.
function refreshClearedSight(map, point, grid)
    local asset = availableArt("stone_wall_v2.png")
    if not asset or not point or grid <= 0 then return {} end
    local ok, id = pcall(Image.addLayer, map, "image", {
        name = "Wall Draw - refresh", asset = asset, x = point.x, y = point.y,
        w = 1/grid, h = 1/grid, angle = 0, color = "00FFFFFF",
    })
    if not ok or type(id) ~= "number" or id < 0 then
        if Debug and Debug.console then Debug.console("Wall Draw LoS - refresh layer unavailable", id) end
        return {}
    end
    return eraseSight(map, { id })
end

local sightArt = { Wall = "los_wall.png", ["Sight only"] = "los_sight.png", ["Transparent barrier"] = "los_window.png" }

function nativeSight(map, name, runs, grid, mode)
    if not PF1WallDrawSight.available() then return nil, nil, "LoS API unavailable" end
    local asset = availableArt(sightArt[mode])
    local ids = {}
    local function add(kind, data)
        data.name = name
        local ok, id = pcall(Image.addLayer, map, kind, data)
        if not ok or type(id) ~= "number" or id < 0 then return false end
        ids[#ids + 1] = id
        return true
    end
    if asset then
        -- Each transparent 128px tile has one horizontal, full-width
        -- occluder. Align it with the same centre and angle as the art.
        for _, run in ipairs(runs) do
            local length = math.sqrt((run.x2 - run.x1)^2 + (run.y2 - run.y1)^2)
            if not add("image", layerTransform(run, length, 128, grid, asset)) then break end
        end
    end
    if #ids == 0 and not add("paint", {}) then return nil, nil, "LoS layer unavailable" end
    if #ids > 1 then
        if #ids == #runs then
            local ok, verified, reason, retrySingle = pcall(PF1WallDrawSight.write, map, ids, runs, mode)
            if ok and verified then return ids end
            if not retrySingle then return nil, eraseSight(map, ids), reason or "LoS API error" end
        end
        -- Some builds ignore image scaling, rotation or sidecar XML.
        -- Reuse just the first layer for the verified single-layer update.
        local first = table.remove(ids, 1)
        local remaining = eraseSight(map, ids)
        if #remaining > 0 then
            if #eraseSight(map, { first }) > 0 then remaining[#remaining + 1] = first end
            return nil, remaining, "LoS cleanup failed"
        end
        ids = { first }
    end
    local ok, verified, reason = pcall(PF1WallDrawSight.write, map, ids, runs, mode)
    if ok and verified then return ids end
    return nil, eraseSight(map, ids), reason or "LoS API error"
end
