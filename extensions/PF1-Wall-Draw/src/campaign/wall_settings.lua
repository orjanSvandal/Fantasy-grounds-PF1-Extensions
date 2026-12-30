local submit, saveSettings, preset, casterLevel, applying, thin, previousForm, manual, allowance
local scalesWithHeight
local useHeight, customLength = "Scale with height", "Custom length"
local inputColor, lockedColor = "FF172331", "FF636B73"

local function amount(control)
    local value = (control.getValue() or ""):gsub(",", ".")
    return tonumber(value) or false
end

local function choices(control, labels, value)
    control.clear()
    control.addItems(labels)
    control.setValue(value)
end

local function measureControls()
    return {
        length = { lengthBase, lengthRate, lengthEvery, lengthMin, result = lengthResult },
        height = { heightBase, heightRate, heightEvery, heightMin, result = heightResult },
        thickness = { thicknessBase, thicknessRate, thicknessEvery, thicknessMin, result = thicknessResult },
        radius = { radiusBase, radiusRate, radiusEvery, radiusMin, result = radiusResult },
    }
end

local function setFormulaEditable(controls, editable)
    for _, control in ipairs(controls) do
        control.setReadOnly(not editable)
        control.setColor(editable and inputColor or lockedColor)
    end
end

local function editMeasure(controls, value)
    controls[1].setValue(tostring(value.base))
    controls[2].setValue(tostring(value.rate))
    controls[3].setValue(tostring(value.every))
    controls[4].setValue(tostring(value.minimum))
end

local function readMeasure(controls)
    local base, rate, every, minimum = amount(controls[1]), amount(controls[2]), amount(controls[3]), amount(controls[4])
    if base and rate and every and minimum then return { base = base, rate = rate, every = every, minimum = minimum } end
end

local function dcControls()
    return { breakDCBase, breakDCRate, breakDCEvery, breakDCMin, breakDCPerInch }
end

local function settings()
    local fields = { form = wallForm.getValue(), edge = amount(edge), thin = thin,
        lengthMode = scalesWithHeight and "Area budget" or "Formula", radiusMode = radiusMode.getValue(), sight = sightMode.getValue(),
        hp = amount(panelHP), hardness = amount(hardness), hpMode = hpMode.getValue(), hpScope = hpScope.getValue() }
    for field, controls in pairs(measureControls()) do
        fields[field] = field == "length" and scalesWithHeight and allowance or readMeasure(controls)
        if not fields[field] then return nil, "Enter a number in each formula field." end
    end
    if manual then
        local name = (manualName.getValue() or ""):match("^%s*(.-)%s*$")
        fields.name = name ~= "" and name or "Wall"
        fields.style = manualStyle.getValue():lower()
        fields.hp, fields.hardness = 0, 0
        fields.hpMode, fields.hpScope = "Fixed", "Per section"
        fields.breakDC = { base = 0, rate = 0, every = 1, minimum = 0, perInch = 0 }
    else
        local dc, perInch = readMeasure(dcControls()), amount(breakDCPerInch)
        if not dc or not perInch then return nil, "Enter a number in each Break DC field." end
        dc.perInch = perInch
        fields.breakDC = dc
    end
    local profile, reason = PF1WallDrawProfiles.placementProfile(preset, casterLevel, fields)
    if not profile then return nil, reason end
    if manual then profile.name, profile.style = fields.name, fields.style end
    return profile, nil, fields
end

local function inDefaultMeasure(controls, value)
    return amount(controls[1]) == value.base and amount(controls[2]) == value.rate
        and amount(controls[3]) == value.every and amount(controls[4]) == value.minimum
end

local function scaledLength(heightControls)
    return PF1WallDrawProfiles.lengthFormula(preset, casterLevel, {
        lengthMode = "Area budget", length = allowance, height = readMeasure(heightControls), thin = thin,
    }) or { base = 0, rate = 0, every = 1, minimum = 0 }
end

local function updateBreakDC(profile, formula)
    if manual then return end
    local terms = { string.format("%g base", formula.base) }
    if formula.rate > 0 then
        local steps = math.floor(math.max(0, casterLevel)/formula.every)
        terms[#terms + 1] = string.format("%g × %d level %s", formula.rate, steps, steps == 1 and "step" or "steps")
    end
    if formula.perInch > 0 then
        terms[#terms + 1] = string.format("%g × %g in", formula.perInch, profile.thickness)
    end
    local breakdown = table.concat(terms, " + ")
    if formula.minimum > 0 then breakdown = breakdown .. string.format("  |  Minimum %g", formula.minimum) end
    breakDCHint.setValue(breakdown)
    breakDCResult.setValue(string.format("%g", profile.breakDC))
end

function update()
    if not submit or applying then return end
    applying = true
    local ring = wallForm.getValue() == "Circle"
    local controls = measureControls()
    if previousForm and previousForm ~= wallForm.getValue() and preset.ringHeight then
        local default = PF1WallDrawProfiles.defaults(preset, casterLevel).height
        if inDefaultMeasure(controls.height, ring and default or preset.ringHeight) then
            editMeasure(controls.height, ring and preset.ringHeight or default)
        end
    end
    previousForm = wallForm.getValue()
    local measureRadius = ring and radiusMode.getValue() == "Formula"
    radiusLabel.setVisible(ring)
    radiusMode.setComboBoxVisible(ring and not manual)
    radiusResult.setVisible(ring)
    for i = 1, 4 do controls.radius[i].setVisible(measureRadius and (not manual or i == 1)) end
    local unit = manual and manual.unit or "ft"
    local lengthName = ring and "Circumference" or "Length"
    lengthLabel.setValue(lengthName .. " (" .. unit .. ")")
    local showLengthMode = allowance ~= nil and not measureRadius
    lengthModeLabel.setVisible(showLengthMode)
    lengthMode.setComboBoxVisible(showLengthMode)
    if scalesWithHeight then editMeasure(controls.length, scaledLength(controls.height)) end
    for i = 1, 4 do controls.length[i].setVisible(not measureRadius and (not manual or i == 1)) end
    local editLength = lengthModify.getValue() == 1
    local editThickness = thicknessModify.getValue() == 1
    setFormulaEditable(controls.length, editLength)
    setFormulaEditable(controls.radius, editLength)
    local customHeight = Session.IsHost or (scalesWithHeight and not measureRadius)
    heightModify.setVisible(customHeight)
    heightModifyLabel.setVisible(customHeight)
    setFormulaEditable(controls.height, customHeight and heightModify.getValue() == 1)
    setFormulaEditable(controls.thickness, editThickness)
    setFormulaEditable(dcControls(), breakDCModify.getValue() == 1)
    for _, mode in ipairs({ lengthMode, radiusMode }) do
        mode.setComboBoxReadOnly(not editLength)
        mode.setColor(editLength and inputColor or lockedColor)
    end
    local chosenLengthMode = scalesWithHeight and useHeight or customLength
    if lengthMode.getValue() ~= chosenLengthMode then lengthMode.setValue(chosenLengthMode) end
    local label = thin == 1 and "Half thickness" or "Normal thickness"
    halve.setText(label, label)
    applying = nil

    local profile, reason, fields = settings()
    if not profile then
        for _, row in pairs(controls) do row.result.setValue("—") end
        breakDCResult.setValue("—")
        breakDCHint.setValue("")
        return summary.setValue(reason)
    end
    lengthResult.setValue(string.format("%.4g %s", profile.length, unit))
    heightResult.setValue(string.format("%.4g %s", profile.height, unit))
    thicknessResult.setValue(profile.thickness > 0 and string.format("%.4g %s", profile.thickness, manual and unit or "in") or "Unspecified")
    radiusResult.setValue(profile.radius and string.format("%.4g %s", profile.radius, unit) or "—")
    local durability = profile.manualDamage and "Manual breaches" or string.format("%d HP %s",
        profile.hp, profile.sharedHP and "for the whole wall" or "per section")
    local stats = string.format("%d sections  |  %s", profile.count, durability)
    if not manual then stats = stats .. string.format("  |  Hardness %d", profile.hardness) end
    updateBreakDC(profile, fields.breakDC)
    summary.setValue(stats)
end

function lengthModeChanged()
    if not submit or applying then return end
    local mode = lengthMode.getValue()
    if allowance and lengthModify.getValue() == 1 and (mode == useHeight or mode == customLength) then
        scalesWithHeight = mode == useHeight
    end
    update()
end

function lengthChanged()
    if not submit or applying then return end
    if scalesWithHeight and lengthModify.getValue() == 1 then
        local controls = measureControls()
        if not inDefaultMeasure(controls.length, scaledLength(controls.height)) then scalesWithHeight = false end
    end
    update()
end

function beginSetup(name, level, defaults, profile, begin, save, mapSetup)
    submit, saveSettings, casterLevel, preset = nil, save, level, profile
    manual = mapSetup
    thin, previousForm = defaults.thin, nil
    lengthModify.setValue(0)
    heightModify.setValue(1)
    thicknessModify.setValue(0)
    breakDCModify.setValue(0)
    local savedAllowance = defaults.lengthMode == "Area budget" and defaults.length
    allowance = not manual and (savedAllowance or preset.area) or nil
    scalesWithHeight = allowance ~= nil and defaults.lengthMode ~= "Formula"
    title.setValue(manual and "Draw Wall" or name)
    caster.setValue(string.format("Caster level %g", level))
    local forms = { "Straight", "Shapable", "Circle" }
    if not Session.IsHost then
        forms = { defaults.form }
        if defaults.form == "Shapable" then forms[#forms+1] = "Straight" end
        if defaults.form ~= "Circle" and (defaults.form == "Shapable" or preset.radius) then
            forms[#forms+1] = "Circle"
        end
        for _, control in ipairs({edge, panelHP, hardness, breakDCPerInch}) do control.setReadOnly(true) end
        for _, control in ipairs({hpMode, hpScope, sightMode}) do control.setComboBoxReadOnly(true) end
        for _, control in ipairs({lengthModify, thicknessModify, breakDCModify, lengthModifyLabel,
            thicknessModifyLabel, breakDCModifyLabel}) do control.setVisible(false) end
    end
    choices(wallForm, forms, defaults.form)
    choices(lengthMode, allowance and { useHeight, customLength } or { customLength }, scalesWithHeight and useHeight or customLength)
    choices(radiusMode, { "From length", "Formula" }, manual and "Formula" or defaults.radiusMode)
    choices(sightMode, { "Off", "Wall", "Sight only", "Transparent barrier" }, defaults.sight)
    choices(hpMode, { "Fixed", "Per caster level", "Per inch of thickness" }, defaults.hpMode)
    choices(hpScope, { "Per section", "Whole wall" }, defaults.hpScope)
    for field, controls in pairs(measureControls()) do
        if field ~= "length" or not scalesWithHeight then editMeasure(controls, defaults[field]) end
    end
    halve.setVisible(preset.canHalve == true)
    edge.setValue(tostring(defaults.edge))
    panelHP.setValue(tostring(defaults.hp))
    hardness.setValue(tostring(defaults.hardness))
    editMeasure(dcControls(), defaults.breakDC)
    breakDCPerInch.setValue(tostring(defaults.breakDC.perInch))
    local showDC = not manual
    for _, control in ipairs({ breakDCLabel, breakDCModify, breakDCModifyLabel,
        breakDCBaseLabel, breakDCRateLabel, breakDCEveryLabel, breakDCMinLabel,
        breakDCPerInchLabel, breakDCResultLabel, breakDCBase, breakDCRate, breakDCEvery, breakDCMin, breakDCPerInch,
        breakDCResult, breakDCHint }) do control.setVisible(showDC) end
    if not Session.IsHost then breakDCModify.setVisible(false); breakDCModifyLabel.setVisible(false) end
    saveButton.setVisible(save ~= nil)
    if manual then
        local unit = manual.unit
        for _, control in ipairs({ caster, rateHeading, everyHeading, minHeading,
            hardnessLabel, hardness, panelHPLabel, panelHP, hpModeLabel, hpMode,
            hpScopeLabel, hpScope }) do control.setVisible(false) end
        for _, row in pairs(measureControls()) do
            for i = 2, 4 do row[i].setVisible(false) end
        end
        for _, control in ipairs({ manualNameLabel, manualName, manualStyleLabel, manualStyle }) do control.setVisible(true) end
        manualName.setValue(name)
        choices(manualStyle, { "Stone", "Iron", "Ice", "Force", "Fire", "Thorns" }, manual.style:gsub("^%l", string.upper))
        heightLabel.setValue("Height (" .. unit .. ")")
        thicknessLabel.setValue("Thickness (" .. unit .. ")")
        radiusLabel.setValue("Radius (" .. unit .. ")")
        edgeLabel.setValue("Section (" .. unit .. ")")
        saveButton.setText("Save setup", "Save setup")
    end
    submit = begin
    update()
end

function toggleThickness()
    if not submit or not preset.canHalve then return end
    thin = thin == 1 and 0 or 1
    update()
end

function save()
    if not saveSettings then return end
    local profile, reason, fields = settings()
    if not profile then return summary.setValue(reason) end
    local saved, message = saveSettings(fields)
    if saved then summary.setValue(manual and "Saved this wall setup." or "Saved to this spell.")
    else summary.setValue(message or "Could not save these wall settings.") end
end

function place()
    if not submit then return end
    local profile, reason, choices = settings()
    if not profile then return summary.setValue(reason) end
    local opened, message = submit(profile, choices)
    if opened then close() else summary.setValue(message or "Could not start wall placement.") end
end
