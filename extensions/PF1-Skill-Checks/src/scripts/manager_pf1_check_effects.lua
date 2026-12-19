-- Success effects are rows under the configured action. Each row owns a native
-- PFRPG effect action and separate settings for duration and copies by margin.
-- The native action remains the source of truth for timing, targets, and options.
local sEffects = "pf1attackcheck.effects"
local sFeint = "Feint; PF1FEINT"
local tRoundsPerUnit = { minute = 10, hour = 600, day = 14400 }

local function whole(value, default)
    return math.max(0, math.floor(PF1SkillRolls.finite(value) or default))
end

local function trim(value)
    return (tostring(value or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function isFeint(sLabel)
    return trim(sLabel):lower() == sFeint:lower()
end

function hasFeint(rows)
    for _, row in ipairs(rows) do
        if isFeint(row.label) then return true end
    end
    return false
end

-- Use the same row representation for persisted settings and editor drafts.
-- Reference the native action node so native fields the extension does not
-- interpret can still be copied and passed back to the ruleset intact.
local function readRows(node, sPath)
    local rows = {}
    for _, row in ipairs(DB.getChildList(node, sPath) or {}) do
        local action = DB.getChild(row, "action")
        if action then
            rows[#rows + 1] = {
                action = action, label = trim(DB.getValue(action, "label", "")),
                extra = whole(DB.getValue(row, "extra", 0), 0), stepextra = whole(DB.getValue(row, "stepextra", 5), 5),
                perstep = DB.getValue(row, "perstep", 0) == 1,
                copies = whole(DB.getValue(row, "copies", 1), 1), step = whole(DB.getValue(row, "step", 3), 3),
                copycap = trim(DB.getValue(row, "copycap", "")),
                refresh = DB.getValue(row, "refresh", 0) == 1,
            }
        end
    end
    return rows
end

local function feintRow()
    return { label = sFeint, durmod = 0, targeting = "self" }
end

-- Read earlier Feint, Dirty Trick, fixed-effect, and damage settings into current
-- rows without changing the record. An explicit format version distinguishes a
-- saved empty list from a record that still needs migration.
function read(node, sOldTarget)
    if DB.getValue(node, "pf1attackcheck.effectsversion", 0) == 1 then return readRows(node, sEffects) end
    local function get(field, default) return DB.getValue(node, "pf1attackcheck." .. field, default) end
    local rows = {}
    if sOldTarget == "feint" or get("feintonhit", 0) == 1 then rows[#rows + 1] = feintRow() end
    local label = trim(get("successlabel", ""))
    if sOldTarget == "dirtytrick" then
        local condition = trim(get("dirtycondition", "Blinded"))
        rows[#rows + 1] = { label = "Dirty Trick; " .. (condition ~= "" and condition or "Blinded"),
            durmod = 1, extra = 1, stepextra = 5, refresh = true }
    elseif label ~= "" then
        rows[#rows + 1] = { label = label, durmod = whole(get("successbase", 1), 1),
            extra = whole(get("successextra", 0), 0), stepextra = whole(get("successstep", 5), 5), refresh = true }
    end
    for _, field in ipairs({ "damagebase", "damageextra" }) do
        local expression = trim(get(field, ""))
        if expression ~= "" then
            local damageType = trim(get("damagetype", ""))
            rows[#rows + 1] = {
                label = "DMG: " .. expression:gsub("%s+", "") .. (damageType == "" and "" or " " .. damageType),
                targeting = "self", apply = "roll", durmod = 1, perstep = field == "damageextra",
                step = whole(get("damagestep", 5), 5),
            }
        end
    end
    return rows
end

-- Copy existing native actions as a complete subtree. Synthesized and migrated
-- rows start with the small set of native fields their old settings provided.
local function writeAction(node, row)
    if row.action then
        DB.copyNode(row.action, node)
    else
        DB.setValue(node, "label", "string", row.label or "")
        DB.setValue(node, "durmod", "number", row.durmod or 1)
        DB.setValue(node, "targeting", "string", row.targeting or "")
        DB.setValue(node, "apply", "string", row.apply or "")
    end
    DB.setValue(node, "type", "string", "effect")
end

local function addRow(nodeList, row)
    local node = DB.createChild(nodeList)
    if not node then error("Could not create an effect row.") end
    writeAction(DB.createChild(node, "action"), row)
    DB.setValue(node, "extra", "number", whole(row.extra, 0))
    DB.setValue(node, "stepextra", "number", whole(row.stepextra, 5))
    DB.setValue(node, "perstep", "number", row.perstep and 1 or 0)
    DB.setValue(node, "copies", "number", whole(row.copies, 1))
    DB.setValue(node, "step", "number", whole(row.step, 3))
    if row.perstep then DB.setValue(node, "copycap", "string", trim(row.copycap)) end
    DB.setValue(node, "refresh", "number", row.refresh and 1 or 0)
    return node
end

-- Create a separate temporary node per editing window. The stock effect editor
-- writes immediately to its bound node, so all of its fields must be editable
-- here without mutating the saved action before the user clicks Save.
function initDraft(node, rows)
    local drafts = DB.createChild(node, "pf1attackcheckdrafts")
    local draft = drafts and DB.createChild(drafts)
    if not draft then return end
    local list = DB.createChild(draft, "effects")
    if not list then DB.deleteNode(draft); return end
    local once, repeated = false, false
    for _, row in ipairs(rows) do
        addRow(list, row)
        if row.perstep then repeated = true else once = true end
    end
    if not once then addRow(list, {}) end
    if not repeated then addRow(list, { perstep = true }) end
    return draft
end

function addDraftRow(draft, bPerStep)
    addRow(DB.createChild(draft, "effects"), { perstep = bPerStep })
end

-- The preset inserts one feint row. Reusing an existing blank Once row keeps the
-- user's other effects and avoids duplicate feint markers.
function addDraftFeint(draft)
    if hasFeint(readRows(draft, "effects")) then return end
    local list = DB.createChild(draft, "effects")
    for _, row in ipairs(DB.getChildList(list)) do
        local action = DB.getChild(row, "action")
        if DB.getValue(row, "perstep", 0) == 0 and trim(DB.getValue(action, "label", "")) == "" then
            writeAction(action, feintRow())
            return
        end
    end
    addRow(list, feintRow())
end

-- Use the PFRPG effect editor on the draft's child action. Once the user opens
-- native options, apply the new action normally instead of using legacy refresh.
function editDraftRow(nodeRow)
    local action = DB.getChild(nodeRow, "action")
    if action and Interface.openWindow("power_action_editor", DB.getPath(action)) then
        DB.setValue(nodeRow, "refresh", "number", 0)
    end
end

local function closeOptions(nodeRow)
    local action = DB.getChild(nodeRow, "action")
    local wnd = action and Interface.findWindow("power_action_editor", DB.getPath(action))
    if wnd then wnd.close() end
end

function removeDraftRow(nodeRow)
    closeOptions(nodeRow)
    DB.deleteNode(nodeRow)
end

-- Close child options windows before deleting their backing rows and draft node.
-- Retain the parent container while any other draft belonging to this action exists.
function closeDraft(draft)
    for _, row in ipairs(DB.getChildList(draft, "effects") or {}) do closeOptions(row) end
    local parent = DB.getParent(draft)
    DB.deleteNode(draft)
    if parent and #DB.getChildList(parent) == 0 then DB.deleteNode(parent) end
end

function getDraft(draft)
    return readRows(draft, "effects")
end

-- Blank rows are editor placeholders. Validate the steps and cap syntax of
-- populated rows. Stat values are resolved later against the roller.
function validate(rows)
    for _, row in ipairs(rows) do
        if trim(row.label) ~= "" then
            if whole(row.extra, 0) > 0 and whole(row.stepextra, 5) == 0 then
                return false, "Enter at least 1 point per duration step."
            end
            if row.perstep then
                if whole(row.copies, 1) > 0 and whole(row.step, 3) == 0 then
                    return false, "Enter at least 1 point per copy step."
                end
                local parsed, err = PF1CheckFormula.parse(trim(row.copycap))
                if parsed and parsed.hasDice then return false, "Max copies requires a static formula." end
                if not parsed then return false, "Invalid Max copies formula. " .. err end
            end
        end
    end
    return true
end

-- Keep the old rows until every replacement has been written. On failure delete
-- only the newly staged rows so the existing options remain available.
function save(node, rows)
    local list = DB.createChild(node, sEffects)
    if not list then return false, "Could not save these effects." end
    local previous = DB.getChildList(list)
    local ok, err = pcall(function()
        for _, row in ipairs(rows) do
            if trim(row.label) ~= "" then addRow(list, row) end
        end
    end)
    if not ok then
        local oldPaths = {}
        for _, row in ipairs(previous) do oldPaths[DB.getPath(row)] = true end
        for _, row in ipairs(DB.getChildList(list)) do
            if not oldPaths[DB.getPath(row)] then DB.deleteNode(row) end
        end
        PF1FG.logIssue("Saving success effects", err)
        return false, "Could not save these effects."
    end
    for _, row in ipairs(previous) do DB.deleteNode(row) end
    DB.setValue(node, "pf1attackcheck.effectsversion", "number", 1)
    return true
end

-- Only full thresholds count. Zero steps still permit a Once effect to apply
-- using its native duration.
local function getSteps(nMargin, nStep)
    return nStep > 0 and math.floor(math.max(0, nMargin) / nStep) or 0
end

-- PFRPG reads spell variables from the action's ancestor nodes. Temporarily copy
-- the row beside the spell's ordinary action list to preserve that context.
-- Remove the scratch action as soon as the native builder returns.
local function makeAction(check, row)
    -- A sibling action list preserves spell/class ancestry for native CL and effect variables.
    local parent = check.spell and DB.getParent(DB.getParent(check.node)) or check.node
    local list = DB.createChild(parent, "pf1successactions")
    local action = DB.createChild(list)
    local ok, rAction = pcall(function()
        writeAction(action, row)
        return SpellManager.getSpellAction(check.source, action)
    end)
    DB.deleteNode(action)
    if #DB.getChildList(list) == 0 then DB.deleteNode(list) end
    if not ok then error(rAction) end
    return rAction
end

-- Margin bonuses are always in rounds. With no bonus, native duration dice and
-- units pass through directly. Convert a duration in minutes, hours, or days
-- before adding rounds so a one-round bonus never becomes one minute or hour.
local function addRounds(action, nExtra)
    if nExtra == 0 then return end
    local nDuration = action.nDuration or 0
    local nScale = tRoundsPerUnit[action.sUnits]
    if nScale then
        -- With mixed units, roll the native duration dice in their own units first.
        for _, die in ipairs(action.aDice or {}) do
            local nSides = tonumber(tostring(die):match("^d(%d+)$"))
            if not nSides or nSides < 1 then error("Invalid duration die: " .. tostring(die)) end
            nDuration = nDuration + math.random(nSides)
        end
        nDuration = math.max(0, nDuration) * nScale
        action.sUnits, action.aDice = "", {}
    end
    action.nDuration = nDuration + nExtra
end

-- Older simple target effects refresh by source and matching label. Keep a
-- longer or indefinite active instance. Any advanced options stay on the native
-- application path so the ruleset can observe and resolve them.
local function refreshLegacy(check, action)
    if not EffectManager or not EffectManager.getEffect or action.sTargeting == "self" then return false end
    if #(action.aDice or {}) > 0 or (action.sUnits or "") ~= "" or (action.sApply or "") ~= ""
        or (action.sChangeState or "") ~= "" then return false end
    local target, source = ActorManager.getCTNode(check.target), ActorManager.getCTNode(check.source)
    if not target or not source then return false end
    local sSource = DB.getPath(source)
    for _, node in ipairs(DB.getChildList(target, "effects") or {}) do
        local existing = EffectManager.getEffect(node)
        if DB.getValue(node, "label", "") == action.sName and existing and existing.sSource == sSource then
            local remaining = DB.getValue(node, "duration", 0)
            local duration = action.nDuration or 0
            if DB.getValue(node, "isactive", 1) ~= 1 or duration == 0 or (remaining ~= 0 and duration >= remaining) then
                DB.setValue(node, "duration", "number", duration)
                DB.setValue(node, "init", "number", DB.getValue(source, "initresult", 0))
                DB.setValue(node, "isactive", "number", 1)
            end
            return true
        end
    end
    return false
end

-- Calculate copies and extra rounds independently. Make one native roll per
-- copy, with a fresh duration dice list. Per-step effects use STACK so repeated
-- bonus effects can coexist, and self effects resolve on the originator.
local function applyRow(check, row, nMargin)
    local nCopies = row.perstep and whole(row.copies, 1) * getSteps(nMargin, whole(row.step, 3)) or 1
    if nCopies == 0 then return true end
    local sCap = row.perstep and trim(row.copycap) or ""
    if sCap ~= "" then
        -- The host evaluates the saved cap against the roller, with the spell
        -- class from the originating Cast Action for an unqualified CL term.
        local nCap, err = PF1CheckFormula.evaluate(sCap, check.source, check.target, {
            tags = check.tags, range = check.range, touch = check.touch,
            casterLevel = check.spell and PF1SkillRolls.getActionCasterLevel(check.node) or nil,
        })
        if not nCap then return false, "Could not calculate Max copies. " .. err end
        nCopies = math.min(nCopies, whole(nCap, 0))
        if nCopies == 0 then return true end
    end
    if not PF1SkillRolls.finite(nCopies) then return false end
    if isFeint(row.label) then
        return PF1CombatManeuvers.addFeint(check.source, check.target, check.secret)
    end
    local nPerStep = whole(row.extra, 0)
    local nExtra = nPerStep > 0 and nPerStep * getSteps(nMargin, whole(row.stepextra, 5)) or 0
    if not PF1SkillRolls.finite(nExtra) then return false end
    local action = makeAction(check, row)
    if not action or not action.sName or action.sName == "" then return false end
    if row.perstep and not (";" .. action.sName:upper() .. ";"):match(";%s*STACK%s*;") then
        action.sName = action.sName .. "; STACK"
    end
    local target = action.sTargeting == "self" and check.source or check.target
    for i = 1, nCopies do
        local applied = PF1FG.shallowCopy(action)
        if action.aDice then
            applied.aDice = {}
            for j, die in ipairs(action.aDice) do applied.aDice[j] = die end
        end
        addRounds(applied, nExtra)
        if not row.refresh or not refreshLegacy(check, applied) then
            local roll = ActionEffect.getRoll(check.source, applied)
            if not roll or not roll.sType then return false end
            roll.bSecret, roll.bTower = check.secret, check.secret
            ActionsManager.actionDirect(check.source, roll.sType, { roll }, { { target } })
        end
    end
    return true
end

-- An unavailable effect row should not prevent later rows from applying. Catch
-- and report individual failures after the comparison result is already visible.
function apply(check, nMargin)
    for _, row in ipairs(check.config.effects) do
        if row.label ~= "" then
            local ok, applied, reason = pcall(applyRow, check, row, nMargin)
            if not ok or not applied then
                PF1FG.logIssue("Attack Check success effect", ok and (reason or row.label) or applied)
                local text = "Attack Check — could not apply " .. row.label .. "."
                if reason then text = text .. " " .. reason end
                local long = { font = "systemfont", text = text }
                local short = { font = "systemfont", text = "Attack Check — a success effect was unavailable." }
                PF1FG.outputResult(check.secret, check.source, check.target, long, short)
            end
        end
    end
end
