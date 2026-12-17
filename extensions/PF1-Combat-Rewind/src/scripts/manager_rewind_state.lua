-- Snapshots contain plain values and paths. Holding database or token
-- handles across turns would leave stale references after an effect expires.
local tCTHealth = { "hp", "hptotal", "hptemp", "wounds", "nonlethal", "status", "stable", "deathsavefail", "deathsavesuccess" }
local tCTCombat = { "initresult", "initrolled", "aoo", "immediate", "reaction", "tokenvis" }
local tSpellLists = { "spellset", "itemspellset", "weaponspellset", "otherspellset" }
local tAbilities = { "strength", "dexterity", "constitution", "intelligence", "wisdom", "charisma" }
local tLeafTypes = { number = true, string = true, formattedtext = true, dice = true, windowreference = true }

local function children(node, field)
    if not node then return {} end
    if field then node = DB.getChild(node, field) end
    return node and DB.getChildList(node) or {}
end

local function copy(value)
    if type(value) ~= "table" then return value end
    local clone = {}
    for key, item in pairs(value) do clone[key] = copy(item) end
    return clone
end

local function equal(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return a == b end
    for key, value in pairs(a) do if not equal(value, b[key]) then return false end end
    for key in pairs(b) do if a[key] == nil then return false end end
    return true
end

local function captureNode(node)
    if not node then return false end
    local kind = DB.getType(node)
    if kind == "node" then
        local entries = {}
        for _, child in ipairs(children(node)) do entries[DB.getName(child)] = captureNode(child) end
        return { kind = kind, entries = entries }
    end
    assert(tLeafTypes[kind], "An unsupported database field is in the combat state.")
    local value, second = DB.getValue(node)
    return { kind = kind, value = copy(value), second = second }
end

local function captureFields(output, node, fields)
    for _, field in ipairs(fields) do output[DB.getPath(node, field)] = captureNode(DB.getChild(node, field)) end
end

local function captureToken(node)
    local token = CombatManager.getTokenFromCT and CombatManager.getTokenFromCT(node)
    if not token then return end
    local container = token.getContainerNode()
    if not container then return end
    local x, y = token.getPosition()
    return { map = DB.getPath(container), id = token.getId(), x = x, y = y,
        height = token.getHeight and token.getHeight(), facing = token.getOrientation and token.getOrientation() }
end

local function tokenMatches(a, b)
    return a and b and a.map == b.map and a.id == b.id
end

function costLabel(cost, count)
    local unit = cost.kind == "points" and "spell point" or "use"
    return count .. " " .. unit .. (count == 1 and "" or "s") .. " — " .. cost.name
end

local function scanSpellcasting(creature, fields, costs, ctPath)
    for _, list in ipairs(tSpellLists) do
        for _, group in ipairs(children(creature, list)) do
            if fields then captureFields(fields, group, { "pointsused" }) end
            if costs and DB.getValue(group, "castertype", "") == "points" then
                costs[#costs + 1] = { kind = "points", name = DB.getValue(group, "label", "Spell pool"),
                    path = DB.getPath(group, "pointsused"), count = 2, action = ctPath and (ctPath .. ".immediate") }
            end
            for _, level in ipairs(children(group, "levels")) do
                if fields then captureFields(fields, level, { "totalcast", "totalprepared", "maxprepared" }) end
                for _, spell in ipairs(children(level, "spells")) do
                    if fields then captureFields(fields, spell, { "cast", "prepared" }) end
                    if costs and (list == "itemspellset" or DB.getChild(spell, "cast")) then
                        costs[#costs + 1] = { kind = "uses", name = DB.getValue(spell, "name", "Ability"),
                            path = DB.getPath(spell, "cast"), count = 1, total = DB.getPath(level, "totalcast") }
                    end
                end
            end
        end
    end
end

function listSpellCosts(sheet, ctPath, fields)
    local costs = {}
    scanSpellcasting(sheet, fields, costs, ctPath)
    for _, cost in ipairs(costs) do cost.label = costLabel(cost, cost.count) end
    table.sort(costs, function(a, b)
        if a.label == b.label then return a.path < b.path end
        return a.label:lower() < b.label:lower()
    end)
    return costs
end

local function captureResources(state, sheet, ctPath)
    local fields = state.fields
    state.costs[DB.getPath(sheet)] = listSpellCosts(sheet, ctPath, fields)
    for _, item in ipairs(children(sheet, "inventorylist")) do captureFields(fields, item, { "count" }) end
    for _, weapon in ipairs(children(sheet, "weaponlist")) do captureFields(fields, weapon, { "ammo", "ammoused" }) end
end

function capture(round, activePath)
    local state = { round = round, active = activePath, actors = {}, health = {}, fields = {}, effects = {}, costs = {} }
    for _, ct in ipairs(children(DB.findNode("combattracker.list"))) do
        local key = DB.getPath(ct)
        local class, linked = DB.getValue(ct, "link", "", "")
        local actor = ActorManager.resolveActor(ct)
        local pc = actor and ActorManager.isPC(actor)
        local sheet = pc and ActorManager.getCreatureNode(actor)
        local sheetPath = sheet and DB.getPath(sheet)
        local hidden = false
        if not pc then
            if CombatManager.isCTHidden then hidden = CombatManager.isCTHidden(ct)
            else hidden = DB.getValue(ct, "tokenvis", 0) ~= 1 end
        end
        state.actors[key] = { class = class, linked = linked, sheet = sheetPath, token = captureToken(ct),
            hidden = hidden, name = DB.getValue(ct, "name", "Combatant") }
        captureFields(state.fields, ct, tCTCombat)
        captureFields(state.health, ct, tCTHealth)
        captureFields(state.effects, ct, { "effects", "targets" })
        if sheet and not state.costs[sheetPath] then
            captureFields(state.health, sheet, { "hp" })
            for _, ability in ipairs(tAbilities) do
                local entry = DB.getChild(sheet, "abilities." .. ability)
                if entry then captureFields(state.health, entry, { "damage", "drain" }) end
            end
            captureResources(state, sheet, key)
        elseif not pc then
            -- The NPC's live spell counters normally sit on its tracker copy.
            -- A direct sheet link can instead point to a writable campaign NPC.
            scanSpellcasting(ct, state.fields)
            if class == "npc" and linked and linked:match("^npc%.[^@.]+$") then
                local npc = DB.findNode(linked)
                if npc and not (DB.isReadOnly and DB.isReadOnly(npc)) then
                    scanSpellcasting(npc, state.fields)
                end
            end
        end
    end
    return state
end

local function rosterMatches(a, b)
    for path, saved in pairs(a.actors) do
        local live = b.actors[path]
        if not live or saved.class ~= live.class or saved.linked ~= live.linked or saved.sheet ~= live.sheet then return false end
    end
    for path in pairs(b.actors) do if not a.actors[path] then return false end end
    return true
end

function canRestore(saved, live)
    if not rosterMatches(saved, live) then return nil, "The Combat Tracker roster changed since that turn." end
    -- Deleting an item or spell removes its owner record. Restoring its
    -- counter must never create an empty substitute for the deleted record.
    for path, value in pairs(saved.fields) do
        if value and live.fields[path] == nil then return nil, "A tracked resource record is missing." end
    end
    return true
end

local function keys(items)
    local sorted = {}
    for key in pairs(items) do sorted[#sorted + 1] = key end
    table.sort(sorted)
    return sorted
end

local function restoreNode(path, saved)
    local node = DB.findNode(path)
    if not saved then
        if node then DB.deleteNode(node) end
        return
    end
    if node and DB.getType(node) ~= saved.kind then error("A tracked field changed data type.", 0) end
    if saved.kind == "node" then
        if not node then
            local parent, name = path:match("^(.*)%.([^.]+)$")
            node = DB.createChild(parent, name)
            assert(node, "Could not restore a combat record.")
        end
        -- Update matching records in place so unchanged effects keep their
        -- identity. Populate labels last when rebuilding an expired effect.
        for _, child in ipairs(children(node)) do
            if not saved.entries[DB.getName(child)] then DB.deleteNode(child) end
        end
        for _, name in ipairs(keys(saved.entries)) do
            if name ~= "label" then restoreNode(path .. "." .. name, saved.entries[name]) end
        end
        if saved.entries.label then restoreNode(path .. ".label", saved.entries.label) end
    elseif not equal(captureNode(node), saved) then
        if saved.kind == "windowreference" then DB.setValue(path, saved.kind, saved.value, saved.second)
        else DB.setValue(path, saved.kind, copy(saved.value)) end
        assert(equal(captureNode(DB.findNode(path)), saved), "A tracked field could not be restored.")
    end
end

local function restoreFields(fields)
    for _, path in ipairs(keys(fields)) do restoreNode(path, fields[path]) end
end

local function restoreTokens(saved)
    local skipped = 0
    for path, actor in pairs(saved.actors) do
        local original = actor.token
        local ct = DB.findNode(path)
        local live = captureToken(ct)
        if tokenMatches(original, live) then
            local token = CombatManager.getTokenFromCT(ct)
            if original.x ~= live.x or original.y ~= live.y then token.setPosition(original.x, original.y) end
            if original.height ~= nil and original.height ~= live.height and token.setHeight then token.setHeight(original.height) end
            if original.facing ~= nil and original.facing ~= live.facing and token.setOrientation then
                token.setOrientation(original.facing)
            end
        elseif original or live then
            skipped = skipped + 1
        end
    end
    return skipped
end

function setActive(path)
    local active = CombatManager.getActiveCT()
    local current = active and DB.getPath(active)
    if current == path then return end
    if active then DB.setValue(active, "active", "number", 0) end
    if path then DB.setValue(path .. ".active", "number", 1) end
end

function apply(saved)
    if DB.getValue("combattracker.round", 0) ~= saved.round then DB.setValue("combattracker.round", "number", saved.round) end
    -- Restore who was active just before the initiative transition. Do this
    -- before restoring records so any immediate field observers cannot leave
    -- changes on the staged turn. The incoming actor activates during replay.
    if saved.initiative then setActive(saved.initiative.activeBefore)
    else setActive(saved.active) end
    restoreFields(saved.fields)
    local skipped = restoreTokens(saved)
    -- Movement can re-evaluate auras. Restore the recorded effects and
    -- health after putting existing tokens back in position.
    restoreFields(saved.effects)
    restoreFields(saved.health)
    return skipped
end

function charge(saved, cost)
    if not cost then return function() end end
    local fields, previous = saved.fields, {}
    local value = fields[cost.path]
    if value == nil or (value and value.kind ~= "number") then return end
    local function set(path, value)
        previous[path] = fields[path]
        fields[path] = { kind = "number", value = value }
    end
    set(cost.path, (value and value.value or 0) + cost.count)
    if cost.action and fields[cost.action] ~= nil then set(cost.action, 1) end
    local total = cost.total and fields[cost.total]
    if total and total.kind == "number" then set(cost.total, total.value + cost.count) end
    return function()
        for path, value in pairs(previous) do fields[path] = value end
    end
end
