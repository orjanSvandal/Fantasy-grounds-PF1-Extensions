-- Small adapters for ruleset calls whose names or signatures can change.
-- Wrap the installed function so extensions on either side can chain it.
local effectBuilder, effectBuilderTakesDrag

function wrap(manager, name, callback)
    local previous = manager and manager[name]
    if type(previous) ~= "function" then return false end
    manager[name] = function(...) return callback(previous, ...) end
    return true
end

function listen(event, callback)
    if not GameManager or type(GameManager.addEventFunction) ~= "function" then return false end
    GameManager.addEventFunction(event, callback)
    return true
end

function callAndRestore(previous, restore, ...)
    local function finish(ok, ...)
        restore(ok, ...)
        if not ok then error((...), 0) end
        return ...
    end
    return finish(pcall(previous, ...))
end

function copy(record)
    local result = {}
    for key, value in pairs(record) do result[key] = value end
    return result
end

function getEffectAction(source, node)
    local builder = SpellManager and SpellManager.getSpellAction
    if type(builder) ~= "function" then return end
    local ok, action = pcall(builder, source, node)
    if ok and type(action) == "table" and action.type == "effect" then return action end
end

local function tryEffectRoll(builder, ...)
    local ok, roll = pcall(builder, ...)
    if ok and type(roll) == "table" and roll.sType == "effect" then return roll end
end

function getEffectRoll(source, action)
    local builder = ActionEffect and ActionEffect.getRoll
    if type(builder) ~= "function" then return end
    -- Remember the successful signature for the installed implementation.
    -- A different builder can be installed later by another extension.
    if builder == effectBuilder then
        if effectBuilderTakesDrag then return tryEffectRoll(builder, nil, source, action) end
        return tryEffectRoll(builder, source, action)
    end
    local roll = tryEffectRoll(builder, source, action)
    if roll then
        effectBuilder, effectBuilderTakesDrag = builder, false
        return roll
    end
    roll = tryEffectRoll(builder, nil, source, action)
    if roll then effectBuilder, effectBuilderTakesDrag = builder, true end
    return roll
end

-- Some Fantasy Grounds script environments omit ipairs.
local function arrayNext(items, i)
    i = i + 1
    if items[i] ~= nil then return i, items[i] end
end

function ordered(items)
    return arrayNext, items, 0
end
