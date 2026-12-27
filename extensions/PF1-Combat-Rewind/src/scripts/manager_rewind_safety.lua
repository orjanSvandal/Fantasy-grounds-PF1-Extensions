-- Host only. Observe outstanding work, never retain leases or resume a job.
local moves, contexts, added = {}, {}, 0
local function movement(stage, id)
    if stage == "planned" or stage == "suspended" then
        moves[id] = true
    elseif stage == "completed" or stage == "interrupted" or stage == "cancelled" or stage == "failed" then
        moves[id] = nil
    end
end

-- A resolution can outlive its callback (children, decisions, receipts).
-- Expired IDs yield nil. Keep only live IDs plus a small batch between sweeps.
local function prune()
    for id in pairs(contexts) do
        if not PF1AutoDamageData.getDataset(id) then contexts[id] = nil end
    end
    added = 0
end

local function resolved(id)
    if contexts[id] then return end
    contexts[id] = true
    added = added + 1
    if added >= 32 then prune() end
end

local function subscribe(callback)
    local geo = PF1MapGeometry
    if geo and geo.version == 1 and geo.subscribeMovement then
        return geo.subscribeMovement("pf1rw", callback)
    end
    return true
end

local watching
function onTabletopInit()
    if not Session.IsHost then return end
    watching = subscribe(movement)
    local data = PF1AutoDamageData
    if data and data.onResolved and data.offResolved and data.getDataset then
        data.onResolved(resolved)
    end
end

function onTabletopClose()
    if not Session.IsHost then return end
    subscribe(nil)
    if PF1AutoDamageData and PF1AutoDamageData.offResolved then PF1AutoDamageData.offResolved(resolved) end
    moves, contexts, added = {}, {}, 0
end

-- These providers can have work invisible to the host queries below, in
-- particular remote dice, tactical decisions and unfinished Cast previews.
function needsReview()
    return (PF1AutoDamage or PF1SkillChecks or PF1SpellTargeting or PF1StatEffects
        or PF1MapGeometry or MCMVersion) and true or false
end

-- Only inspect whether these registered FG windows are open. No calls into
-- their scripts, no closing windows or inferring that a closed UI means idle.
local function open(class)
    return Interface.findWindow(class, "")
end

function check()
    if PF1TR then
        local tr = PF1TR.version == 1 and PF1TR.api
        if not tr or not tr.pending or not tr.state or tr.state.version ~= 1 or not tr.refreshOwner then
            return nil, "Rewind requires Trigger Manager with State v1 when it is loaded."
        end
        if next(tr.pending()) then
            return nil, "Finish pending reactions and their actions first. Check /trpending."
        end
    end
    if not watching or next(moves) then
        return nil, "Finish or cancel guided movement before rewinding."
    end
    local manual = open("manualrolls")
    if manual and manual.list and manual.list.getWindowCount() > 0 then
        return nil, "Resolve or cancel outstanding manual rolls first."
    end
    if MCMVersion and open("mcm_config") then
        return nil, "Finish or dismiss the Minion control choice before rewinding."
    end
    if MCMVersion and (open("mcm_control") or open("mcm_select")) then
        return nil, "Finish the Minion turn or use /mcm stop and let dispatched actions finish."
    end
    if (PF1MapGeometry and open("pf1mg_teleport")) or
        (PF1SpellTargeting and (open("pf1at_cast_choices") or open("pf1at_target_warning"))) then
        return nil, "Finish or cancel targeting and teleport decisions first."
    end
    if EffectManager and EffectManager.isDelayedUpdate and EffectManager.isDelayedUpdate() then
        return nil, "Wait for pending effect changes to finish."
    end
    local ad = PF1AutoDamage
    if ad and ad.awaitingChoice and ad.awaitingChoice() then
        return nil, "Resolve Auto Damage decisions or cancel the Full Attack first."
    end
    -- npcReady also requires enabled automation and native damage tracking.
    if ad and ad.npcReady and OptionsManager.getOption("PF1AD_MODE") ~= "off" and not ad.npcReady() then
        return nil, "Auto Damage is not ready. Finish the Full Attack or check damage tracking."
    end
    prune()
    local data = PF1AutoDamageData
    if next(contexts) or (data and data.getActiveContext and data.getActiveContext()) then
        return nil, "Finish outstanding attacks, damage and linked actions before rewinding."
    end
    return true
end
