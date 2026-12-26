-- Optional host-side adapter for Trigger & Reaction Manager State v1.
-- The event and candidate IDs belong to one evaluation, never a global frame.
local function provider()
    local tr = Session.IsHost and PF1TR and PF1TR.version == 1 and PF1TR.api
    local state = tr and tr.state
    if state and state.version == 1 and type(state.read) == "function"
        and type(state.history) == "function" then return tr end
end

local fields = {
    HP = "hp", HPMAX = "max", WOUNDS = "wounds", TEMPHP = "temp",
    NONLETHAL = "nonlethal", ACTIVE = "active", PRESENT = "present",
    CONSCIOUS = "conscious",
}

local function scalar(value)
    if type(value) == "number" then return value end
    if type(value) == "boolean" then return value and 1 or 0 end
end

local function actorValue(read, stat, param)
    if stat == "FIELD" and param then return scalar(read(param)) end
    if stat == "CONDITION" and param then
        local present = read(param)
        if type(present) == "boolean" then return scalar(present) end
    elseif (stat == "STATUS" or stat == "LABEL") and param then
        local text = read(stat:lower())
        if type(text) == "string" and text ~= "" then
            return text:upper() == param:upper() and 1 or 0
        end
    elseif not param then
        if stat == "HPEFFECTIVE" then
            local hp, temp = read("hp"), read("temp")
            if type(hp) == "number" and type(temp) == "number" then return hp + math.max(temp, 0) end
        elseif fields[stat] then
            local value = read(fields[stat])
            if stat == "PRESENT" or stat == "CONSCIOUS" then
                if type(value) == "boolean" then return scalar(value) end
            elseif type(value) == "number" then return value end
        end
    end
end

local function actionValue(h, key, param)
    if not param and (key == "TOTAL" or key == "MODIFIER") then
        local value = h[key:lower()]
        if type(value) == "number" then return value end
    end
    -- Only committed events may supply application outcomes. An active
    -- Auto Damage context ID is neither a roll ID nor proof of causation.
    if h.phase ~= "after" or type(h.context) ~= "table" then return end
    if key == "VALUE" and param then return scalar(h.context[param]) end
    if not param and (key == "DAMAGEAPPLIED" or key == "HPBEFORE" or key == "HPAFTER") then
        local value = h.context[key]
        if type(value) == "number" then return value end
    end
end

function bind(eventId, reactionId)
    local tr = provider()
    if not tr then error("Host Trigger Manager State v1 unavailable", 0) end
    if type(eventId) ~= "string" or eventId == "" or
        (reactionId ~= nil and (type(reactionId) ~= "string" or reactionId == "")) then
        error("Expected a State event ID and optional reaction ID", 0)
    end
    local state, envelope = tr.state
    return function(scope, key, original)
        local param = original:match(":%s*(.-)%s*$")
        if param == "" then error("Empty historical property", 0) end
        if param then key = key:match("^([^:]+)") end
        if scope == "ACTION" then
            if not envelope then
                local why
                envelope, why = state.history(eventId, reactionId)
                if not envelope then error(why, 0) end
            end
            return actionValue(envelope, key, param)
        end
        local role, stat = key:match("^([%a_]+)%.([%w_]+)$")
        if not role then error("Expected endpoint.role.statistic", 0) end
        if role == "S" then role = "SOURCE" elseif role == "T" then role = "TARGET" end
        local function read(property)
            local value, why = state.read(eventId, reactionId, role, scope:lower(), property)
            if value == nil then error(original .. ": " .. tostring(why), 0) end
            return value
        end
        return actorValue(read, stat, param)
    end
end

local function test(c, r, e)
    if not e.id or not r.id then return nil, "Missing State event or reaction ID" end
    local actors = { OWNER = r.owner, SELF = r.owner, SOURCE = e.source, TARGET = e.target }
    return PF1StatEffects.evaluateCondition(c.value, actors, e.id, r.id)
end

function register()
    local tr = provider()
    if not tr or type(tr.registerCondition) ~= "function" then return false end
    tr.registerCondition("powerwords_state", {
        events = { state = true }, label = "Power Words State", test = test, reportErrors = true,
    })
    return true
end

function onTabletopInit()
    -- Power Words loads at 1160, TRM at 1220. Leave existing hook order intact.
    if Session.IsHost and PF1TR and not register() and Timer and Timer.start then
        Timer.start(0.1, register)
    end
end
