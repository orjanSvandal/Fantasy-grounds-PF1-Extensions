-- Append terms to the main editor's text control. The builder has no database
-- fields of its own. Direct typing and this helper use the same formula parser.
local sOther = "Other skill…"
-- The shared Roll and Defense dialog keeps Size in the first visible choices.
-- The Term combobox uses this order as defined in the window.
local aKinds = { "Ability modifier", "Size", "AC", "BAB", "Caster Level",
    "Character Level", "CMB", "CMD", "Number", "Dice", "Skill bonus", "Trained skill bonus" }
local field
local bReady

function onInit()
    local available = {}
    for _, kind in ipairs(aKinds) do
        if PF1FG.supportsCheckStat(kind:lower()) then available[#available + 1] = kind end
    end
    termkind.addItems(available)
    ability.addItems(PF1SkillRolls.getAbilityNames())
    termkind.setValue(aKinds[1])
    ability.setValue("Wisdom")
    dice.setValue("1d20")
    sizemultiplier.setValue("1")
end

-- The chosen side sets the destination control. The actor only provides suggested
-- skill names here. The defense can still refer to any target at roll time.
function bindTerms(control, bDefense, actor)
    field = control
    title.setValue(bDefense and "Defense formula" or "Roll formula")
    local names = PF1SkillRolls.getSkillNames(actor)
    names[#names + 1] = sOther
    skill.addItems(names)
    skill.setValue("Sense Motive")
    expression.setValue(field.getValue())
    status.setValue("")
    bReady = true
    refreshFields()
end

function refreshFields()
    if not bReady then return end
    local sKind = termkind.getValue()
    local bSkill = sKind == "Skill bonus" or sKind == "Trained skill bonus"
    local bSize = sKind == "Size"
    ability.setVisible(sKind == "Ability modifier")
    skill.setVisible(bSkill)
    customskill.setVisible(bSkill and skill.getValue() == sOther)
    dice.setVisible(sKind == "Dice")
    number.setVisible(sKind == "Number")
    sizemultiplier.setVisible(bSize)
    valuelabel.setValue(bSize and "Multiplier" or "Value")
end

-- Serialize each UI choice using the formula syntax and preserve specialty
-- parentheses inside skill arguments.
local function getTerm()
    local sKind = termkind.getValue()
    if sKind == "Ability modifier" then return ability.getValue() end
    if sKind == "Caster Level" then return "CL" end
    if sKind == "Character Level" then return "LVL" end
    if sKind == "Dice" then
        local term = dice.getValue():match("^%s*(%d*[dD]%d+)%s*$")
        return term, "Enter dice such as 1d20 or 2d6."
    end
    if sKind == "Number" then return tostring(number.getValue()) end
    if sKind == "Size" then
        local sMultiplier = (sizemultiplier.getValue() or ""):match("^%s*(.-)%s*$")
        if sMultiplier == "" then return "SIZE" end
        local nMultiplier = PF1SkillRolls.finite(sMultiplier)
        if not nMultiplier then return nil, "Enter a numeric Size multiplier." end
        return nMultiplier == 1 and "SIZE" or ("SIZE * " .. tostring(nMultiplier))
    end
    if sKind == "Skill bonus" or sKind == "Trained skill bonus" then
        local name = skill.getValue()
        if name == sOther then name = customskill.getValue() end
        if not name or name == "" then return end
        local sFunction = sKind == "Trained skill bonus" and "Trained" or "Skill"
        return sFunction .. "(" .. name .. ")"
    end
    return sKind
end

-- Join terms to the current sum, or start a new sum using |. Validate the full
-- expression before updating the main editor control.
function addTerm(bAlternative)
    if not field then return end
    local term, reason = getTerm()
    if not term then status.setValue(reason or "Choose a value to add."); return end
    local current = (field.getValue() or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local updated = term
    if current ~= "" then
        if bAlternative then
            updated = current .. " | " .. term
        elseif term:sub(1, 1) == "-" then
            updated = current .. " - " .. term:sub(2)
        else
            updated = current .. " + " .. term
        end
    end
    local parsed, err = PF1CheckFormula.parse(updated)
    if not parsed then status.setValue(err); return end
    field.setValue(updated)
    expression.setValue(updated)
    status.setValue("")
end
