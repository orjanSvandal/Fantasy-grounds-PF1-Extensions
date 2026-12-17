-- The exported barriers have XY geometry only. Apply them to the whole
-- height of the template. The existing shape tests still determine whether
-- any part of a creature's footprint is inside the spell in three dimensions.
local epsilon = 0.000001

local function cross(ax, ay, bx, by)
    return ax*by - ay*bx
end

local function overlaps(wall, left, top, right, bottom)
    return wall.right >= left - epsilon and wall.left <= right + epsilon
        and wall.bottom >= top - epsilon and wall.top <= bottom + epsilon
end

local function onBarrier(walls, x, y)
    for _, wall in ipairs(walls) do
        if overlaps(wall, x, y, x, y) then
            local dx, dy = wall.bx - wall.ax, wall.by - wall.ay
            if math.abs(cross(dx, dy, x - wall.ax, y - wall.ay)) <= epsilon*(math.abs(dx) + math.abs(dy)) then
                return true
            end
        end
    end
    return false
end

local function intersection(wall, x, y, dx, dy)
    local nx, ny = wall.bx - wall.ax, wall.by - wall.ay
    local qx, qy = wall.ax - x, wall.ay - y
    local denominator = cross(dx, dy, nx, ny)
    if math.abs(denominator) > epsilon then
        local t, u = cross(qx, qy, nx, ny)/denominator, cross(qx, qy, dx, dy)/denominator
        -- Include wall endpoints. A diagonal may not slip through the grid
        -- corner where two barriers meet or turn across a wall's tip.
        if t >= -epsilon and t <= 1 + epsilon and u >= -epsilon and u <= 1 + epsilon then
            return math.max(0, math.min(1, t))
        end
    elseif math.abs(cross(qx, qy, dx, dy)) <= epsilon*(math.abs(dx) + math.abs(dy)) then
        local length2 = dx*dx + dy*dy
        local a = (qx*dx + qy*dy)/length2
        local b = a + (nx*dx + ny*dy)/length2
        local first, last = math.max(0, math.min(a, b)), math.min(1, math.max(a, b))
        if first <= last then return first end
    end
end

local function crossing(walls, x, y, endX, endY)
    local dx, dy = endX - x, endY - y
    if math.abs(dx) + math.abs(dy) <= epsilon then return end
    local left, right = math.min(x, endX), math.max(x, endX)
    local top, bottom = math.min(y, endY), math.max(y, endY)
    local first
    for _, wall in ipairs(walls) do
        if overlaps(wall, left, top, right, bottom) then
            local hit = intersection(wall, x, y, dx, dy)
            if hit and (not first or hit < first) then first = hit end
        end
    end
    return first
end

local function anyFootprintPoint(token, step, visit)
    local cells = token.cells or 1
    for j = 1, cells do
        for i = 1, cells do
            local x = token.x + (i - (cells + 1)/2)*step
            local y = token.y + (j - (cells + 1)/2)*step
            if visit(x, y) then return true end
        end
    end
    return false
end

function hasDirectPath(map, source, target, step)
    if source == target or (source.path and source.path == target.path) or #map.segments == 0 then return true end
    return anyFootprintPoint(source, step, function(x, y)
        return anyFootprintPoint(target, step, function(endX, endY)
            return not crossing(map.segments, x, y, endX, endY)
        end)
    end)
end

function cubePlacement(map, side)
    local walls = map.segments
    if #walls == 0 then return end
    local half, checked = side/2, {}
    local rules = PF1SpellTargetRules
    local function openFootprint(cell)
        local left, top = cell.x - half, cell.y - half
        local right, bottom = cell.x + half, cell.y + half
        for _, wall in ipairs(walls) do
            if overlaps(wall, left, top, right, bottom) then
                local dx, dy = wall.bx - wall.ax, wall.by - wall.ay
                local first, last = rules.clipRectangle(wall.ax, wall.ay, dx, dy, left, top, right, bottom)
                if first and first <= last then
                    local t = (first + last)/2
                    local x, y = wall.ax + dx*t, wall.ay + dy*t
                    if math.abs(x - cell.x) < half - epsilon and math.abs(y - cell.y) < half - epsilon then return false end
                end
            end
        end
        return true
    end
    return function(previous, cell)
        -- Occupancy and joins test the wall in XY at every elevation.
        -- A cube can share a wall face, but its interior must be clear and
        -- the route cannot step across a blocked shared face.
        local key = cell.x .. "," .. cell.y
        if checked[key] == nil then checked[key] = openFootprint(cell) end
        return checked[key] and (not previous or not crossing(walls, previous.x, previous.y, cell.x, cell.y))
    end
end

local function push(queue, item)
    local i = #queue + 1
    while i > 1 do
        local parent = math.floor(i/2)
        if queue[parent].cost <= item.cost then break end
        queue[i], i = queue[parent], parent
    end
    queue[i] = item
end

local function pop(queue)
    local first = queue[1]
    local last = table.remove(queue)
    if #queue == 0 then return first end
    local i = 1
    while 2*i <= #queue do
        local child = 2*i
        if queue[child + 1] and queue[child + 1].cost < queue[child].cost then child = child + 1 end
        if queue[child].cost >= last.cost then break end
        queue[i], i = queue[child], child
    end
    queue[i] = last
    return first
end

local function center(grid, i, j)
    return grid.offsetX + (i + 0.5)*grid.step, grid.offsetY + (j + 0.5)*grid.step
end

local function nearby(grid, x, y, visit)
    local left = math.floor((x - grid.offsetX)/grid.step - 0.5)
    local top = math.floor((y - grid.offsetY)/grid.step - 0.5)
    for i = left, left + 1 do
        for j = top, top + 1 do
            local cx, cy = center(grid, i, j)
            local distance = math.sqrt((cx - x)^2 + (cy - y)^2)
            if visit(i, j, cx, cy, distance) then return true end
        end
    end
    return false
end

local directions = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 1, 1 }, { -1, 1 }, { 1, -1 }, { -1, -1 } }

local function routes(walls, source, grid, radius)
    -- Dijkstra on cell centers. Match Spell Targeting's existing geometric
    -- range model, so a diagonal has its geometric length. The same radius
    -- bounds the entire search, including the first hop from an off-grid point.
    local distance, queue = {}, {}
    local function offer(i, j, cx, cy, cost, fromX, fromY)
        if cost > radius + epsilon then return end
        local column = distance[i]
        local best = column and column[j]
        if best and best <= cost + epsilon then return end
        if crossing(walls, fromX, fromY, cx, cy) then return end
        if not column then column = {}; distance[i] = column end
        column[j] = cost
        push(queue, { i = i, j = j, x = cx, y = cy, cost = cost })
    end
    anyFootprintPoint(source, grid.step, function(x, y)
        if not onBarrier(walls, x, y) then
            nearby(grid, x, y, function(i, j, cx, cy, cost) offer(i, j, cx, cy, cost, x, y) end)
        end
    end)
    local diagonal = math.sqrt(2)*grid.step
    while #queue > 0 do
        local point = pop(queue)
        if point.cost == distance[point.i][point.j] then
            for n, direction in ipairs(directions) do
                local i, j = point.i + direction[1], point.j + direction[2]
                local cx, cy = center(grid, i, j)
                local cost = point.cost + (n <= 4 and grid.step or diagonal)
                offer(i, j, cx, cy, cost, point.x, point.y)
            end
        end
    end
    return distance
end

local function routeReaches(distances, walls, grid, x, y, budget)
    return nearby(grid, x, y, function(i, j, px, py, cost)
        local length = distances[i] and distances[i][j]
        return length and length + cost <= budget + epsilon and not crossing(walls, px, py, x, y)
    end)
end

local function burstFilter(map, walls, anchor, radius, grid, spread)
    local canDetour = spread and radius <= 40*grid.step
    local distances
    return function(token)
        if hasDirectPath(map, anchor, token, grid.step) then return true end
        if not canDetour then return false end
        local zGap = math.max(0, (token.z or 0) - anchor.top, anchor.z - (token.top or token.z or 0))
        if zGap > radius then return false end
        local budget = math.sqrt(radius*radius - zGap*zGap)
        if not distances then distances = routes(walls, anchor, grid, radius) end
        return anyFootprintPoint(token, grid.step, function(x, y)
            return routeReaches(distances, walls, grid, x, y, budget)
        end)
    end, spread and not canDetour and "Detours exceed 40 grid squares." or nil
end

function prepare(map, area, grid, spread, startToken)
    local origin, radius = area.origin, area.size
    local walls, x, y = {}, origin.x, origin.y
    local bound = radius + (area.burstAnchor and area.burstAnchor.half or 0)
    for _, wall in ipairs(map.segments) do
        if overlaps(wall, x - bound, y - bound, x + bound, y + bound) then walls[#walls + 1] = wall end
    end
    if area.burstAnchor then return burstFilter(map, walls, area.burstAnchor, radius, grid, spread) end
    if #walls == 0 then return function() return true end end
    if onBarrier(walls, x, y) then
        -- A snapped corner can sit exactly on a wall. Start the collision
        -- test infinitesimally toward the creature that fixes the start side.
        if startToken then
            local dx, dy = startToken.x - x, startToken.y - y
            local distance = math.sqrt(dx*dx + dy*dy)
            if distance > epsilon then x, y = x + dx/distance*0.0001, y + dy/distance*0.0001 end
        end
        if onBarrier(walls, x, y) then return function() return false end, "Start on a barrier. Move to another corner." end
    end

    local rules = PF1SpellTargetRules
    if area.shape == "line" then
        local hit = crossing(walls, x, y, origin.x + area.dx*radius, origin.y + area.dy*radius)
        if not hit then return function() return true end end
        local clipped = { shape = "line", origin = origin, dx = area.dx, dy = area.dy, dz = area.dz,
            step = grid.step, size = math.max(0, radius*hit - math.max(0.0001, radius*0.000002)) }
        return function(token)
            if not rules.inside(clipped, token) then return false end
            -- A wall can cut through a grid square. A corner of that square
            -- touching the near part of the line is insufficient when the
            -- occupied cell itself is on the far side of the barrier.
            return anyFootprintPoint(token, grid.step, function(cx, cy)
                local square = { x = cx, y = cy, half = grid.step/2, z = token.z, top = token.top }
                return rules.inside(clipped, square) and not crossing(walls, x, y, cx, cy)
            end)
        end, nil, clipped
    end

    if spread and radius > 40*grid.step then return nil, "Spread exceeds 40 grid squares." end
    local distances
    local function reaches(cx, cy, zGap)
        if not crossing(walls, x, y, cx, cy) then return true end
        if not spread then return false end
        -- A creature whose height is separated from the origin has less
        -- horizontal range available. Use the same spherical distance as an
        -- unobstructed area when checking the length of the detour.
        local budget = math.sqrt(math.max(0, radius*radius - zGap*zGap))
        if not distances then distances = routes(walls, { x = x, y = y }, grid, radius) end
        return routeReaches(distances, walls, grid, cx, cy, budget)
    end

    return function(token)
        local base = token.z or 0
        local top, z = token.top or base, origin.z or 0
        local zGap = math.max(0, base - z, z - top)
        return anyFootprintPoint(token, grid.step, function(cx, cy)
            return rules.intersectsColumn(area, cx, cy, base, top) and reaches(cx, cy, zGap)
        end)
    end
end
