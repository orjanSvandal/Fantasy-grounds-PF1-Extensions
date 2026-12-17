-- Fantasy Grounds fits bitmap widgets to the requested box and leaves them
-- unrotated. Paint in screen space with bitmaps that have the needed aspect.
local sizes = { 128, 64, 32, 16, 8, 7, 6, 5, 4, 3, 2, 1 }
local horizontal = { [1] = "pf1at_solid" }
local vertical = { [1] = "pf1at_solid" }
for i = 1, #sizes do
    local size = sizes[i]
    if size > 1 then
        horizontal[size] = "pf1at_bar_" .. size
        vertical[size] = "pf1at_bar_v_" .. size
    end
end
-- Two-pixel raster bands often have an odd number of pixels across. These
-- sprites paint those bands in one widget with the same bounds as tiled bars.
for width = 3, 23, 2 do
    horizontal[width/2] = "pf1at_bar_" .. width .. "x2"
    vertical[width/2] = "pf1at_bar_v_" .. width .. "x2"
end

function bitmap(state, icon, x, y, w, h, color)
    local index = state.widgetCount + 1
    local entry = state.widgets[index]
    if not entry then
        local item = state.input.addBitmapWidget(state.widgetOptions or icon)
        if not item then return end
        if item.setEnabled then item.setEnabled(false) end
        entry = { item = item }
        state.widgets[index] = entry
    end
    state.widgetCount = index
    local item, changedIcon = entry.item, entry.icon ~= icon
    w, h = math.max(1, math.floor(w + 0.5)), math.max(1, math.floor(h + 0.5))
    if changedIcon then item.setBitmap(icon) end
    if changedIcon or entry.w ~= w or entry.h ~= h then item.setSize(w, h) end
    if entry.x ~= x or entry.y ~= y then item.setPosition("topleft", x, y) end
    if changedIcon or entry.color ~= color then item.setColor((color:gsub("^#", ""))) end
    if not entry.visible then item.setVisible(true) end
    entry.icon, entry.x, entry.y, entry.w, entry.h, entry.color, entry.visible = icon, x, y, w, h, color, true
end

function endFrame(state)
    for i = state.widgetCount + 1, #state.widgets do
        local entry = state.widgets[i]
        if entry.visible then
            entry.item.setVisible(false)
            entry.visible = false
        end
    end
end

function clear(state)
    for _, entry in ipairs(state.widgets) do entry.item.destroy() end
    state.widgets, state.widgetCount = {}, 0
end

local function strip(state, x, y, count, thickness, upright, color)
    local icons = upright and vertical or horizontal
    for _, ratio in ipairs(sizes) do
        local span = ratio*thickness
        local w, h = span, thickness
        if upright then w, h = h, w end
        local icon = icons[ratio]
        while count >= ratio do
            bitmap(state, icon, x + w/2, y + h/2, w, h, color)
            if upright then y = y + h else x = x + w end
            count = count - ratio
        end
        if count == 0 then return end
    end
end

function rectangle(state, left, top, right, bottom, color)
    left, top = math.floor(math.max(0, left) + 0.5), math.floor(math.max(0, top) + 0.5)
    right = math.floor(math.min(state.camera.w, right) + 0.5)
    bottom = math.floor(math.min(state.camera.h, bottom) + 0.5)
    local w, h = right - left, bottom - top
    if w <= 0 or h <= 0 then return end
    local icon = w >= h and horizontal[w/h] or vertical[h/w]
    if icon then
        bitmap(state, icon, left + w/2, top + h/2, w, h, color)
        return
    end
    -- Fill each part once so neighbouring pieces of a translucent shape have
    -- the same opacity. Alternate orientation to tile the final remainder.
    while w > 0 and h > 0 do
        if w >= h then
            local count = math.floor(w/h)
            strip(state, left, top, count, h, false, color)
            left, w = left + count*h, w - count*h
        else
            local count = math.floor(h/w)
            strip(state, left, top, count, w, true, color)
            top, h = top + count*w, h - count*w
        end
    end
end

-- Clip a large ring before painting it. Calculate the two visible spans
-- per band directly so a circle never needs hundreds of overlapping edges.
function ring(state, x, y, radius, color, width)
    local inner, outer = math.max(0, radius - width/2), radius + width/2
    local inner2, outer2 = inner^2, outer^2
    local w, h = state.camera.w, state.camera.h
    local nearX, nearY = math.max(0, -x, x - w), math.max(0, -y, y - h)
    local farX, farY = math.max(math.abs(x), math.abs(w - x)), math.max(math.abs(y), math.abs(h - y))
    if nearX^2 + nearY^2 > outer2 or farX^2 + farY^2 < inner2 then return end
    local top, bottom = math.max(0, math.floor(y - outer)), math.min(h, math.ceil(y + outer))
    for row = top, bottom - 1, 2 do
        local nextRow = math.min(row + 2, bottom)
        local near = math.max(0, row - y, y - nextRow)
        local far = math.max(math.abs(row - y), math.abs(nextRow - y))
        local edge = math.sqrt(math.max(0, outer2 - near^2))
        if far >= inner then
            rectangle(state, x - edge, row, x + edge, nextRow, color)
        else
            local hole = math.sqrt(inner2 - far^2)
            rectangle(state, x - edge, row, x - hole, nextRow, color)
            rectangle(state, x + hole, row, x + edge, nextRow, color)
        end
    end
end

-- Scan across the shorter screen axis. Each band covers the intersection
-- with the entire stroke polygon, so adjacent bands meet even on a diagonal.
local function paintStroke(state, points, columns, width, color)
    local minorKey, majorKey = columns and "x" or "y", columns and "y" or "x"
    local low, high = math.huge, -math.huge
    for _, point in ipairs(points) do
        low, high = math.min(low, point[minorKey]), math.max(high, point[minorKey])
    end
    local limit = columns and state.camera.w or state.camera.h
    low, high = math.max(0, math.floor(low)), math.min(limit, math.ceil(high))
    local bandSize = width >= 3 and high - low > 64 and 2 or 1
    local previousStart, previousEnd, previousBand
    local function draw(from, to, first, last)
        if columns then rectangle(state, from, first, to, last, color)
        else rectangle(state, first, from, last, to, color) end
    end
    for band = low, high - 1, bandSize do
        local lastBand = math.min(band + bandSize, high)
        local start, finish = math.huge, -math.huge
        local a = points[#points]
        for _, b in ipairs(points) do
            local first, last = PF1SpellTargetRules.clipAxis(a[minorKey], b[minorKey] - a[minorKey], band, lastBand)
            if first then
                local origin, delta = a[majorKey], b[majorKey] - a[majorKey]
                local u, v = origin + delta*first, origin + delta*last
                start, finish = math.min(start, u, v), math.max(finish, u, v)
            end
            a = b
        end
        local left, right = math.floor(start), math.ceil(finish)
        if left ~= previousStart or right ~= previousEnd then
            if previousStart and previousEnd > previousStart then draw(previousBand, band, previousStart, previousEnd) end
            previousStart, previousEnd, previousBand = left, right, band
        end
    end
    if previousStart and previousEnd > previousStart then draw(previousBand, high, previousStart, previousEnd) end
end

function line(state, x1, y1, x2, y2, color, width)
    local dx, dy = x2 - x1, y2 - y1
    local length = math.sqrt(dx*dx + dy*dy)
    if length < 0.001 then return end
    local half = math.max(1, width/2)
    if math.abs(dx) < 0.001 or math.abs(dy) < 0.001 then
        rectangle(state, math.min(x1, x2) - half, math.min(y1, y2) - half,
            math.max(x1, x2) + half, math.max(y1, y2) + half, color)
        return
    end
    local pad = half*math.sqrt(2)
    local first, last = PF1SpellTargetRules.clipRectangle(x1, y1, dx, dy, -pad, -pad,
        state.camera.w + pad, state.camera.h + pad)
    if not first or first > last then return end
    local ux, uy = dx/length, dy/length
    local ax, ay = x1 + dx*first - ux*half, y1 + dy*first - uy*half
    local bx, by = x1 + dx*last + ux*half, y1 + dy*last + uy*half
    local ox, oy = -uy*half, ux*half
    local points = {
        { x = ax + ox, y = ay + oy }, { x = bx + ox, y = by + oy },
        { x = bx - ox, y = by - oy }, { x = ax - ox, y = ay - oy },
    }
    paintStroke(state, points, math.abs(dx) < math.abs(dy), width, color)
end
