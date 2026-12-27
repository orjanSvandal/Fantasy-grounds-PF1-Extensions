-- PFRPG inherits the 3.5E Cast pipeline. CoreRPG makes a private copy of
-- the entire roll list for each target group before applying modifiers.
API_VERSION = 1
local installed

-- This is an eligibility predicate, not a test for a configured save/DC.
function requiresSave(path, source, target)
    local action = type(path) == "string" and path ~= "" and DB.findNode(path)
    if not action or not source or not target or not PF1SpellTargeting.hasNativeCasting() then return true end
    local shape = DB.getValue(action, "pf1at.shape", "off")
    if shape == "off" or shape == "wall" then return true end
    local mode = DB.getValue(action, "pf1at.saveFilter", "normal")
    if mode == "none" then return false end
    if mode ~= "enemies" and mode ~= "allies" then return true end
    local id = ActorManager.getCTNodeName(source)
    local same = id and id ~= "" and id == ActorManager.getCTNodeName(target)
    if same then return mode == "allies" end
    local a, b = ActorManager.getFaction(source), ActorManager.getFaction(target)
    -- A neutral or unknown relationship matches neither selective filter.
    if (a ~= "friend" and a ~= "foe") or (b ~= "friend" and b ~= "foe") then return false end
    return (mode == "allies") == (a == b)
end

-- Snapshot once before the first result can change factions. Keep this on
-- the list, not on a serialized roll. Teleport uses the very same snapshot.
function exemptions(source, groups, rolls, fallback)
    if rolls.tPF1ATExempt then return rolls.tPF1ATExempt end
    local first = rolls[1]
    if not first or first.sType ~= "cast" then return end
    local path = first.sActionPath or fallback
    if not path or path == "" then return end
    local save
    for _, roll in ipairs(rolls) do if roll.sType == "castsave" then save = true end end
    if not save then return end
    local skip = {}
    for _, group in ipairs(groups) do
        for _, target in ipairs(group) do
            local id = ActorManager.getCTNodeName(target)
            if id and id ~= "" and not requiresSave(path, source, target) then skip[id] = true end
        end
    end
    if next(skip) then rolls.tPF1ATExempt = skip; return skip end
end

local function prepare(source, groups, rolls)
    if not rolls or not rolls[1] or rolls[1].sType ~= "cast" then return end
    rolls.tPF1ATExempt = nil
    local skip = exemptions(source, groups, rolls)
    if not skip then return end
    -- Native Cast normally targets "each". Explicit linked casts can supply
    -- one mixed group. Keep its order and give each member a native copy.
    for i = #groups, 1, -1 do
        local group = groups[i]
        if #group > 1 then
            table.remove(groups, i)
            for j = #group, 1, -1 do table.insert(groups, i, { group[j] }) end
        end
    end
end

local function filter(targets, rolls)
    local skip = rolls.tPF1ATExempt
    if not skip or not targets or #targets ~= 1 or not skip[ActorManager.getCTNodeName(targets[1])] then return end
    for i = #rolls, 1, -1 do
        local roll = rolls[i]
        if roll.sType == "castsave" then
            table.remove(rolls, i)
        else
            roll.sPF1ATSave = "not-required"
            -- Auto Damage stamps its phase list before CoreRPG splits targets.
            -- Preserve the cast ID, chain, context and attack/SR requirements.
            if roll.sDesc then
                roll.sDesc = roll.sDesc:gsub("(%[PF1AD%-G%s+[%w%-]+%s+[%w._%-]+%s+a?r?)s(%s*@?[%w%-]*%s*%])", "%1%2")
            end
        end
    end
end

function onTabletopInit()
    if installed or not PF1SpellTargeting.hasNativeCasting() or not GameManager or not GameManager.addEventFunction
        or not ActionsManager or not ActionsManager.applyModifiersToRolls then return end
    installed = true
    GameManager.addEventFunction("onActionPostTargeting", prepare)
    local previous = ActionsManager.applyModifiersToRolls
    ActionsManager.applyModifiersToRolls = function(source, targets, rolls, ...)
        filter(targets, rolls)
        return previous(source, targets, rolls, ...)
    end
end
