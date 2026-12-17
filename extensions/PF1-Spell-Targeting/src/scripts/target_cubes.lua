-- A placement has its own 3D lattice. The first cube fixes the XY grid
-- alignment and the base of layer zero.
local neighbors = { { 1, 0, 0 }, { -1, 0, 0 }, { 0, 1, 0 }, { 0, -1, 0 }, { 0, 0, 1 }, { 0, 0, -1 } }

local function key(col, row, layer)
    return col .. ":" .. row .. ":" .. layer
end

function create(point, side, step, offsetX, offsetY)
    local x, y = point.x - side/2, point.y - side/2
    if step then
        x = offsetX + math.floor((point.x - offsetX)/step)*step
        y = offsetY + math.floor((point.y - offsetY)/step)*step
    end
    return { x = x, y = y, z = point.z or 0, side = side, cells = {}, order = {} }
end

function layerAt(layout, z)
    return math.floor((z - layout.z)/layout.side + 0.5)
end

function at(layout, point)
    local col, row = math.floor((point.x - layout.x)/layout.side), math.floor((point.y - layout.y)/layout.side)
    local layer = layerAt(layout, point.z or layout.z)
    return col, row, layer, layout.cells[key(col, row, layer)]
end

function center(layout, col, row, layer)
    return layout.x + (col + 0.5)*layout.side, layout.y + (row + 0.5)*layout.side, layout.z + layer*layout.side
end

local function cube(layout, col, row, layer)
    local x, y, z = center(layout, col, row, layer)
    return { col = col, row = row, layer = layer, id = key(col, row, layer), x = x, y = y, z = z }
end

-- Convert the placed columns to cube positions for the ordinary 3D renderer
-- and for callers of the cube placement API. The working layout stays flat.
function stack(layout, layers)
    local blocks = {}
    for _, column in ipairs(layout.order) do
        for layer = 0, layers - 1 do
            if column.points then
                blocks[#blocks + 1] = { x = column.x, y = column.y, z = column.z + layer*layout.side,
                    col = column.col, row = column.row, layer = layer, points = column.points }
            else blocks[#blocks + 1] = cube(layout, column.col, column.row, layer) end
        end
    end
    return blocks
end

local function remove(layout, id, canJoin)
    layout.cells[id] = nil
    local first = layout.cells[key(0, 0, 0)]
    local kept, reachable = {}, {}
    if first then
        local queue = { first }
        reachable[first.id] = true
        local i = 1
        while i <= #queue do
            local cell = queue[i]
            for _, delta in ipairs(neighbors) do
                local nextCell = layout.cells[key(cell.col + delta[1], cell.row + delta[2], cell.layer + delta[3])]
                if nextCell and not reachable[nextCell.id] and (not canJoin or canJoin(cell, nextCell)) then
                    reachable[nextCell.id] = true
                    queue[#queue + 1] = nextCell
                end
            end
            i = i + 1
        end
    end
    for _, cell in ipairs(layout.order) do
        if reachable[cell.id] then kept[#kept + 1] = cell
        else layout.cells[cell.id] = nil end
    end
    local dropped = #layout.order - #kept - 1
    layout.order = kept
    return dropped
end

local function directRoute(layout, last, tip, remaining, canPlace, canJoin)
    local position, destination = { last.col, last.row, last.layer }, { tip.col, tip.row, tip.layer }
    local distance, direction, taken = {}, {}, { 0, 0, 0 }
    local route = {}
    for axis = 1, 3 do
        local delta = destination[axis] - position[axis]
        distance[axis], direction[axis] = math.abs(delta), delta < 0 and -1 or 1
    end
    -- Walk the next grid face reached by the line between cube centers.
    -- Resolve simultaneous crossings in X, Y, Z order for face connectivity.
    while true do
        local nextAxis, first = nil, math.huge
        for axis = 1, 3 do
            if taken[axis] < distance[axis] then
                local crossing = (taken[axis] + 0.5)/distance[axis]
                if crossing < first then nextAxis, first = axis, crossing end
            end
        end
        if not nextAxis then return route end
        position[nextAxis] = position[nextAxis] + direction[nextAxis]
        taken[nextAxis] = taken[nextAxis] + 1
        local nextCell = cube(layout, position[1], position[2], position[3])
        if canJoin and not canJoin(last, nextCell) then return route, "wall" end
        if not layout.cells[nextCell.id] then
            if #route >= remaining then return route, "limit" end
            if not canPlace(nextCell.x, nextCell.y, nextCell.z) then return route, "range" end
            route[#route + 1] = nextCell
        end
        last = nextCell
    end
end

local function gridDistance(a, b)
    return math.abs(a.col - b.col) + math.abs(a.row - b.row) + math.abs(a.layer - b.layer)
end

local function spreadRoute(layout, tip, remaining, canPlace, canJoin, rangeLayer)
    if not canPlace(tip.x, tip.y, tip.z) or not canJoin(nil, tip) then return end
    -- Every placed cube is already connected and counts as a free starting
    -- point. BFS finds the fewest new face-connected cubes around the wall.
    local queue, seen = {}, {}
    local fromLayer, toLayer = math.min(tip.layer, rangeLayer or tip.layer), math.max(tip.layer, rangeLayer or tip.layer)
    for _, cell in ipairs(layout.order) do
        fromLayer, toLayer = math.min(fromLayer, cell.layer), math.max(toLayer, cell.layer)
        if gridDistance(cell, tip) <= remaining then queue[#queue + 1] = { cell = cell, cost = 0 } end
    end
    local i = 1
    while i <= #queue do
        local node = queue[i]
        if node.cell.id == tip.id then
            local reversed, route = {}, {}
            while node.previous do
                reversed[#reversed + 1], node = node.cell, node.previous
            end
            for n = #reversed, 1, -1 do route[#route + 1] = reversed[n] end
            return route
        end
        local from, cost = node.cell, node.cost + 1
        for _, delta in ipairs(neighbors) do
            local c, r, l = from.col + delta[1], from.row + delta[2], from.layer + delta[3]
            -- Walls extend vertically. Leaving the span of the endpoints
            -- and casting height can only spend cubes and casting range.
            if l >= fromLayer and l <= toLayer and cost + math.abs(c - tip.col) + math.abs(r - tip.row)
                + math.abs(l - tip.layer) <= remaining then
                local nextCell = cube(layout, c, r, l)
                if not seen[nextCell.id] and not layout.cells[nextCell.id]
                    and canPlace(nextCell.x, nextCell.y, nextCell.z) and canJoin(from, nextCell) then
                    seen[nextCell.id] = true
                    queue[#queue + 1] = { cell = nextCell, cost = cost, previous = node }
                end
            end
        end
        i = i + 1
    end
end

function place(layout, point, limit, canPlace, canJoin, spread, rangeLayer)
    local col, row, layer, occupied = at(layout, point)
    if occupied then return nil, remove(layout, occupied.id, canJoin) end

    local tip, last = cube(layout, col, row, layer), layout.order[#layout.order]
    local remaining = limit - #layout.order
    if remaining <= 0 then return "limit" end
    local route, reason
    if last then
        route, reason = directRoute(layout, last, tip, remaining, canPlace, canJoin)
        if reason == "wall" and spread then
            local around = spreadRoute(layout, tip, remaining, canPlace, canJoin, rangeLayer)
            if around then route, reason = around, nil end
        end
    else
        if not canPlace(tip.x, tip.y, tip.z) then return "range" end
        if canJoin and not canJoin(nil, tip) then return "wall" end
        route = { tip }
    end
    for _, cell in ipairs(route) do
        layout.cells[cell.id] = cell
        layout.order[#layout.order + 1] = cell
    end
    return reason
end
