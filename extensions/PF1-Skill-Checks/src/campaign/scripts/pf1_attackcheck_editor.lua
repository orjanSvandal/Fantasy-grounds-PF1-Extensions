-- Editor controller for one persisted Cast Action or weapon. Keep unsaved roll
-- and defense choices in controls, and give the native effect editor a temporary
-- copy of each action row.
local sOther = "Other skill…"
local sChoose = "Choose skill"
local bReady
local nodeRecord, nodeDraft
local aRollModes, aTargetModes
local nRollMode, nTargetMode
local nStatic, nOpposed

-- Use the custom entry for any stored name outside the suggestions. This keeps
-- specialties and skills from other extensions editable.
local function fillSkills(control, custom, names, current)
    local items, selected = { sChoose, sOther }, sChoose
    for _, name in ipairs(names) do
        items[#items + 1] = name
        if current == name then selected = name end
    end
    if current ~= "" and selected == sChoose then
        selected = sOther
        custom.setValue(current)
    end
    control.addItems(items)
    control.setValue(selected)
end

function isEditing(node)
    return node == nodeRecord
end

-- Fill the controls before allowing change callbacks to refresh the layout.
-- Native control setters can fire while the window is still initializing.
function bindAttackCheck(node, draft)
    bReady = false
    nodeRecord, nodeDraft = node, draft
    aRollModes, aTargetModes = PF1AttackChecks.getEditorModes()
    local config = PF1AttackChecks.read(node)
    actionname.setValue(PF1AttackChecks.getEditorLabel(node))
    local skills = PF1SkillRolls.getSkillNames(PF1AttackChecks.getEditorActor(node))
    fillSkills(rollskill, rollcustom, skills, config.rollskill)
    fillSkills(targetskill, targetcustom, skills, config.targetskill)
    for _, pair in ipairs({ { rollability, config.rollability }, { targetability, config.targetability } }) do
        pair[1].addItems(PF1SkillRolls.getAbilityNames())
        pair[1].setValue(pair[2])
    end
    rollstored.addItems(PF1AttackChecks.getStoredChoices())
    targetstored.addItems(PF1AttackChecks.getStoredChoices())
    rollstored.setValue(config.rollstored)
    targetstored.setValue(config.targetstored)
    nRollMode, nTargetMode = config.rollmode, config.targetmode
    nStatic, nOpposed = config.rollstatic, config.targetopposed
    reverseactors.setValue(config.reverseactors)
    rollmod.setValue(config.rollmod)
    targetmod.setValue(config.targetmod)
    rollterms.setValue(config.rollterms)
    targetterms.setValue(config.targetterms)
    status.setValue(config.problem or "")
    bReady = true
    refreshFields()
end

function cycleRoll()
    if not bReady then return end
    nRollMode = (nRollMode + 1) % #aRollModes
    refreshFields()
end

function cycleTarget()
    if not bReady then return end
    nTargetMode = (nTargetMode + 1) % #aTargetModes
    refreshFields()
end

-- The source's die is independent of the selected stat and the defense mode.
function toggleStatic()
    if not bReady then return end
    nStatic = 1 - nStatic
    refreshFields()
end

-- Dice on the defending side are an independent setting. Cycling through defense
-- sources keeps the user's choice of static DC or opposed d20.
function toggleOpposed()
    nOpposed = 1 - nOpposed
    refreshFields()
end

function addEffect(bPerStep)
    if bReady then PF1CheckEffects.addDraftRow(nodeDraft, bPerStep) end
end

-- Fill the editable Bluff and defense expression, then add the Feint success
-- row without replacing the user's other rows.
function useFeintSetup()
    local sTargetMode, sTargetSkill, sFormula, nDefenseRoll = PF1AttackChecks.getFeintDefense()
    for i, mode in ipairs(aRollModes) do if mode.key == "skill" then nRollMode = i - 1 end end
    for i, mode in ipairs(aTargetModes) do if mode.key == sTargetMode then nTargetMode = i - 1 end end
    rollskill.setValue("Bluff")
    if sTargetSkill ~= "" then targetskill.setValue(sTargetSkill) end
    rollmod.setValue(0)
    targetmod.setValue(0)
    rollterms.setValue("")
    targetterms.setValue(sFormula)
    nStatic, nOpposed = 0, nDefenseRoll
    reverseactors.setValue(0)
    PF1CheckEffects.addDraftFeint(nodeDraft)
    refreshFields()
end

-- Bind the formula builder to one text control. Suggestions come from the source
-- record, and the actual bonus is resolved for the chosen side at roll time.
function editTerms(bDefense)
    local old = Interface.findWindow("pf1_attackcheck_terms", "")
    if old then old.close() end
    local panel = Interface.openWindow("pf1_attackcheck_terms", "")
    if not panel then return end
    local field = bDefense and targetterms or rollterms
    panel.bindTerms(field, bDefense, PF1AttackChecks.getEditorActor(nodeRecord))
end

-- Close the builder before freeing its bound controls and draft rows. Cancel and
-- the X button reach this cleanup through the same window hook.
function onClose()
    local panel = Interface.findWindow("pf1_attackcheck_terms", "")
    if panel then panel.close() end
    local draft = nodeDraft
    nodeDraft = nil
    if draft then PF1CheckEffects.closeDraft(draft) end
end

-- The same layout hosts skill, ability, and simple stat choices. Show only the
-- controls needed by the current mode and retain values for the other modes.
function refreshFields()
    if not bReady then return end
    local roll, target = aRollModes[nRollMode + 1], aTargetModes[nTargetMode + 1]
    rollmode.setText(roll.label, roll.label, roll.label)
    targetmode.setText(target.label, target.label, target.label)
    rollskill.setVisible(roll.key == "skill")
    rollability.setVisible(roll.key == "ability")
    rollstored.setVisible(roll.key == "stored")
    rollmethod.setVisible(roll.key ~= "stored")
    rollcustom.setVisible(roll.key == "skill" and rollskill.getValue() == sOther)
    targetskill.setVisible(target.key == "skill")
    targetability.setVisible(target.key == "ability")
    targetstored.setVisible(target.key == "stored")
    opposedmode.setVisible(target.key ~= "stored")
    targetcustom.setVisible(target.key == "skill" and targetskill.getValue() == sOther)
    local sourceMethod = nStatic == 1 and "Static" or "Roll dice"
    rollmethod.setText(sourceMethod, sourceMethod, sourceMethod)
    local defenseName = nOpposed == 1 and "Opposed d20" or "Static DC"
    opposedmode.setText(defenseName, defenseName, defenseName)
    targettermslabel.setValue(target.key == "formula" and "Defense formula" or "Defense terms")
end

local function skillValue(control, custom)
    local value = control.getValue()
    if value == sOther then value = custom.getValue() end
    if value == sChoose then return "" end
    return (tostring(value or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

-- Convert UI values to the manager's data representation and save the current
-- draft. Keep the window open so validation errors can be corrected in place.
function saveSettings()
    local ok, err = PF1AttackChecks.save(nodeRecord, {
        rollmode = nRollMode, targetmode = nTargetMode,
        rollskill = skillValue(rollskill, rollcustom), targetskill = skillValue(targetskill, targetcustom),
        rollability = rollability.getValue(), targetability = targetability.getValue(),
        rollstored = rollstored.getValue(), targetstored = targetstored.getValue(),
        rollmod = rollmod.getValue(), targetmod = targetmod.getValue(),
        rollstatic = nStatic, reverseactors = reverseactors.getValue(),
        rollterms = rollterms.getValue(), targetterms = targetterms.getValue(), targetopposed = nOpposed,
        effects = PF1CheckEffects.getDraft(nodeDraft),
    })
    if ok then close() else status.setValue(err) end
end
