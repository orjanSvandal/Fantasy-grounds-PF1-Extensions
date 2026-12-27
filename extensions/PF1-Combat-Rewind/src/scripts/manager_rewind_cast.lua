-- Rewind is configured on a native Cast record. Keep the Cast dispatch
-- group for action linkers, but give its single roll a private result type.
-- This opens a menu without a second attack, spell resistance check, or save.
local sRollType = "pf1rwcast"
local bInstalled
local tModes = { current = true, previous = true, choose = true }

function isRewindCast(node)
    return node and DB.getValue(node, "type", "") == "cast" and DB.getValue(node, "pf1rw_cast", 0) == 1
end

local function castActor(node)
    if not node or DB.getValue(node, "type", "") ~= "cast" then return end
    local path = DB.getPath(node)
    local root = path:match("^(charsheet%.[^.]+)%.") or path:match("^(combattracker%.list%.[^.]+)%.")
        or path:match("^(npc%.[^.]+)%.")
    local caster = root and DB.findNode(root)
    return caster and ActorManager.resolveActor(caster)
end

function readPreset(node)
    local mode = DB.getValue(node, "pf1rw_mode", "")
    if tModes[mode] then
        return { mode = mode, resource = DB.getValue(node, "pf1rw_cost", ""), amount = DB.getValue(node, "pf1rw_amount", 0) }
    end
end

function setup(node)
    local actor = castActor(node)
    if not actor then return end
    local sheet = ActorManager.isPC(actor) and ActorManager.getCreatureNode(actor)
    local costs = PF1RewindState.listSpellCosts(sheet)
    if sheet then
        local prefix = DB.getPath(sheet) .. "."
        for _, cost in PF1RewindState.ordered(costs) do cost.key = cost.path:sub(#prefix + 1) end
    end
    local key = DB.getPath(node)
    local editor = Interface.findWindow("pf1rw_cast_settings", "")
    if editor then editor.close() end
    editor = Interface.openWindow("pf1rw_cast_settings", "")
    if editor then editor.loadAction(key, readPreset(node), costs) end
end

function savePreset(path, mode, resource, amount)
    local node = DB.findNode(path)
    if not node or DB.getValue(node, "type", "") ~= "cast" or not (Session.IsHost or DB.isOwner(node))
        or (DB.isReadOnly and DB.isReadOnly(node)) then return nil, "Open an editable Cast action." end
    if not tModes[mode] then return nil, "Choose a rewind destination." end
    if resource ~= "" and (not amount or amount < 1 or amount == math.huge or math.floor(amount) ~= amount) then
        return nil, "Enter a positive whole number for the cost."
    end
    DB.setValue(node, "pf1rw_cost", "string", resource)
    DB.setValue(node, "pf1rw_amount", "number", resource ~= "" and amount or 0)
    DB.setValue(node, "pf1rw_mode", "string", mode)
    DB.setValue(node, "pf1rw_cast", "number", 1)
    return true
end

local function resolve(_, target, roll)
    local path = roll.sPF1RWCastPath
    local node = type(path) == "string" and DB.findNode(path)
    local actor = isRewindCast(node) and castActor(node)
    if actor then PF1CombatRewind.openFromCast(actor, target, node, roll.sPF1RWOrigin) end
end

function onTabletopInit()
    if bInstalled or not SpellManager or not ActionsManager then return end
    local original = SpellManager.onSpellAction
    if type(original) ~= "function" or type(ActionsManager.registerResultHandler) ~= "function"
        or type(ActionsManager.performMultiAction) ~= "function" then return end

    local actionType = { bUseModStack = false }
    if GameManager and type(GameManager.addAction) == "function" then
        GameManager.addAction(sRollType, actionType)
    elseif GameSystem and type(GameSystem.actions) == "table" then
        GameSystem.actions[sRollType] = actionType
    else
        return
    end
    ActionsManager.registerResultHandler(sRollType, resolve)

    SpellManager.onSpellAction = function(drag, node, subRoll, ...)
        local actor = (not subRoll or subRoll == "") and isRewindCast(node) and castActor(node)
        if not actor then return original(drag, node, subRoll, ...) end
        -- A regular click opens one menu even with several targets selected.
        -- Explicit drag and linked actions still supply their own target.
        local origin = Session.IsHost and (drag and "gm-drop" or "gm") or "player"
        local roll = { sType = sRollType, sDesc = "Combat Rewind", aDice = {}, nMod = 0,
            bSelfTarget = true, sPF1RWCastPath = DB.getPath(node), sPF1RWOrigin = origin }
        return ActionsManager.performMultiAction(drag, actor, "cast", { roll })
    end
    bInstalled = true
end
