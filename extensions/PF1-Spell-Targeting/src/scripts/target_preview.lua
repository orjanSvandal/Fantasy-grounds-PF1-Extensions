-- Placement widgets live on the local map input control. The passive hover
-- ring uses the same renderer with the image as its widget container.
local sShadow = "#EF111C24"
local sRangeColor = "#FF87C8FF"
local sHeightColor = "#FF93BFFD"
local sOriginColor = "#FFFFD783"
local sLoadedWall = "#FFDB91FF"
local sFarthestColor = "#FFE2B8FF"
local sWarningColor = "#FFFF9676"
local sCubeGround = "#FF61D88C"
local sCubeAbove = "#FFC9F5A6"
local sCubeBelow = "#FF3E9C62"
local sVolumeGuide = "#A084ADC3"
local tFigureColors = { "#FFFF9DC8", "#FFACC2FF", "#FF8DD9FF", "#FFFFA489", "#FFDEB0FF", "#FF8DE6AD" }
local tFootprint = { { -1, -1 }, { 1, -1 }, { 1, 1 }, { -1, 1 } }

-- Viewpoint coordinates, tokens and grid sizes stay in image pixels.
-- Mouse callbacks, control dimensions and widget bounds share local UI units.
-- Convert the zoom once at this boundary, including for passive range rings.
local function uiScale()
    local raw = Interface and Interface.getUIScale and Interface.getUIScale()
    local scale = tonumber(raw)
    if not scale or not (scale > 0 and scale < math.huge) then return 1, raw end
    -- Accept either /scaleui percentages (50..200) or a normalized ratio.
    if scale >= 50 then scale = scale / 100 end
    return scale, raw
end

function view(image, input)
    local x, y, zoom = image.getViewpoint()
    local w, h = input.getSize()
    if not x or not y or not zoom or zoom <= 0 or not w or not h or w <= 0 or h <= 0 then return end
    local scale, raw = uiScale()
    return { x = x, y = y, zoom = zoom / scale, nativeZoom = zoom, w = w, h = h, rawScale = raw }
end

function toMap(camera, x, y)
    return { x = camera.x + (x - camera.w/2)/camera.zoom, y = camera.y + (y - camera.h/2)/camera.zoom }
end

function toScreen(camera, point)
    return (point.x - camera.x)*camera.zoom + camera.w/2, (point.y - camera.y)*camera.zoom + camera.h/2
end

-- Local, opt-in samples only. Clicking the caster centre off-axis gives
-- an independent reference for checking the projected position in FGU.
local diagnostics = false
function onInit()
    if not Comm or not Comm.registerSlashHandler then return end
    Comm.registerSlashHandler("pf1atscale", function(_, args)
        local mode = (args or ""):lower():match("^%s*(.-)%s*$")
        if mode == "on" or mode == "off" then diagnostics = mode == "on" end
        Comm.addChatMessage({ font = "systemfont", text = "Spell Targeting coordinate logging "
            .. (diagnostics and "on" or "off") .. " (/pf1atscale on|off)" })
    end, "on|off")
end

function logClick(state)
    if not diagnostics or not Debug or not Debug.console then return end
    local c, source, cursor = state.camera, state.source, state.cursor
    local x, y = toScreen(c, source)
    Debug.console(string.format("PF1AT scale=%s zoom=%.5f uiZoom=%.5f view=(%.2f,%.2f) control=%gx%g "
        .. "grid=%g gridUI=%.2f offset=(%g,%g) clickUI=(%.2f,%.2f) clickMap=(%.2f,%.2f) "
        .. "sourceMap=(%.2f,%.2f) sourceUI=(%.2f,%.2f)",
        tostring(c.rawScale or "unavailable"), c.nativeZoom, c.zoom, c.x, c.y, c.w, c.h,
        state.grid, state.grid*c.zoom, state.offsetX, state.offsetY, state.pointerX, state.pointerY,
        cursor.x, cursor.y, source.x, source.y, x, y))
end

local function arrowhead(state, x, y, dx, dy, color, size, width)
    local length = math.sqrt(dx^2 + dy^2)
    if length < 1 then return end
    local ux, uy = dx/length, dy/length
    local bx, by, wing = x - size*ux, y - size*uy, size*0.53
    PF1SpellTargetGraphics.line(state, bx - wing*uy, by + wing*ux, x, y, color, width)
    PF1SpellTargetGraphics.line(state, bx + wing*uy, by - wing*ux, x, y, color, width)
end

local function stroke(state, points, color, width)
    local lx, ly = toScreen(state.camera, points[#points])
    for _, point in ipairs(points) do
        local x, y = toScreen(state.camera, point)
        PF1SpellTargetGraphics.line(state, lx, ly, x, y, color, width)
        lx, ly = x, y
    end
end

local function outline(state, points, color)
    stroke(state, points, sShadow, 8)
    stroke(state, points, color, 4)
end

local function circlePoints(state, origin, radius)
    local count = math.min(96, math.max(16, math.ceil(2*math.pi*radius*state.camera.zoom/12)))
    local points = {}
    for i = 0, count - 1 do
        local a = i*2*math.pi/count
        points[#points + 1] = { x = origin.x + radius*math.cos(a), y = origin.y + radius*math.sin(a) }
    end
    return points
end

local function circleFits(state, origin, radius)
    local x, y = toScreen(state.camera, origin)
    local r = radius*state.camera.zoom
    return r >= 45 and x - r >= 0 and y - r >= 0 and x + r <= state.camera.w and y + r <= state.camera.h
end

local function circleOutline(state, origin, radius, color)
    local x, y = toScreen(state.camera, origin)
    local r = radius*state.camera.zoom
    PF1SpellTargetGraphics.ring(state, x, y, r, sShadow, 8)
    PF1SpellTargetGraphics.ring(state, x, y, r, color, 4)
end

local function disk(state, origin, radius, tint, icon)
    local x, y = toScreen(state.camera, origin)
    local r = radius*state.camera.zoom
    if x + r < 0 or y + r < 0 or x - r > state.camera.w or y - r > state.camera.h then return end
    PF1SpellTargetGraphics.bitmap(state, icon, x, y, r*2, r*2, tint)
end

local function drawOrigin(state, origin)
    local zoom = state.camera.zoom
    disk(state, origin, 7/zoom, sShadow, "pf1at_origin_dot")
    disk(state, origin, 5/zoom, sOriginColor, "pf1at_origin_dot")
end

-- Screen-space bands fill a polygon with a uniform low opacity. Limit the
-- number of bands so a large cone stays responsive while the cursor moves.
local function fillPolygon(state, points, color)
    local screen, top, bottom = {}, math.huge, -math.huge
    for i, point in ipairs(points) do
        local x, y = toScreen(state.camera, point)
        screen[i] = { x = x, y = y }
        top, bottom = math.min(top, y), math.max(bottom, y)
    end
    top, bottom = math.max(0, math.floor(top)), math.min(state.camera.h, math.ceil(bottom))
    local band = math.max(2, math.ceil((bottom - top)/100))
    for y = top, bottom - 1, band do
        local endY = math.min(bottom, y + band)
        local middle, crossings = (y + endY)/2, {}
        local previous = screen[#screen]
        for _, p in ipairs(screen) do
            if (p.y > middle) ~= (previous.y > middle) then
                crossings[#crossings + 1] = p.x + (middle - p.y)*(previous.x - p.x)/(previous.y - p.y)
            end
            previous = p
        end
        table.sort(crossings)
        for i = 1, #crossings - 1, 2 do PF1SpellTargetGraphics.rectangle(state, crossings[i], y, crossings[i + 1], endY, color) end
    end
end

local function cellSpan(first, last, gridStart, size, viewport)
    return math.floor((math.max(first, 0) - gridStart)/size - 0.000001),
        math.floor((math.min(last, viewport) - gridStart)/size + 0.000001)
end

local function wallReaches(coverage, tile)
    if not coverage then return true end
    local key = table.concat({ tile.x, tile.y, tile.z, tile.top }, ",")
    if coverage.squares[key] == nil then coverage.squares[key] = not not coverage.filter(tile) end
    return coverage.squares[key]
end

local function drawSquares(state, area, color, valid)
    local camera, step = state.camera, area.step
    local cell = step and step*camera.zoom
    local isLine = area.shape == "line"
    if not cell or cell < (isLine and 2 or 10) then return false end
    local anchor = area.burstAnchor
    if anchor and not state.image.getDistanceBetween then return false end
    local x, y = toScreen(camera, area.origin)
    local radius = (area.size + (anchor and anchor.half or 0))*camera.zoom
    local dx, dy = (area.dx or 0)*radius, (area.dy or 0)*radius
    local gx, gy = toScreen(camera, { x = state.offsetX, y = state.offsetY })
    local top, bottom = y - radius, y + radius
    local groundHeight = 5*state.scale
    if isLine then top, bottom = math.min(y, y + dy), math.max(y, y + dy) end
    local firstRow, lastRow = cellSpan(top, bottom, gy, cell, camera.h)
    local rules = PF1SpellTargetRules
    local originZ = area.origin.z or 0
    local zMin, zMax = originZ - area.size, originZ + area.size
    if isLine then
        local endZ = originZ + area.dz*area.size
        zMin, zMax = math.min(originZ, endZ), math.max(originZ, endZ)
    elseif area.shape == "cone" then zMin, zMax = rules.coneHeightBounds(area) end
    local areaFirstCol, areaLastCol = cellSpan(x - radius, x + radius, gx, cell, camera.w)
    -- Large areas at low zoom can cover much of the window. Keep the smooth
    -- outline for those while drawing individual squares at normal zoom.
    if not isLine and (lastRow - firstRow + 1)*(areaLastCol - areaFirstCol + 1) > 1200 then return false end
    local tile, coverage = { half = step/2 }, state.wallCoverage
    for row = firstRow, lastRow do
        local sy = gy + row*cell
        local wy = state.offsetY + (row + 0.5)*step
        local firstCol, lastCol = areaFirstCol, areaLastCol
        if isLine then
            -- Restrict the work to columns the ray can enter in this row.
            local first, last = rules.clipAxis(y, dy, sy, sy + cell)
            if first then
                local a, b = x + dx*first, x + dx*last
                firstCol, lastCol = cellSpan(math.min(a, b), math.max(a, b), gx, cell, camera.w)
            else firstCol, lastCol = 1, 0 end
        end
        for col = firstCol, lastCol do
            local wx = state.offsetX + (col + 0.5)*step
            tile.x, tile.y = wx, wy
            local tint
            if anchor then
                local distance = state.image.getDistanceBetween(anchor.token, { x = wx, y = wy })
                tile.z, tile.top = anchor.z, anchor.top
                if distance and distance <= area.tokenRadius and wallReaches(coverage, tile) then tint = color end
            else
                tile.z, tile.top = zMin, zMax
                if rules.inside(area, tile) and wallReaches(coverage, tile) then
                    tile.z, tile.top = 0, groundHeight
                    local ground = rules.inside(area, tile) and wallReaches(coverage, tile)
                    tint = color
                    if valid and not ground then
                        tint = sHeightColor
                        state.hasHeightSquares = true
                    end
                end
            end
            if tint then
                PF1SpellTargetGraphics.bitmap(state, "pf1at_grid_square", gx + (col + 0.5)*cell, sy + cell/2, cell, cell, tint)
            end
        end
    end
    return true
end

local function drawDirection(state, area, color, plain)
    local camera = state.camera
    local x, y = toScreen(camera, area.origin)
    local dx, dy = area.dx*area.size*camera.zoom, area.dy*area.size*camera.zoom
    local length = math.sqrt(dx^2 + dy^2)
    if length < 1 then return end
    local shaft = area.shape == "line" and 5 or 2
    PF1SpellTargetGraphics.line(state, x, y, x + dx, y + dy, sShadow, shaft + 3)
    PF1SpellTargetGraphics.line(state, x, y, x + dx, y + dy, color, shaft)
    if plain then return end
    -- Leave the arrow visible when a full-length template runs off the map window.
    local first, last = PF1SpellTargetRules.clipRectangle(x, y, dx, dy, 12, 12, camera.w - 12, camera.h - 12)
    if first and (last - first)*length >= 14 then
        local tipX, tipY = x + dx*last, y + dy*last
        arrowhead(state, tipX, tipY, dx, dy, sShadow, 12, 6)
        arrowhead(state, tipX, tipY, dx, dy, color, 12, 3)
    end
end

local function drawCube(state, point, size, color, fill)
    local x, y = toScreen(state.camera, point)
    local half = size*state.camera.zoom/2
    local left, right, top, bottom = x - half, x + half, y - half, y + half
    if right < 0 or left > state.camera.w or bottom < 0 or top > state.camera.h then return end
    PF1SpellTargetGraphics.rectangle(state, left, top, right, bottom, fill)
    PF1SpellTargetGraphics.line(state, left, top, right, top, color, 3)
    PF1SpellTargetGraphics.line(state, right, top, right, bottom, color, 3)
    PF1SpellTargetGraphics.line(state, right, bottom, left, bottom, color, 3)
    PF1SpellTargetGraphics.line(state, left, bottom, left, top, color, 3)
end

local function cubeColor(cube, size)
    if cube.z > 0.000001 then return sCubeAbove end
    if cube.z + size < -0.000001 then return sCubeBelow end
    return sCubeGround
end

-- A column can contain several stacked cubes. From overhead, show the one
-- nearest the layer being edited. The 3D panel shows every placed cube.
local function drawCubeArea(state, area)
    local columns = {}
    for _, cube in ipairs(area.blocks) do
        local column = cube.col .. ":" .. cube.row
        local old = columns[column]
        if not old or math.abs(cube.z - state.startHeight) < math.abs(old.z - state.startHeight) then columns[column] = cube end
    end
    for _, cube in ipairs(area.blocks) do
        if columns[cube.col .. ":" .. cube.row] == cube then
            local color = cubeColor(cube, area.size)
            local onLayer = math.abs(cube.z - state.startHeight) < 0.000001
            drawCube(state, cube, area.size, color, (onLayer and "#60" or "#31") .. color:sub(4))
            if cube == area.origin then drawOrigin(state, cube) end
        end
    end
end

local function conePoints(area)
    local origin = area.origin
    -- For each horizontal outward normal, find the farthest point on the
    -- spherical sector. This also handles a cone pointing straight up.
    local points, c, s = {}, area.cosAngle, math.sin(area.halfAngle)
    for i = 0, 47 do
        local a = i*2*math.pi/48
        local nx, ny = math.cos(a), math.sin(a)
        local dot = area.dx*nx + area.dy*ny
        local x, y = nx, ny
        if dot < c then
            local perpendicular = math.sqrt(math.max(0, 1 - dot^2))
            if dot*c + perpendicular*s <= 0 then
                x, y = 0, 0
            else
                local cross = perpendicular > 0.000001 and s/perpendicular or 0
                x = area.dx*c + (nx - area.dx*dot)*cross
                y = area.dy*c + (ny - area.dy*dot)*cross
            end
        end
        points[#points + 1] = { x = origin.x + x*area.size, y = origin.y + y*area.size }
    end
    return points
end

local function drawCasterCorners(state)
    for i, corner in ipairs(state.corners) do
        if not state.cornerIndex or state.cornerIndex == i then
            local x, y = toScreen(state.camera, corner)
            local size = state.cornerIndex and math.min(state.cornerSize, 9) or state.cornerSize
            local color = sOriginColor
            if state.hoverCorner == i then size, color = size + math.min(2, size/4), "#FFFFFFFF" end
            local border = size + math.min(4, size/2)
            PF1SpellTargetGraphics.bitmap(state, "pf1at_corner", x, y, border, border, sShadow)
            PF1SpellTargetGraphics.bitmap(state, "pf1at_corner", x, y, size, size, color)
        end
    end
end

local function textWidget(state, slot, text, left, y)
    local label = state[slot]
    if not label then
        label = state.input.addTextWidget({ font = "pf1at_dialog_label", text = "", displaymode = "2D" })
        state[slot] = label
        if label.setEnabled then label.setEnabled(false) end
    end
    label.setText(text)
    local width = label.getSize()
    label.setPosition("topleft", math.floor(left + width/2), math.floor(y))
    label.setVisible(true)
    label.bringToFront()
end

local function drawVolumePanel(state, label)
    local camera = state.camera
    local width, height = 194, 152
    if camera.w >= 620 and camera.h >= 440 then width, height = 248, 184 end
    local left, top = camera.w - width - 16, 14
    local box = { left = left, top = top, right = left + width, bottom = top + height }
    state.volumeBox = box
    PF1SpellTargetGraphics.bitmap(state, "pf1at_volume_panel", left + width/2, top + height/2, width, height, "#FFFFFFFF")
    textWidget(state, "volumeTitle", label, left + 11, top + height*15/152)
end

-- Orthographic projection with the same scale on each image axis. Z points
-- up and the XY plane stays visible, even when the spell is aimed vertically.
local function volumeProject(x, y, z)
    return { x = x*0.9396926208 + y*0.3420201433,
        y = (y*0.9396926208 - x*0.3420201433)*0.5 - z*0.8660254038 }
end

local function lineProject(along, across, z)
    -- The line always sits in the side plane (across = 0). A small depth
    -- offset lets the boxes show which side of that plane a creature occupies.
    return { x = along + across*0.24, y = -z + across*0.16 }
end

local function directionFrame(area)
    local horizontal = math.sqrt(area.dx^2 + area.dy^2)
    if horizontal > 0.000001 then return area.dx/horizontal, area.dy/horizontal, horizontal end
    return 1, 0, horizontal
end

local function fitVolume(box, points)
    local minX, maxX, minY, maxY = math.huge, -math.huge, math.huge, -math.huge
    for _, p in ipairs(points) do
        minX, maxX, minY, maxY = math.min(minX, p.x), math.max(maxX, p.x), math.min(minY, p.y), math.max(maxY, p.y)
    end
    local top = box.top + (box.bottom - box.top)*0.2 + 8
    local bottom = box.bottom - 12
    local scale = math.min((box.right - box.left - 32)/math.max(0.35, maxX - minX),
        (bottom - top)/math.max(0.35, maxY - minY))
    local cx = (box.left + box.right - (minX + maxX)*scale)/2
    local cy = (top + bottom - (minY + maxY)*scale)/2
    return function(p) return cx + p.x*scale, cy + p.y*scale end, scale
end

local function volumeEdge(state, screen, a, b, tint, weight)
    local x, y = screen(a)
    local tx, ty = screen(b)
    PF1SpellTargetGraphics.line(state, x, y, tx, ty, tint, weight)
end

local function dashedEdge(state, x, y, tx, ty, color)
    local dx, dy = tx - x, ty - y
    local count = math.ceil(math.sqrt(dx^2 + dy^2)/9)
    for i = 0, count - 1 do
        local a, b = i/count, (i + 0.56)/count
        PF1SpellTargetGraphics.line(state, x + dx*a, y + dy*a, x + dx*b, y + dy*b, color, 2)
    end
end

local function figureColor(state, path)
    if not state.figureColors then state.figureColors, state.figureCount = {}, 0 end
    local color = state.figureColors[path]
    if not color then
        color = tFigureColors[state.figureCount % #tFigureColors + 1]
        state.figureColors[path] = color
        state.figureCount = state.figureCount + 1
    end
    return color
end

local function addCuboid(figures, bounds, project, x, y, half, base, top, tint)
    local foot, crown = {}, {}
    for i, p in ipairs(tFootprint) do
        local px, py = x + p[1]*half, y + p[2]*half
        foot[i], crown[i] = project(px, py, base), project(px, py, top)
        bounds[#bounds + 1] = foot[i]
        bounds[#bounds + 1] = crown[i]
    end
    figures[#figures + 1] = { foot = foot, crown = crown, tint = tint }
end

local function volumeFigures(state, hits, origin, unit, ux, uy, project, bounds)
    local figures = {}
    local function add(row, tint)
        local dx, dy = (row.x - origin.x)/unit, (row.y - origin.y)/unit
        local along, across = dx*ux + dy*uy, dy*ux - dx*uy
        local base, top = (row.z - origin.z)/unit, (row.top - origin.z)/unit
        -- Use the creature's size for the drawing. Targeting still tests
        -- the occupied grid squares, including a full square for tiny tokens.
        addCuboid(figures, bounds, project, along, across, row.bodySize/(2*unit), base, top, tint)
    end
    for _, row in ipairs(hits) do
        if row.path ~= state.source.path then add(row, figureColor(state, row.path)) end
    end
    add(state.source, sOriginColor)
    return figures
end

local function drawVolumeFigures(state, screen, figures, sharedEdges)
    local edges, opaqueEdges
    if sharedEdges then edges, opaqueEdges = {}, {} end
    local function drawEdge(a, b, color)
        if not edges then
            volumeEdge(state, screen, a, b, color, 1.5)
            return
        end
        -- Only discard strokes completely covered by a later opaque stroke.
        -- This preserves the layer colours where differently shaded cubes meet.
        local first, last = string.format("%.9f,%.9f", a.x, a.y), string.format("%.9f,%.9f", b.x, b.y)
        if last < first then first, last = last, first end
        local key = first .. ":" .. last
        edges[#edges + 1] = { a = a, b = b, color = color, key = key }
        if color:sub(2, 3) == "FF" then opaqueEdges[key] = #edges end
    end
    for _, figure in ipairs(figures) do
        local foot, crown, tint = figure.foot, figure.crown, figure.tint
        local shade = "#A8" .. tint:sub(4)
        for i = 1, #foot do
            local nextPoint = i % #foot + 1
            drawEdge(foot[i], foot[nextPoint], shade)
            drawEdge(foot[i], crown[i], tint)
            drawEdge(crown[i], crown[nextPoint], tint)
        end
    end
    if edges then
        for i, edge in ipairs(edges) do
            if i >= (opaqueEdges[edge.key] or i) then
                volumeEdge(state, screen, edge.a, edge.b, edge.color, 1.5)
            end
        end
    end
end

local function drawLineVolume(state, area, color, hits)
    drawVolumePanel(state, "3D line")
    local ux, uy, horizontal = directionFrame(area)
    local start, tip = lineProject(0, 0, 0), lineProject(horizontal, 0, area.dz)
    local floor = lineProject(horizontal, 0, 0)
    local points = { start, tip, floor }
    local figures = volumeFigures(state, hits, area.origin, area.size, ux, uy, lineProject, points)
    local screen = fitVolume(state.volumeBox, points)
    local x, y = screen(start)
    local tx, ty = screen(tip)
    if horizontal > 0.000001 and math.abs(area.dz) > 0.000001 then
        local fx, fy = screen(floor)
        dashedEdge(state, x, y, fx, fy, sVolumeGuide)
        PF1SpellTargetGraphics.line(state, fx, fy, tx, ty, sHeightColor, 2)
    end
    drawVolumeFigures(state, screen, figures)
    PF1SpellTargetGraphics.line(state, x, y, tx, ty, sShadow, 8)
    arrowhead(state, tx, ty, tx - x, ty - y, sShadow, 10, 6)
    PF1SpellTargetGraphics.line(state, x, y, tx, ty, color, 4)
    arrowhead(state, tx, ty, tx - x, ty - y, color, 10, 3)
    PF1SpellTargetGraphics.bitmap(state, "pf1at_area_disk", x, y, 9, 9, sOriginColor)
end

local function drawConeVolume(state, area, color, hits)
    drawVolumePanel(state, "3D cone")

    -- Build rings on the actual sphere in the plane perpendicular to the
    -- cone's axis, using coordinates along and across its map heading.
    local ux, uy, horizontal = directionFrame(area)
    local apex, tip = volumeProject(0, 0, 0), volumeProject(horizontal, 0, area.dz)
    local points = { apex, tip }
    local rings = { {}, {} }
    local count = 24
    for index, ring in ipairs(rings) do
        local polar = area.halfAngle*index/#rings
        local c, s = math.cos(polar), math.sin(polar)
        for i = 0, count - 1 do
            local t = i*2*math.pi/count
            local a, b = s*math.cos(t), s*math.sin(t)
            local p = volumeProject(horizontal*c - area.dz*b, a, area.dz*c + horizontal*b)
            ring[#ring + 1], points[#points + 1] = p, p
        end
    end
    local figures = volumeFigures(state, hits, area.origin, area.size, ux, uy, volumeProject, points)
    local screen = fitVolume(state.volumeBox, points)
    for index, ring in ipairs(rings) do
        local previous = ring[#ring]
        for _, point in ipairs(ring) do
            volumeEdge(state, screen, previous, point, index == #rings and color or sVolumeGuide, index == #rings and 2 or 1)
            previous = point
        end
    end
    for i = 1, count, 6 do
        volumeEdge(state, screen, apex, rings[2][i], color, 2)
        volumeEdge(state, screen, rings[2][i], rings[1][i], sVolumeGuide, 1)
        volumeEdge(state, screen, rings[1][i], tip, sVolumeGuide, 1)
    end
    drawVolumeFigures(state, screen, figures)
    local x, y = screen(apex)
    local tx, ty = screen(tip)
    PF1SpellTargetGraphics.line(state, x, y, tx, ty, sHeightColor, 2)
    arrowhead(state, tx, ty, tx - x, ty - y, sHeightColor, 8, 2)
    PF1SpellTargetGraphics.bitmap(state, "pf1at_area_disk", x, y, 9, 9, sOriginColor)
end

local function sphereRing(state, screen, project, color, width)
    local previous = project(1, 0)
    for i = 1, 28 do
        local angle = i*2*math.pi/28
        local point = project(math.cos(angle), math.sin(angle))
        volumeEdge(state, screen, previous, point, color, width)
        previous = point
    end
end

local function drawSphereVolume(state, area, color, hits)
    drawVolumePanel(state, "3D sphere")
    local points = { { x = -1, y = -1 }, { x = 1, y = 1 } }
    local figures = volumeFigures(state, hits, area.origin, area.size, 1, 0, volumeProject, points)
    local screen, radius = fitVolume(state.volumeBox, points)
    local cx, cy = screen({ x = 0, y = 0 })
    PF1SpellTargetGraphics.bitmap(state, "pf1at_area_disk", cx, cy, radius*2, radius*2, color)
    sphereRing(state, screen, function(a, b) return volumeProject(a, b, 0) end, color, 1.5)
    sphereRing(state, screen, function(a, b) return volumeProject(a, 0, b) end, sVolumeGuide, 1.5)
    sphereRing(state, screen, function(a, b) return volumeProject(0, a, b) end, sVolumeGuide, 1.5)
    -- When it exists below or above the equator, show the actual Z=0 slice.
    local ground = -area.origin.z/area.size
    if math.abs(ground) > 0.001 and math.abs(ground) < 0.999 then
        local slice = math.sqrt(1 - ground^2)
        sphereRing(state, screen, function(a, b) return volumeProject(a*slice, b*slice, ground) end, sHeightColor, 2)
    end
    drawVolumeFigures(state, screen, figures)
    PF1SpellTargetGraphics.bitmap(state, "pf1at_area_disk", cx, cy, 9, 9, sOriginColor)
end

local function drawTargetVolume(state, hits, anchor)
    drawVolumePanel(state, "Target elevation")
    local source, unit = anchor or state.source, state.grid
    local points, figures = {}, {}
    local function add(row, color)
        -- Project both map axes onto one horizontal axis at a fixed heading.
        -- Depth never contributes to vertical screen position in this view.
        local x = ((row.x - source.x)*0.8660254038 + (row.y - source.y)*0.5)/unit
        local half, top, base = row.bodySize/(2*unit), -row.top/unit, -row.z/unit
        local figure = { left = x - half, right = x + half, top = top, base = base, color = color, x = x }
        figures[row.path] = figure
        points[#points + 1] = { x = figure.left, y = top }
        points[#points + 1] = { x = figure.right, y = base }
    end
    for _, hit in ipairs(hits) do add(hit, figureColor(state, hit.path)) end
    add(source, sOriginColor)
    points[#points + 1] = { x = 0, y = 0 }
    local box = state.volumeBox
    local screen = fitVolume({ left = box.left + 25, right = box.right, top = box.top, bottom = box.bottom }, points)
    local _, zero = screen({ x = 0, y = 0 })
    PF1SpellTargetGraphics.line(state, box.left + 9, zero, box.right - 9, zero, sHeightColor, 2)
    PF1SpellTargetGraphics.line(state, box.left + 9, box.bottom - 10, box.left + 9, box.top + 38, sVolumeGuide, 2)
    arrowhead(state, box.left + 9, box.top + 38, 0, -1, sHeightColor, 6, 2)
    state.hasGroundLabel = true
    local labelY = zero < box.bottom - 22 and zero + 9 or zero - 9
    textWidget(state, "volumeGround", "0 " .. (state.unit or "ft"), box.left + 13, labelY)

    if state.farthestA then
        local a, b = figures[state.farthestA.path], figures[state.farthestB.path]
        local ax, ay = screen({ x = a.x, y = (a.top + a.base)/2 })
        local bx, by = screen({ x = b.x, y = (b.top + b.base)/2 })
        PF1SpellTargetGraphics.line(state, ax, ay, bx, by, state.spacingExceeded and sWarningColor or sFarthestColor, 2)
    end
    local function drawFigure(figure)
        local x1, y1 = screen({ x = figure.left, y = figure.top })
        local x2, y2 = screen({ x = figure.right, y = figure.base })
        PF1SpellTargetGraphics.rectangle(state, x1, y1, x2, y2, "#45" .. figure.color:sub(4))
        PF1SpellTargetGraphics.line(state, x1, y1, x2, y1, figure.color, 2)
        PF1SpellTargetGraphics.line(state, x2, y1, x2, y2, figure.color, 2)
        PF1SpellTargetGraphics.line(state, x2, y2, x1, y2, figure.color, 2)
        PF1SpellTargetGraphics.line(state, x1, y2, x1, y1, figure.color, 2)
    end
    for _, hit in ipairs(hits) do
        if hit.path ~= source.path then drawFigure(figures[hit.path]) end
    end
    drawFigure(figures[source.path])
end

local function drawCubesVolume(state, area, hits)
    drawVolumePanel(state, "3D cubes")
    local points, blocks = {}, {}
    for _, block in ipairs(area.blocks) do
        local x, y = block.col - area.origin.col, block.row - area.origin.row
        local z = block.layer - area.origin.layer
        addCuboid(blocks, points, volumeProject, x, y, 0.5, z, z + 1, cubeColor(block, area.size))
    end
    local figures = volumeFigures(state, hits, area.origin, area.size, 1, 0, volumeProject, points)
    local screen = fitVolume(state.volumeBox, points)
    drawVolumeFigures(state, screen, blocks, true)
    drawVolumeFigures(state, screen, figures)
end

local function wallIsometric(x, y, z)
    -- Equal scale on all three axes. Map X and Y follow the 30-degree
    -- diagonals and Z stays vertical at every wall bearing and slope.
    return { x = (x - y)*0.8660254038, y = (x + y)*0.5 - z }
end

local function drawWallGrid(state, screen, minX, maxX, minY, maxY)
    local gridColor, border = "#557393AD", "#858EB3CA"
    local a, b = wallIsometric(minX, minY, 0), wallIsometric(maxX, minY, 0)
    local c, d = wallIsometric(maxX, maxY, 0), wallIsometric(minX, maxY, 0)
    volumeEdge(state, screen, a, b, border, 1)
    volumeEdge(state, screen, b, c, border, 1)
    volumeEdge(state, screen, c, d, border, 1)
    volumeEdge(state, screen, d, a, border, 1)
    -- Thin the grid on long walls so the guides read at panel scale.
    local step = math.max(1, math.ceil(math.max(maxX - minX, maxY - minY)/4))
    for x = minX + step, maxX - 1, step do
        volumeEdge(state, screen, wallIsometric(x, minY, 0), wallIsometric(x, maxY, 0), gridColor, 1)
    end
    for y = minY + step, maxY - 1, step do
        volumeEdge(state, screen, wallIsometric(minX, y, 0), wallIsometric(maxX, y, 0), gridColor, 1)
    end
end

local function shadeWallFace(state, screen, a, b, tint)
    local ax, ay = screen(a.base)
    local bx, by = screen(b.base)
    local _, topA = screen(a.top)
    local _, topB = screen(b.top)
    local span = math.abs(bx - ax)
    if span < 1 then return end
    -- The sides project vertically. Fill between the sloping edges with
    -- a few adjacent strips, then draw the precise edges over the fill.
    local strips = math.ceil(math.min(span, math.max(span, math.abs(by - ay))/4))
    for i = 0, strips - 1 do
        local x1, x2 = ax + (bx - ax)*i/strips, ax + (bx - ax)*(i + 1)/strips
        local t = (i + 0.5)/strips
        PF1SpellTargetGraphics.rectangle(state, math.min(x1, x2), topA + (topB - topA)*t,
            math.max(x1, x2), ay + (by - ay)*t, tint)
    end
end

local function drawWallVolume(state, area, valid)
    local corners, ring = {}, area and area.shape == "circle"
    local reference = ring and area.origin
    if ring then
        for i = 0, 23 do
            local angle = i*math.pi/12
            corners[#corners + 1] = { x = reference.x + area.size*math.cos(angle),
                y = reference.y + area.size*math.sin(angle), z = reference.z }
        end
    else
        for _, corner in ipairs(state.wallPoints or {}) do corners[#corners + 1] = corner end
        if area then
            if #corners == 0 then corners[1] = area.origin end
            local start = area.origin
            corners[#corners + 1] = { x = start.x + area.dx*area.size, y = start.y + area.dy*area.size,
                z = start.z + area.dz*area.size }
        end
        reference = corners[1]
    end
    if #corners < 2 then return end

    local vertices, bounds, faces = {}, {}, {}
    local unit = state.grid
    local height = state.wallPlacement.height*state.scale/unit
    local minX, maxX, minY, maxY = 0, 0, 0, 0
    local groundTop, groundBottom = math.huge, -math.huge
    for i, corner in ipairs(corners) do
        local x, y, z = (corner.x - reference.x)/unit, (corner.y - reference.y)/unit, corner.z/unit
        minX, maxX, minY, maxY = math.min(x, minX), math.max(x, maxX), math.min(y, minY), math.max(y, maxY)
        local base, top, ground = wallIsometric(x, y, z), wallIsometric(x, y, z + height), wallIsometric(x, y, 0)
        groundTop, groundBottom = math.min(groundTop, ground.y), math.max(groundBottom, ground.y)
        vertices[i] = { x = x, y = y, z = z, base = base, top = top, ground = ground, depth = x + y + z }
        bounds[#bounds + 1], bounds[#bounds + 2] = base, top
    end
    minX, maxX = math.floor(minX + 0.000001) - 1, math.ceil(maxX - 0.000001) + 1
    minY, maxY = math.floor(minY + 0.000001) - 1, math.ceil(maxY - 0.000001) + 1
    -- Leave room above and below the ground plane. Small elevation edits
    -- can then move the wall while the grid stays in the same screen position.
    bounds[#bounds + 1] = wallIsometric(minX, maxY, 0)
    bounds[#bounds + 1] = wallIsometric(maxX, minY, 0)
    bounds[#bounds + 1] = { x = 0, y = math.min((minX + minY)/2, groundTop - height - math.max(2, height/2)) }
    bounds[#bounds + 1] = { x = 0, y = math.max((maxX + maxY)/2, groundBottom + math.max(1, height/4)) }

    drawVolumePanel(state, "Isometric wall")
    local box = state.volumeBox
    local screen = fitVolume({ left = box.left, right = box.right, top = box.top, bottom = box.bottom - 12 }, bounds)
    drawWallGrid(state, screen, minX, maxX, minY, maxY)
    for i = 1, ring and #vertices or #vertices - 1 do
        local a, b = vertices[i], vertices[i % #vertices + 1]
        if math.abs(a.z) > 0.000001 or math.abs(b.z) > 0.000001 then
            volumeEdge(state, screen, a.ground, b.ground, "#B079B8D8", 1.5)
        end
        local invalid = not valid and (ring or (area and i == #vertices - 1))
        local rear = ring and b.y - a.y < b.x - a.x
        local edge = invalid and "#FFFFB285" or (rear and "#FF78ABA8" or "#FFBEFFEE")
        local tint = invalid and "#DA995238" or (rear and "#DD294550" or "#F23B726F")
        faces[#faces + 1] = { a = a, b = b, edge = edge, tint = tint, depth = a.depth + b.depth, index = i }
    end
    for i, v in ipairs(vertices) do
        if (not ring or i % 6 == 1) and math.abs(v.z) > 0.000001 then
            local x, y = screen(v.ground)
            local _, z = screen(v.base)
            dashedEdge(state, x, y, x, z, sHeightColor)
        end
    end
    table.sort(faces, function(a, b)
        if a.depth ~= b.depth then return a.depth < b.depth end
        return a.index < b.index
    end)
    for _, face in ipairs(faces) do
        local a, b, edge = face.a, face.b, face.edge
        shadeWallFace(state, screen, a, b, face.tint)
        volumeEdge(state, screen, a.base, b.base, edge, 2)
        volumeEdge(state, screen, a.top, b.top, edge, 2)
        if not ring then volumeEdge(state, screen, a.base, a.top, edge, 2) end
    end
    if not ring then
        local first, last = vertices[1], vertices[#vertices]
        local edge = area and not valid and "#FFFFB285" or "#FFBEFFEE"
        volumeEdge(state, screen, last.base, last.top, edge, 2)
        local x, y = screen(first.base)
        PF1SpellTargetGraphics.bitmap(state, "pf1at_origin_dot", x, y, 7, 7, sOriginColor)
        x, y = screen(last.base)
        PF1SpellTargetGraphics.bitmap(state, "pf1at_origin_dot", x, y, 7, 7, edge)
    end
    state.hasGroundLabel = true
    textWidget(state, "volumeGround", "XY grid · 0 " .. (state.unit or "ft"), box.left + 12, box.bottom - 11)
end

local function template(state, area, valid)
    local color = valid and "#FFBEFFEE" or "#FFFFB285"
    local fill = valid and "#43BEFFEE" or "#43FFB285"
    local origin = area.origin
    if area.shape == "line" then
        if not state.wallPlacement then drawSquares(state, area, color, valid) end
        drawDirection(state, area, color, state.wallLines ~= nil)
        if state.wallPlacement then
            drawOrigin(state, { x = origin.x + area.dx*area.size, y = origin.y + area.dy*area.size })
        end
    elseif area.shape == "cone" then
        if not drawSquares(state, area, color, valid) then
            local points = conePoints(area)
            fillPolygon(state, points, valid and "#69BEFFEE" or "#69FFB285")
            outline(state, points, color)
        end
        drawDirection(state, area, color)
    elseif area.shape == "cubes" then
        drawCubeArea(state, area)
    elseif state.wallPlacement then
        circleOutline(state, origin, area.size, color)
    elseif area.burstAnchor then
        drawSquares(state, area, color, valid)
        local x, y, half = origin.x, origin.y, area.burstAnchor.half
        outline(state, { { x = x - half, y = y - half }, { x = x + half, y = y - half },
            { x = x + half, y = y + half }, { x = x - half, y = y + half } }, sOriginColor)
    elseif state.settings.shape ~= "targets" and drawSquares(state, area, color, valid) then
        circleOutline(state, origin, area.size, color)
    elseif circleFits(state, origin, area.size) then
        -- The circle texture already carries its transparent fill and solid
        -- perimeter in its alpha channel. Tint it without fading the edge.
        disk(state, origin, area.size, color, "pf1at_area_disk")
    else
        local points = circlePoints(state, origin, area.size)
        fillPolygon(state, points, fill)
        circleOutline(state, origin, area.size, color)
    end
end

-- Outline reachable cursor positions, including the half-square shift of
-- even-sized tokens. Cache the outline as the cursor translates the group.
local function drawPlacement(state)
    local p, plan, camera = state.placement, state.projection, state.camera
    if not plan or not p.limit then state.rangeDrawing = nil; return end
    local side = state.grid * camera.zoom
    local radius = math.floor(p.limit / p.units)
    -- Avoid thousands of widgets on strategic maps. The exact numeric
    -- distance and the valid/invalid destination tint remain available.
    if radius > 128 or side < 3 then state.rangeDrawing = nil; return end
    local shift = (plan.destination.size - 1)/2
    local x, y = toScreen(camera, { x = state.offsetX + shift*state.grid, y = state.offsetY + shift*state.grid })
    local key = { x, y, side, radius }
    for _, row in ipairs(plan.tokens) do
        key[#key+1] = row.requested.x - plan.destination.x
        key[#key+1] = row.requested.y - plan.destination.y
        key[#key+1] = row.requested.size
        key[#key+1] = state.visible[row.id].z
    end
    local signature = table.concat(key, "/")
    if state.rangeDrawing and state.rangeDrawing.signature == signature then
        state.widgetCount = state.rangeDrawing.count
        return
    end
    local function line(a, b, c, d)
        if a == c and b == d then return end
        PF1SpellTargetGraphics.line(state, x+a*side, y+b*side, x+c*side, y+d*side, sRangeColor, 2)
    end
    local row = plan.tokens[1].requested
    local center = p.cell.y - (row.y - plan.destination.y)
    local prevL, prevR
    for j = center-radius-row.size+1, center+radius+p.cell.size do
        local l, r = PF1SpellTeleport.placementSpan(state, j)
        if l and prevL then
            line(prevL, j, l, j)
            line(prevR, j, r, j)
        elseif l then line(l, j, r, j)
        elseif prevL then line(prevL, j, prevR, j) end
        if l then
            line(l, j, l, j+1)
            line(r, j, r, j+1)
        end
        prevL, prevR = l, r
    end
    state.rangeDrawing = { signature = signature, count = state.widgetCount }
end

function drawRange(state, origin)
    local range = state.settings.range
    if state.settings.teleport then
        if state.stage == "map" then return drawPlacement(state) end
        range = state.settings.targetRange and state.settings.targetRange * state.scale
    end
    if range then
        local defaultHeight = state.settings.origin == "point" and 0 or state.source.z
        local height = state.startHeight or (origin and origin.z) or defaultHeight
        if state.settings.origin == "caster" then height = state.source.z end
        range = PF1SpellTargetRules.horizontalRadius(range, height - state.source.z)
    end
    if not range or range <= 0 then
        state.rangeDrawing = nil
        return
    end

    local center = state.source
    local camera = state.camera
    local x, y = toScreen(camera, center)
    local r = range*camera.zoom
    local previous = state.rangeDrawing
    -- The range ring is always the first batch of widgets. Keep it in place
    -- while the cursor moves, and rebuild it only if its screen bounds change.
    if previous and previous.x == x and previous.y == y and previous.r == r
        and previous.w == camera.w and previous.h == camera.h then
        state.widgetCount = previous.count
        return
    end
    if circleFits(state, center, range) then
        disk(state, center, range, sRangeColor, "pf1at_range_ring")
    else
        circleOutline(state, center, range, sRangeColor)
    end
    state.rangeDrawing = { x = x, y = y, r = r, w = camera.w, h = camera.h, count = state.widgetCount }
end

local function frameKey(state, area, valid, origin, hits)
    local camera, source, hover = state.camera, state.source, state.cubeHover
    local first, second = state.farthestA, state.farthestB
    local key = {
        camera.x, camera.y, camera.zoom, camera.w, camera.h,
        source.path, source.x, source.y, source.z, source.half, source.bodySize,
        state.settings.shape, state.settings.origin, state.settings.range or false,
        state.startHeight or false, not not valid, not not state.spacingExceeded,
        state.index or false, state.stage or false, state.wallCoverage or false, not not state.showWalls,
        state.wallLines or false, state.wallLines and #state.wallLines or 0,
        state.cornerIndex or false, state.hoverCorner or false, state.cornerSize or false,
        first and first.path or false, second and second.path or false,
        not not origin, not not area, not not hover,
    }
    if origin then
        key[#key + 1], key[#key + 2], key[#key + 3] = origin.x, origin.y, origin.z
    end
    if area then
        local i = #key
        key[i + 1], key[i + 2], key[i + 3], key[i + 4] = area.shape, area.size, area.step or false, area.halfAngle or false
        key[i + 5], key[i + 6], key[i + 7] = area.dx or false, area.dy or false, area.dz or false
        -- Adding cubes appends to the order; deleting one replaces the list.
        key[i + 8], key[i + 9] = area.blocks or false, area.blocks and #area.blocks or 0
        local anchor = area.burstAnchor
        key[i + 10], key[i + 11], key[i + 12] = anchor and anchor.path or false,
            anchor and anchor.half or 0, anchor and anchor.bodySize or 0
    end
    if hover then
        local i = #key
        key[i + 1], key[i + 2], key[i + 3], key[i + 4] = hover.x, hover.y, hover.z, not not hover.valid
    end
    for _, hit in ipairs(hits) do
        local i = #key
        key[i + 1], key[i + 2], key[i + 3], key[i + 4] = hit.path, hit.x, hit.y, hit.z
        key[i + 5], key[i + 6], key[i + 7] = hit.half, hit.bodySize, not not state.outsideRange[hit.path]
    end
    return key
end

local function sameFrame(previous, nextKey)
    if not previous or #previous ~= #nextKey then return false end
    for i, value in ipairs(nextKey) do
        if previous[i] ~= value then return false end
    end
    return true
end

function draw(state, area, valid, origin, hits)
    local key = frameKey(state, area, valid, origin, hits)
    if sameFrame(state.previewKey, key) then return end
    state.widgetCount = 0
    state.volumeBox, state.hasHeightSquares, state.hasGroundLabel = nil, false, false
    drawRange(state, origin)
    for _, leg in ipairs(state.wallLines or {}) do template(state, leg, true) end
    if area then template(state, area, valid) end
    if state.stage == "map" or state.saved then
        local side = state.grid * state.camera.zoom
        local function footprint(row, color)
            for _, cell in ipairs(row.footprint) do
                local x, y = toScreen(state.camera, { x = state.offsetX + (cell.x + 0.5)*state.grid,
                    y = state.offsetY + (cell.y + 0.5)*state.grid })
                PF1SpellTargetGraphics.bitmap(state, "pf1at_grid_square", x, y, side, side, color)
            end
        end
        for i, saved in pairs(state.saved or {}) do
            if i ~= state.index and state.visible[saved.row.id] then footprint(saved.row, sHeightColor) end
        end
        if state.projection then
            for _, row in ipairs(state.projection.tokens) do footprint(row, valid and sCubeGround or sWarningColor) end
        end
    end
    if state.cubeHover then
        local hover = state.cubeHover
        local color = hover.valid and cubeColor(hover, state.settings.size) or sWarningColor
        drawCube(state, hover, state.settings.size, "#B0" .. color:sub(4), "#25" .. color:sub(4))
    end
    if state.farthestA then
        local x, y = toScreen(state.camera, state.farthestA)
        local tx, ty = toScreen(state.camera, state.farthestB)
        PF1SpellTargetGraphics.line(state, x, y, tx, ty, sShadow, 7)
        PF1SpellTargetGraphics.line(state, x, y, tx, ty, state.spacingExceeded and sWarningColor or sFarthestColor, 3)
    end
    for _, hit in ipairs(hits) do
        local tint = state.outsideRange[hit.path] and sWarningColor or "#FFE7CE7E"
        disk(state, hit, math.max(hit.half*1.35, 7/state.camera.zoom), tint, "pf1at_target_ring")
    end
    if state.corners then drawCasterCorners(state) end
    if state.showWalls and state.wallMap then
        for _, wall in ipairs(state.wallMap.segments) do
            local x1, y1 = toScreen(state.camera, { x = wall.ax, y = wall.ay })
            local x2, y2 = toScreen(state.camera, { x = wall.bx, y = wall.by })
            PF1SpellTargetGraphics.line(state, x1, y1, x2, y2, sLoadedWall, 2)
        end
    end
    if origin and state.settings.shape ~= "cubes" and not (area and area.burstAnchor) and (not state.corners or state.cornerIndex)
        and (state.settings.shape ~= "targets" or state.settings.origin ~= "caster") then drawOrigin(state, origin) end
    if state.camera.w >= 360 and state.camera.h >= 360 then
        if state.wallPlacement and (state.wallPoints or (area and area.shape ~= "cubes")) then
            drawWallVolume(state, area, valid)
        elseif state.settings.shape == "targets" then
            if #hits > 0 then drawTargetVolume(state, hits) end
        elseif area then
            local color = valid and "#FFBEFFEE" or "#FFFFB285"
            if area.shape == "line" then drawLineVolume(state, area, color, hits)
            elseif area.shape == "cone" then drawConeVolume(state, area, color, hits)
            elseif area.shape == "cubes" then drawCubesVolume(state, area, hits)
            elseif area.burstAnchor then drawTargetVolume(state, hits, area.burstAnchor)
            elseif not state.wallPlacement then drawSphereVolume(state, area, color, hits) end
        end
    end
    if state.volumeTitle and not state.volumeBox then state.volumeTitle.setVisible(false) end
    if state.volumeGround and not state.hasGroundLabel then state.volumeGround.setVisible(false) end
    PF1SpellTargetGraphics.endFrame(state)
    state.previewKey = key
end

function clear(state)
    PF1SpellTargetGraphics.clear(state)
    state.previewKey, state.rangeDrawing = nil, nil
    if state.volumeTitle then state.volumeTitle.destroy(); state.volumeTitle = nil end
    if state.volumeGround then state.volumeGround.destroy(); state.volumeGround = nil end
end
