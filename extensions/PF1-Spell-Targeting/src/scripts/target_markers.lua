local abilities = { "strength", "dexterity", "constitution", "intelligence", "wisdom", "charisma" }
local castMarkerDivisor = 6
local lifetimeField = "pf1at_lifetime_effect"
local watchingExpiry
local expiryDepth = 0
local removing = {}

local function trim(text)
    return (text or ""):match("^%s*(.-)%s*$")
end

function payload(label)
    if type(label) ~= "string" then return end
    local first = label:upper():match("^%s*ONCASTTOKEN%s*[:;]%s*()")
    if first then return trim(label:sub(first)) end
end

function center(state)
    local area = (state.wallCoverage and state.wallCoverage.clipped) or state.area
    if not area then return state.hits[1] end
    if area.blocks then
        local x, y, z = 0, 0, 0
        for _, block in ipairs(area.blocks) do
            x, y, z = x + block.x, y + block.y, z + (block.z or 0)
        end
        local count = #area.blocks
        if count > 0 then return { x = x/count, y = y/count, z = z/count } end
    end
    local origin = area.origin
    if area.dx then
        local half = area.size/2
        return { x = origin.x + half*area.dx, y = origin.y + half*area.dy,
            z = (origin.z or 0) + half*(area.dz or 0) }
    end
    return origin
end

function gridScale(map, token, savedGrid, widthDivisor)
    local w, h
    if token.getImageSize then w, h = token.getImageSize() end
    local pixels = math.max(w or 0, h or 0)
    local liveGrid = map and Image and Image.getGridSize and Image.getGridSize(map)
    local grid = liveGrid and liveGrid > 0 and liveGrid or savedGrid
    if pixels <= 0 or not grid or grid <= 0 then return end
    local container = token.getContainerScale and token.getContainerScale()
    return grid/((widthDivisor or 3)*pixels*(container and container > 0 and container or 1))
end

function placeMapMarker(image, name, point)
    if not (Session.IsHost and image.addToken and UtilityManager and UtilityManager.resolveDisplayToken) then
        return nil, "This map cannot create a marker token."
    end
    local prototype = UtilityManager.resolveDisplayToken("", name)
    if not prototype or prototype == "" then return nil, "No marker token is available." end
    local token
    local placed = pcall(function()
        token = image.addToken(prototype, point.x, point.y)
        if not token then return end
        if token.setName then token.setName(name) end
        if token.setPublicEdit then token.setPublicEdit(false) end
        if token.setHeight then token.setHeight(point.z or 0) end
        if token.setScale then
            local grid = image.getGridSize and image.getGridSize()
            local normal = token.getScale and token.getScale()
            token.setScale(gridScale(image.getDatabaseNode(), token, grid) or (normal and normal > 0 and normal or 1)/3)
        end
    end)
    if placed and token then return token end
    if token and token.delete then pcall(token.delete) end
    return nil, "Fantasy Grounds could not place the marker token."
end

local function tryRoll(builder, ...)
    local ok, roll = pcall(builder, ...)
    if ok and type(roll) == "table" and roll.sType == "effect" then return roll end
end

local function makeRoll(source, row, label, rounds)
    local native = SpellManager and SpellManager.getSpellAction
    if type(native) ~= "function" then return end
    local ok, action = pcall(native, source, row)
    if not ok or type(action) ~= "table" or action.type ~= "effect" then return end
    local built = payload(action.sName) or payload(action.sLabel)
    local effect = built and built ~= "" and built or label
    action.sName, action.sLabel, action.sTargeting = effect, effect, ""
    if (tonumber(action.nDuration) or 0) == 0 and (not action.aDice or #action.aDice == 0) then
        action.nDuration, action.sUnits = rounds, ""
    end
    if PF1StatCompat and PF1StatCompat.getEffectRoll then return PF1StatCompat.getEffectRoll(source, action) end
    local builder = ActionEffect and ActionEffect.getRoll
    if type(builder) == "function" then
        return tryRoll(builder, source, action) or tryRoll(builder, nil, source, action)
    end
end

local function applyMarkerEffects(caster, marker, spell, rounds)
    local source, target = ActorManager.resolveActor(caster), ActorManager.resolveActor(marker)
    local rows = DB.getChildList(spell, "actions") or {}
    table.sort(rows, function(a, b)
        local orderA, orderB = DB.getValue(a, "order", 0), DB.getValue(b, "order", 0)
        if orderA ~= orderB then return orderA < orderB end
        return DB.getPath(a) < DB.getPath(b)
    end)
    local failures = 0
    for _, row in ipairs(rows) do
        if DB.getValue(row, "type", "") == "effect" then
            local label = payload(DB.getValue(row, "label", ""))
            if label then
                local roll = label ~= "" and source and target and makeRoll(source, row, label, rounds)
                local ok, result
                if roll and ActionsManager and ActionsManager.actionDirect then
                    ok, result = pcall(ActionsManager.actionDirect, source, "effect", { roll }, { { target } })
                end
                if not ok or result == false then failures = failures + 1 end
            end
        end
    end
    return failures
end

local function copyNPCSpell(marker, caster, spell, info)
    local spells = DB.getParent(spell)
    local level = spells and DB.getParent(spells)
    local levels = level and DB.getParent(level)
    local class = levels and DB.getParent(levels)
    if not class or DB.getName(spells) ~= "spells" or DB.getName(levels) ~= "levels" then return end
    local slot = DB.getValue(level, "level", tonumber(DB.getName(level):match("^level(%d+)$")))
    if type(slot) ~= "number" or slot < 0 or slot % 1 ~= 0 then return end
    local actor = ActorManager.resolveActor(caster)
    local manager = ActorManager35E
    if not actor or not manager or not manager.getAbilityBonus or not manager.getAbilityScore then return end

    -- NPCs opened from the Combat Tracker read their spellbook and stats
    -- from that combatant. Reuse the spell and action IDs for sheet-relative links.
    local copiedClass = DB.createChild(DB.createChild(marker, "spellset"), DB.getName(class))
    local available = "availablelevel" .. slot
    for _, field in ipairs(DB.getChildList(class)) do
        local name = DB.getName(field)
        if name ~= "levels" and name ~= "pointsused" and not name:match("^availablelevel%d+$") then
            if not DB.copyNode(field, DB.getPath(copiedClass, name)) then return end
        end
    end
    DB.setValue(copiedClass, "cl", "number", info.cl or DB.getValue(class, "cl", 0))
    DB.setValue(copiedClass, available, "number", math.max(1, DB.getValue(class, available, 0)))
    local casterType = DB.getValue(class, "castertype", "")
    if casterType == "points" then DB.setValue(copiedClass, "pointsused", "number", 0) end
    local copiedLevel = DB.createChild(DB.createChild(copiedClass, "levels"), "level" .. slot)
    DB.setValue(copiedLevel, "level", "number", slot)
    local copiedSpell = DB.createChild(DB.createChild(copiedLevel, "spells"), DB.getName(spell))
    if not DB.copyNode(spell, copiedSpell) then return end
    DB.setValue(copiedSpell, "cast", "number", 0)
    if casterType ~= "spontaneous" and casterType ~= "points" then
        DB.setValue(copiedSpell, "prepared", "number", math.max(1, DB.getValue(spell, "prepared", 0)))
    end
    if SpellManager and SpellManager.updateSpellClassCounts then SpellManager.updateSpellClassCounts(copiedClass) end

    for _, ability in ipairs(abilities) do
        local score = manager.getAbilityScore(actor, ability)
        local modifier = manager.getAbilityBonus(actor, ability)
        -- NPCs get their modifier from the score alone. Include sheet bonuses
        -- and ability damage in the equivalent score while keeping its parity.
        local npcScore = score >= 0 and score + 2*(modifier - math.floor((score - 10)/2)) or 10 + 2*modifier
        DB.setValue(marker, ability, "number", npcScore)
    end
    DB.setValue(marker, "babgrp", "string", string.format("%+d", manager.getAbilityScore(actor, "bab")))
    return true
end

local function effectValue(effect, field, legacyField)
    local value = DB.getValue(effect, legacyField)
    if value ~= nil then return value end
    if EffectVarManager and EffectVarManager.getEffectVarFromNode then
        return EffectVarManager.getEffectVarFromNode(effect, field, nil)
    end
end

local function remainingRounds(effect)
    return tonumber(effectValue(effect, "nDuration", "duration"))
end

local function rememberLifetime(marker, label, created, existing)
    local lifetime
    if created then
        local ok, path = pcall(DB.getPath, created)
        local group = DB.getPath(marker, "effects") .. "."
        if ok and type(path) == "string" and path:sub(1, #group) == group and DB.findNode(path) then
            lifetime = path
        end
    end
    if not lifetime then
        -- Some effect managers add a row without returning it, or change its
        -- label. Match the new timed row when placing a marker.
        local added, ambiguous
        for _, effect in ipairs(DB.getChildList(marker, "effects") or {}) do
            local path = DB.getPath(effect)
            if (not existing or not existing[path]) and (remainingRounds(effect) or 0) > 0 then
                if effectValue(effect, "sName", "label") == label then
                    if lifetime then return end
                    lifetime = path
                end
                if added then ambiguous = true end
                added = path
            end
        end
        if not lifetime and existing and not ambiguous then lifetime = added end
    end
    DB.setValue(marker, lifetimeField, "string", lifetime or "")
    return lifetime
end

local function removeMarker(marker, path)
    removing[path] = true
    local ok, err = pcall(function()
        local token = CombatManager.getTokenFromCT(marker)
        if not token and Token and Token.getToken then
            local container = DB.getValue(marker, "tokenrefnode", "")
            local id = tonumber(DB.getValue(marker, "tokenrefid", ""))
            if container ~= "" and id then token = Token.getToken(container, id) end
        end
        -- Keep the map link available until the token is gone. Some rulesets'
        -- Combat Tracker helpers only clean up the combatant record.
        if token then token.delete() end
        local live = DB.findNode(path)
        if live and CombatManager.deleteCombatant then pcall(CombatManager.deleteCombatant, live) end
        live = DB.findNode(path)
        if live then DB.deleteNode(live) end
    end)
    removing[path] = nil
    if not ok and Debug and Debug.console then Debug.console("Spell Targeting token cleanup", err) end
end

local function checkLifetime(marker, adopt)
    if not marker or DB.getValue(marker, "pf1at_marker", 0) ~= 1 then return end
    local path = DB.getPath(marker)
    if removing[path] then return end
    local lifetime = DB.getValue(marker, lifetimeField, "")
    if lifetime == "" and adopt then
        lifetime = rememberLifetime(marker, DB.getValue(marker, "name", ""):gsub(";", ",")) or ""
    end
    local group = path .. ".effects."
    if lifetime:sub(1, #group) ~= group then return end
    local effect = DB.findNode(lifetime)
    local rounds = effect and remainingRounds(effect)
    if not effect or (rounds and rounds <= 0) then removeMarker(marker, path) end
end

local function checkCombatTracker(adopt)
    local tracker = DB.findNode("combattracker.list")
    if not tracker then return end
    for _, marker in ipairs(DB.getChildList(tracker) or {}) do
        checkLifetime(marker, adopt)
    end
end

local function checkAfter(manager, key)
    local previous = manager and manager[key]
    if type(previous) ~= "function" then return end
    local function finish(ok, ...)
        expiryDepth = expiryDepth - 1
        if not ok then error((...), 0) end
        if expiryDepth == 0 then checkCombatTracker() end
        return ...
    end
    manager[key] = function(...)
        expiryDepth = expiryDepth + 1
        return finish(pcall(previous, ...))
    end
end

function initExpiry()
    if watchingExpiry or not Session.IsHost or not CombatManager or not CombatManager.getTokenFromCT then return end
    watchingExpiry = true
    DB.addHandler("combattracker.list.*.effects", "onChildDeleted", function(list)
        if expiryDepth == 0 then checkLifetime(DB.getParent(list)) end
    end)
    -- Inspect the saved effect after the whole turn transition. Expiry can
    -- remove the row silently or leave it at zero.
    for _, event in ipairs({ "nextActor", "nextRound", "onInitChangeEvent" }) do
        checkAfter(CombatManager, event)
    end
    for _, event in ipairs({ "processEffects", "expireEffectByNode", "expireEffect" }) do
        checkAfter(EffectManager, event)
    end
    checkCombatTracker(true)
end

local function shareOwnedSheet(marker, owner)
    for _, user in ipairs(User.getActiveUsers()) do
        if user == owner then
            local path = DB.getPath(marker)
            local existing = Interface.findWindow("npc", path)
            local sheet = existing or Interface.openWindow("npc", path)
            if not sheet then return end
            local ok, err = pcall(sheet.share, owner)
            if not existing then sheet.close() end
            if not ok then error(err, 0) end
            return
        end
    end
end

function place(map, caster, spell, info, point, rounds, owner)
    if not (Session.IsHost and spell and CombatManager and CombatManager.createCombatantNode and CombatManager.addTokenFromCT
        and UtilityManager and UtilityManager.resolveDisplayToken and TokenManager and TokenManager.linkToken
        and EffectManager and EffectManager.addEffectByTable) then
        return nil, "The ruleset could not create the spell token."
    end
    local name = info.name ~= "" and info.name or "Spell"
    local prototype = UtilityManager.resolveDisplayToken("", name)
    if not prototype or prototype == "" then return nil, "No spell marker token is available." end
    local marker = CombatManager.createCombatantNode()
    if not marker then return nil, "The Combat Tracker could not add the spell token." end

    local hasPlayerOwner = type(owner) == "string" and owner ~= ""
    local token, linkedLifetime, sheetProblem, ownerAssigned
    local ok, placed = pcall(function()
        DB.setValue(marker, "pf1at_marker", "number", 1)
        DB.setValue(marker, "name", "string", name)
        DB.setValue(marker, "nonid_name", "string", name)
        DB.setValue(marker, "type", "string", "object")
        DB.setValue(marker, "link", "windowreference", "npc", "")
        DB.setValue(marker, "friendfoe", "string", DB.getValue(caster, "friendfoe", "neutral"))
        DB.setValue(marker, "token", "token", prototype)
        DB.setValue(marker, "tokenvis", "number", 1)
        local units = Image.getDistanceBaseUnits and Image.getDistanceBaseUnits(map)
        DB.setValue(marker, "space", "number", units and units > 0 and units or 5)
        DB.setValue(marker, "reach", "number", 0)
        local initiative = DB.getValue(caster, "initresult", 0)
        DB.setValue(marker, "initresult", "number", initiative)
        if Session.RulesetName == "PFRPG" or Session.RulesetName == "3.5E" then
            local copied, result = pcall(copyNPCSpell, marker, caster, spell, info)
            if not copied or not result then
                local partial = DB.getChild(marker, "spellset")
                if partial then DB.deleteNode(partial) end
                if not copied and Debug and Debug.console then Debug.console("Spell Targeting", result) end
                sheetProblem = true
            end
        end
        if hasPlayerOwner then
            -- This Combat Tracker record is the NPC sheet used by the token.
            local assigned, err = pcall(DB.setOwner, marker, owner)
            ownerAssigned = assigned and DB.getOwner(marker) == owner
            if not assigned and Debug and Debug.console then Debug.console("Spell Targeting token ownership", err) end
        end
        token = CombatManager.addTokenFromCT(map, marker, point.x, point.y)
        if not token or TokenManager.linkToken(marker, token) == false then return false end
        token.setPosition(point.x, point.y)
        if token.setHeight then token.setHeight(point.z or 0) end
        if token.setName then token.setName(name) end
        if token.setPublicEdit then token.setPublicEdit(false) end
        if TokenManager.updateVisibility then TokenManager.updateVisibility(marker) end
        if token.setScale then
            local normal = token.getScale and token.getScale()
            token.setScale(gridScale(map, token, nil, castMarkerDivisor)
                or (normal and normal > 0 and normal or 1)/castMarkerDivisor)
        end
        EffectManager.addEffectByTable(marker, { sName = "SKIPTURN", nDuration = 0, bSkipAnnounce = true })
        local existing
        if rounds and rounds > 0 then
            existing = {}
            for _, effect in ipairs(DB.getChildList(marker, "effects") or {}) do
                existing[DB.getPath(effect)] = true
            end
        end
        local label = name:gsub(";", ",")
        local timer = EffectManager.addEffectByTable(marker, { sName = label, nDuration = rounds or 0,
            sSource = DB.getPath(caster), nInit = initiative, bSkipAnnounce = true })
        linkedLifetime = existing and rememberLifetime(marker, label, timer, existing)
        if not linkedLifetime then DB.setValue(marker, lifetimeField, "string", "") end
        return true
    end)
    if not ok or not placed then
        if token then token.delete() end
        DB.deleteNode(marker)
        if not ok and Debug and Debug.console then Debug.console("Spell Targeting", placed) end
        return nil, "Fantasy Grounds could not place the spell token."
    end

    local failed = applyMarkerEffects(caster, marker, spell, rounds or 0)
    local notes = {}
    if rounds == nil then
        notes[#notes + 1] = name .. " was placed with a manual duration. Set Token duration in Area Targets to time it."
    elseif rounds > 0 and not linkedLifetime then
        notes[#notes + 1] = name .. " was placed, but its expiry effect could not be linked."
    end
    if failed > 0 then
        notes[#notes + 1] = string.format("%d ONCASTTOKEN effect(s) for %s could not be applied.", failed, name)
    end
    if sheetProblem then notes[#notes + 1] = "Could not copy " .. name .. " to the marker's NPC sheet." end
    if ownerAssigned then
        local shared, err = pcall(shareOwnedSheet, marker, owner)
        if not shared and Debug and Debug.console then Debug.console("Spell Targeting NPC sheet sharing", err) end
    elseif hasPlayerOwner then
        notes[#notes + 1] = name .. " was placed, but ownership of its NPC sheet could not be assigned."
    end
    return marker, #notes > 0 and table.concat(notes, " ") or nil
end
