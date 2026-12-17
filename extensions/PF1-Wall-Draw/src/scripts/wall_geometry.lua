local function key(col, row)
    return col .. "," .. row
end

local epsilon = 0.000001

local function pointAt(path, distance, index)
    while index < #path and path[index].distance < distance do index = index + 1 end
    local a, b = path[index - 1], path[index]
    local fraction = (distance - a.distance)/(b.distance - a.distance)
    return { x = a.x + (b.x - a.x)*fraction, y = a.y + (b.y - a.y)*fraction,
        z = a.z + (b.z - a.z)*fraction }, index
end

-- Put section boundaries at regular intervals along the whole path. Keep
-- any clicked corner inside a section so its artwork and breach follow the bend.
local function traceLine(profile, area, side, add)
    local origin = area.origin
    local baseZ = origin.z or 0
    local corners = area.points or { origin, { x = origin.x + area.dx*area.size, y = origin.y + area.dy*area.size,
        z = baseZ + (area.dz or 0)*area.size } }
    local path = { { x = origin.x, y = origin.y, z = baseZ, distance = 0 } }
    local length = 0
    for i = 2, #corners do
        local a, b = path[#path], corners[i]
        local z = b.z or baseZ
        local distance = math.sqrt((b.x - a.x)^2 + (b.y - a.y)^2 + (z - a.z)^2)
        if distance > epsilon then
            length = length + distance
            path[#path + 1] = { x = b.x, y = b.y, z = z, distance = length }
        end
    end
    if length < epsilon or length > profile.length*side/profile.size + epsilon then
        return nil, "Choose an end corner within the wall's maximum length."
    end

    local count = math.max(1, math.min(profile.columns, math.ceil((length - epsilon)/side)))
    local segment = 2
    for i = 1, count do
        local first = (i - 1)*side
        local last = i == count and length or i*side
        local start, at = pointAt(path, first, segment)
        local center = pointAt(path, (first + last)/2, at)
        local finish, nextSegment = pointAt(path, last, at)
        local points = { start }
        for j = at, nextSegment - 1 do
            local corner = path[j]
            if corner.distance > first + epsilon and corner.distance < last - epsilon then
                points[#points + 1] = { x = corner.x, y = corner.y, z = corner.z }
            end
        end
        points[#points + 1] = finish
        add(i, center, points)
        segment = nextSegment
    end
    return true
end

-- Split the confirmed Spell Targeting path into damageable wall sections.
function trace(profile, area, side)
    local origin = area.origin
    local order = {}
    local function add(index, center, points)
        order[index] = { x = center.x, y = center.y, z = center.z or origin.z, col = index - 1, row = 0, points = points }
    end
    if area.shape == "circle" then
        local radius, count = area.size, profile.columns
        local steps = math.ceil(48/count)
        local function point(angle)
            return { x = origin.x + radius*math.cos(angle), y = origin.y + radius*math.sin(angle) }
        end
        for i = 1, count do
            local points = {}
            for j = 0, steps do points[j + 1] = point(2*math.pi*((i - 1) + j/steps)/count) end
            add(i, point(2*math.pi*(i - 0.5)/count), points)
        end
    else
        local ok, reason = traceLine(profile, area, side, add)
        if not ok then return nil, reason end
    end
    return { order = order, side = side }
end

function encodePath(points)
    local coordinates = {}
    for _, p in ipairs(points) do
        local xy = string.format("%.6f,%.6f", p.x, p.y)
        coordinates[#coordinates + 1] = p.z and (xy .. string.format(",%.6f", p.z)) or xy
    end
    return table.concat(coordinates, " ")
end

function decodePath(text)
    if text == "" then return end
    local points = {}
    -- Previous wall records stored just XY. Their elevations remain in the
    -- panel records and their existing artwork can be redrawn directly.
    for coordinate in text:gmatch("%S+") do
        local x, y, z = coordinate:match("^([^,]+),([^,]+),?([^,]*)$")
        local px, py = tonumber(x), tonumber(y)
        if px and py then points[#points + 1] = { x = px, y = py, z = tonumber(z) } end
    end
    if #points >= 2 then return points end
end

function readColumns(blocks)
    local columns, byPosition = {}, {}
    for _, block in ipairs(blocks) do
        local id = key(block.col, block.row)
        local column = byPosition[id]
        if not column then
            column = { x = block.x, y = block.y, col = block.col, row = block.row, panels = {}, points = block.points }
            columns[#columns + 1], byPosition[id] = column, column
        end
        column.panels[#column.panels + 1] = block
    end
    return columns
end

local function traceBands(bands, column)
    for i = 2, #column.points do
        local a, b = column.points[i - 1], column.points[i]
        bands[#bands + 1] = { x1 = a.x, y1 = a.y, x2 = b.x, y2 = b.y, column = column }
    end
end

function sectionBands(columns, size)
    local structure, bands = {}, {}
    for _, column in ipairs(columns) do structure[key(column.col, column.row)] = column end
    for _, column in ipairs(columns) do
        if column.points then
            traceBands(bands, column)
        else
            local west = structure[key(column.col - 1, column.row)] ~= nil
            local east = structure[key(column.col + 1, column.row)] ~= nil
            local north = structure[key(column.col, column.row - 1)] ~= nil
            local south = structure[key(column.col, column.row + 1)] ~= nil
            local half, x, y = size/2, column.x, column.y
            -- Keep the original wall face after a breach. A missing neighbor
            -- must not rotate or extend the surviving stone into the hole.
            if west or east or not (north or south) then
                local full = not (north or south)
                bands[#bands + 1] = { x1 = x - ((west or full) and half or 0), y1 = y,
                    x2 = x + ((east or full) and half or 0), y2 = y, column = column }
            end
            if north or south then
                local full = not (west or east)
                bands[#bands + 1] = { x1 = x, y1 = y - ((north or full) and half or 0),
                    x2 = x, y2 = y + ((south or full) and half or 0), column = column }
            end
        end
    end
    return bands
end

local function distanceToPath(points, x, y)
    local closest = math.huge
    for i = 2, #points do
        local a, b = points[i - 1], points[i]
        local dx, dy = b.x - a.x, b.y - a.y
        local distance = dx*dx + dy*dy
        if distance > 0 then
            local t = math.max(0, math.min(1, ((x - a.x)*dx + (y - a.y)*dy)/distance))
            closest = math.min(closest, (x - a.x - t*dx)^2 + (y - a.y - t*dy)^2)
        end
    end
    return closest
end

function columnAt(columns, size, x, y)
    local best, closest = nil, (size/3)^2
    for index, column in ipairs(columns) do
        if column.points then
            local distance = distanceToPath(column.points, x, y)
            if distance < closest then best, closest = index, distance end
        elseif x >= column.x - size/2 and x < column.x + size/2
            and y >= column.y - size/2 and y < column.y + size/2 then return index end
    end
    return best
end
