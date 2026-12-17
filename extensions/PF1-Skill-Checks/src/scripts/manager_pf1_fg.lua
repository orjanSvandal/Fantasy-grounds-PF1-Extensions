-- Adapter for Fantasy Grounds hooks shared by Attack Check, standalone checks,
-- and the feint tracker. Keep ruleset callback ownership here so these features
-- can coexist on the same native skill or attack result handler.
local tObservers, tInstalled = {}, {}
local tIssues = {}

-- Both supported rulesets expose many of the same managers. Read the active
-- ruleset because those managers also exist in Pathfinder campaigns.
function is35E()
    local name = Session and Session.RulesetName
    if (not name or name == "") and User and User.getRulesetName then name = User.getRulesetName() end
    return name == "3.5E"
end

function supportsCheckStat(kind)
    return (kind ~= "cmd" and kind ~= "cmb") or not is35E()
end

-- Record the first failure per integration point. Repeated calls may occur for
-- each target, so deduplicate console output and expose it via /pf1checkstatus.
function logIssue(sOperation, err)
    if tIssues[sOperation] then return end
    tIssues[sOperation] = tostring(err)
    if Debug and Debug.console then Debug.console("PF1 Skill Checks — " .. sOperation .. ": " .. tostring(err)) end
end

-- Capture whichever implementation the ruleset or another extension has already
-- installed. Each adapter receives that function along with the original arguments.
function wrap(manager, sMethod, callback)
    local previous = manager and manager[sMethod]
    if type(previous) ~= "function" then return false end
    manager[sMethod] = function(...) return callback(previous, ...) end
    return true
end

-- PFRPG and older compatible ruleset code expose this helper under different
-- package names. Choose by the available method.
function getDefenseManager()
    if ActorManager35E and type(ActorManager35E.getDefenseValue) == "function" then return ActorManager35E end
    if ActorManager2 and type(ActorManager2.getDefenseValue) == "function" then return ActorManager2 end
end

-- Both check paths can use the same native roll type. A named observer can handle
-- its own marked rolls and return true to stop dispatch for that result.
function registerResultObserver(sType, sName, callback)
    tObservers[sType] = tObservers[sType] or {}
    tObservers[sType][sName] = callback
    ensureResultObserver(sType, true)
end

-- Check the registry during setup and again before a tagged roll can resolve.
-- The ruleset can install a handler after initialization, and a stored hotkey
-- may enter directly through targeting without calling the roll builder.
function ensureResultObserver(sType, bOptional)
    if not ActionsManager or not ActionsManager.getResultHandler or not ActionsManager.registerResultHandler then
        if not bOptional then logIssue("Roll results", "The ruleset action result registry is unavailable.") end
        return false
    end
    local previous = ActionsManager.getResultHandler(sType)
    if type(previous) ~= "function" then
        if not bOptional then logIssue("Roll results for " .. sType, "The ruleset result handler is unavailable.") end
        return false
    end
    if tInstalled[sType] == previous then return true end

    -- If another extension wraps this handler later, a superseded observer just forwards.
    local function onResult(rSource, rTarget, rRoll, ...)
        if tInstalled[sType] == onResult and type(rRoll) == "table" then
            for _, observer in pairs(tObservers[sType]) do
                if observer(previous, rSource, rTarget, rRoll, ...) then return end
            end
        end
        return previous(rSource, rTarget, rRoll, ...)
    end
    ActionsManager.registerResultHandler(sType, onResult)
    tInstalled[sType] = onResult
    return true
end

-- Use an independent header when preparing chat output or adding action data.
-- Tables nested in that header, such as the dice list, still share their values.
function shallowCopy(value)
    local copy = {}
    for k, v in pairs(value) do copy[k] = v end
    return copy
end

local function callAttackStage(sStage, callback, ...)
    if not callback then return true end
    local ok, err = pcall(callback, ...)
    if not ok then logIssue(sStage, err) end
    return ok
end

-- Publish a comparison that Attack Check has already resolved. Preserve the
-- ruleset's pre, resolve, post, and event order so other extensions still see
-- these results. Return false only if there is no native result stage to invoke.
function publishAttack(rSource, rTarget, rRoll, rMessage)
    if not ActionAttack or type(ActionAttack.onAttackResolve) ~= "function" then return false end
    callAttackStage("Before attack resolution", ActionAttack.onPreAttackResolve, rSource, rTarget, rRoll, rMessage)
    if callAttackStage("Attack resolution", ActionAttack.onAttackResolve, rSource, rTarget, rRoll, rMessage) then
        callAttackStage("After attack resolution", ActionAttack.onPostAttackResolve, rSource, rTarget, rRoll, rMessage)
        if GameManager then
            callAttackStage("Attack result event", GameManager.callEventFunctions, "onAttackPostResolve", rSource, rTarget, rRoll)
        end
    end
    -- The ruleset may already have published part of the result if one of its hooks threw.
    return true
end

-- Use the ruleset's rich and short result variants so the caller can supply
-- full GM detail and reduced text for the other output channel.
function outputResult(bSecret, rSource, rTarget, long, short)
    if ActionsManager and ActionsManager.outputResult then
        ActionsManager.outputResult(bSecret, rSource, rTarget, long, short)
    else
        Comm.addChatMessage(long)
    end
end

-- Prefer the ruleset's expiration path because extensions may listen for effects
-- ending. Older rulesets can remove the effect record directly.
function expireEffect(nodeCT, nodeEffect)
    if EffectManager and EffectManager.expireEffectByNode then
        EffectManager.expireEffectByNode(nodeCT, nodeEffect, { bSkipAnnounce = true })
    else
        DB.deleteNode(nodeEffect)
    end
end

-- Keep diagnostics within the current session. This command gives a bug report
-- the loaded extension versions and the first failing integration call.
local function showStatus()
    local aLines = { "PF1 Skill Checks — Active extensions" }
    if Extension and Extension.getExtensions then
        local aNames = {}
        for _, name in pairs(Extension.getExtensions()) do
            if type(name) == "string" then aNames[#aNames + 1] = name end
        end
        table.sort(aNames)
        for _, name in ipairs(aNames) do
            local info = Extension.getExtensionInfo and Extension.getExtensionInfo(name)
            local version = info and info.version
            aLines[#aLines + 1] = version and (name .. " " .. tostring(version)) or name
        end
    end
    for operation, issue in pairs(tIssues) do aLines[#aLines + 1] = operation .. ": " .. issue end
    Comm.addChatMessage({ text = table.concat(aLines, "\n"), font = "systemfont" })
end

function onTabletopInit()
    Comm.registerSlashHandler("pf1checkstatus", showStatus, "Show active Fantasy Grounds extensions and PF1 Skill Checks diagnostics")
end

function onTabletopClose()
    tIssues = {}
end
