-- Range expressions use ruleset distance units. The map controller converts
-- the resolved values to map pixels before testing geometry.
-- A spread setting of -1 follows the selected shape and spell text.
local tDefaults = {
    saveFilter = "normal", targetRange = "",
    shape = "circle", participants = "self", destination = "map", origin = "point", endOrigin = "", faction = "all", excludeSelf = 0,
    sizeMode = "fixed", sizeFixed = 20, sizeBase = 0, sizeStep = 1, sizeMultiplier = 1, sizeSkill = "",
    rangeMode = "spell", rangeFixed = 30, rangeBase = 0, rangeStep = 1, rangeMultiplier = 1, rangeSkill = "",
    countMode = "unlimited", countFixed = 1, countBase = 0, countStep = 1, countMultiplier = 1, countSkill = "", countCap = 0,
    coneAngle = 90, spacingMode = "pairwise", maxSpacing = 0, spread = -1,
    createToken = 0, tokenRounds = -1,
}
local tNumberWords = { a = 1, an = 1, one = 1, two = 2, three = 3, four = 4, five = 5,
    six = 6, seven = 7, eight = 8, nine = 9, ten = 10, twelve = 12, twenty = 20 }
local tRangePresets = { close = { base = 25, step = 2, perStep = 5 },
    medium = { base = 100, step = 1, perStep = 10 }, long = { base = 400, step = 1, perStep = 40 } }
local sLevelRequired = "Set the caster level on this spell's casting group to use that formula."

function read(node, spellRange)
    local config = {}
    for key, value in pairs(tDefaults) do config[key] = node and DB.getValue(node, "pf1at." .. key, value) or value end
    if config.shape == "teleport" then config.excludeSelf = 0 end
    if config.countMode == "clplusone" then config.countMode, config.countBase = "cl", 1 end
    -- Older Cast actions stored a request to read the original spell text.
    if config.rangeMode == "spell" and spellRange ~= nil then
        for key, value in pairs(spellRangeConfig(spellRange, config.rangeMultiplier)) do config[key] = value end
    end
    return config
end

function hasSavedSettings(node)
    return DB.getValue(node, "pf1at.shape", "") ~= ""
end

function save(node, config)
    if config.shape == "teleport" then config.excludeSelf = 0 end
    for key, default in pairs(tDefaults) do
        if config.shape == "teleport" or (key ~= "participants" and key ~= "destination" and key ~= "targetRange") then
            DB.setValue(node, "pf1at." .. key, type(default), config[key] or default)
        end
    end
end

function parseNumber(text)
    return tonumber(text) or tNumberWords[text]
end

local function levelSuffix(text)
    return text:match("^[%.%s%-]*/%s*(.*)") or text:match("^[%.%s%-]*per%s+(.*)")
        or text:match("^[%.%s%-]*for%s+every%s+(.*)") or text:match("^[%.%s%-]*every%s+(.*)")
end

function levelStep(text)
    local tail = levelSuffix(text)
    if not tail then return end
    tail = tail:gsub("^every%s+", ""):gsub("^caster%s+", "")
    local rest = tail:match("^levels?%f[%A](.*)$")
    if rest then return 1, rest end
    local amount, label = tail:match("^(%w+)[%s%-]+(.+)$")
    local step = parseNumber(amount)
    if step and step >= 1 then
        label = label:gsub("^full%s+", ""):gsub("^caster%s+", "")
        rest = label:match("^levels?%f[%A](.*)$")
        if rest then return step, rest end
    end
end

local function readFeet(text)
    local value, unit, tail = text:match("^([%d%.,]+)[%s%.%-]*([%a]+)(.*)$")
    if not value then return end
    local n = tonumber((value:gsub(",", "")))
    if not n then return end
    if unit == "mile" or unit == "miles" then n = n * 5280
    elseif unit ~= "ft" and unit ~= "feet" and unit ~= "foot" then return end
    return n, tail
end

local function addedDistance(tail)
    return tail:match("^[%.,%s]*%+%s*(.+)") or tail:match("^[%.,%s]+plus%s+(.+)")
end

function readSpellRange(text)
    local range = (text or ""):lower():gsub("^%s*range%f[%A]%s*:?%s*", ""):gsub("^%s+", "")
    range = range:gsub("^up%s+to%s+", "")
    local category = range:match("^(%a+)")
    if category == "short" then category = "close" end
    if tRangePresets[category] or category == "unlimited" or category == "touch" then return category end
    if category == "personal" then return "fixed", 0 end

    local feet, tail = readFeet(range)
    local extra
    if feet then
        extra = addedDistance(tail)
    else
        local amount, suffix = range:match("^([%d%.,]+)(.*)$")
        extra = suffix and addedDistance(suffix)
        feet = extra and tonumber((amount:gsub(",", "")))
    end
    if not feet then return end
    if extra then
        local amount, levels = readFeet(extra)
        local step = amount and levelStep(levels)
        if not step then return end
        for mode, preset in pairs(tRangePresets) do
            if feet == preset.base and amount == preset.perStep and step == preset.step then return mode end
        end
        return "cl", amount, step, feet
    end
    local step = levelStep(tail)
    if step then return "cl", feet, step, 0 end
    if not levelSuffix(tail) then return "fixed", feet end
end

function spellRangeConfig(spellRange, multiplier)
    local mode, value, step, base = readSpellRange(spellRange)
    local scale = multiplier or 1
    local config = { rangeMode = mode or "unlimited", rangeMultiplier = scale, rangeUnknown = not mode }
    if mode == "fixed" then
        config.rangeFixed = value
    elseif mode == "cl" then
        config.rangeBase, config.rangeStep, config.rangeMultiplier = base*scale, step, value*scale
    end
    return config
end

local function stepped(value, step, multiplier, base)
    return base + math.floor(value/step)*multiplier
end

local function checked(value)
    if not (value >= 0 and value < math.huge) then return nil, "Enter a finite, non-negative value." end
    return value
end

local function quantity(mode, fixed, multiplier, cl, reach)
    if mode == "unlimited" then return nil end
    local n
    if mode == "fixed" then n = fixed
    elseif mode == "touch" then n = reach
    elseif cl and cl > 0 then
        local preset = tRangePresets[mode]
        if preset then n = stepped(cl, preset.step, preset.perStep, preset.base) end
    end
    if not n then return nil, sLevelRequired end
    return checked(n * multiplier)
end

local function configuredQuantity(config, field, cl, actor, reach)
    local mode, multiplier = config[field .. "Mode"], config[field .. "Multiplier"]
    if mode ~= "cl" and mode ~= "skill" and mode ~= "clplusone" then
        return quantity(mode, config[field .. "Fixed"], multiplier, cl, reach)
    end
    local value, step = cl, config[field .. "Step"] or 1
    local base = mode == "clplusone" and 1 or (config[field .. "Base"] or 0)
    if mode == "skill" then
        local problem
        value, problem = PF1SpellTargetSkills.ranks(actor, config[field .. "Skill"])
        if value == nil then return nil, problem end
    elseif not cl or cl <= 0 then
        return nil, sLevelRequired
    end
    if not (step > 0 and step < math.huge) then return nil, "Enter a positive number in Every." end
    local result, problem = checked(stepped(value, step, multiplier, base))
    if result and field ~= "count" then result = math.floor(result + 0.5) end
    return result, problem
end

function endpoint(config)
    if config.endOrigin and config.endOrigin ~= "" then return config.endOrigin end
    return config.shape == "line" and config.origin == "point" and "point" or "direction"
end

function resolveRange(config, cl, spellRange, reach, actor)
    if config.rangeMode == "spell" then config = spellRangeConfig(spellRange, config.rangeMultiplier) end
    local distance, errorText = configuredQuantity(config, "range", cl, actor, reach)
    return distance, errorText, config.rangeUnknown
end

function defaultSpread(shape, spreadKeyword)
    return (shape == "cubes" or spreadKeyword) and 1 or 0
end

function resolve(config, cl, spellRange, reach, spreadKeyword, actor)
    local spread = config.spread
    if spread ~= 0 and spread ~= 1 then spread = defaultSpread(config.shape, spreadKeyword) end
    local result = { shape = config.shape, origin = config.origin, faction = config.faction,
        excludeSelf = config.excludeSelf == 1, spread = spread == 1,
        endOrigin = endpoint(config), coneAngle = config.coneAngle, createToken = config.createToken == 1 }
    local errorText
    result.range, errorText, result.rangeUnknown = resolveRange(config, cl, spellRange, reach, actor)
    if errorText then return nil, errorText end
    if config.shape == "teleport" then
        result.teleport, result.firstSelf = config.destination, config.participants == "self"
        result.excludeSelf = false
        result.targetRange = result.range
        local text = tostring(config.targetRange or ""):lower():match("^%s*(.-)%s*$")
        if text == "unlimited" then result.targetRange = nil
        elseif text ~= "" then
            local feet = tonumber(text)
            if not feet or feet < 0 or feet >= math.huge then return nil, "Enter target range in feet or Unlimited." end
            result.targetRange = feet
        end
        result.shape, result.origin, result.createToken = "targets", "caster", false
    elseif config.shape ~= "targets" or config.origin ~= "caster" then
        result.size, errorText = configuredQuantity(config, "size", cl, actor)
        if errorText then return nil, errorText end
        if not result.size or result.size <= 0 then return nil, "The area size must be greater than zero." end
    end
    result.cap, errorText = configuredQuantity(config, "count", cl, actor)
    if errorText then return nil, errorText end
    if config.countCap > 0 then result.cap = math.min(result.cap or config.countCap, config.countCap) end
    if result.cap then result.cap = math.floor(result.cap) end
    if result.teleport and result.cap and result.cap < 1 then return nil, "Teleport requires at least one target." end
    if config.shape == "cubes" then
        if not result.cap or result.cap < 1 then return nil, "Set a maximum of at least one cube in Area Targets." end
        result.origin, result.cubeLimit, result.cap = "point", result.cap, nil
    elseif result.shape == "targets" then
        result.spacingMode = config.spacingMode
        if config.maxSpacing and config.maxSpacing > 0 then result.maxSpacing = config.maxSpacing end
    end
    if config.shape == "cone" and (result.coneAngle <= 0 or result.coneAngle >= 360) then
        return nil, "Enter a cone angle between 0 and 360 degrees."
    end
    return result
end

-- Use token centers horizontally and the gap between vertical spans. A map
-- point has zero height. Creatures whose spans overlap have no vertical gap.
function distance2(a, b)
    local az, bz = a.z or 0, b.z or 0
    local dz = math.max(0, az - (b.top or bz), bz - (a.top or az))
    return (a.x - b.x)^2 + (a.y - b.y)^2 + dz^2
end

function within(a, b, distance)
    return not distance or distance2(a, b) <= distance^2 + 0.001
end

-- Fantasy Grounds measures between occupied squares in the map's units.
function tokenDistance(a, b)
    if a.path == b.path then return 0 end
    return Token.getDistanceBetween(a.token, b.token)
end

function withinTokenRange(a, b, limit)
    if not limit then return true end
    local distance = tokenDistance(a, b)
    return distance ~= nil and distance <= limit
end

function farthestPair(tokens, fromPrimary)
    local first, second, longest
    local last = fromPrimary and math.min(1, #tokens - 1) or #tokens - 1
    for i = 1, last do
        for j = i + 1, #tokens do
            local distance = tokenDistance(tokens[i], tokens[j])
            if distance and (not longest or distance > longest) then
                first, second, longest = tokens[i], tokens[j], distance
            end
        end
    end
    return first, second, longest
end

function eligible(source, target, settings)
    if target.path == source.path and settings.excludeSelf then return false end
    if settings.faction == "all" then return true end
    if settings.faction == "allies" then
        return target.path == source.path or (source.faction ~= "" and source.faction == target.faction)
    end
    return (source.faction == "friend" and target.faction == "foe")
        or (source.faction == "foe" and target.faction == "friend")
end

function snapCorner(point, step, offsetX, offsetY)
    return { x = math.floor((point.x - offsetX)/step + 0.5)*step + offsetX,
        y = math.floor((point.y - offsetY)/step + 0.5)*step + offsetY, z = point.z }
end

function horizontalRadius(length, rise)
    if math.abs(rise) > length + 0.000001 then return end
    return math.sqrt(math.max(0, length^2 - rise^2))
end

local function snapTip(origin, dx, dy, dz, size, grid)
    local idealX, idealY = origin.x + dx, origin.y + dy
    local nearest = snapCorner({ x = idealX, y = idealY }, grid.step, grid.offsetX, grid.offsetY)
    local bestX, bestY, error2
    -- The ideal tip is within range. Round toward the start if its nearest
    -- corner would extend the spell. Looking one corner farther in each
    -- direction also handles diagonal casts and short elevated endpoints.
    for j = -1, 1 do
        for i = -1, 1 do
            local x, y = nearest.x + i*grid.step, nearest.y + j*grid.step
            local tx, ty = x - origin.x, y - origin.y
            local length2 = tx*tx + ty*ty + dz*dz
            local delta = (x - idealX)^2 + (y - idealY)^2
            if length2 >= 0.0001 and length2 <= size*size + 0.000001 and (not error2 or delta < error2) then
                bestX, bestY, error2 = tx, ty, delta
            end
        end
    end
    return bestX, bestY
end

function template(shape, origin, aim, size, angle, step, variableLength, cornerGrid)
    local area = { shape = shape, origin = origin, size = size, step = step }
    if shape == "line" or shape == "cone" then
        if not aim then return end
        local dx, dy = aim.x - origin.x, aim.y - origin.y
        local dz = (aim.z or origin.z or 0) - (origin.z or 0)
        if not variableLength then
            local maxHorizontal = horizontalRadius(size, dz)
            if not maxHorizontal then return nil, "The height difference exceeds the spell's length." end
            local horizontal = math.sqrt(dx^2 + dy^2)
            -- When the click gives only a bearing, retain the absolute height
            -- entered for the tip of the full-length template.
            if horizontal < 0.01 then
                if maxHorizontal >= 0.01 then return nil, "Click away from the origin to choose a direction." end
                dx, dy = 0, 0
            else
                dx, dy = dx*maxHorizontal/horizontal, dy*maxHorizontal/horizontal
            end
        end
        local length = math.sqrt(dx^2 + dy^2 + dz^2)
        if length < 0.01 then return end
        area.clipped = variableLength and length > size + 0.000001 or nil
        if cornerGrid then
            local factor = math.min(1, size/length)
            dz = dz*factor
            dx, dy = snapTip(origin, dx*factor, dy*factor, dz, size, cornerGrid)
            if not dx then return nil, "No grid corner at this height is within the spell's length." end
            length = math.sqrt(dx^2 + dy^2 + dz^2)
        end
        area.dx, area.dy, area.dz = dx/length, dy/length, dz/length
        if variableLength or cornerGrid then area.size = math.min(size, length) end
        if shape == "cone" then
            area.halfAngle = math.rad(angle/2)
            area.cosAngle = math.cos(area.halfAngle)
        end
    end
    return area
end

-- Return the closed interval along a segment that touches this slab.
function clipAxis(origin, delta, low, high)
    local epsilon = 0.000001
    if math.abs(delta) < epsilon then
        if origin >= low - epsilon and origin <= high + epsilon then return 0, 1 end
        return
    end
    local a, b = (low - origin)/delta, (high - origin)/delta
    local first, last = math.max(0, math.min(a, b)), math.min(1, math.max(a, b))
    if first <= last + epsilon then return first, last end
end

function clipRectangle(x, y, dx, dy, left, top, right, bottom)
    local ax, bx = clipAxis(x, dx, left, right)
    local ay, by = clipAxis(y, dy, top, bottom)
    if ax and ay then
        local first, last = math.max(ax, ay), math.min(bx, by)
        if first <= last + 0.000001 then return first, last end
    end
end

local function insideFootprint(px, py, x, y, half)
    return math.abs(px - x) < half - 0.000001 and math.abs(py - y) < half - 0.000001
end

function lineFootprint(area, x, y, half)
    local origin, length = area.origin, area.size
    if length <= 0 then return end
    local dx, dy = area.dx*length, area.dy*length
    local first, last = clipRectangle(origin.x, origin.y, dx, dy,
        x - half, y - half, x + half, y + half)
    -- A corner touch has no interval. A ray along an edge does have an
    -- interval, but its midpoint still lies outside the open square.
    if not first or last <= first then return end
    local middle = (first + last)/2
    if insideFootprint(origin.x + dx*middle, origin.y + dy*middle, x, y, half) then return first, last end
end

local function intersectsLine(area, x, y, half, base, top)
    local first, last = lineFootprint(area, x, y, half)
    if not first then return false end
    local origin, length = area.origin, area.size
    local lower, upper = clipAxis(origin.z or 0, area.dz*length, base, top)
    if not lower then return false end
    first, last = math.max(first, lower), math.min(last, upper)
    if first > last then return false end
    local middle = (first + last)/2
    return insideFootprint(origin.x + area.dx*length*middle, origin.y + area.dy*length*middle, x, y, half)
end

local function inCone(area, horizontal2, dot, cosine, z)
    return dot + z*area.dz >= math.sqrt(horizontal2 + z^2)*cosine - 0.001
end

function coneHeightBounds(area)
    local c, s = area.cosAngle, math.sin(area.halfAngle)
    local horizontal = math.sqrt(math.max(0, 1 - area.dz^2))
    local rise = area.dz >= c and 1 or math.max(0, area.dz*c + horizontal*s)
    local drop = -area.dz >= c and 1 or math.max(0, -area.dz*c + horizontal*s)
    local base = area.origin.z or 0
    return base - area.size*drop, base + area.size*rise
end

-- Intersect the solid template at this XY position with a closed Z interval.
-- The renderer and token targeting both use this test for a cone's columns.
function intersectsColumn(area, x, y, base, top)
    local ox, oy = x - area.origin.x, y - area.origin.y
    local horizontal2 = ox^2 + oy^2
    local rise2 = area.size^2 - horizontal2
    if rise2 < -0.001 then return false end
    local rise, originZ = math.sqrt(math.max(0, rise2)), area.origin.z or 0
    local low, high = math.max(base - originZ, -rise), math.min(top - originZ, rise)
    if low > high + 0.000001 then return false end
    if area.shape ~= "cone" then return true end

    -- Clip the creature's vertical span to the sphere first. The cone may
    -- cut through the middle of that span even if neither endpoint is inside.
    if horizontal2 < 0.000001 and low <= 0 and high >= 0 then return true end
    local dot, cosine = ox*area.dx + oy*area.dy, area.cosAngle
    if inCone(area, horizontal2, dot, cosine, low) or inCone(area, horizontal2, dot, cosine, high) then return true end
    if dot > 0 then
        local best = area.dz*horizontal2/dot
        return best > low and best < high and inCone(area, horizontal2, dot, cosine, best)
    end
    return false
end

local function intersectsCubes(area, token)
    local size = area.size
    local tokenBase = token.z or 0
    local tokenTop = token.top or tokenBase
    -- Only a positive overlap counts. Creatures in the square next to a
    -- cube, or standing right on top of it, share a boundary but no volume.
    local half = size/2 + (token.half or 0) - 0.000001
    for _, block in ipairs(area.blocks) do
        if tokenTop > block.z and tokenBase < block.z + size
            and math.abs(token.x - block.x) < half and math.abs(token.y - block.y) < half then return true end
    end
    return false
end

local function burstDistance(area, token)
    local distance = tokenDistance(area.burstAnchor, token)
    if distance and distance <= area.tokenRadius then return distance end
end

function inside(area, token)
    if area.burstAnchor then return burstDistance(area, token) ~= nil end
    if area.shape == "cubes" then return intersectsCubes(area, token) end
    local base = token.z or 0
    local top = token.top or base
    local isLine, step = area.shape == "line", area.step or 0
    local cells = area.step and (token.cells or 1) or 1
    local half = cells > 1 and step/2 or token.half or step/2
    for iy = 1, cells do
        for ix = 1, cells do
            local x = token.x + (ix - (cells + 1)/2)*step
            local y = token.y + (iy - (cells + 1)/2)*step
            if isLine then
                if intersectsLine(area, x, y, half, base, top) then return true end
            elseif intersectsColumn(area, x, y, base, top) then return true end
        end
    end
    return false
end

local function areaDistance(area, token)
    if area.burstAnchor then return burstDistance(area, token) end
    if inside(area, token) then return distance2(token, area.origin) end
end

function pickArea(area, source, tokens, settings, excluded, passesWalls, picks)
    local eligibleTokens, selected, priority, distances, blocked = {}, {}, {}, {}, 0
    for index, path in ipairs(picks or {}) do priority[path] = index end
    for _, token in ipairs(tokens) do
        if priority[token.path] then
            eligibleTokens[#eligibleTokens + 1] = token
        elseif not excluded[token.path] and eligible(source, token, settings) then
            local distance = areaDistance(area, token)
            if distance then
                if not passesWalls or passesWalls(token) then
                    distances[token.path] = distance
                    eligibleTokens[#eligibleTokens + 1] = token
                else
                    blocked = blocked + 1
                end
            end
        end
    end
    table.sort(eligibleTokens, function(a, b)
        local pa, pb = priority[a.path] or math.huge, priority[b.path] or math.huge
        if pa ~= pb then return pa < pb end
        local da, db = distances[a.path] or 0, distances[b.path] or 0
        if da == db then return a.path < b.path end
        return da < db
    end)
    for i = 1, math.min(#eligibleTokens, settings.cap or #eligibleTokens) do selected[i] = eligibleTokens[i] end
    return selected, #eligibleTokens, blocked
end

-- Detached, coplanar square-grid query. x/y are top-left cell indices.
-- Caller supplies combatant footprints and checks line of effect separately.
function directionalTargets(shape,feet,origin,aim,actors,unit)
    if (shape~="line" and shape~="cone") or not unit or unit<=0 or feet<=0 then return end
    local function center(actor)
        local size=actor.size or 1
        return {x=actor.x+size/2,y=actor.y+size/2,cells=size,half=size/2}
    end
    local from,to=center(origin),center(aim)
    local corner={x=from.x+(to.x>=from.x and from.half or -from.half),
        y=from.y+(to.y>=from.y and from.half or -from.half)}
    local area=template(shape,corner,to,feet/unit,90,1)
    if not area then return end
    local ids={}
    for id,actor in pairs(actors) do
        if id~=origin.id and inside(area,center(actor)) then ids[#ids+1]=id end
    end
    table.sort(ids)
    return ids
end
