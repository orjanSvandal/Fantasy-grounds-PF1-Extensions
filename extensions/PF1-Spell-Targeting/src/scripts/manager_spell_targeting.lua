local current, hoveredRange
local rCastDispatch, bReplayingCast, bWatchingCast
local pendingCubePlacement, wallPlacementProvider, wallSpellMatcher
local sDragType = "pf1at_placement"
local autoTargetRequest, autoTargetReply = "pf1at_check_targets", "pf1at_checked_targets"
local markerRequest = "pf1at_place_spell_token"
local autoTargetSequence = 0
local confirmWidth = 188
local autoWidth = 214
local tPanKeys = { w = { 0, -1 }, a = { -1, 0 }, s = { 0, 1 }, d = { 1, 0 } }
local tSizeHeight = { fine = 0.5, diminutive = 1, tiny = 2.5, small = 5, medium = 5,
    large = 10, huge = 15, gargantuan = 20, colossal = 30 }
local tSizeShort = { f = "fine", d = "diminutive", t = "tiny", s = "small", m = "medium", l = "large",
    h = "huge", g = "gargantuan", c = "colossal" }

local function notify(message)
    Comm.addChatMessage({ font = "systemfont", text = "Spell Targeting — " .. message })
end

local function casterNode(action)
    local actionPath = DB.getPath(action)
    local path = actionPath:match("^(charsheet%.[^.]+)%.") or actionPath:match("^(combattracker%.list%.[^.]+)%.")
        or actionPath:match("^(npc%.[^.]+)%.")
    return path and DB.findNode(path)
end

local function spellDetails(action)
    local spell = DB.getChild(action, "...")
    local native = hasNativeCasting()
    local details = PF1SpellTargetSuggestions.readInformation(spell, not native)
    details.name = spell and DB.getValue(spell, "name", "Spell") or "Spell"
    if native then
        local group = DB.getChild(action, ".......")
        details.cl = group and DB.getValue(group, "cl", 0)
    else
        details.cl = 0
    end
    return details
end

local function savedWall(action)
    local shape = DB.getValue(action, "pf1at.shape", "")
    return shape == "wall" or (shape == "cubes" and DB.getValue(action, "pf1at.sizeMode", "") == "wall"
        and DB.getValue(action, "pf1at.countMode", "") == "wall")
end

local function wallTitle(name)
    return name:lower():match("^%s*wall%s+of%s+%S") ~= nil or (wallSpellMatcher and wallSpellMatcher(name))
end

function readSettings(action, details)
    local config = PF1SpellTargetRules.read(action, details.range)
    local saved = PF1SpellTargetRules.hasSavedSettings(action)
    local useOrdinary = not wallPlacementProvider and savedWall(action)
    if saved and not useOrdinary then
        if savedWall(action) then config.shape, config.sizeMode, config.countMode = "wall", "fixed", "unlimited" end
        if DB.getValue(action, "pf1at.faction", "") == "" then
            config.faction = details.shared and "all" or PF1SpellTargetSuggestions.defaultFaction(details, config.shape)
        end
        if config.shape == "targets" then
            local savedDistance = DB.getValue(action, "pf1at.maxSpacing", -1)
            local savedMode = DB.getValue(action, "pf1at.spacingMode", "")
            if savedDistance < 0 or (savedDistance == 0 and savedMode == "") then
                local distance, mode = PF1SpellTargetSuggestions.targetSpacing(details)
                if savedDistance < 0 then config.maxSpacing = distance or 0 end
                if savedMode == "" and mode then config.spacingMode = mode end
            end
        end
        return config
    end
    local suggested, note = PF1SpellTargetSuggestions.suggest(details)
    if useOrdinary then
        config.sizeMode, config.countMode = "fixed", "unlimited"
        config.sizeMultiplier, config.countMultiplier, config.countCap = 1, 1, 0
    end
    for key, value in pairs(suggested) do
        if not useOrdinary or not key:match("^range") then config[key] = value end
    end
    if not saved and hasNativeCasting() and wallPlacementProvider and wallTitle(details.name) then
        config.shape = "wall"
        return config
    end
    return config, note or "Review before saving."
end

function configure(action, preview, castNormally)
    if not action then return end
    local old = Interface.findWindow("pf1at_settings", "")
    if old then old.close() end
    local editor = Interface.openWindow("pf1at_settings", "")
    if not editor then return end
    local details = spellDetails(action)
    if hasNativeCasting() then
        local root = casterNode(action)
        local actor = root and ActorManager.resolveActor(root)
        details.skills = PF1SpellTargetSkills.names(actor)
    end
    editor.loadAction(action, details, preview, castNormally)
    return true
end

function writeSettings(action, config)
    if not action or not (Session.IsHost or DB.isOwner(action)) or (DB.isReadOnly and DB.isReadOnly(action)) then
        return nil, "Copy the spell to an editable character or NPC sheet first."
    end
    if config.shape == "teleport" and not PF1SpellTeleport.available() then
        return nil, "Enable Geo 0.5.0 teleportation to edit this spell."
    end
    if config.shape == "wall" and not wallPlacementProvider then return nil, "Enable Wall Draw to use its placement settings." end
    if config.tokenFormula and not PF1SpellTargetDuration.save(action, config.tokenFormula) then
        return nil, "Could not save the spell token's duration."
    end
    PF1SpellTargetRules.save(action, config)
    return true
end

local function isCastAction(action)
    local kind = action and DB.getValue(action, "type", "")
    return kind == "cast" or (not hasNativeCasting() and kind == "powercast")
end

function isConfigured(action)
    return isCastAction(action)
        and DB.getValue(action, "pf1at.shape", "") ~= "off" and DB.getValue(action, "pf1rw_cast", 0) ~= 1
end

function hasNativeCasting()
    return Session.RulesetName == "PFRPG" or Session.RulesetName == "3.5E"
end

function showMapLauncher()
    return not hasNativeCasting() and Session.RulesetName ~= "5E"
end

-- The optional wall add-on can supply a geometric trace or use the default
-- grid placement. The trace has no dependence on spell names or PF1 rules.
wallPlacementApiVersion = 7
function registerWallPlacementProvider(provider, matchesSpell)
    if type(provider) ~= "function" then return false end
    wallPlacementProvider = provider
    wallSpellMatcher = type(matchesSpell) == "function" and matchesSpell or nil
    return true
end

function hasWallPlacementProvider()
    return wallPlacementProvider ~= nil
end

local function isWallPlacement(action)
    if not hasNativeCasting() or not wallPlacementProvider or not isConfigured(action) then return false end
    if PF1SpellTargetRules.hasSavedSettings(action) then return savedWall(action) end
    local spell = DB.getChild(action, "...")
    return spell and wallTitle(DB.getValue(spell, "name", ""))
end

local function markedTargets(source, actor)
    local targets = {}
    for _, target in ipairs(TargetingManager.getFullTargets(actor) or {}) do
        local ct = ActorManager.getCTNode(target)
        if ct then targets[DB.getPath(ct)] = true end
    end
    for _, row in ipairs(DB.getChildList(source, "targets") or {}) do
        local target = DB.getValue(row, "noderef", "")
        if target ~= "" then targets[target] = true end
    end
    return targets
end

local function replaceTargets(source, previous, chosen)
    local sourcePath = DB.getPath(source)
    for path in pairs(previous) do
        if not chosen[path] then TargetingManager.removeTarget(sourcePath, path) end
    end
    for path in pairs(chosen) do
        if not previous[path] then
            local target = DB.findNode(path)
            if target then TargetingManager.notifyAddTarget(source, target) end
        end
    end
end

local function creatureHeight(ct, space)
    -- The tracker usually records the creature's exact space. Read the size
    -- when that value is missing or 5 ft, which can be a single-cell default
    -- for creatures smaller than Small. This never changes their XY footprint.
    if space > 0 and space ~= 5 then return space end
    local actor = ActorManager.resolveActor(ct)
    local creature = (actor and ActorManager.getCreatureNode(actor)) or ct
    local size = tostring(DB.getValue(creature, "size", "")):lower():match("^%s*(%a+)%s*$")
    local height = tSizeHeight[tSizeShort[size] or size]
    if height then return height end
    local creatureType = DB.getValue(creature, "type", ""):lower():gsub("%b()", " ")
    for word in creatureType:gmatch("%a+") do
        if tSizeHeight[word] then return tSizeHeight[word] end
    end
    local legacy = ActorManager35E or ActorManager2
    local isSize = (ActorCommonManager and ActorCommonManager.isCreatureSizeDnD3) or (legacy and legacy.isSize)
    if actor and isSize then
        for category, feet in pairs(tSizeHeight) do
            if isSize(actor, category) then return feet end
        end
    end
    return 5
end

local function tokenRow(state, token, ct)
    local x, y = token.getPosition()
    if not x or not y then return end
    local space = tonumber(DB.getValue(ct, "space", 0)) or 0
    local cells = math.max(1, math.ceil(space/state.units))
    -- Native token elevation is an image-space coordinate alongside x and y.
    -- The entered heights in feet are converted separately at the UI boundary.
    local z = token.getHeight and tonumber(token.getHeight()) or 0
    local height = state.manual and (space > 0 and space or state.units) or creatureHeight(ct, space)
    local bodySize = height*state.scale
    return { path = DB.getPath(ct), token = token, x = x, y = y, z = z, top = z + bodySize, bodySize = bodySize,
        half = cells*state.grid/2, cells = cells,
        faction = DB.getValue(ct, "friendfoe", ""), name = DB.getValue(ct, "name", "Combatant") }
end

local function collect(state)
    local entries, byPath = {}, {}
    local source = state.source
    -- The engine supplies integer keys, which need not describe a dense array.
    -- A gap must not hide the next endpoint or an intervening creature.
    for _, token in pairs(state.image.getTokens()) do
        -- isVisible's first return is current local visibility, including
        -- fog and lighting. Do not add a client-only highlight for hidden tokens.
        if Session.IsHost or token.isVisible() then
            local node = CombatManager.getCTFromToken(token)
            if node and DB.getValue(node, "pf1at_marker", 0) ~= 1
                and (not state.manual or DB.getValue(node, "pf1wd_wall", "") == "") then
                local row = tokenRow(state, token, node)
                if row and not byPath[row.path] then
                    entries[#entries + 1] = row
                    byPath[row.path] = row
                end
            end
        end
    end
    if not byPath[source.path] then
        byPath[source.path] = source
        entries[#entries + 1] = source
    end
    return entries, byPath
end

local function pointedAt(cursor, tokens)
    if not cursor then return end
    local nearest, distance
    for _, row in ipairs(tokens) do
        if math.abs(cursor.x - row.x) <= row.half and math.abs(cursor.y - row.y) <= row.half then
            local d = (cursor.x - row.x)^2 + (cursor.y - row.y)^2
            if not distance or d < distance or (d == distance and row.path < nearest.path) then
                nearest, distance = row, d
            end
        end
    end
    return nearest
end

local function creatureOffset(state, row, requested, corner)
    local offset = math.max(0, math.min(row.bodySize, requested or 0))
    if corner then
        local step = 5*state.scale
        local levels = math.floor(row.bodySize/step + 0.000001)
        return math.min(levels, math.floor(offset/step + 0.5))*step
    end
    return offset
end

-- A creature height entry is an offset from its live base elevation. Free
-- map points use absolute elevation; an empty tip follows the start's height.
local function pointHeight(state, point, requested, fallback, corner)
    if point and point.bodySize then
        return point.z + creatureOffset(state, point, requested, corner)
    end
    return requested or fallback
end

local function areaOrigin(state, point)
    if not point then return end
    if state.tokenBurst then return { x = point.x, y = point.y, z = point.z } end
    local reference = state.chooseCorner and state.source or point
    local z = pointHeight(state, reference, state.startValue, 0, state.chooseCorner)
    if state.step and not state.chooseCorner
        and (state.settings.shape ~= "targets" or state.settings.origin ~= "caster") then
        point = PF1SpellTargetRules.snapCorner(point, state.step, state.offsetX, state.offsetY)
    end
    return { x = point.x, y = point.y, z = z }
end

local function casterBase(state)
    local source = state.source
    return { x = source.x, y = source.y, z = source.z }
end

local function updateCasterCorners(state)
    local source, cursor, zoom = state.source, state.cursor, state.camera.zoom
    local halfCellOnScreen = state.grid*zoom/2
    state.cornerSize = math.min(16, halfCellOnScreen)
    local radius = math.min(halfCellOnScreen, math.max(8, state.cornerSize*0.85))/zoom
    local closest = radius^2
    if state.cornerCells ~= source.cells then
        state.cornerCells = source.cells
        state.cornerIndex, state.aim, state.aimPath, state.message = nil, nil, nil, nil
    end
    state.corners, state.hoverCorner = {}, nil
    local left, top = source.x - source.half, source.y - source.half
    if state.step then
        local start = PF1SpellTargetRules.snapCorner({ x = left, y = top }, state.step, state.offsetX, state.offsetY)
        left, top = start.x, start.y
    end
    local right, bottom = left + 2*source.half, top + 2*source.half
    local function addCorner(x, y)
        local i = #state.corners + 1
        state.corners[i] = { x = x, y = y, z = source.z }
        if cursor and not state.cornerIndex then
            local distance = (cursor.x - x)^2 + (cursor.y - y)^2
            if distance <= closest then closest, state.hoverCorner = distance, i end
        end
    end
    -- Each side contributes one start per cell. The end of each side is
    -- the first point on the next side, so the four outer corners occur once.
    for i = 0, source.cells - 1 do
        local offset = i*state.grid
        addCorner(left + offset, top)
        addCorner(right, top + offset)
        addCorner(right - offset, bottom)
        addCorner(left, bottom - offset)
    end
end

local function inCastingRange(state, origin, creature)
    -- The caster's own selected point is their origin, including a point
    -- above their base. It never spends the placement range of the spell.
    if state.settings.origin == "caster" then return true end
    if state.tokenBurst and creature then
        return PF1SpellTargetRules.withinTokenRange(state.source, creature, state.rangeFeet)
    end
    return PF1SpellTargetRules.within(casterBase(state), origin, state.settings.range)
end

local function inCubeRange(state, point)
    if not inCastingRange(state, point) then return false end
    local placement = state.wallPlacement
    if not placement then return true end
    return inCastingRange(state, { x = point.x, y = point.y, z = point.z + placement.height*state.scale })
end

local function wallBaseLocked(state)
    return state.wallPlacement and (state.cubes or state.areaPlaced or (state.wallPoints and #state.wallPoints > 0))
end

local function wallTipEditable(state)
    return state.wallPlacement and state.editEnd and #state.wallPoints > 0 and not state.areaPlaced
end

local function canPick(state, row, origin)
    if state.stage == "swap" and row and state.primarySet[row.path] then return false end
    local settings = state.settings
    if not row then return false end
    if settings.teleport then
        if settings.firstSelf and row.path == state.source.path and state.stage ~= "swap" then return true end
        if not PF1SpellTargetRules.withinTokenRange(state.source, row, settings.targetRange) then return false end
    end
    if not PF1SpellTargetRules.eligible(state.source, row, settings) then return false end
    -- Keep a manually selected creature visible even outside casting range.
    -- Confirmation gives the player a chance to review and override it.
    if settings.origin == "caster" then return true end
    return origin and PF1SpellTargetRules.within(origin, row, settings.size)
end

local function hasLineOfEffect(state, row)
    return not state.wallMap or PF1SpellTargetWallEffect.hasDirectPath(state.wallMap, state.source, row, state.step)
end

local function canAutoTarget(state)
    return not state.stage and state.settings.shape == "targets" and state.ready and #state.hits < #state.tokens
        and #state.picks < (state.settings.cap or math.huge)
end

local function isDirectional(state)
    return state.settings.shape == "line" or state.settings.shape == "cone"
end

local function template(state, origin, aim)
    local settings = state.settings
    if aim then
        aim = { x = aim.x, y = aim.y, z = pointHeight(state, aim, state.endValue, origin.z) }
        if state.wallPlacement and settings.shape == "line" then
            aim = PF1SpellTargetRules.snapCorner(aim, state.step, state.offsetX, state.offsetY)
        end
    end
    local area, reason = PF1SpellTargetRules.template(settings.shape, origin, aim, settings.size,
        settings.coneAngle, state.step, settings.endOrigin ~= "direction", state.step and state)
    if area and state.tokenBurst then
        area.burstAnchor, area.tokenRadius = state.startCreature, state.sizeUnits
    end
    return area, reason
end

local function hoverPoint(state, mode)
    if mode == "caster" then return state.source end
    if mode == "target" then return state.pointed end
    return state.cursor
end

local function captureWalls(state, imageNode)
    if not Session.IsHost then
        state.wallError = "Map walls are checked on the GM client."
    elseif not state.step then
        state.wallError = "Use a square grid."
    else
        -- Keep just the parsed geometry and door states for this placement
        -- session. The temporary XML is cleared by the capture function.
        local ok, map, reason = pcall(PF1SpellTargetWallMap.capture, imageNode)
        if ok then state.wallMap, state.wallError = map, reason
        else state.wallError = "Could not read image export." end
        if state.wallMap and state.settings.shape == "cubes" then
            state.canJoinCube = PF1SpellTargetWallEffect.cubePlacement(state.wallMap, state.settings.size)
        end
    end
end

local function getWallFilter(state, area)
    if not state.wallMap then return end

    -- The nearest grid corner can sit on a wall. Use the caster's side for
    -- a free point, or the anchoring creature's side for a token origin.
    local origin, startToken = area.origin, state.startCreature or state.source
    local key = table.concat({ origin.x, origin.y, origin.z or 0, area.size, area.dx or 0, area.dy or 0,
        area.dz or 0, startToken.x, startToken.y, area.burstAnchor and startToken.half or 0,
        area.burstAnchor and startToken.path or "" }, ",")
    local cache = state.wallCache
    if not cache or cache.key ~= key then
        -- Only a changed snapped template needs fresh geometry. All checks
        -- share the parsed wall map until this placement session closes.
        local spread = state.settings.spread and area.shape ~= "line"
        local filter, reason, clipped = PF1SpellTargetWallEffect.prepare(state.wallMap, area, state, spread, startToken)
        cache = { key = key, filter = filter, reason = reason, clipped = clipped, spread = spread, tokens = {}, squares = {} }
        state.wallCache = cache
    end
    if not cache.filter then
        state.wallStatus = "Line of effect unavailable. " .. cache.reason
        return
    end

    if #state.wallMap.segments > 0 then state.wallCoverage = cache end
    return function(token)
        local last = cache.tokens[token.path]
        if last and token.x == last.x and token.y == last.y and token.z == last.z
            and token.top == last.top and token.cells == last.cells then return last.passesWalls end
        local passes = cache.filter(token)
        token.passesWalls = passes
        cache.tokens[token.path] = token
        return passes
    end, cache
end

local function wallStatus(map, spread, status)
    return string.format("Line of effect (%s)  |  %s map  |  %d barriers  |  %d/%d open  |  %s",
        spread and "spread" or "direct", map.source, map.blockers, map.open, map.toggles, status)
end

local function calculateCubes(state)
    local cubes, size, cursor = PF1SpellTargetCubes, state.settings.size, state.cursor
    local layout, base = state.cubes, state.startValue or 0
    if layout then
        base = state.wallPlacement and layout.z or layout.z + cubes.layerAt(layout, base)*size
    end
    local point = cursor and { x = cursor.x, y = cursor.y, z = base }
    if not layout and point then layout = cubes.create(point, size, state.step, state.offsetX, state.offsetY) end
    state.cubeLattice, state.cubePoint, state.cubeHover = layout, point, nil
    state.startHeight, state.cubeLow, state.cubeHigh = base, nil, nil
    if layout and point then
        local col, row, layer, occupied = cubes.at(layout, point)
        if not occupied and not state.invalidHeight then
            local x, y, z = cubes.center(layout, col, row, layer)
            local hover = { x = x, y = y, z = z }
            hover.valid = inCubeRange(state, hover) and (not state.canJoinCube or state.canJoinCube(nil, hover))
            state.cubeHover = hover
        end
    end

    local area, first
    local hits, candidates = {}, 0
    local valid = not state.invalidHeight
    if state.cubes then
        first = layout.order[1]
        local blocks = state.cubeStack or layout.order
        area = { shape = "cubes", origin = blocks[1], size = size, blocks = blocks }
        local low, high = first.z, first.z
        for _, block in ipairs(blocks) do
            low, high = math.min(low, block.z), math.max(high, block.z)
            if not inCastingRange(state, block) then valid = false end
        end
        if state.wallPlacement then
            for _, column in ipairs(layout.order) do
                if not inCubeRange(state, column) then valid = false end
            end
        end
        state.cubeLow, state.cubeHigh = low, high + size
        if valid and not state.wallPlacement then
            hits, candidates = PF1SpellTargetRules.pickArea(area, state.source, state.tokens, state.settings, state.excluded, nil, state.picks)
        end
    end
    state.origin, state.area, state.anchored, state.hits = first, area, first, hits
    state.valid, state.ready, state.candidates = valid, valid and first ~= nil, candidates
    if state.wallMap then state.wallStatus = wallStatus(state.wallMap, state.settings.spread, "cube placement") end
end

local function validateWallPath(state, points, baseZ)
    for i, point in ipairs(points) do
        if not inCubeRange(state, { x = point.x, y = point.y, z = point.z or baseZ }) then
            return nil, "The wall extends beyond the casting range."
        end
        if i > 1 and state.wallMap and not PF1SpellTargetWallEffect.hasDirectPath(state.wallMap,
            points[i - 1], point, state.step) then
            return nil, "A barrier crosses the wall. Choose a clear placement."
        end
    end
    return true
end

-- Use the actual wall centerline, including the contour of a circle.
local function wallLayout(state, area)
    if area.clipped then return nil, "Choose an end corner within the wall's maximum length." end
    local placement = state.wallPlacement
    local origin = area.origin
    local cache = state.wallPathCache
    local key = area.points or table.concat({ origin.x, origin.y, origin.z, area.size,
        area.dx or 0, area.dy or 0, area.dz or 0 }, ",")
    if not cache or cache.key ~= key or cache.size ~= area.size then
        local path, reason = placement.trace(area, placement.size*state.scale)
        cache = { key = key, size = area.size, path = path, reason = reason }
        state.wallPathCache = cache
    end
    if not cache.path then return nil, cache.reason end
    if #cache.path.order == 0 or #cache.path.order*placement.layers > placement.count then
        return nil, "This wall does not fit its section allowance."
    end
    for _, column in ipairs(cache.path.order) do
        local ok, reason = validateWallPath(state, column.points, origin.z)
        if not ok then return nil, reason end
    end
    return cache.path
end

local function calculateWallLine(state)
    local points = state.wallPoints
    local first, last = points[1], points[#points]
    local corner = areaOrigin(state, state.cursor)
    local origin = first or corner
    local area, reason
    state.startHeight = origin and origin.z or state.startValue or 0
    state.endHeight = last and (not state.areaPlaced and state.endValue or last.z) or state.startHeight
    state.origin, state.anchored = origin, first
    -- Earlier legs were checked on click. Confirm rechecks the full route.
    state.ready = #points > 1 and not state.invalidHeight
    state.hits, state.candidates = {}, 0
    if last and corner and not state.areaPlaced then
        corner.z = state.endHeight
        if corner.x ~= last.x or corner.y ~= last.y then
            area, reason = template(state, last, corner)
        elseif corner.z ~= last.z then
            reason = "Choose another grid corner for the next wall point."
        end
    end
    state.area = area
    state.wallCorner = corner
    local valid = corner and not state.invalidHeight and not reason
    if valid and not last then
        valid = inCubeRange(state, corner)
        if not valid then reason = "Choose a starting corner within casting range." end
    elseif valid and state.area then
        if state.area.clipped or state.wallLength + state.area.size > state.settings.size + 0.000001 then
            valid, reason = false, "That corner exceeds the remaining wall length."
        else valid, reason = validateWallPath(state, { last, corner }, last.z) end
    end
    state.valid, state.directionMessage = valid, reason
end

local function calculate(state, byPath)
    local settings = state.settings
    if state.stage == "map" then return PF1SpellTeleport.preview(state, byPath) end
    if state.wallPoints then return calculateWallLine(state) end
    if settings.shape == "cubes" then return calculateCubes(state) end
    local directed = isDirectional(state)
    local anchored = settings.origin == "caster" and state.source or state.anchor or byPath[state.anchorPath]
    local start = (not state.dragging and anchored) or hoverPoint(state, settings.origin)
    if state.chooseCorner then
        anchored = state.corners[state.cornerIndex]
        start = anchored
    end
    local lockedEnd, aim
    if directed and anchored then
        lockedEnd = settings.endOrigin == "caster" and state.source or state.aim or byPath[state.aimPath]
        state.hoverAim = hoverPoint(state, settings.endOrigin)
        aim = lockedEnd or state.hoverAim
    end
    state.startCreature = state.chooseCorner and state.source or (start and start.bodySize and start)
    state.endCreature = aim and aim.bodySize and aim
    local origin = areaOrigin(state, start)
    state.startHeight = origin and origin.z or pointHeight(state, state.startCreature, state.startValue, 0, state.chooseCorner)
    state.endHeight = pointHeight(state, aim, state.endValue, state.startHeight)
    local valid = origin and not state.invalidHeight and inCastingRange(state, origin, state.startCreature)
    local ready = anchored and valid and not state.dragging
    local area, hits, candidates = nil, {}, 0
    state.directionMessage = nil
    state.wallLayout = nil
    if origin then
        local shape = settings.shape
        if shape == "targets" then
            if state.wallMap then state.wallStatus = wallStatus(state.wallMap, false, "check at cast") end
            if anchored and settings.size then
                area = PF1SpellTargetRules.template("circle", origin, nil, settings.size, nil, state.step)
            end
            if ready then
                for _, path in ipairs(state.picks) do
                    if canPick(state, byPath[path], origin) and #hits < (settings.cap or math.huge) then
                        hits[#hits + 1] = byPath[path]
                    end
                end
            end
            ready = ready and #hits > 0 and not state.invalidSpacing
            if state.stage == "swap" then
                ready = ready and #hits == #state.primary
                state.swapOutOfRange = false
                if ready then
                    state.hits = hits
                    local swap = PF1SpellTeleport.swapPlan(state)
                    state.swapOutOfRange, ready = not swap, swap ~= nil
                end
            end
        else
            if not directed or anchored then
                area, state.directionMessage = template(state, origin, aim)
            end
            ready = ready and area and (not directed or lockedEnd ~= nil)
            if area and valid and state.wallPlacement then
                state.wallLayout, state.directionMessage = wallLayout(state, area)
                valid = state.wallLayout ~= nil
                ready = ready and valid
            elseif area and valid then
                local passesWalls, wallPreview = getWallFilter(state, area)
                state.passesWalls = passesWalls
                local blocked
                hits, candidates, blocked = PF1SpellTargetRules.pickArea(area, state.source, state.tokens, settings,
                    state.excluded, passesWalls, state.picks)
                if passesWalls then
                    local status = wallPreview.reason or string.format("%d excluded", blocked)
                    state.wallStatus = wallStatus(state.wallMap, wallPreview.spread, status)
                    state.wallApplied = true
                end
            end
        end
    else
        ready = false
    end
    state.origin, state.area, state.anchored, state.hits = origin, area, anchored, hits
    state.valid, state.ready, state.candidates = valid, ready, candidates
    state.lockedEnd = lockedEnd
    if ready and settings.shape ~= "targets" then state.areaPlaced = true end
end

local function checkSelection(state)
    local rules, settings = PF1SpellTargetRules, state.settings
    if state.stage == "map" then
        state.farthestA, state.farthestB, state.spacingExceeded, state.outsideRange = nil, nil, false, {}
        return
    end
    state.farthestA, state.farthestB, state.spacingDistance = rules.farthestPair(state.hits, settings.spacingMode == "primary")
    state.spacingExceeded = settings.maxSpacing and state.spacingDistance and state.spacingDistance > settings.maxSpacing
    state.outsideRange = {}
    state.hasOutsideRange = false
    if settings.shape ~= "targets" then return end
    for _, hit in ipairs(state.hits) do
        if not settings.teleport and not rules.withinTokenRange(state.source, hit, state.rangeFeet) then
            state.outsideRange[hit.path] = true
            state.hasOutsideRange = true
        end
    end
end

local function prompt(state)
    if state.invalidHeight then return "Enter a height in " .. state.unit .. " or leave the field blank for the default." end
    if state.invalidSpacing then return "Enter a non-negative maximum gap in " .. state.unit .. "." end
    if state.message then return state.message end
    if state.stage == "individual" then
        local cap, n = state.settings.cap, #state.saved
        if cap and n >= cap then return "Maximum targets selected. Press Cast." end
        return "Select target " .. (n+1) .. (cap and " of " .. cap or "") .. (n > 0 and " or press Cast." or ".")
    end
    if state.stage == "swap" then
        if state.swapOutOfRange then return "Check both destinations against placement range. Click a partner to remove it." end
        return string.format("Select partners in order (%d/%d). Each pair swaps places.", #state.hits, #state.primary)
    end
    if state.stage == "map" then
        if state.index and state.reference then
            local title = "Select destination for " .. state.reference.name
            if state.projection and not state.valid then return title .. " — Outside range." end
            return title .. " — Click a square or choose Direction & Distance."
        end
        if state.ready then return "Review the destination and Cast, or click another square." end
        if state.projection and not state.valid then return "Keep every destination within placement range of the caster." end
        if state.cursor and not state.projection then return "Formation unavailable. Check the selected tokens or Reset." end
        return "Click a square for the caster anchor, or choose Direction & Distance."
    end
    if state.wallPoints then
        if state.areaPlaced then return "Confirm the wall or use Reset to place it again." end
        if state.directionMessage then return state.directionMessage end
        if state.ready then return "Click another grid corner or confirm the wall." end
        if not state.anchored then return "Click a starting grid corner." end
        return state.wallPlacement.multiple and "Click the next grid corner." or "Click an end grid corner."
    end
    if state.wallPlacement and state.settings.shape ~= "cubes" then
        if state.origin and not inCastingRange(state, state.origin) then return "Choose a point within casting range." end
        if state.directionMessage then return state.directionMessage end
        if state.areaPlaced then return "Confirm the wall or use Reset to place it again." end
        if state.settings.shape == "circle" then return "Click to place the center of the ring." end
        return state.anchored and "Click an end grid corner." or "Click a starting grid corner."
    end
    if state.settings.shape == "cubes" then
        if not state.anchored then return "Click a square to place the first cube." end
        if not state.valid then return "Some cubes are outside casting range. Remove them or move the caster." end
        if state.wallPlacement then return "Click to extend the area or remove a column. Reset to change the base height." end
        return "Click to extend the area or remove a cube on this layer. Shift-click adjusts creature selection."
    end
    if state.chooseCorner and not state.cornerIndex then return "Click a highlighted corner along the edge of the caster's space." end
    if state.origin and not state.valid then return "Outside the casting range." end
    if state.directionMessage then return state.directionMessage end
    if not state.anchored then
        return state.settings.origin == "target" and "Click a token to set the start." or "Click the map to place the start."
    end
    if state.settings.shape == "targets" then
        if state.settings.spacingMode == "primary" and #state.hits == 0 then return "Click the primary target first." end
        return "Click creatures to add or remove them."
    end
    if state.settings.shape == "line" and state.area and state.area.clipped then
        return string.format("The line stops at %g %s. The chosen end is farther away.", state.area.size/state.scale, state.unit)
    end
    if isDirectional(state) and not state.lockedEnd then
        if state.settings.endOrigin == "target" then
            local start = state.anchored.name
            return (start and ("Start at " .. start .. ". ") or "") .. "Click a token to place the end."
        end
        return "Click to place the end or set the direction."
    end
    if isDirectional(state) and not state.area then return "Choose a different start or end point." end
    if state.candidates > #state.hits then return "The target cap is reached. Click creatures to adjust, or Reset to aim again." end
    return "Click creatures to adjust the highlighted targets. Reset to aim again."
end

local function updateHeightHUD(state)
    if not state.editStart and not state.editEnd then return end
    local start = state.startHeight/state.scale
    local label = state.wallPlacement and not state.editEnd and "Base"
        or (state.settings.shape == "cubes" and "Layer" or (isDirectional(state) and "Start" or "Center"))
    local tipLabel = state.wallPlacement and state.wallPlacement.multiple and "Next" or "End"
    local active = state.anchored and state.editEnd and tipLabel or label
    local heights = string.format("Z %s %+.4g %s", label, start, state.unit)
    local area = state.area
    if state.editEnd then
        local endpoint = state.endHeight/state.scale
        heights = heights .. string.format("  |  Z %s %+.4g %s", tipLabel, endpoint, state.unit)
        if area then
            local tip = (area.origin.z + area.size*area.dz)/state.scale
            if math.abs(tip - endpoint) > 0.01 then heights = heights .. string.format(" (tip %+.4g %s)", tip, state.unit) end
            if area.shape == "cone" and state.camera.w >= 700 then
                local base, peak = PF1SpellTargetRules.coneHeightBounds(area)
                heights = heights .. string.format("  |  Cone %+.3g to %+.3g %s", base/state.scale, peak/state.scale, state.unit)
            end
        end
    elseif state.wallPlacement or state.settings.shape == "cubes" then
        local topLabel = state.wallPlacement and "Placement top" or "Cube top"
        local height = state.wallPlacement and state.wallPlacement.height or state.settings.size/state.scale
        heights = heights .. string.format("  |  %s %+.4g %s", topLabel, start + height, state.unit)
        if state.cubeLow and state.camera.w >= 700 then
            heights = heights .. string.format("  |  Placed %+.4g to %+.4g %s", state.cubeLow/state.scale, state.cubeHigh/state.scale, state.unit)
        end
    elseif area and state.settings.shape ~= "targets" and state.camera.w >= 700 then
        heights = heights .. string.format("  |  Sphere %+.3g to %+.3g %s", start - area.size/state.scale, start + area.size/state.scale, state.unit)
    end
    local atCreature = active == "End" and state.endCreature or (active ~= "End" and state.startCreature)
    if atCreature and state.camera.w >= 620 then
        local maxOffset = creatureOffset(state, atCreature, atCreature.bodySize, active ~= "End" and state.chooseCorner)
        heights = heights .. string.format("  |  Offset 0–%g %s", maxOffset/state.scale, state.unit)
    end
    local guidance = wallBaseLocked(state) and not wallTipEditable(state) and "Reset to change the base"
        or "Q up / E down or scroll (" .. active .. ")"
    local text = guidance .. "  |  " .. heights
    if text ~= state.heightText then
        state.window.pf1at_map_height_status.setValue(text)
        state.heightText = text
    end
end

local function updateHUD(state)
    local controls, camera = state.window, state.camera
    local info = state.spell .. (state.wallPlacement and "" or ("  |  " .. #state.hits .. " targets")) .. "  |  WASD pan"
    if state.stage ~= "map" and state.wallMap and #state.wallMap.segments > 0 then
        info = info .. (state.showWalls and "  |  Loaded walls in purple (L)" or "  |  L shows loaded walls")
    end
    if state.settings.teleport then
        local function range(value) return value and string.format("%g %s", value, state.unit) or "unlimited" end
        info = state.spell .. "  |  Targeting " .. range(state.settings.targetRange)
            .. "  |  Placement " .. range(state.rangeFeet)
        if state.projection then info = info .. "  |  From caster " .. range(state.projection.farthest) end
    elseif state.rangeFeet then info = info .. "  |  range " .. string.format("%g %s", state.rangeFeet, state.unit)
    elseif state.settings.rangeUnknown then info = info .. "  |  no range read from spell" end
    if state.settings.cap then info = info .. "  |  max " .. state.settings.cap end
    if state.settings.cubeLimit then
        local count = state.area and #state.area.blocks or 0
        info = info .. string.format("  |  %d / %d cubes", count, state.settings.cubeLimit)
    end
    if state.wallPoints then
        info = info .. string.format("  |  %.1f / %g %s placed", state.wallLength/state.scale, state.settings.size/state.scale, state.unit)
    end
    if state.hasHeightSquares then info = info .. "  |  Blue squares at other heights" end
    local names = {}
    for i = 1, math.min(5, #state.hits) do
        local hit = state.hits[i]
        names[i] = hit.name
    end
    local summary = #names > 0 and table.concat(names, ", ") or ""
    if #state.hits > #names then summary = summary .. " +" .. (#state.hits - #names) end
    if state.saved then
        local choices = {}
        for i, saved in ipairs(state.saved) do
            local cell = saved.row.requested
            choices[i] = string.format("%s → (%d, %d)", state.visible[saved.row.id].name, cell.x, cell.y)
        end
        summary = table.concat(choices, ", ")
        controls.pf1at_map_status.setTooltipText(table.concat(choices, "\n"))
    end
    local spacing = ""
    if state.farthestA then
        local feet = string.format("%.1f", state.spacingDistance):gsub("%.0$", "")
        local label = state.settings.spacingMode == "primary" and "Farthest from primary" or "Farthest apart"
        spacing = "\n" .. label .. "  " .. feet .. " " .. state.unit
        if state.settings.maxSpacing then
            spacing = spacing .. string.format("  (limit %g %s)", state.settings.maxSpacing, state.unit)
        end
        spacing = spacing .. "  |  " .. state.farthestA.name .. " ↔ " .. state.farthestB.name
    elseif state.settings.spacingMode == "primary" and state.hits[1] then
        spacing = "\nPrimary target  " .. state.hits[1].name
    end
    local wallStatus = state.wallStatus and ("\n" .. state.wallStatus) or ""
    local text = info .. "\n" .. prompt(state) .. wallStatus .. spacing .. (summary ~= "" and ("\n" .. summary) or "")
    if text ~= state.statusText then
        controls.pf1at_map_status.setValue(text)
        state.statusText = text
    end
    updateHeightHUD(state)
    if state.wallPlacement then
        local editable = not wallBaseLocked(state)
        if editable ~= state.baseEditable then
            controls.pf1at_map_start_label.setVisible(editable)
            controls.pf1at_map_start_height.setVisible(editable)
            state.baseEditable = editable
        end
        if state.editEnd then
            local tipEditable = not not wallTipEditable(state)
            if tipEditable ~= state.tipEditable then
                controls.pf1at_map_end_label.setVisible(tipEditable)
                controls.pf1at_map_end_height.setVisible(tipEditable)
                state.tipEditable = tipEditable
            end
        end
    end
    local confirm = controls.pf1at_map_confirm
    local stage = state.index or state.stage or "primary"
    if state.settings.teleport and state.displayStage ~= stage then
        state.displayStage = stage
        local map = state.stage == "map"
        controls.pf1at_map_marked.setVisible(map)
        if map then controls.pf1at_map_marked.setText("Direction & Distance", "Direction & Distance") end
        controls.pf1at_map_spacing_label.setVisible(not map)
        controls.pf1at_map_spacing.setVisible(not map)
        local back = state.saved and "Undo" or "Reset"
        controls.pf1at_map_reset.setText(back, back)
        local label = state.stage and "Cast" or "Choose destination"
        confirm.setText(label, label)
    end
    local ready = not not state.ready
    local auto = not not canAutoTarget(state)
    if auto ~= state.autoVisible then
        controls.pf1at_map_auto.setVisible(auto)
        state.autoVisible = auto
    end
    if ready ~= state.confirmVisible then
        confirm.setVisible(ready)
        state.confirmVisible = ready
    end
    if ready then
        local point = state.settings.shape ~= "targets" and state.origin
        local area = state.wallCoverage and state.wallCoverage.clipped or state.area
        if state.cubes then
            point = state.cubes.order[#state.cubes.order]
        elseif state.wallPoints then
            point = state.wallPoints[#state.wallPoints]
        elseif point and area and area.dx then
            point = { x = point.x + area.dx*area.size, y = point.y + area.dy*area.size }
        end
        local width, height = auto and autoWidth or confirmWidth, auto and 65 or 30
        local x, y = math.max(8, camera.w - width - 12), 12
        if point then
            x, y = PF1SpellTargetPreview.toScreen(camera, point)
            x = math.max(8, math.min(camera.w - width - 10, x + 13))
            y = math.max(10, math.min(camera.h - ((state.editStart or state.editEnd) and 235 or 169), y + 14))
        end
        local box = state.volumeBox
        if box and x + width > box.left and x < box.right and y + height > box.top and y < box.bottom then
            if box.left >= width + 16 then x = box.left - width - 8
            elseif auto then y = box.bottom + 8
            else y = math.max(8, box.top - 38) end
        end
        x, y = math.floor(x), math.floor(y)
        if x ~= state.confirmX or y ~= state.confirmY then
            confirm.setAnchor("left", "pf1at_map_capture", "left", "absolute", x)
            confirm.setAnchor("top", "pf1at_map_capture", "top", "absolute", y)
            state.confirmX, state.confirmY = x, y
        end
    end
end

local function refresh(state, x, y)
    local camera = PF1SpellTargetPreview.view(state.image, state.input)
    if not camera then return end
    state.camera = camera
    if x and y then state.pointerX, state.pointerY = x, y end
    if state.pointerX then state.cursor = PF1SpellTargetPreview.toMap(camera, state.pointerX, state.pointerY) end
    if state.source.path ~= "" then
        local liveSource = DB.findNode(state.source.path)
        local sourceToken = liveSource and CombatManager.getTokenFromCT(liveSource)
        local container = sourceToken and sourceToken.getContainerNode()
        if not container or DB.getPath(container) ~= state.map then
            stop(state.input)
            return notify(state.manual and "The source token left this map." or "The caster left this map.")
        end
        local livePosition = tokenRow(state, sourceToken, liveSource)
        if not livePosition then return end
        if state.settings.teleport and (livePosition.x ~= state.source.x or livePosition.y ~= state.source.y
            or livePosition.z ~= state.source.z or livePosition.cells ~= state.source.cells
            or state.grid ~= state.image.getGridSize()) then
            stop(state.input)
            return notify("Teleport cancelled. The caster or grid changed.")
        end
        state.source = livePosition
    end
    local byPath = {}
    if not state.wallPlacement then
        state.tokens, byPath = collect(state)
        state.pointed = pointedAt(state.cursor, state.tokens)
    end
    if state.chooseCorner then updateCasterCorners(state) end
    state.wallStatus = state.wallError and ("Line of effect unavailable. " .. state.wallError)
    state.wallApplied, state.wallCoverage, state.passesWalls = false, nil, nil
    if state.settings.teleport then
        state.visible = byPath
        local stale = not PF1SpellTeleport.available()
        for _, list in ipairs({ state.primary, state.picks }) do
            for _, path in ipairs(list) do
                local row = byPath[path]
                if not row or not PF1SpellTargetRules.withinTokenRange(state.source, row, state.settings.targetRange)
                    or (not (state.settings.firstSelf and path == state.source.path)
                    and not PF1SpellTargetRules.eligible(state.source, row, state.settings)) then stale = true end
            end
        end
        if stale then
            stop(state.input)
            return notify("Teleport cancelled. Check the selected creatures, map and targeting range.")
        end
    end
    calculate(state, byPath)
    checkSelection(state)
    local effectiveArea = state.wallCoverage and state.wallCoverage.clipped or state.area
    PF1SpellTargetPreview.draw(state, effectiveArea, state.valid, state.origin, state.hits)
    updateHUD(state)
    return true
end

local function readFeet(control, scale)
    local text = (control.getValue() or ""):gsub(",", ".")
    if text:match("^%s*$") then return nil, false end
    local height = tonumber(text)
    if not height or math.abs(height*scale) == math.huge or height ~= height then return nil, true end
    return height*scale, false
end

function heightChanged(input)
    local state = current
    if not state or state.input ~= input then return end
    local editStart = state.editStart and not wallBaseLocked(state)
    local editEnd = state.editEnd and (not state.wallPlacement or wallTipEditable(state))
    if not editStart and not editEnd then return end
    local invalidStart, invalidEnd
    if editStart then state.startValue, invalidStart = readFeet(state.window.pf1at_map_start_height, state.scale) end
    if editEnd then state.endValue, invalidEnd = readFeet(state.window.pf1at_map_end_height, state.scale) end
    state.invalidHeight = invalidStart or invalidEnd
    state.message = nil
    refresh(state)
end

function spacingChanged(input)
    local state = current
    if not state or state.input ~= input or state.settings.shape ~= "targets" then return end
    local spacing, invalid = readFeet(state.window.pf1at_map_spacing, 1)
    state.invalidSpacing = invalid or (spacing and spacing < 0)
    if not state.invalidSpacing then state.settings.maxSpacing = spacing and spacing > 0 and spacing or nil end
    state.message = nil
    refresh(state)
end

function scrollHeight(input, notches)
    local state = current
    if not state or state.input ~= input or not notches or notches == 0 then return false end
    local editTip = state.anchored and state.editEnd
    if state.wallPlacement then
        editTip = wallTipEditable(state)
        if not editTip and wallBaseLocked(state) then return true end
    end
    if not editTip and not state.editStart then return false end
    local row = editTip and state.endCreature or (not editTip and state.startCreature)
    local value = editTip and state.endHeight or state.startHeight
    local settings = state.settings
    if row then
        local step = state.manual and state.grid or 5*state.scale
        value = creatureOffset(state, row, value - row.z + notches*step, not editTip and state.chooseCorner)
    elseif (editTip and settings.endOrigin == "target") or (not editTip and settings.origin == "target") then
        return true
    else
        local step = settings.shape == "cubes" and settings.size or state.grid
        value = value + notches*step
    end
    local control = editTip and state.window.pf1at_map_end_height or state.window.pf1at_map_start_height
    control.setValue(string.format("%g", value/state.scale))
    return true
end

function keyPressed(input, keycode)
    local state = current
    if not state or state.input ~= input or type(keycode) ~= "number" or keycode < 65 or keycode > 122 then return false end
    if (Input.isControlPressed and Input.isControlPressed()) or (Input.isAltPressed and Input.isAltPressed()) then return false end
    local key = string.char(keycode):lower()
    if key == "q" then return scrollHeight(input, 1) end
    if key == "e" then return scrollHeight(input, -1) end
    if key == "l" and state.stage ~= "map" and state.wallMap and #state.wallMap.segments > 0 then
        state.showWalls = not state.showWalls
        if state.showWalls and state.wallMap.liveError and Debug and Debug.console then
            Debug.console("Spell Targeting uses saved wall data. " .. state.wallMap.liveError)
        end
        refresh(state)
        return true
    end
    local delta = tPanKeys[key]
    if not delta or not state.image.setViewpoint then return false end
    local camera = PF1SpellTargetPreview.view(state.image, state.input)
    if not camera then return false end
    -- Pan the local view by one grid cell. Refresh under the same screen
    -- cursor so an uncommitted start or endpoint follows the new viewpoint.
    state.image.setViewpoint(camera.x + delta[1]*state.grid, camera.y + delta[2]*state.grid, camera.nativeZoom)
    refresh(state)
    return true
end

local function mapContext(action, openMap, placement)
    if not isConfigured(action) then return nil, "Configure Area Targets on this Cast action." end
    local root = casterNode(action)
    if not root or (not Session.IsHost and not DB.isOwner(root)) then return nil, "Use an action on your own character sheet." end
    if not ActorManager or not ActorManager.resolveActor or not ActorManager.getCTNode
        or not CombatManager or not CombatManager.getTokenFromCT or not ImageManager or not ImageManager.getImageControl then
        return nil, "This ruleset does not provide the shared map and Combat Tracker controls."
    end
    local actor = ActorManager.resolveActor(root)
    local ct = actor and ActorManager.getCTNode(actor)
    local token = ct and CombatManager.getTokenFromCT(ct)
    local container = token and token.getContainerNode()
    if not container then return nil, "Place the caster's Combat Tracker token on the map." end
    local image, window = ImageManager.getImageControl(token, openMap)
    if image and (not window or not window.pf1at_map_capture) then window = image.window end
    if not image or not window or not window.pf1at_map_capture then return nil, "Open the caster's map in its regular map window." end
    local grid = image.getGridSize()
    local units = Image.getDistanceBaseUnits(container)
    if not grid or grid <= 0 or not units or units <= 0 then return nil, "Enable a map grid to set its scale." end
    local details = spellDetails(action)
    local reach = DB.getValue(ct, "reach", units)
    local settings
    if placement then
        local config = PF1SpellTargetRules.read(action)
        local range, reason, unknown = PF1SpellTargetRules.resolveRange(config, details.cl, details.range, reach, actor)
        if reason then return nil, reason end
        if image.getGridType() ~= "square" then return nil, "Use a square grid for wall placement." end
        local shape = placement.shape
        settings = { shape = shape, origin = "point", endOrigin = shape == "line" and "point" or nil,
            size = placement.shapeSize or placement.size, cubeLimit = shape == "cubes" and placement.count or nil,
            range = range, rangeUnknown = unknown, spread = config.spread ~= 0 }
    elseif openMap then
        local reason
        local config = readSettings(action, details)
        local spreadKeyword = PF1SpellTargetSuggestions.isSpread(details)
        settings, reason = PF1SpellTargetRules.resolve(config, details.cl, details.range, reach, spreadKeyword, actor)
        if not settings then return nil, reason end
        if settings.teleport then
            if not PF1SpellTeleport.available() then return nil, "Enable Geo 0.5.0 teleportation for this Cast." end
            if image.getGridType() ~= "square" then return nil, "Teleport needs a square grid." end
        end
    else
        -- A passive hover only needs the spell range or its saved override.
        -- Area, angle, and target-count settings are validated during placement.
        local config = PF1SpellTargetRules.read(action)
        settings = { range = PF1SpellTargetRules.resolveRange(config, details.cl, details.range, reach, actor) }
    end
    local unit = not hasNativeCasting() and Image.getDistanceSuffix and Image.getDistanceSuffix(container)
    unit = type(unit) == "string" and unit:match("^%s*(.-)%s*$")
    return { ct = ct, token = token, container = container, image = image, window = window, unit = unit or nil,
        grid = grid, units = units, scale = grid/units, spell = details.name, casterLevel = details.cl, settings = settings }
end

function manualMapContext(window)
    if not Session.IsHost then return nil, "The GM uses manual map placement." end
    local image = window and window.image
    if not image or not window.pf1at_map_capture or not image.getDatabaseNode
        or not image.getGridSize or not image.getGridType or not image.getGridOffset
        or not image.addBitmapWidget or not image.getViewpoint or not Image or not Image.getDistanceBaseUnits then
        return nil, "Open the map in its regular Fantasy Grounds image window."
    end
    local container = image.getDatabaseNode()
    local grid = image.getGridSize()
    local units = container and Image.getDistanceBaseUnits(container)
    if not grid or grid <= 0 or not units or units <= 0 or image.getGridType() ~= "square" then
        return nil, "Enable a square grid with a distance scale on this map."
    end
    local suffix = Image.getDistanceSuffix and Image.getDistanceSuffix(container)
    local unit = type(suffix) == "string" and suffix:match("^%s*(.-)%s*$")
    return { image = image, window = window, container = container, grid = grid, units = units,
        scale = grid/units, unit = unit and unit ~= "" and unit or "units", manual = true }
end

local function canTarget()
    return TargetingManager and TargetingManager.notifyAddTarget and TargetingManager.removeTarget
        and TargetingManager.getFullTargets and CombatManager and CombatManager.getCTFromToken
        and CombatManager.getTokenFromCT and ActorManager and ActorManager.resolveActor and ActorManager.getCTNode
end

local function isMapCreature(ct)
    return ct and DB.getValue(ct, "pf1at_marker", 0) ~= 1 and DB.getValue(ct, "pf1wd_wall", "") == ""
end

local function mapSources(image)
    local sources, selected, seen = {}, {}, {}
    if image.getSelectedTokens then
        for _, token in pairs(image.getSelectedTokens() or {}) do
            local ct = CombatManager.getCTFromToken(token)
            if ct then selected[DB.getPath(ct)] = true end
        end
    end
    for _, token in pairs(image.getTokens()) do
        local ct = CombatManager.getCTFromToken(token)
        if isMapCreature(ct) then
            local path = DB.getPath(ct)
            if not seen[path] then
                sources[#sources + 1] = { name = DB.getValue(ct, "name", "Creature"), path = path, selected = selected[path] }
                seen[path] = true
            end
        end
    end
    table.sort(sources, function(a, b)
        if a.name == b.name then return a.path < b.path end
        return a.name < b.name
    end)
    return sources
end

function configureMap(window)
    local context, reason = manualMapContext(window)
    if not context then return nil, reason end
    if not canTarget() or not context.image.getTokens then
        return nil, "This ruleset does not provide the shared map targeting controls."
    end
    if current then return nil, "Finish the current map placement first." end
    local sources = mapSources(context.image)
    if #sources == 0 then return nil, "Place a Combat Tracker creature on the map first." end
    local dialog = Interface.openWindow("pf1at_settings", "")
    if not dialog then return nil, "Could not open Area Targets." end
    dialog.loadManual(window, context.units, context.unit, sources)
    return true
end

function hideRange(button)
    if not hoveredRange or (button and hoveredRange.button ~= button) then return end
    PF1SpellTargetPreview.clear(hoveredRange)
    hoveredRange = nil
end

function showRange(action, button)
    if current then return end
    hideRange()
    local context = mapContext(action, false)
    local range = context and context.settings.range
    if not range then return end

    -- Attach these widgets to the image itself. The placement controls stay
    -- inactive and the image continues to handle clicks and movement normally.
    local image = context.image
    if range > 0 and image.addBitmapWidget and image.getSize then
        local camera = PF1SpellTargetPreview.view(image, image)
        local source = tokenRow(context, context.token, context.ct)
        if camera and source then
            context.settings.range = range*context.scale
            hoveredRange = { button = button, mapInput = context.window.pf1at_map_capture, input = image,
                camera = camera, source = source, settings = context.settings, widgets = {}, widgetCount = 0,
                widgetOptions = { displaymode = "2D" } }
            PF1SpellTargetPreview.drawRange(hoveredRange)
        end
    end
    return range
end

local function sharedCast()
    return PowerActionManagerCore and PowerActionManagerCore.performAction
end

function castNative(path, drag, chosen, resume)
    local action = path and DB.findNode(path)
    local dispatch = resume or (hasNativeCasting() and SpellManager and SpellManager.onSpellAction) or sharedCast()
    if not isCastAction(action) or not dispatch then
        notify("The Cast action is unavailable.")
        return false
    end
    local getTargets
    if chosen then
        -- On a player client the Combat Tracker can still be receiving the
        -- target edits. Supply the confirmed selection to the synchronous
        -- native Cast while leaving its normal roll builders in place.
        getTargets = TargetingManager.getFullTargets
        TargetingManager.getFullTargets = function(actor, ...)
            local ct = actor and ActorManager.getCTNode(actor)
            if ct and DB.getPath(ct) == chosen.source then return chosen.actors end
            return getTargets(actor, ...)
        end
    end
    local oldReplay = bReplayingCast
    bReplayingCast = true
    local ok, result = pcall(dispatch, drag, action)
    bReplayingCast = oldReplay
    if getTargets then TargetingManager.getFullTargets = getTargets end
    if not ok then
        if Debug and Debug.console then Debug.console("Spell Targeting", result) end
        notify("The ruleset could not finish the Cast action.")
    end
    return ok and result ~= false
end

local function beginPreview(context, actionPath, resume, placement)
    hideRange()
    local image, window, settings = context.image, context.window, context.settings
    local grid, units, scale = context.grid, context.units, context.scale
    local input = window.pf1at_map_capture
    local source = context.ct and tokenRow(context, context.token, context.ct)
    if context.manual and placement then
        source = { path = "", x = 0, y = 0, z = 0, half = 0, bodySize = 0 }
    end
    if not source then return nil, "The caster's position is unavailable on this map." end
    local rangeFeet, sizeUnits = settings.range, settings.size
    if settings.range then settings.range = settings.range*scale end
    if settings.size then settings.size = settings.size*scale end
    if current then stop(current.input) end
    window.pf1at_map_start_height.setValue("")
    window.pf1at_map_end_height.setValue("")
    window.pf1at_map_spacing.setValue(string.format("%g", settings.maxSpacing or 0))
    local offsetX, offsetY = image.getGridOffset()
    current = { input = input, image = image, window = window, grid = grid, units = units, scale = scale, unit = context.unit or "ft",
        actionPath = actionPath, resume = resume, wallPlacement = placement, manual = context.manual,
        map = DB.getPath(context.container), spell = context.spell, casterLevel = context.casterLevel, settings = settings,
        rangeFeet = rangeFeet, sizeUnits = sizeUnits,
        step = image.getGridType() == "square" and grid or nil, offsetX = offsetX or 0, offsetY = offsetY or 0,
        source = source, widgets = {}, widgetOptions = { displaymode = "2D" }, picks = {}, excluded = {} }
    if placement and (placement.multiple or placement.elevation) then
        current.wallPoints, current.wallLines, current.wallLength = {}, {}, 0
    end
    local directed = isDirectional(current)
    current.tokenBurst = settings.shape == "burst" and (settings.origin == "caster" or settings.origin == "target")
    current.chooseCorner = directed and settings.origin == "caster"
    current.editStart = not current.tokenBurst and (settings.origin ~= "caster" or settings.shape ~= "targets")
    current.editEnd = directed and (not placement or placement.elevation)
    local heightLabel = placement and (placement.elevation and "Start Z" or "Base Z")
        or (settings.shape == "cubes" and "Layer Z" or (directed and "Start" or "Center"))
    if not placement and settings.shape ~= "cubes" then
        heightLabel = heightLabel .. (settings.origin == "point" and " Z" or " offset")
    end
    window.pf1at_map_start_label.setValue(heightLabel .. " (" .. current.unit .. ")")
    local creatureTip = settings.endOrigin == "caster" or settings.endOrigin == "target"
    local tipLabel = placement and placement.multiple and "Next Z" or (creatureTip and "End offset" or "End Z")
    window.pf1at_map_end_label.setValue(tipLabel .. " (" .. current.unit .. ")")
    window.pf1at_map_height_status.setVisible(current.editStart or current.editEnd)
    window.pf1at_map_start_label.setVisible(current.editStart)
    window.pf1at_map_start_height.setVisible(current.editStart)
    window.pf1at_map_end_label.setVisible(current.editEnd and not placement)
    window.pf1at_map_end_height.setVisible(current.editEnd and not placement)
    window.pf1at_map_spacing_label.setVisible(settings.shape == "targets")
    window.pf1at_map_spacing.setVisible(settings.shape == "targets")
    if settings.shape == "targets" then
        local label = settings.spacingMode == "primary" and "From first" or "Max gap"
        window.pf1at_map_spacing_label.setValue(label .. " (" .. current.unit .. ")")
    end
    input.setVisible(true)
    window.pf1at_map_status.setVisible(true)
    window.pf1at_map_reset.setVisible(true)
    if window.pf1at_map_reset.setText then window.pf1at_map_reset.setText("Reset", "Reset") end
    window.pf1at_map_cancel.setVisible(true)
    window.pf1at_map_marked.setVisible(not placement and not context.manual and not settings.teleport)
    if window.pf1at_map_marked.setText then
        window.pf1at_map_marked.setText("Cast on previous marked targets", "Cast on previous marked targets")
    end
    if window.pf1at_map_confirm.setText then
        local label = placement and (context.manual and "Place wall" or "Cast")
            or (context.manual and "Apply targets" or "Cast on highlighted targets")
        window.pf1at_map_confirm.setText(label, label)
    end
    window.pf1at_map_keys.setVisible(true)
    local state = current
    if settings.teleport then
        state.originalCap = settings.cap
        if not PF1SpellTeleport.placement(state) then
            stop(input)
            return nil, "Geo cannot locate the caster."
        end
        PF1SpellTeleport.begin(state)
        state.configuration = PF1SpellTargetRules.read(DB.findNode(actionPath))
        if DB.addHandler and DB.removeHandler then
            state.changed = function()
                if current == state then stop(input); notify("Teleport cancelled. Spell settings changed.") end
            end
            state.removed = function(node)
                if current ~= state then return end
                local id = DB.getPath(node)
                if id ~= state.source.path and not state.primarySet[id] then
                    local selected = false
                    for _, path in ipairs(state.picks) do if id == path then selected = true end end
                    if not selected then return end
                end
                stop(input)
                notify("Teleport cancelled. A participant left the map.")
            end
            state.mapChanged = function(node) state.removed(DB.getParent(node)) end
            DB.addHandler("combattracker.list.*", "onDelete", state.removed)
            DB.addHandler("combattracker.list.*.tokenrefnode", "onUpdate", state.mapChanged)
            DB.addHandler(actionPath .. ".pf1at.*", "onUpdate", state.changed)
            DB.addHandler(actionPath, "onDelete", state.changed)
        end
    end
    if state.stage ~= "map" then captureWalls(state, context.container) end
    refresh(state)
    if current == state then window.pf1at_map_keys.setFocus() end
    return true
end

function start(action, resume, placement)
    local context, reason = mapContext(action, true, placement)
    if not context then return nil, reason end
    if not canTarget() then return nil, "This ruleset does not expose the native targeting actions." end
    return beginPreview(context, DB.getPath(action), resume, placement)
end

function startManual(window, path, config, name)
    if current then return nil, "Finish the current map placement first." end
    local context, reason = manualMapContext(window)
    if not context then return nil, reason end
    if not canTarget() then return nil, "This ruleset does not expose the shared map targeting controls." end
    local ct = path and DB.findNode(path)
    local token = isMapCreature(ct) and CombatManager.getTokenFromCT(ct)
    local map = token and token.getContainerNode()
    if not map or DB.getPath(map) ~= DB.getPath(context.container) then
        return nil, "Choose a source creature on this map."
    end
    local settings, problem = PF1SpellTargetRules.resolve(config, 0, "", context.units)
    if not settings then return nil, problem end
    context.ct, context.token, context.settings = ct, token, settings
    context.spell = name ~= "" and name or "Area effect"
    pendingCubePlacement = nil
    if PF1WallDraw and PF1WallDraw.stopPicking then PF1WallDraw.stopPicking() end
    return beginPreview(context)
end

local function wallPlacement(size, height, count, commit, geometry)
    if type(size) ~= "number" or type(height) ~= "number" or type(count) ~= "number" or type(commit) ~= "function"
        or not (size > 0 and height > 0 and count >= 1 and size < math.huge and height < math.huge and count < math.huge) then
        return nil, "Wall placement requires a positive section size, height, and count."
    end
    local layers = height/size
    if type(geometry) == "table" and geometry.partialHeight then layers = math.max(1, math.ceil(layers - 0.000000001)) end
    if layers ~= math.floor(layers) or count ~= math.floor(count) or layers > count then
        return nil, "The height must fit a whole number of cubes within the cube count."
    end
    local placement = { shape = "cubes", size = size, height = height, layers = layers, count = count, commit = commit }
    if geometry then
        if type(geometry) ~= "table" or type(geometry.trace) ~= "function"
            or (geometry.shape ~= "line" and geometry.shape ~= "circle")
            or type(geometry.size) ~= "number" or not (geometry.size > 0 and geometry.size < math.huge) then
            return nil, "Install Wall Draw 1.4.0 or later for line and circle placement."
        end
        placement.shape, placement.shapeSize, placement.trace = geometry.shape, geometry.size, geometry.trace
        placement.multiple = geometry.shape == "line" and geometry.multiple == true
        placement.elevation = geometry.shape == "line" and geometry.elevation == true
    end
    return placement
end

function startManualWall(window, name, size, height, count, commit, geometry)
    if current then return nil, "Finish the current map placement first." end
    local context, reason = manualMapContext(window)
    if not context then return nil, reason end
    local placement, problem = wallPlacement(size, height, count, commit, geometry)
    if not placement then return nil, problem end
    context.spell = name
    context.settings = { shape = placement.shape, origin = "point", endOrigin = "point",
        size = placement.shapeSize or placement.size, cubeLimit = placement.shape == "cubes" and placement.count or nil, spread = true }
    pendingCubePlacement = nil
    return beginPreview(context, nil, nil, placement)
end

-- Rebuild from clicks, never from client-provided blocks or map scale.
function validatePlayerWall(action, sheet, request, profile, geometry)
    if not Session.IsHost or not isWallPlacement(action) then return end
    local root = casterNode(action)
    if not root or not sheet or DB.getPath(root) ~= DB.getPath(sheet) then return end
    local placement = wallPlacement(profile.size, profile.height, profile.count, function() end, geometry)
    if not placement or placement.count > 4096 then return end
    local ctx, reason = mapContext(action, true, placement)
    if not ctx then return nil, reason end
    if DB.getPath(ctx.container) ~= request.map or ctx.grid ~= request.grid
        or type(request.scale) ~= "number" or math.abs(ctx.scale-request.scale) > 0.000001 then return end
    local points = request.points
    local circle = placement.shape == "circle"
    if type(points) ~= "table" or #points > 512 or (circle and #points ~= 1)
        or (not circle and (#points < 2 or (not placement.multiple and #points ~= 2))) then return end
    local x, y = ctx.image.getGridOffset()
    local clean = {}
    for i = 1, #points do
        local point = points[i]
        if type(point) ~= "table" then return end
        for _, key in ipairs({"x","y","z"}) do
            if type(point[key]) ~= "number" or not (math.abs(point[key]) < 10000000) then return end
        end
        local corner = PF1SpellTargetRules.snapCorner(point, ctx.grid, x or 0, y or 0)
        if math.abs(corner.x-point.x) > 0.00001 or math.abs(corner.y-point.y) > 0.00001 then return end
        if i > 1 and corner.x == clean[i-1].x and corner.y == clean[i-1].y then return end
        clean[i] = corner
    end
    ctx.source = tokenRow(ctx, ctx.token, ctx.ct)
    if not ctx.source then return end
    ctx.step, ctx.wallPlacement = ctx.grid, placement
    if ctx.settings.range then ctx.settings.range = ctx.settings.range*ctx.scale end
    if not inCubeRange(ctx, clean[1]) then return nil, "Wall origin out of range." end
    captureWalls(ctx, ctx.container)
    local path, problem = wallLayout(ctx, { shape = placement.shape, origin = clean[1],
        size = placement.shapeSize*ctx.scale, points = not circle and clean or nil })
    if not path then return nil, problem end
    return { map = request.map, grid = ctx.grid, blockSize = placement.size*ctx.scale,
        caster = ctx.source, blocks = PF1SpellTargetCubes.stack(path, placement.layers) }
end

local function requestWallPlacement(action, resume)
    local path = DB.getPath(action)
    local function begin(size, height, count, commit, geometry)
        if pendingCubePlacement ~= begin then return nil, "Open the Cast action again to start a new placement." end
        local node = DB.findNode(path)
        if not isWallPlacement(node) then return nil, "The Cast action is unavailable or its wall settings changed." end
        local placement, problem = wallPlacement(size, height, count, commit, geometry)
        if not placement then return nil, problem end
        local ok, reason = start(node, resume, placement)
        if ok then pendingCubePlacement = nil end
        return ok, reason
    end
    pendingCubePlacement = begin
    local ok, claimed, reason = pcall(wallPlacementProvider, action, begin)
    if not ok and Debug and Debug.console then Debug.console("Spell Targeting", claimed) end
    if pendingCubePlacement == nil or (ok and claimed) then return true end
    pendingCubePlacement = nil
    return nil, (ok and reason) or "Could not open Wall Draw for this Cast action."
end

function open(action, resume)
    local old = Interface.findWindow("pf1at_cast_choices", "")
    if old then old.close() end
    if current then stop(current.input) end
    pendingCubePlacement = nil
    local started, reason
    if isWallPlacement(action) then started, reason = requestWallPlacement(action, resume)
    else started, reason = start(action, resume) end
    if started then return end
    local dialog = action and Interface.openWindow("pf1at_cast_choices", "")
    if dialog then dialog.loadAction(DB.getPath(action), spellDetails(action).name, reason, resume)
    else notify(reason) end
end

function openCompatibleCast(action, resume)
    if hasNativeCasting() or not isConfigured(action) or not (resume or sharedCast()) then return false end
    local root = casterNode(action)
    if not root or (not Session.IsHost and not DB.isOwner(root)) then return false end
    local path = DB.getPath(action)
    return configure(action, function()
        if current then stop(current.input) end
        return start(DB.findNode(path), resume)
    end, function()
        return castNative(path, nil, nil, resume)
    end)
end

local function closeWarning()
    local dialog = Interface.findWindow("pf1at_target_warning", "")
    if dialog then dialog.close() end
end

-- The caller may attach an unpaid hold to an active map preview.
function attachExecution(path,id,onCancel,managed)
    if not current or current.actionPath~=path or current.execution or current.manual
        or current.settings.teleport or current.settings.shape=="wall" then return false end
    current.execution={id=id,cancel=onCancel,managed=managed}
    return true
end

function stop(input, closing)
    -- Closing the map disposes of its image widgets with the image control.
    if closing and hoveredRange and hoveredRange.mapInput == input then hoveredRange = nil end
    if not current or current.input ~= input then return end
    local state = current
    current = nil
    if state.execution and not state.submitting and state.execution.cancel then
        pcall(state.execution.cancel,state.execution.id)
    end
    if state.changed then
        DB.removeHandler("combattracker.list.*", "onDelete", state.removed)
        DB.removeHandler("combattracker.list.*.tokenrefnode", "onUpdate", state.mapChanged)
        DB.removeHandler(state.actionPath .. ".pf1at.*", "onUpdate", state.changed)
        DB.removeHandler(state.actionPath, "onDelete", state.changed)
    end
    if state.saved then state.window.pf1at_map_status.setTooltipText("") end
    if state.settings.teleport then PF1SpellTeleport.closeDirection() end
    state.wallMap, state.wallCache, state.wallCoverage = nil, nil, nil
    closeWarning()
    if closing then return end
    PF1SpellTargetPreview.clear(state)
    local keys = state.window.pf1at_map_keys
    if keys.hasFocus() then keys.setFocus(false) end
    input.setVisible(false)
    for _, name in ipairs({ "keys", "status", "confirm", "auto", "reset", "cancel", "marked", "height_status",
        "start_label", "start_height", "end_label", "end_height", "spacing_label", "spacing" }) do
        state.window["pf1at_map_" .. name].setVisible(false)
    end
end

function motion(input, x, y)
    if current and current.input == input then refresh(current, x, y) end
end

local function pickToken(state)
    local pointed = state.pointed
    if not pointed then return "Click a visible creature to select it." end
    for i, path in ipairs(state.picks) do
        if path == pointed.path then
            if state.settings.firstSelf and path == state.source.path then return "The caster is the required first target." end
            table.remove(state.picks, i)
            state.excluded[path] = true
            state.autoRequest = nil
            return
        end
    end
    if state.settings.teleport and not PF1SpellTargetRules.withinTokenRange(state.source, pointed, state.settings.targetRange) then
        return "That creature is outside targeting range."
    end
    if not canPick(state, pointed, state.origin) then return "That creature is outside the selection area or excluded by the creature filter." end
    if state.settings.cap and #state.picks >= state.settings.cap then return "Target limit reached. Click a selected creature to remove it." end
    state.excluded[pointed.path] = nil
    state.picks[#state.picks + 1] = pointed.path
    state.autoRequest = nil
end

local function autoCandidates(state)
    local rules, settings = PF1SpellTargetRules, state.settings
    local primary = state.hits[1]
    local picked, candidates = {}, {}
    for _, path in ipairs(state.picks) do picked[path] = true end
    for _, row in ipairs(state.tokens) do
        if not (picked[row.path] or state.excluded[row.path]) and canPick(state, row, state.origin)
            and (settings.teleport or rules.withinTokenRange(state.source, row, state.rangeFeet)) then
            local distance = rules.tokenDistance(primary, row)
            if distance and (not settings.maxSpacing or distance <= settings.maxSpacing) then
                candidates[#candidates + 1] = { row = row, distance = distance }
            end
        end
    end
    table.sort(candidates, function(a, b)
        if a.distance == b.distance then return a.row.path < b.row.path end
        return a.distance < b.distance
    end)
    return candidates
end

local function fillAutoTargets(state, candidates, reachable)
    local rules, settings = PF1SpellTargetRules, state.settings
    local pairwise = settings.maxSpacing and settings.spacingMode ~= "primary"
    local chosen = {}
    for i, row in ipairs(state.hits) do
        if not reachable(row) then
            state.message = "Check range and line of effect from the caster to " .. row.name .. " before adding targets."
            return updateHUD(state)
        end
        chosen[i] = row
    end

    local before = #state.picks
    for _, candidate in ipairs(candidates) do
        if #state.picks >= (settings.cap or math.huge) then break end
        local row, fits = candidate.row, true
        -- The primary distance was checked above. Compare only against the
        -- remaining chosen creatures and stop at the first incompatible pair.
        if pairwise then
            for i = 2, #chosen do
                if not rules.withinTokenRange(chosen[i], row, settings.maxSpacing) then fits = false; break end
            end
        end
        if fits and reachable(row) then
            chosen[#chosen + 1] = row
            state.picks[#state.picks + 1] = row.path
        end
    end
    local added = #state.picks - before
    if added == 0 then state.message = "No other creatures match the targeting limits."
    else state.message = string.format("Added %d %s. Click creatures to adjust the selection.", added, added == 1 and "target" or "targets") end
    refresh(state)
end

local function sendAutoReply(user, id, allowed, failure)
    Comm.deliverOOBMessage({ type = autoTargetReply, id = id, paths = table.concat(allowed or {}, " "), failure = failure }, user)
end

-- Map walls are available on the host. Return only the requested combatants
-- that the owner can reach from their caster, without sending map geometry.
local function handleAutoRequest(msg)
    if not Session.IsHost or type(msg.user) ~= "string" or msg.user == ""
        or type(msg.action) ~= "string" or type(msg.paths) ~= "string" or not tonumber(msg.id) then return end
    local action = DB.findNode(msg.action)
    if not isConfigured(action) then return end
    local root = casterNode(action)
    local actor = root and ActorManager.resolveActor(root)
    local ct = actor and ActorManager.getCTNode(actor)
    if not ct or (DB.getOwner(root) ~= msg.user and DB.getOwner(ct) ~= msg.user) then return end

    local token = CombatManager.getTokenFromCT(ct)
    local container = token and token.getContainerNode()
    local grid = container and Image.getGridSize and Image.getGridSize(container)
    local units = container and Image.getDistanceBaseUnits(container)
    if not grid or grid <= 0 or not units or units <= 0 then
        return sendAutoReply(msg.user, msg.id, nil, "The GM could not check the caster's map grid.")
    end
    local details = spellDetails(action)
    local range, errorText, unknown = PF1SpellTargetRules.resolveRange(readSettings(action, details), details.cl,
        details.range, DB.getValue(ct, "reach", units), actor)
    if errorText or unknown then return sendAutoReply(msg.user, msg.id, nil, "Set the spell's casting range in Area Targets.") end

    local ok, map, reason = pcall(PF1SpellTargetWallMap.capture, container)
    if not ok or (not map and not PF1SpellTargetWallMap.isUnobstructed(reason)) then
        return sendAutoReply(msg.user, msg.id, nil, "The GM could not check line of effect on this map.")
    end
    local geometry = { grid = grid, units = units, scale = grid/units, step = grid, wallMap = map }
    geometry.source = tokenRow(geometry, token, ct)
    if not geometry.source then return sendAutoReply(msg.user, msg.id, nil, "The caster's map position is unavailable.") end
    local mapPath = DB.getPath(container)
    local allowed = {}
    for path in msg.paths:gmatch("%S+") do
        local target = path:match("^combattracker%.list%.[^.@]+$") and DB.findNode(path)
        local targetToken = target and CombatManager.getTokenFromCT(target)
        local targetMap = targetToken and targetToken.getContainerNode()
        if targetMap and DB.getPath(targetMap) == mapPath then
            local row = tokenRow(geometry, targetToken, target)
            if row and PF1SpellTargetRules.withinTokenRange(geometry.source, row, range)
                and hasLineOfEffect(geometry, row) then allowed[#allowed + 1] = path end
        end
    end
    sendAutoReply(msg.user, msg.id, allowed)
end

local function sameTokenPosition(a, b)
    return b and a.x == b.x and a.y == b.y and a.z == b.z and a.top == b.top and a.cells == b.cells
end

local function handleAutoReply(msg)
    if Session.IsHost or not current then return end
    local state, request = current, current.autoRequest
    if not request or tostring(msg.id) ~= request.id then return end
    state.autoRequest = nil
    if not refresh(state) or current ~= state or not canAutoTarget(state) then return end
    if msg.failure and msg.failure ~= "" then state.message = msg.failure; return updateHUD(state) end
    if not sameTokenPosition(state.source, request.source) or state.spacingExceeded or state.hasOutsideRange then
        state.message = "The selected creatures or their distances changed. Try automatic targeting again."
        return updateHUD(state)
    end
    local clear = {}
    for path in (msg.paths or ""):gmatch("%S+") do clear[path] = true end
    fillAutoTargets(state, autoCandidates(state), function(row)
        return clear[row.path] and sameTokenPosition(row, request.rows[row.path])
    end)
end

function autoTarget(input)
    local state = current
    if not state or state.input ~= input or not canAutoTarget(state) then return end
    if not refresh(state) or current ~= state or not canAutoTarget(state) then return end
    closeWarning()
    if state.settings.rangeUnknown then
        state.message = "Set the spell's casting range in Area Targets."
        return updateHUD(state)
    end
    if state.spacingExceeded or state.hasOutsideRange then
        state.message = "Review the selected creatures outside the distance limits first."
        return updateHUD(state)
    end

    local candidates = autoCandidates(state)
    if Session.IsHost then
        if not state.wallMap and not PF1SpellTargetWallMap.isUnobstructed(state.wallError) then
            state.message = "Could not check line of effect on this map."
            return updateHUD(state)
        end
        return fillAutoTargets(state, candidates, function(row) return hasLineOfEffect(state, row) end)
    end

    local user = User and User.getUsername and User.getUsername()
    if not OOBManager or not Comm.deliverOOBMessage or not user or user == "" or not state.step then
        state.message = "The GM's line-of-effect check is unavailable."
        return updateHUD(state)
    end
    autoTargetSequence = autoTargetSequence + 1
    local request = { id = tostring(autoTargetSequence), source = state.source, rows = {} }
    local paths = {}
    for _, row in ipairs(state.hits) do request.rows[row.path] = row; paths[#paths + 1] = row.path end
    for _, candidate in ipairs(candidates) do
        local row = candidate.row
        request.rows[row.path], paths[#paths + 1] = row, row.path
    end
    state.autoRequest = request
    state.message = "Checking casting range and line of effect with the GM."
    updateHUD(state)
    local ok, sent = pcall(Comm.deliverOOBMessage, { type = autoTargetRequest, id = request.id, user = user,
        action = state.actionPath, paths = table.concat(paths, " ") }, "")
    if (not ok or sent == false) and state.autoRequest == request then
        state.autoRequest = nil
        state.message = "Could not request the GM's line-of-effect check."
        updateHUD(state)
    end
end

local function adjustAreaTarget(state)
    local path = state.pointed and state.pointed.path
    if not path then return "Click a creature to adjust the targets, or Reset to aim again." end
    for index, picked in ipairs(state.picks) do
        if picked == path then
            table.remove(state.picks, index)
            state.excluded[path] = true
            return
        end
    end
    for _, hit in ipairs(state.hits) do
        if hit.path == path then state.excluded[path] = true; return end
    end
    if state.settings.cap and #state.picks >= state.settings.cap then
        return "Target limit reached. Click a selected creature to remove it."
    end
    state.excluded[path] = nil
    state.picks[#state.picks + 1] = path
end

local function placeCube(state)
    local placement = state.wallPlacement
    local layout = state.cubeLattice
    if not layout or not state.cubePoint then return end
    local cubes = PF1SpellTargetCubes
    local limit = placement and math.floor(state.settings.cubeLimit/placement.layers) or state.settings.cubeLimit
    local rangeLayer = placement and 0 or cubes.layerAt(layout, state.source.z)
    local reason, dropped = cubes.place(layout, state.cubePoint, limit,
        function(x, y, z) return inCubeRange(state, { x = x, y = y, z = z }) end,
        state.canJoinCube, state.settings.spread, rangeLayer)
    state.cubes = #layout.order > 0 and layout or nil
    if placement then
        state.cubeStack = state.cubes and cubes.stack(layout, placement.layers) or nil
        if dropped then dropped = dropped*placement.layers end
    end
    if reason == "limit" then return "Cube limit reached. Click a filled cube to remove it." end
    if reason == "range" then return "Placement stops at the casting range. Choose a square inside it." end
    if reason == "wall" then return "A wall blocks cube placement. Choose a clear route." end
    if dropped and dropped > 0 then
        return string.format("Removed %d disconnected %s.", dropped, dropped == 1 and "cube" or "cubes")
    end
end

local function placeAnchor(state)
    local point = hoverPoint(state, state.settings.origin)
    local origin = areaOrigin(state, point)
    if not origin then return "Click a visible token to set the origin." end
    if not inCastingRange(state, origin, point) or (state.wallPlacement and not inCubeRange(state, origin)) then
        return "Choose an origin within casting range."
    end
    if state.settings.origin == "target" then state.anchorPath = state.pointed.path
    else state.anchor = { x = origin.x, y = origin.y } end
    state.aim, state.aimPath = nil, nil
end

local function placeEnd(state)
    local aim = state.hoverAim
    if not aim then return "Click a visible token to place the end." end
    local area, reason = template(state, state.origin, aim)
    if not area then return reason or "Choose a different end point." end
    if state.settings.endOrigin == "target" then state.aimPath = aim.path
    else state.aim = aim end
end

function click(input, x, y, shift)
    local state = current
    if not state or state.input ~= input then return false end
    if not refresh(state, x, y) or current ~= state then return true end
    PF1SpellTargetPreview.logClick(state)
    if state.invalidHeight then return true end
    local settings = state.settings
    state.message = nil
    if state.stage == "map" then
        state.vector, state.plan = nil, nil
        PF1SpellTeleport.preview(state, state.visible)
        if state.valid then
            state.directionSession = nil
            PF1SpellTeleport.closeDirection()
            PF1SpellTeleport.accept(state, { position = state.projection.destination })
        end
    elseif state.stage == "individual" then
        if not canPick(state, state.pointed, state.origin) then
            state.message = "Select an eligible creature within targeting range."
        else
            state.message = PF1SpellTeleport.selectCreature(state, state.pointed.path)
        end
    elseif state.wallPoints then
        if not shift and not state.areaPlaced and state.valid and state.wallCorner and (#state.wallPoints == 0 or state.area) then
            state.wallPoints[#state.wallPoints + 1] = state.wallCorner
            if state.area then
                state.wallLines[#state.wallLines + 1] = state.area
                state.wallLength = state.wallLength + state.area.size
                if not state.wallPlacement.multiple then state.areaPlaced = true end
                -- Start each new leg at the last corner's height unless the GM
                -- enters another elevation. The points already placed stay put.
                state.endValue = nil
                if state.editEnd and not state.areaPlaced then state.window.pf1at_map_end_height.setValue("") end
            end
        end
    elseif state.wallPlacement and settings.shape ~= "cubes" and state.areaPlaced then
        return true
    elseif state.wallPlacement and settings.shape ~= "cubes" and state.area and not state.wallLayout then
        return true
    elseif state.chooseCorner and not state.cornerIndex then
        if not shift then state.cornerIndex = state.hoverCorner end
    elseif settings.shape == "targets" and state.anchored then
        state.message = pickToken(state)
    elseif settings.shape == "cubes" then
        if shift and state.ready and not state.wallPlacement then state.message = adjustAreaTarget(state)
        elseif not shift then state.message = placeCube(state) end
    elseif state.areaPlaced then
        state.message = adjustAreaTarget(state)
    elseif not shift then
        if state.anchored and isDirectional(state) and settings.endOrigin ~= "caster" then
            state.message = placeEnd(state)
        elseif settings.origin ~= "caster" then state.message = placeAnchor(state) end
    end
    refresh(state)
    return true
end

function active(input)
    return current and current.input == input
end

function pressPlacement(input, x, y, shift)
    local state = current
    if not state or state.input ~= input or state.areaPlaced or shift or not x or not y then return false end
    if state.chooseCorner and not state.cornerIndex then return click(input, x, y, false) end
    if state.settings.shape ~= "line" then return false end
    local mode = state.anchored and state.settings.endOrigin or state.settings.origin
    if mode ~= "target" then return false end
    return click(input, x, y, false)
end

function dragStart(input, x, y, drag)
    local state = current
    if not state or state.input ~= input or state.areaPlaced or state.settings.origin == "caster"
        or (state.settings.shape ~= "circle" and state.settings.shape ~= "burst") then return false end
    drag.setType(sDragType)
    state.dragging, state.message = true, nil
    refresh(state, x, y)
    return true
end

function drop(input, x, y, drag)
    if not current or current.input ~= input or drag.getType() ~= sDragType then return false end
    current.dragging = false
    return click(input, x, y, false)
end

function dragEnd(input)
    if current and current.input == input and current.dragging then
        current.dragging = false
        refresh(current)
    end
end

function reset(input)
    if not current or current.input ~= input then return end
    local state = current
    closeWarning()
    if state.saved then
        PF1SpellTeleport.undo(state)
        return refresh(state)
    end
    state.anchor, state.anchorPath, state.aim, state.aimPath, state.message = nil, nil, nil, nil, nil
    state.cornerIndex = nil
    state.areaPlaced, state.dragging = nil, nil
    state.excluded, state.picks = {}, {}
    state.autoRequest = nil
    if state.settings.teleport then
        PF1SpellTeleport.closeDirection()
        state.vector, state.plan, state.projection, state.stage, state.primarySet = nil, nil, nil, nil, nil
        state.index, state.saved, state.reference = nil, nil, nil
        state.settings.cap = state.originalCap
        state.directionSession = nil
        PF1SpellTeleport.begin(state)
    end
    state.cubes, state.cubeStack = nil, nil
    state.wallLayout, state.wallPathCache = nil, nil
    if state.wallPoints then
        state.wallPoints, state.wallLines, state.wallLength = {}, {}, 0
        state.startValue, state.endValue, state.invalidHeight = nil, nil, nil
    end
    state.window.pf1at_map_start_height.setValue("")
    state.window.pf1at_map_end_height.setValue("")
    refresh(state)
end

local function sameTargets(previous, nextHits)
    if #previous ~= #nextHits then return false end
    local seen = {}
    for _, hit in ipairs(previous) do seen[hit.path] = true end
    for _, hit in ipairs(nextHits) do if not seen[hit.path] then return false end end
    return true
end

local function addTargetsWarning(reasons, label, targets)
    if #targets == 0 then return end
    local shown = math.min(#targets, 3)
    local names = table.concat(targets, ", ", 1, shown)
    if #targets > shown then names = names .. " and " .. (#targets - shown) .. " more" end
    reasons[#reasons + 1] = label .. names .. "."
end

local function selectionWarning(state)
    local reasons, blocked, outside, filtered, picks = {}, {}, {}, {}, {}
    local individual = state.settings.shape == "targets"
    local rules = PF1SpellTargetRules
    for _, path in ipairs(state.picks) do picks[path] = true end
    for _, hit in ipairs(state.hits) do
        if individual then
            if not hasLineOfEffect(state, hit) then
                blocked[#blocked + 1] = hit.name
            end
        elseif picks[hit.path] then
            if not rules.inside(state.area, hit) then outside[#outside + 1] = hit.name
            elseif state.passesWalls and not state.passesWalls(hit) then blocked[#blocked + 1] = hit.name end
            if not rules.eligible(state.source, hit, state.settings) then filtered[#filtered + 1] = hit.name end
        end
    end
    addTargetsWarning(reasons, "No line of effect to ", blocked)
    addTargetsWarning(reasons, "Outside the placed area - ", outside)
    addTargetsWarning(reasons, "Outside the creature filter - ", filtered)
    if state.spacingExceeded then
        local first, second = state.farthestA, state.farthestB
        local distance, limit = state.spacingDistance, state.settings.maxSpacing
        if state.settings.spacingMode == "primary" then
            reasons[#reasons + 1] = string.format("%s is %.2f %s from primary target %s. The limit is %g %s.",
                second.name, distance, state.unit, first.name, limit, state.unit)
        else
            reasons[#reasons + 1] = string.format("%s and %s are %.2f %s apart. The limit is %g %s.",
                first.name, second.name, distance, state.unit, limit, state.unit)
        end
    end
    local count, name = 0, nil
    for _, hit in ipairs(state.hits) do
        if state.outsideRange[hit.path] then count, name = count + 1, hit.name end
    end
    if count == 1 then
        reasons[#reasons + 1] = string.format("%s is outside the %g %s casting range.", name, state.rangeFeet, state.unit)
    elseif count > 1 then
        reasons[#reasons + 1] = string.format("%d selected creatures are outside the %g %s casting range.", count, state.rangeFeet, state.unit)
    end
    if #reasons > 0 then return table.concat(reasons, "\n") end
end

local function finite(value)
    return type(value) == "number" and value == value and math.abs(value) < math.huge
end

local function receiveMarker(msg, localCast)
    if not Session.IsHost or type(msg.action) ~= "string" or type(msg.map) ~= "string" then return end
    local point = { x = tonumber(msg.x), y = tonumber(msg.y), z = tonumber(msg.z) }
    if not finite(point.x) or not finite(point.y) or not finite(point.z) then return end
    local action = DB.findNode(msg.action)
    if not isConfigured(action) or isWallPlacement(action) then return end
    local root = casterNode(action)
    local actor = root and ActorManager.resolveActor(root)
    local ct = actor and ActorManager.getCTNode(actor)
    if not ct or (not localCast and (type(msg.user) ~= "string" or msg.user == ""
        or (DB.getOwner(root) ~= msg.user and DB.getOwner(ct) ~= msg.user))) then return end
    local casterToken = CombatManager.getTokenFromCT(ct)
    local map = casterToken and casterToken.getContainerNode()
    if not map or DB.getPath(map) ~= msg.map then return end
    local details = spellDetails(action)
    local config = readSettings(action, details)
    if config.createToken ~= 1 then return end
    local level = tonumber(msg.level)
    if finite(level) and level >= 0 then details.cl = level end
    local spell = DB.getChild(action, "...")
    local casterPath = DB.getPath(ct)
    local function place()
        if not DB.findNode(msg.action) or not DB.findNode(casterPath) then return end
        local resolved, rounds = pcall(PF1SpellTargetDuration.resolve, action, actor, details,
            config.tokenRounds, hasNativeCasting())
        if not resolved then
            if Debug and Debug.console then Debug.console("Spell Targeting duration", rounds) end
            rounds = nil
        end
        local creature = ActorManager.getCreatureNode(actor) or root
        local owner = DB.getOwner(creature)
        local ok, _, note = pcall(PF1SpellTargetMarkers.place, map, ct, spell, details, point, rounds, owner)
        if not ok then notify("Fantasy Grounds could not finish placing the spell token.")
        elseif note then notify(note) end
    end
    local powerWords = hasNativeCasting() and PF1StatCast
    if type(msg.cast) == "string" and #msg.cast <= 64 and msg.cast:match("^[%w%-]+$")
        and type(msg.targets) == "string" and powerWords and powerWords.afterPreviewCast
        and PF1StatEffects and PF1StatEffects.hasCastRows(actor, msg.action) then
        local targets = {}
        for path in msg.targets:gmatch("%S+") do
            if path:match("^combattracker%.list%.[%w_%-]+$") and DB.findNode(path) then
                -- Older Power Words waits for every configured save. Never
                -- block a marker on a save that the ruleset didn't launch.
                local target = ActorManager.resolveActor(DB.findNode(path))
                if DB.getValue(action, "savetype", "") == "" or PF1SpellSaves.requiresSave(msg.action, actor, target) then
                    targets[#targets + 1] = path
                end
            end
        end
        return powerWords.afterPreviewCast(msg.cast, casterPath, targets, place)
    end
    place()
end

local function placeCastToken(state, point, castID, chosenPaths)
    local targets = {}
    for path in pairs(chosenPaths) do targets[#targets + 1] = path end
    local msg = { type = markerRequest, action = state.actionPath, map = state.map, cast = castID,
        x = tostring(point.x), y = tostring(point.y), z = tostring(point.z or 0),
        level = state.casterLevel and tostring(state.casterLevel), targets = table.concat(targets, " ") }
    if Session.IsHost then return receiveMarker(msg, true) end
    msg.user = User and User.getUsername and User.getUsername()
    if msg.user and msg.user ~= "" and Comm.deliverOOBMessage then
        local ok, sent = pcall(Comm.deliverOOBMessage, msg, "")
        if ok and sent ~= false then return end
    end
    notify("The spell token could not be requested from the GM.")
end

local function castTeleport(plan, actionPath, actor, resume, owner)
    local source = ActorManager.getCTNode(actor)
    local targets, paths = {}, {}
    for _, row in ipairs(plan.tokens) do
        local node = DB.findNode(row.id)
        local target = node and ActorManager.resolveActor(node)
        if not target then return false end
        targets[#targets + 1], paths[row.id] = target, true
    end
    local previous = markedTargets(source, actor)
    if not pcall(replaceTargets, source, previous, paths) then
        pcall(replaceTargets, source, markedTargets(source, actor), previous)
        return false
    end
    local started = PF1SpellTeleportCast.dispatch(plan, function()
        return castNative(actionPath, nil, { source = plan.anchor, actors = targets }, resume)
    end, actionPath, owner)
    if not started then pcall(replaceTargets, source, markedTargets(source, actor), previous) end
    return started
end

-- Player intent arrives through the owned PC sheet. Resolve the action,
-- caster and all target actors locally before invoking the native Cast once.
function receiveTeleport(sheet, owner, msg)
    if not Session.IsHost or type(msg.action) ~= "string" or type(msg.rows) ~= "table" or #msg.rows == 0
        or not owner or owner == "" or DB.getOwner(sheet) ~= owner then return false end
    local action = DB.findNode(msg.action)
    -- Match the actor lookup used by 3.5E SpellManager.onSpellAction.
    local root = action and DB.getChild(action, ".........")
    if not root or DB.getPath(root) ~= DB.getPath(sheet) or DB.getValue(action, "pf1at.shape", "") ~= "teleport"
        or DB.getPath(action) ~= msg.action or not msg.action:match("%.actions%.[%w_%-]+$") then return false end
    local context = mapContext(action, true)
    if not context or DB.getPath(context.container) ~= msg.map or context.settings.teleport ~= msg.mode then return false end
    local settings = context.settings
    local count = msg.mode == "swap" and #msg.rows/2 or #msg.rows
    if count % 1 ~= 0 or (settings.cap and count > settings.cap) then return false end
    context.source = tokenRow(context, context.token, context.ct)
    context.primary, context.hits, context.visible = {}, {}, {}
    context.rangeFeet = settings.range
    for i, choice in ipairs(msg.rows) do
        if type(choice) ~= "table" then return false end
        local id = choice.id
        if type(id) ~= "string" or not id:match("^combattracker%.list%.[%w_%-]+$") or context.visible[id] then return false end
        local node = DB.findNode(id)
        local token = node and CombatManager.getTokenFromCT(node)
        local container = token and token.getContainerNode()
        if not container or not isMapCreature(node) or DB.getPath(container) ~= msg.map then return false end
        local participant = ActorManager.resolveActor(node)
        if not participant or (not ActorManager.isPC(participant) and not CombatManager.getTokenVisibilityFromCT(node)) then
            return false
        end
        local row = tokenRow(context, token, node)
        local secondary = msg.mode == "swap" and i % 2 == 0
        if not row or not PF1SpellTargetRules.withinTokenRange(context.source, row, settings.targetRange) then return false end
        if i == 1 and settings.firstSelf then
            if id ~= context.source.path then return false end
        elseif not PF1SpellTargetRules.eligible(context.source, row, settings) then return false end
        context.visible[id] = row
        if secondary then context.hits[#context.hits + 1] = row
        else context.primary[#context.primary + 1] = id end
    end
    local plan = PF1SpellTeleport.rebuild(context, msg)
    if not plan then return false end
    return castTeleport(plan, msg.action, ActorManager.resolveActor(sheet), nil, owner)
end

local function confirmPreview(state, approval)
    local input = state.input
    if not state.ready then return end
    local previous = approval and approval.hits or state.hits
    local usedWalls = state.wallApplied
    if not refresh(state) or current ~= state or not state.ready then return end
    local primaryChanged = state.settings.spacingMode == "primary" and previous[1] and previous[1].path ~= state.hits[1].path
    if primaryChanged or not sameTargets(previous, state.hits) then
        if usedWalls or state.wallApplied or approval then
            state.message = "Targets changed. Check the updated highlights and confirm again."
        else
            state.message = "Creatures moved. Check the updated highlights and confirm again."
        end
        updateHUD(state)
        return
    end
    local warning = state.stage ~= "map" and selectionWarning(state)
    if warning and (not approval or warning ~= approval.message) then
        closeWarning()
        local dialog = Interface.openWindow("pf1at_target_warning", "")
        if dialog then
            local reviewed = { hits = state.hits, message = warning }
            dialog.loadWarning(warning, function(proceed)
                if current ~= state then return end
                if proceed then confirmPreview(state, reviewed)
                else reset(input) end
            end, state.manual)
        else
            state.message = "The target warning could not open. Check the highlighted creatures."
            updateHUD(state)
        end
        return
    end
    if not state.manual and not isConfigured(DB.findNode(state.actionPath)) then
        stop(input)
        return notify("The configured Cast action is unavailable.")
    end
    local source = DB.findNode(state.source.path)
    local actor = ActorManager.resolveActor(source)
    if not actor then
        stop(input)
        return notify("The selected source is unavailable in the Combat Tracker.")
    end
    if state.settings.teleport and not state.stage then
        PF1SpellTeleport.advance(state)
        state.showWalls = false
        return refresh(state)
    end
    if state.stage == "swap" then
        state.plan = PF1SpellTeleport.swapPlan(state)
    elseif state.saved then
        state.plan = PF1SpellTeleport.individualPlan(state)
    end
    if state.settings.teleport then
        for key, value in pairs(PF1SpellTargetRules.read(DB.findNode(state.actionPath))) do
            if state.configuration[key] ~= value then stop(input); return notify("Teleport cancelled. Spell settings changed.") end
        end
        if not state.plan or not PF1SpellTeleportCast.ready() then
            return notify("Check placement range from the caster and the selected creatures.")
        end
        if Session.IsHost then
            -- Rebuild local choices too. A changed formation, scale or
            -- displacement origin must not silently change the reviewed cells.
            local intent = PF1SpellTeleport.intent(state)
            local check = { settings = state.settings, primary = state.primary, map = state.map, hits = state.hits,
                units = state.units, grid = state.grid, source = state.source, visible = state.visible, rangeFeet = state.rangeFeet }
            local confirmed = PF1SpellTeleport.rebuild(check, intent)
            if not confirmed then return notify("Placement changed. Check the destinations or undo the last choice.") end
            state.plan = confirmed
        end
        if not Session.IsHost then
            if PF1SpellTeleportCast.send(state, actor) then stop(input) end
            return
        end
        stop(input)
        if not castTeleport(state.plan, state.actionPath, actor, state.resume) then
            notify("Could not confirm the native teleport Cast.")
        end
        return
    end
    local previousTargets, chosenPaths, chosenActors = markedTargets(source, actor), {}, {}
    for _, hit in ipairs(state.hits) do
        local target = ActorManager.resolveActor(DB.findNode(hit.path))
        if target then
            chosenPaths[hit.path] = true
            chosenActors[#chosenActors + 1] = target
        end
    end
    local applied = pcall(replaceTargets, source, previousTargets, chosenPaths)
    if not applied then
        pcall(replaceTargets, source, markedTargets(source, actor), previousTargets)
        state.message = "The ruleset could not apply these targets."
        updateHUD(state)
        return
    end
    local point = state.settings.createToken and PF1SpellTargetMarkers.center(state)
    state.submitting=true
    stop(input)
    if state.manual then
        if point then
            local _, reason = PF1SpellTargetMarkers.placeMapMarker(state.image, state.spell, point)
            if reason then notify(reason) end
        end
        return
    end
    local function dispatch()
        return castNative(state.actionPath, nil, { source = state.source.path, actors = chosenActors }, state.resume)
    end
    local cast, castID
    if point and hasNativeCasting() and PF1StatCast and PF1StatCast.observePreview then
        cast, castID = PF1StatCast.observePreview(state.actionPath, dispatch)
    else cast = dispatch() end
    if cast and point then placeCastToken(state, point, castID, chosenPaths) end
end

local function confirmWallPlacement(state)
    if state.committing or not refresh(state) or current ~= state or not state.ready then return end
    if not state.manual and not isConfigured(DB.findNode(state.actionPath)) then
        stop(state.input)
        return notify("The configured Cast action is unavailable.")
    end
    -- Hand off a snapshot before clearing the map preview. Providers save
    -- their own records and return true once that commit succeeds.
    local placement = state.wallPlacement
    local path = state.cubes or state.wallLayout
    if state.wallPoints then
        local reason
        path, reason = wallLayout(state, { shape = "line", origin = state.wallPoints[1],
            size = state.wallLength, points = state.wallPoints })
        if not path then
            state.message = reason or "The wall could not be placed."
            updateHUD(state)
            return
        end
    end
    local layout = { map = state.map, blockSize = placement.size*state.scale, grid = state.grid,
        blocks = PF1SpellTargetCubes.stack(path, placement.layers) }
    local function completed(success, message)
        if success then castNative(state.actionPath, nil, { source = state.source.path, actors = {} }, state.resume)
        else notify(message or "Wall placement declined.") end
    end
    if not Session.IsHost and not state.manual and placement.trace then
        layout.points, layout.scale = state.wallPoints or { state.area.origin }, state.scale
    end
    state.committing = true
    local ok, accepted, reason = pcall(state.wallPlacement.commit, layout, completed)
    state.committing = nil
    if not ok or not accepted then
        if not ok and Debug and Debug.console then Debug.console("Spell Targeting", accepted) end
        state.message = reason or "The add-on could not save the placement."
        if current == state then updateHUD(state) end
        return
    end
    if current == state then stop(state.input) end
    if accepted == "pending" then return notify("Wall submitted to the GM host.") end
    if not state.manual then castNative(state.actionPath, nil, { source = state.source.path, actors = {} }, state.resume) end
end

function confirm(input)
    if not current or current.input ~= input then return end
    if current.wallPlacement then confirmWallPlacement(current)
    else confirmPreview(current) end
end

function castMarked(input)
    if not current or current.input ~= input or current.wallPlacement or current.manual then return end
    if current.settings.teleport then
        local state = current
        if state.stage ~= "map" then return end
        local dialog = Interface.openWindow("pf1at_direction", "")
        if dialog then
            local session = {}
            state.directionSession = session
            dialog.load(PF1SpellTeleport.travelLimit(state), function(vector)
                if current ~= state or state.stage ~= "map" or session ~= state.directionSession then return false end
                if not refresh(state) or current ~= state then return false end
                local projected, valid = PF1SpellTeleport.project(state, vector)
                if not valid then return false end
                state.directionSession, state.projection, state.valid = nil, projected, true
                PF1SpellTeleport.accept(state, vector)
                refresh(state)
                return true
            end, state.vector)
        end
        return
    end
    current.submitting=true
    local path, resume = current.actionPath, current.resume
    stop(input)
    castNative(path, nil, nil, resume)
end

local function finishDispatch(ok, ...)
    rCastDispatch = nil
    if not ok then error((...), 0) end
    return ...
end

local function watchSpellAction(manager, key)
    local previous = manager and manager[key]
    if type(previous) ~= "function" then return end
    manager[key] = function(drag, action, options, ...)
        if action and DB.getValue(action, "type", "") == "effect"
            and PF1SpellTargetMarkers.payload(DB.getValue(action, "label", "")) then
            notify("ONCASTTOKEN effects are applied from a confirmed cast preview with Create spell token enabled.")
            return true
        end
        local subRoll = options
        if type(options) == "table" then subRoll = options.sSubRoll end
        if bReplayingCast or rCastDispatch or drag or (subRoll and subRoll ~= "" and subRoll ~= "cast") or not isConfigured(action) then
            return previous(drag, action, options, ...)
        end
        -- A wall spell can have no attack, save, or SR roll for actionDirect
        -- to capture. Open setup from the compact Cast button in that case too.
        if isWallPlacement(action) and not (type(options) == "table" and options.targets) and select("#", ...) == 0 then
            open(action, function(_, node) return previous(nil, node, options) end)
            return true
        end
        rCastDispatch = { action = action }
        return finishDispatch(pcall(previous, drag, action, options, ...))
    end
end

local function wantsCastPreview(drag, options, ...)
    if bReplayingCast or drag or select("#", ...) > 0 then return false end
    if type(options) == "table" then
        if options.targets or options.aTargets or options.tTargets or options.rTarget then return false end
        options = options.sSubRoll or options.sSubroll
    end
    return not options or options == "" or options == "cast" or options == "powercast"
end

local function watchCompatibleCast(manager, key)
    local previous = manager and manager[key]
    if type(previous) ~= "function" then return end
    manager[key] = function(drag, action, options, ...)
        if wantsCastPreview(drag, options, ...)
            and openCompatibleCast(action, function(_, node) return previous(nil, node, options) end) then
            return true
        end
        return previous(drag, action, options, ...)
    end
end

local function watchADNDCast(previous)
    PowerManagerADND.onCastAction = function(drag, actor, action, subRoll, ...)
        if wantsCastPreview(drag, subRoll, ...)
            and openCompatibleCast(action, function(_, node) return previous(nil, actor, node, subRoll) end) then
            return true
        end
        return previous(drag, actor, action, subRoll, ...)
    end
end

function onTabletopInit()
    if bWatchingCast then return end
    PF1SpellTargetMarkers.initExpiry()
    local native = hasNativeCasting()
    local ruleset = Session.RulesetName
    local pf2 = (ruleset == "PFRPG2" or ruleset == "SFRPG2") and SpellManager
    local adnd = PowerManagerADND and PowerManagerADND.onCastAction
    local legacyADND = ruleset == "2E" and not adnd and PowerManager
    if not (native or ruleset == "5E" or sharedCast() or (pf2 and pf2.onSpellAction)
        or adnd or (legacyADND and legacyADND.performAction)) then return end
    if OOBManager and OOBManager.registerOOBMsgHandler then
        OOBManager.registerOOBMsgHandler(autoTargetRequest, handleAutoRequest)
        OOBManager.registerOOBMsgHandler(autoTargetReply, handleAutoReply)
        OOBManager.registerOOBMsgHandler(markerRequest, function(msg) receiveMarker(msg) end)
    end
    bWatchingCast = true
    if not native then
        watchCompatibleCast(PowerActionManagerCore, "performAction")
        watchCompatibleCast(pf2, "onSpellAction")
        watchCompatibleCast(legacyADND, "performAction")
        if type(adnd) == "function" then watchADNDCast(adnd) end
        return
    end
    if not ActionsManager or type(ActionsManager.actionDirect) ~= "function" then return end
    local previous = ActionsManager.actionDirect
    ActionsManager.actionDirect = function(source, kind, rolls, targets, ...)
        local frame = rCastDispatch
        if not frame or targets or type(rolls) ~= "table" then
            return previous(source, kind, rolls, targets, ...)
        end
        local castRoll
        for _, roll in ipairs(rolls) do
            if roll.sType == "cast" then castRoll = roll; break end
        end
        if not castRoll then return previous(source, kind, rolls, targets, ...) end
        -- Let the ruleset and its wrappers build the native Cast group first.
        -- Linked casts with explicit targets pass through. The captured group
        -- is dispatched once, after the compact Cast button's preview closes.
        if not frame.opened then
            local extra = { n = select("#", ...), ... }
            local unpackArgs = table.unpack or unpack
            frame.opened = true
            local launched=false
            local preview
            open(frame.action, function()
                if launched then return false end
                launched=true
                local execution=preview and preview.execution
                if execution then
                    rolls[1].sPF1ATExecution=execution.id
                    rolls[1].bRMPreview=execution.managed
                end
                return previous(source, kind, rolls, targets, unpackArgs(extra, 1, extra.n))
            end)
            preview=current
        end
        return true
    end
    watchSpellAction(SpellManager, "onSpellAction")
    watchSpellAction(PowerActionManagerCore, "performAction")
end
