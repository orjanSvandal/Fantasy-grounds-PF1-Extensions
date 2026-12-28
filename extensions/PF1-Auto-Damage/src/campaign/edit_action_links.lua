-- Both action selection and the result editor update this draft. Save
-- validates the final links together, including their possible branches.
local nodeRecord, sPrimary, sSecondary, bCast, bSaveSuccess
local tStages, tRolls = {}, {}

local function showSaveSuccess()
    local label = (bSaveSuccess and "[X] " or "[ ] ") .. "Also link on a successful save"
    save_success.setText(label, label, label)
    save_success.setTooltipText(label)
end

local function showSelection(control, stage)
    local label = "Choose an available action"
    for _, option in ipairs(stage.options) do
        if option.value == stage.value then label = option.label; break end
    end
    if stage.value == "roll" then
        local config = PF1AutoDamageRecords.rollConfiguration(nodeRecord, stage.key, tRolls[stage.key])
        if config then label = label .. " — " .. config.dice.text end
    end
    control.setValue(label)
    control.setTooltipText(label)
end

local function damageDestination()
    local hit = tStages.hit
    return hit and PF1AutoDamageRecords.linkedDamageRecord(nodeRecord, hit.value)
end

local function refresh()
    showSelection(primary_selection, tStages[sPrimary])
    if sSecondary then showSelection(secondary_selection, tStages[sSecondary]) end
    local linked = damageDestination()
    edit_damage.setVisible(linked ~= nil and not DB.isReadOnly(linked))
    local hasAfter = tStages.after ~= nil and tStages.after.value ~= "off"
    threshold_hint.setVisible(hasAfter)
end

function loadLinks(node)
    nodeRecord = node
    local records = PF1AutoDamageRecords
    local hit, hitValue, hitName = records.linkChoices(node)
    local after, afterValue, afterName, options = records.afterDamageChoices(node)
    local kind = records.recordKind(node)
    bCast = kind == "cast"
    bSaveSuccess = bCast and records.linkOnSaveSuccess(node)
    if hit then tStages.hit = { key = "hit", options = hit, value = hitValue } end
    if after then tStages.after = { key = "after", options = after, value = afterValue } end
    sPrimary = hit and "hit" or "after"
    sSecondary = hit and after and "after" or nil
    subject.setValue(hitName or afterName or "")
    primary_label.setValue(bCast and "On Spell Hit / After Cast" or (hit and "On Hit" or "After Damage"))
    save_success.setVisible(bCast)
    if bCast then showSaveSuccess() end
    for _, control in ipairs({ secondary_label, secondary_selection, secondary_pick, secondary_roll }) do
        control.setVisible(sSecondary ~= nil)
    end
    if options then
        threshold_hint.setValue(options.percent > 0 and ("Legacy "..options.percent.."% fallback. Edit migrated conditions in Reactions.") or "Use Power Words State in Reactions for damage thresholds.")
        if options.legacySave then status.setValue("Choose a spell Cast to replace the saved shortcut.") end
    end
    if not sSecondary then
        local width = getSize()
        setSize(width, 246)
        threshold_hint.setStaticBounds(18, 142, 584, 18)
    end
    refresh()
end

function toggleSaveSuccess()
    if not bCast then return end
    bSaveSuccess = not bSaveSuccess
    showSaveSuccess()
end

function chooseAction(secondary)
    local stage = tStages[secondary and sSecondary or sPrimary]
    PF1AutoDamage.chooseLink(stage.options, function(item)
        stage.value = item.value
        status.setValue("")
        refresh()
    end)
end

function openRoll(secondary)
    local stage = tStages[secondary and sSecondary or sPrimary]
    local editor = Interface.findWindow("pf1ad_roll_links", "")
    if editor then editor.close() end
    editor = Interface.openWindow("pf1ad_roll_links", "")
    if not editor then return end
    local config = PF1AutoDamageRecords.rollConfiguration(nodeRecord, stage.key, tRolls[stage.key])
    editor.loadResults(nodeRecord, stage.key, config, function(encoded)
        tRolls[stage.key], stage.value = encoded, "roll"
        status.setValue("")
        refresh()
    end)
end

local function persist()
    local hit, after = tStages.hit, tStages.after
    local saved, reason = PF1AutoDamageRecords.saveConfiguration(nodeRecord, hit and hit.value, after and after.value,
        { rolls = tRolls, onSaveSuccess = bSaveSuccess })
    if not saved then
        status.setValue(reason or "Choose an available action for each link.")
        return
    end
    return true
end

function saveLinks()
    if persist() then close() end
end

function openLinkedDamage()
    local linked = damageDestination()
    if linked and persist() then PF1AutoDamage.editLink(linked) end
end

function onClose()
    for _, class in ipairs({ "pf1ad_roll_links", "pf1ad_pick_link" }) do
        local editor = Interface.findWindow(class, "")
        if editor then editor.close() end
    end
end
