-- Snapshots contain plain values and paths. Holding database or token
-- handles across turns would leave stale references after an effect expires.
local tCTHealth = { "hp", "hptotal", "hptemp", "wounds", "nonlethal", "status", "stable", "deathsavefail", "deathsavesuccess" }
local tCTCombat = { "initresult", "initrolled", "aoo", "aoomax", "space", "reach", "immediate", "reaction", "tokenvis" }
local tSpellLists = { "spellset", "itemspellset", "weaponspellset", "otherspellset" }
local tAbilities = { "strength", "dexterity", "constitution", "intelligence", "wisdom", "charisma" }
local tLeafTypes = { number = true, string = true, formattedtext = true, dice = true, windowreference = true }

-- Some FG script environments omit ipairs. Keep array order in the UI too.
local function advance(t, i)
    i = i + 1
    if t[i] ~= nil then return i, t[i] end
end

function ordered(t)
    return advance, t, 0
end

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
        for _, child in ordered(children(node)) do entries[DB.getName(child)] = captureNode(child) end
        return { kind = kind, entries = entries }
    end
    assert(tLeafTypes[kind], "An unsupported database field is in the combat state.")
    local value, second = DB.getValue(node)
    return { kind = kind, value = copy(value), second = second }
end

local function captureFields(output, node, fields)
    for _, field in ordered(fields) do output[DB.getPath(node, field)] = captureNode(DB.getChild(node, field)) end
end

local function captureToken(node, verify)
    local token = CombatManager.getTokenFromCT and CombatManager.getTokenFromCT(node)
    if not token then return end
    local container = token.getContainerNode()
    if not container then return end
    local x, y = token.getPosition()
    local planned = verify and Token and Token.getPlannedMovementDistance and Token.getPlannedMovementDistance(token)
    return { planned = planned and planned > 0, map = DB.getPath(container), id = token.getId(), x = x, y = y,
        height = token.getHeight and token.getHeight(), facing = token.getOrientation and token.getOrientation() }
end

local function tokenMatches(a, b)
    return a and b and a.map == b.map and a.id == b.id
end

local function geometry()
    if PF1MapGeometry and PF1MapGeometry.version == 1 then return PF1MapGeometry end
end

local function captureGeometry(path, actor)
    local g = geometry()
    local a = g and g.getActor and actor.token and g.getActor(path)
    if not a then return end
    if g.switchProfile and a.config then actor.profile = a.config.active end
    if not g.mountedStatus then return end
    local status = assert(g.mountedStatus(path))
    actor.mount, actor.rider, actor.selected = status.mount, status.rider, status.selected
    if actor.mount and g.mountedMovement then
        local b = assert(g.mountedMovement(path))
        actor.move = { spent = b.spent, mode = b.mode }
        if b.limit ~= b.speed then actor.move.limit = b.limit end
    end
end

function costLabel(cost, count)
    local unit = cost.kind == "points" and "spell point" or "use"
    return count .. " " .. unit .. (count == 1 and "" or "s") .. " — " .. cost.name
end

local function scanSpellcasting(creature, fields, costs, ctPath)
    for _, list in ordered(tSpellLists) do
        for _, group in ordered(children(creature, list)) do
            if fields then captureFields(fields, group, { "pointsused" }) end
            if costs and DB.getValue(group, "castertype", "") == "points" then
                costs[#costs + 1] = { kind = "points", name = DB.getValue(group, "label", "Spell pool"),
                    path = DB.getPath(group, "pointsused"), count = 2, action = ctPath and (ctPath .. ".immediate") }
            end
            for _, level in ordered(children(group, "levels")) do
                if fields then captureFields(fields, level, { "totalcast", "totalprepared", "maxprepared" }) end
                for _, spell in ordered(children(level, "spells")) do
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
    for _, cost in ordered(costs) do cost.label = costLabel(cost, cost.count) end
    table.sort(costs, function(a, b)
        if a.label == b.label then return a.path < b.path end
        return a.label:lower() < b.label:lower()
    end)
    return costs
end

local function captureResources(state, sheet, ctPath)
    local fields = state.fields
    state.costs[DB.getPath(sheet)] = listSpellCosts(sheet, ctPath, fields)
    for _, item in ordered(children(sheet, "inventorylist")) do captureFields(fields, item, { "count" }) end
    for _, weapon in ordered(children(sheet, "weaponlist")) do captureFields(fields, weapon, { "ammo", "ammoused" }) end
end

-- TR v1 persists usage under its host data root. Keep the counter tree
-- opaque: no pool/source key decoding, definitions, grants, mail or settings.
local counters = "pf1trdata.counters"

-- Private host snapshots only. Copy on both sides of every provider call so
-- a failed restore cannot mutate the destination or the rollback payload.
local participants={}
local function participantKeys()
    local keys={}
    for key in pairs(participants) do keys[#keys+1]=key end
    table.sort(keys)
    return keys
end
function registerParticipant(key,provider)
    if not Session.IsHost or type(key)~="string" or key=="" or participants[key]
        or type(provider)~="table" or type(provider.capture)~="function"
        or type(provider.validate)~="function" or type(provider.restore)~="function" then return false end
    participants[key]=provider
    return true
end
function unregisterParticipant(key)
    if not Session.IsHost then return false end
    participants[key]=nil
    return true
end
local function checkParticipants(saved,live)
    for key in pairs(saved.participants or {}) do
        if not participants[key] then return nil,"Missing rewind participant "..key end
    end
    for _,key in ordered(participantKeys()) do
        local provider=participants[key]
        local dest=(saved.participants or {})[key]
        local backup=(live.participants or {})[key]
        if not dest or not backup then return nil,"No matching checkpoint for "..key end
        if provider.busy and provider.busy() then return nil,"Resolve pending work in "..key.." first." end
        local ok,why=provider.validate(copy(dest),copy(backup))
        if not ok then return nil,why or ("Cannot restore "..key) end
    end
    return true
end
local function restoreParticipants(saved)
    local errors={}
    for _,key in ordered(participantKeys()) do
        local ok,result=pcall(participants[key].restore,copy(saved.participants[key]))
        if not ok or result~=true then errors[#errors+1]=key end
    end
    assert(#errors==0,"Participant restore failed: "..table.concat(errors,", "))
end

function capture(round, activePath, verify)
    local state = { round = round, active = activePath, actors = {}, health = {}, fields = {}, effects = {}, costs = {} }
    if PF1TR and PF1TR.version == 1 and PF1TR.api then
        state.usage = captureNode(DB.findNode(counters))
    end
    for _, ct in ordered(children(DB.findNode("combattracker.list"))) do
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
        state.actors[key] = { class = class, linked = linked, sheet = sheetPath, token = captureToken(ct, verify),
            hidden = hidden, name = DB.getValue(ct, "name", "Combatant"), wall = DB.getValue(ct, "pf1wd_wall", "") }
        local entry = state.actors[key]
        captureGeometry(key, entry)
        captureFields(state.fields, ct, tCTCombat)
        -- Geo owns the rider's temporary size and its pre-mount space.
        if entry.mount then state.fields[key .. ".space"] = nil end
        captureFields(state.health, ct, tCTHealth)
        captureFields(state.effects, ct, { "effects", "targets" })
        if sheet and not state.costs[sheetPath] then
            captureFields(state.health, sheet, { "hp" })
            for _, ability in ordered(tAbilities) do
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
    state.participants={}
    for _,key in ordered(participantKeys()) do
        local data=participants[key].capture(round,activePath)
        assert(type(data)=="table","Invalid participant capture "..key)
        state.participants[key]=copy(data)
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

local function resetsMovement(saved, path)
    return saved.initiative and path == saved.active and saved.initiative.activeBefore ~= path
end

function canRestore(saved, live)
    local ok,ready,reason=pcall(checkParticipants,saved,live)
    if not ok then return nil,"Rewind participant preflight failed." end
    if not ready then return nil,reason end
    if not rosterMatches(saved, live) then return nil, "The Combat Tracker roster changed since that turn." end
    for path, actor in pairs(saved.actors) do
        local now = live.actors[path]
        local a, b = actor.token, now.token
        if b and b.planned then return nil, "Approve or cancel planned token movement first." end
        -- Wall Draw applies proxy wounds to the currently selected panel.
        if actor.wall ~= now.wall or (actor.wall ~= "" and
            (not tokenMatches(a, b) or a.x ~= b.x or a.y ~= b.y or a.height ~= b.height)) then
            return nil, "Restore the original Wall Draw panel selection and marker before rewinding."
        end
        if actor.mount or actor.rider or now.mount or now.rider then
            if not tokenMatches(a, b) then return nil, "A rider or mount token changed maps or is missing." end
            local g = geometry()
            if not (g and g.setMount and g.mountedStatus and g.mountedMovement and g.resetMountedMovement) then
                return nil, "Mounted rewind requires Geometry Manager movement and relationship support."
            end
            -- setMount(on) creates a GM grant. Never silently grant a PC
            -- permission, or substitute a different saved mount selection.
            if actor.mount ~= now.mount and (actor.sheet or actor.selected ~= now.selected) then
                return nil, "Re-establish the original mount and rider pairing in Geometry Manager first."
            end
            if actor.move and actor.move.spent > 0 and
                not resetsMovement(saved, path) and
                (not equal(actor.move, now.move) or a.x ~= b.x or a.y ~= b.y or
                    (saved.initiative and path == saved.initiative.activeBefore and path ~= live.active)) then
                return nil, "Geometry Manager cannot restore this partially spent mounted movement allowance."
            end
        end
    end
    -- A mounted rider has no independent space field in this snapshot.
    -- Deleting an item or spell removes its owner record. Restoring its
    -- counter must never create an empty substitute for the deleted record.
    for path, value in pairs(saved.fields) do
        if value and live.fields[path] == nil and not path:match("^combattracker%.list%.[^.]+%.space$") then
            return nil, "A tracked resource record is missing."
        end
    end
    return true
end

local function keys(items)
    local sorted = {}
    for key in pairs(items) do sorted[#sorted + 1] = key end
    table.sort(sorted)
    return sorted
end

-- State DB watches health updates, but deleting a previously absent leaf
-- need not send an update. Use the public write boundary to rebase that CT.
local healthLeaves = { hp = true, wounds = true, hptemp = true, nonlethal = true }
local function deleteField(node, path)
    local id, field = path:match("^(combattracker%.list%.[^.]+)%.([^.]+)$")
    local st = PF1TR and PF1TR.api and PF1TR.api.state
    if st and st.write and healthLeaves[field] then
        st.write(id, "health", function() DB.deleteNode(node) end)
    else
        DB.deleteNode(node)
    end
end

local function restoreNode(path, saved)
    local node = DB.findNode(path)
    if not saved then
        if node then deleteField(node, path) end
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
        for _, child in ordered(children(node)) do
            if not saved.entries[DB.getName(child)] then DB.deleteNode(child) end
        end
        for _, name in ordered(keys(saved.entries)) do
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
    for _, path in ordered(keys(fields)) do restoreNode(path, fields[path]) end
end

local function dismountChanged(saved, g, before)
    if not (g and g.mountedStatus) then return end
    for path, actor in pairs(saved.actors) do
        if actor.token and (not before or before.actors[path].mount) then
            local now = g.mountedStatus(path)
            if now and now.mount and now.mount ~= actor.mount then assert(g.setMount(path, "off")) end
        end
    end
end

local function reconcileRider(saved, path, actor, g)
    local now = assert(g.mountedStatus(path))
    if now.mount ~= actor.mount then now = assert(g.setMount(path, "on", actor.mount)) end
    assert(now.mount == actor.mount and g.mountedStatus(actor.mount).rider == path,
        "Mounted relationship could not be restored.")
    local move = actor.move
    local b = assert(g.mountedMovement(path))
    local mode = b.mode ~= move.mode and move.mode or nil
    if move.spent == 0 or resetsMovement(saved, path) then
        if mode or b.spent ~= 0 or b.limit ~= (move.limit or b.speed) then
            assert(g.resetMountedMovement(path, move.limit, mode))
        end
    else
        assert(b.spent == move.spent and not mode, "Mounted movement expenditure changed.")
    end
end

local function restoreTokens(saved, g)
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
            local a = g and g.getActor and g.getActor(path)
            if a then
                if actor.profile and a.config.active ~= actor.profile then
                    assert(g.switchProfile(path, actor.profile))
                    a = assert(g.getActor(path))
                    assert(a.config.active == actor.profile, "Reach profile could not be restored.")
                end
                -- Confirm native callbacks updated Geo before suppression ends.
                assert(a.map == original.map and a.px == original.x and a.py == original.y
                    and (original.height == nil or a.z == original.height),
                    "Geometry Manager did not confirm the token position.")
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

function apply(saved, before)
    local g = geometry()
    dismountChanged(saved, g, before)
    if DB.getValue("combattracker.round", 0) ~= saved.round then DB.setValue("combattracker.round", "number", saved.round) end
    -- Restore who was active just before the initiative transition. Do this
    -- before restoring records so any immediate field observers cannot leave
    -- changes on the staged turn. The incoming actor activates during replay.
    if saved.initiative then setActive(saved.initiative.activeBefore)
    else setActive(saved.active) end
    restoreFields(saved.fields)
    local skipped = restoreTokens(saved, g)
    for path, actor in pairs(saved.actors) do
        if actor.mount then reconcileRider(saved, path, actor, g) end
    end
    -- Movement can re-evaluate auras. Restore the recorded effects and
    -- health after putting existing tokens back in position.
    restoreFields(saved.effects)
    restoreFields(saved.health)
    restoreParticipants(saved)
    if saved.usage ~= nil then
        restoreNode(counters, saved.usage)
        for path, actor in pairs(saved.actors) do
            PF1TR.api.refreshOwner(actor.sheet or path)
        end
    end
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
