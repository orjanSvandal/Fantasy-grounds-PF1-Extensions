local action, choices, numbers, manual
local casterSkills, skillSet, formulaRows
local previewCast, castNormally
local durationDetails, durationDraft, durationDefault, legacyRounds
local spreadKeyword, suggestedSpread, wallOptions, suggestion
local chooseSkill = "— Choose a skill —"
local savedTeleport
local tChoices = {
    participants = { { "self", "Yes" }, { "targets", "No" } },
    saveFilter = { { "normal", "Normal" }, { "enemies", "Enemies only" },
        { "allies", "Allies only" }, { "none", "None" } },
    destination = { { "map", "Group Teleport" }, { "individual", "Individual Teleport" }, { "swap", "Creature Swap" } },
    shape = { { "off", "Off" }, { "targets", "Targets" }, { "circle", "Circle" },
        { "cone", "Cone" }, { "line", "Line" }, { "burst", "Burst" }, { "cubes", "Shapable cubes" },
        { "teleport", "Teleport" }, { "wall", "From Wall Draw" } },
    origin = { { "caster", "Caster" }, { "point", "Point on map" }, { "target", "Creature on map" } },
    endOrigin = { { "direction", "Map direction (full length)" }, { "point", "Point on map" },
        { "target", "Creature on map" }, { "caster", "Caster" } },
    faction = { { "all", "All creatures" }, { "allies", "Allies only" }, { "enemies", "Enemies only" } },
    excludeSelf = { { 0, "Include caster" }, { 1, "Exclude caster" } },
    spread = { { 0, "No" }, { 1, "Yes" } },
    sizeMode = { { "fixed", "Fixed distance" }, { "cl", "Caster level" }, { "skill", "Skill ranks" }, { "close", "Close range" },
        { "medium", "Medium range" }, { "long", "Long range" } },
    rangeMode = { { "unlimited", "Unlimited" }, { "fixed", "Fixed distance" }, { "touch", "Touch" },
        { "cl", "Caster level" }, { "skill", "Skill ranks" }, { "close", "Close range" }, { "medium", "Medium range" },
        { "long", "Long range" } },
    countMode = { { "unlimited", "Unlimited" }, { "fixed", "Fixed count" }, { "cl", "Caster level" },
        { "skill", "Skill ranks" } },
    spacingMode = { { "pairwise", "Between any two targets" }, { "primary", "From primary target" } },
}

local function choiceLabel(key, option)
    if manual then
        if option[1] == "caster" then return "Source token" end
        if key == "excludeSelf" then return option[1] == 1 and "Exclude source" or "Include source" end
    end
    return option[2]
end

local function selected(key)
    local value = choices[key].getValue()
    for _, option in ipairs(tChoices[key]) do if choiceLabel(key, option) == value then return option[1] end end
end

local function available(key, value)
    if value == "teleport" then
        return savedTeleport or (not manual and not previewCast and PF1SpellTeleport.available())
    end
    if value == "wall" then return wallOptions end
    if value == "skill" then return casterSkills ~= nil and not (manual or previewCast) end
    if not (manual or previewCast) then return true end
    if key == "shape" then return value ~= "off" end
    if key == "sizeMode" then return value == "fixed" end
    if key == "rangeMode" and value == "touch" then return previewCast ~= nil end
    if key == "rangeMode" or key == "countMode" then return value == "fixed" or value == "unlimited" end
    return true
end

local function usesSize(shapeName, start)
    return shapeName ~= "teleport" and shapeName ~= "off" and shapeName ~= "wall" and (shapeName ~= "targets" or start ~= "caster")
end

local function showFormula(field, enabled, mode)
    local row = formulaRows[field]
    local skill = enabled and mode == "skill"
    local scaled = enabled and (skill or mode == "cl")
    row.skill.setVisible(skill)
    row.skillLabel.setVisible(skill)
    row.base.setVisible(scaled)
    row.baseLabel.setVisible(scaled)
    row.step.setVisible(scaled)
    row.stepLabel.setVisible(scaled)
end

local function fillChoices(key, control, value)
    local labels, current = {}, nil
    for _, option in ipairs(tChoices[key]) do
        if available(key, option[1]) then
            local label = choiceLabel(key, option)
            labels[#labels + 1] = label
            if option[1] == value then current = label end
        end
    end
    control.clear()
    control.addItems(labels)
    control.setValue(current or labels[1])
end

local function closeDurationDraft()
    if not durationDraft then return end
    local draft = durationDraft
    durationDraft = nil
    tokenDurationFields.setValue()
    local list = DB.getParent(draft)
    DB.deleteNode(draft)
    if list and #DB.getChildList(list) == 0 then DB.deleteNode(list) end
end

local function createDurationDraft()
    if durationDraft or not (Session.IsHost or DB.isOwner(action))
        or (DB.isReadOnly and DB.isReadOnly(action)) then return end
    local list = DB.createChild(action, "pf1at_duration_drafts")
    durationDraft = list and DB.createChild(list)
    if not durationDraft then return end
    local formula = PF1SpellTargetDuration.settings(action, durationDetails, legacyRounds)
    PF1SpellTargetDuration.write(durationDraft, formula or {})
    tokenDurationFields.setValue("pf1at_duration_fields", DB.getPath(durationDraft))
end

function restoreSpellDuration()
    if durationDraft and durationDefault then PF1SpellTargetDuration.write(durationDraft, durationDefault) end
end

function onClose()
    closeDurationDraft()
end

local function loadConfig(config, note, spellSpreads)
    config.endOrigin = PF1SpellTargetRules.endpoint(config)
    suggestion = note and ("Suggested from the spell record. " .. note) or ""
    savedTeleport = config.shape == "teleport"
    local choiceControls = { saveFilter = saveFilter, participants = participants, destination = destination, shape = shape, origin = origin, endOrigin = endOrigin, faction = faction, excludeSelf = excludeSelf,
        sizeMode = sizeMode, rangeMode = rangeMode, countMode = countMode, spread = spread, spacingMode = spacingMode }
    numbers = { sizeFixed = sizeFixed, sizeMultiplier = sizeMultiplier, rangeFixed = rangeFixed,
        rangeMultiplier = rangeMultiplier, countFixed = countFixed, countMultiplier = countMultiplier,
        countCap = countCap, coneAngle = coneAngle, maxSpacing = maxSpacing }
    choices = nil
    formulaRows = {
        size = { base = sizeBase, baseLabel = sizeBaseLabel, step = sizeStep, stepLabel = sizeStepLabel,
            skill = sizeSkill, skillLabel = sizeSkillLabel },
        range = { base = rangeBase, baseLabel = rangeBaseLabel, step = rangeStep, stepLabel = rangeStepLabel,
            skill = rangeSkill, skillLabel = rangeSkillLabel },
        count = { base = countBase, baseLabel = countBaseLabel, step = countStep, stepLabel = countStepLabel,
            skill = countSkill, skillLabel = countSkillLabel },
    }
    local skills = { chooseSkill }
    skillSet = {}
    for _, name in ipairs(casterSkills or {}) do
        skills[#skills + 1], skillSet[name] = name, true
    end
    for field, row in pairs(formulaRows) do
        local skill = config[field .. "Skill"]
        row.skill.clear()
        row.skill.addItems(skills)
        row.skill.setValue(skillSet[skill] and skill or chooseSkill)
        numbers[field .. "Base"] = row.base
        numbers[field .. "Step"] = row.step
    end
    wallOptions = not (manual or previewCast) and PF1SpellTargeting.hasWallPlacementProvider()
    spreadKeyword = spellSpreads
    suggestedSpread = config.spread == -1 and PF1SpellTargetRules.defaultSpread(config.shape, spreadKeyword) or nil
    config.spread = suggestedSpread or config.spread
    for key, control in pairs(choiceControls) do fillChoices(key, control, config[key]) end
    for key, control in pairs(numbers) do control.setValue(tostring(config[key])) end
    targetRange.setValue(config.targetRange or "")
    createToken.setValue(config.createToken)
    legacyRounds = config.tokenRounds
    tokenRounds.setValue(config.tokenRounds < 0 and "Auto" or tostring(config.tokenRounds))
    choices = choiceControls
    update()
    status.setValue(config.shape == "wall" and "" or suggestion)
end

function loadAction(node, details, preview, ordinaryCast)
    closeDurationDraft()
    action, manual = node, nil
    casterSkills = details.skills
    durationDetails = PF1SpellTargeting.hasNativeCasting() and details or nil
    durationDefault = durationDetails and PF1SpellTargetDuration.suggest(details.duration)
    if durationDetails then
        local text = details.duration or ""
        local note = text ~= "" and ("Spell duration  " .. text) or "Spell duration is blank"
        if not durationDefault then note = note .. "\nSet a duration below. Zero keeps the token until removed." end
        tokenDurationNote.setValue(note)
    end
    previewCast, castNormally = preview, ordinaryCast
    if previewCast then
        saveOnly.setText("Save & preview", "Save & preview")
        castOrdinary.setVisible(true)
    end
    local cl = details.cl
    spell.setValue(details.name .. (cl and cl > 0 and ("  |  Caster level " .. cl) or ""))
    local range = details.rangeText or details.range
    rangeText.setValue(range ~= "" and ("Spell range  " .. range) or "Spell range is blank")
    local config, note = PF1SpellTargeting.readSettings(node, details)
    loadConfig(config, note, PF1SpellTargetSuggestions.isSpread(details))
end

local newPreset = "— New preset —"

local function loadPresetList(name)
    manual.updatingPresets = true
    local names = PF1SpellTargetPresets.names()
    table.insert(names, 1, newPreset)
    manualPreset.clear()
    manualPreset.addItems(names)
    manualPreset.setValue(name or newPreset)
    manual.updatingPresets = nil
end

function choosePreset()
    if not manual or manual.updatingPresets then return end
    local name = manualPreset.getValue()
    local config = name ~= newPreset and PF1SpellTargetPresets.read(name)
    if not config then
        config = PF1SpellTargetRules.read()
        config.sizeFixed, config.rangeMode, config.countFixed = 4*manual.units, "unlimited", 8
        config.tokenRounds = 0
        name = ""
    end
    manualName.setValue(name)
    loadConfig(config)
end

function loadManual(window, units, unit, sources)
    closeDurationDraft()
    action, previewCast, castNormally = nil, nil, nil
    casterSkills = nil
    durationDetails, durationDefault = nil, nil
    manual = { map = window, units = units, unit = unit, paths = {} }
    spell.setVisible(false)
    rangeText.setVisible(false)
    saveOnly.setVisible(false)
    for _, control in ipairs({ manualPresetLabel, manualPreset, manualSourceLabel, manualSource,
        manualNameLabel, manualName, manualSave, manualPreview }) do control.setVisible(true) end
    sizeFixedLabel.setValue(unit)
    rangeFixedLabel.setValue(unit)
    maxSpacingLabel.setValue("Maximum distance (" .. unit .. ")")
    selfLabel.setValue("Source in selection")
    createToken.setTooltipText("Place a removable map marker at the confirmed area.")
    local labels, selectedLabel, selectedCount = { "Choose a source" }, nil, 0
    for _, source in ipairs(sources) do
        local label, index = source.name, 2
        while manual.paths[label] or label == labels[1] do
            label = string.format("%s (%d)", source.name, index)
            index = index + 1
        end
        labels[#labels + 1], manual.paths[label] = label, source.path
        if source.selected then selectedLabel, selectedCount = label, selectedCount + 1 end
    end
    manualSource.clear()
    manualSource.addItems(labels)
    manualSource.setValue(#sources == 1 and labels[2] or (selectedCount == 1 and selectedLabel or labels[1]))
    loadPresetList()
    choosePreset()
end

function update()
    if not choices then return end
    local mode = selected("shape")
    local wall = mode == "wall"
    if suggestedSpread ~= nil then
        -- A user change becomes an override. Otherwise the shown default
        -- follows the shape, including when a spell is changed to cubes.
        if selected("spread") ~= suggestedSpread then
            suggestedSpread = nil
        else
            local nextSpread = PF1SpellTargetRules.defaultSpread(mode, spreadKeyword)
            if nextSpread ~= suggestedSpread then
                suggestedSpread = nextSpread
                spread.setValue(tChoices.spread[nextSpread + 1][2])
            end
        end
    end
    local cubes = mode == "cubes"
    local fixed = manual or previewCast
    if fixed and cubes and selected("countMode") == "unlimited" then countMode.setValue("Fixed count") end
    local teleport = mode == "teleport"
    originLabel.setVisible(not wall and not cubes and not teleport)
    origin.setVisible(not wall and not cubes and not teleport)
    participantsLabel.setVisible(teleport)
    participants.setVisible(teleport)
    destinationLabel.setVisible(teleport)
    destination.setVisible(teleport)
    factionLabel.setVisible(not wall)
    faction.setVisible(not wall)
    selfLabel.setVisible(not wall and not teleport)
    excludeSelf.setVisible(not wall and not teleport)
    targetRangeLabel.setVisible(teleport)
    targetRange.setVisible(teleport)
    local showSaves = not manual and not wall and mode ~= "off" and PF1SpellTargeting.hasNativeCasting()
    saveFilterLabel.setVisible(showSaves)
    saveFilter.setVisible(showSaves)
    wallHint.setVisible(wall)
    local size = usesSize(mode, selected("origin"))
    local sizeRule = selected("sizeMode")
    local fixedSize = size and sizeRule == "fixed"
    sizeLabel.setValue(cubes and "Cube edge" or ((mode == "line" or mode == "cone") and "Length" or "Radius"))
    sizeLabel.setVisible(size)
    sizeMode.setVisible(size and not fixed)
    sizeFixedLabel.setVisible(fixedSize)
    sizeFixed.setVisible(fixedSize)
    sizeMultiplierLabel.setVisible(size and not fixed)
    sizeMultiplier.setVisible(size and not fixed)
    showFormula("size", size and not fixed, sizeRule)
    local range = selected("rangeMode")
    rangeLabel.setVisible(not wall)
    rangeMode.setVisible(not wall)
    rangeFixedLabel.setVisible(not wall and range == "fixed")
    rangeFixed.setVisible(not wall and range == "fixed")
    rangeMultiplierLabel.setVisible(not fixed and not wall and range ~= "unlimited")
    rangeMultiplier.setVisible(not fixed and not wall and range ~= "unlimited")
    showFormula("range", not wall and not fixed, range)
    countLabel.setValue(cubes and "Maximum cubes" or "Maximum targets")
    local count = selected("countMode")
    countLabel.setVisible(not wall)
    countMode.setVisible(not wall)
    countFixedLabel.setVisible(not wall and count == "fixed")
    countFixed.setVisible(not wall and count == "fixed")
    local scaleCount = not wall and count ~= "unlimited"
    countMultiplierLabel.setVisible(scaleCount and not fixed)
    countMultiplier.setVisible(scaleCount and not fixed)
    showFormula("count", not wall and not fixed, count)
    capLabel.setVisible(not wall and not fixed)
    countCap.setVisible(not wall and not fixed)
    local directed = mode == "line" or mode == "cone"
    endOriginLabel.setVisible(directed)
    endOrigin.setVisible(directed)
    local canSpread = mode == "circle" or mode == "burst" or mode == "cone" or cubes
    spreadLabel.setVisible(canSpread)
    spread.setVisible(canSpread)
    local targets = mode == "targets" or teleport
    spacingModeLabel.setVisible(targets)
    spacingMode.setVisible(targets)
    maxSpacingLabel.setVisible(targets)
    maxSpacing.setVisible(targets)
    coneAngleLabel.setVisible(mode == "cone")
    coneAngle.setVisible(mode == "cone")
    local canCreateToken = not teleport and not wall and mode ~= "off"
    createToken.setVisible(canCreateToken)
    createTokenLabel.setVisible(canCreateToken)
    local hasToken = not manual and canCreateToken and createToken.getValue() == 1
    local useEffectDuration = hasToken and durationDetails ~= nil
    if useEffectDuration then createDurationDraft() end
    tokenDurationFields.setVisible(useEffectDuration and durationDraft ~= nil)
    tokenDurationNote.setVisible(useEffectDuration)
    readTokenDuration.setVisible(useEffectDuration and durationDraft ~= nil and durationDefault ~= nil)
    tokenRoundsLabel.setVisible(hasToken and not useEffectDuration)
    tokenRounds.setVisible(hasToken and not useEffectDuration)
end

local function readConfig()
    if selected("shape") == "wall" then return { shape = "wall" } end
    local config = {}
    for key in pairs(choices) do config[key] = selected(key) end
    if config.shape == "teleport" then
        config.excludeSelf = 0
        local range = (targetRange.getValue() or ""):lower():match("^%s*(.-)%s*$")
        if range ~= "" and range ~= "unlimited" and not (tonumber(range) and tonumber(range) >= 0 and tonumber(range) < math.huge) then
            return nil, "Enter targeting range in feet, Unlimited or leave it blank."
        end
        config.targetRange = range
    end
    config.createToken = config.shape == "teleport" and 0 or createToken.getValue()
    if durationDetails then
        config.tokenRounds = legacyRounds
        if config.createToken == 1 then
            if not durationDraft then return nil, "Copy the spell to an editable sheet to set its duration." end
            config.tokenFormula = PF1SpellTargetDuration.read(durationDraft)
        end
    else
        local time = manual and "0" or (tokenRounds.getValue() or ""):lower():match("^%s*(.-)%s*$")
        if time ~= "" and time ~= "auto" then
            local rounds = tonumber(time)
            if rounds and rounds >= 0 and rounds < math.huge and rounds % 1 == 0 then
                config.tokenRounds = rounds
            elseif config.createToken == 1 then
                return nil, "Enter Auto or a non-negative whole number of rounds."
            end
        end
    end
    if config.spread == suggestedSpread then config.spread = -1 end
    for key, control in pairs(numbers) do
        local text = (control.getValue() or ""):gsub(",", ".")
        local n = tonumber(text)
        if not n or n < 0 or n ~= n or n == math.huge then return nil, "Enter a non-negative number in each numeric field." end
        config[key] = n
    end
    for field, row in pairs(formulaRows) do
        if config[field .. "Step"] <= 0 then return nil, "Enter a positive number in Every." end
        local skill = row.skill.getValue()
        config[field .. "Skill"] = skillSet[skill] and skill or ""
        if config.shape ~= "off" and config[field .. "Mode"] == "skill" and config[field .. "Skill"] == ""
            and (field ~= "size" or usesSize(config.shape, config.origin)) then
            return nil, "Choose a skill for each setting that uses Skill ranks."
        end
    end
    if config.shape == "cubes" then
        config.origin = "point"
        if config.countMode == "unlimited" and config.countCap < 1 then
            return nil, "Choose a cube count or enter a hard cap of at least one."
        end
    end
    return config
end

function save()
    if not action then return end
    local config, problem = readConfig()
    if not config then return status.setValue(problem) end
    local ok, reason = PF1SpellTargeting.writeSettings(action, config)
    if ok and previewCast then ok, reason = previewCast() end
    if ok then close() else status.setValue(reason) end
end

function runOrdinaryCast()
    local callback = castNormally
    if not callback then return end
    close()
    callback()
end

local function readManual()
    local config, reason = readConfig()
    if not config then return nil, reason end
    local valid, problem = PF1SpellTargetRules.resolve(config, 0, "", manual.units)
    if not valid then return nil, problem end
    return config, (manualName.getValue() or ""):match("^%s*(.-)%s*$")
end

function savePreset()
    if not manual then return end
    local config, name = readManual()
    if not config then return status.setValue(name) end
    if name == newPreset then return status.setValue("Choose another name for the preset.") end
    local saved, reason = PF1SpellTargetPresets.save(name, config)
    if not saved then return status.setValue(reason) end
    loadPresetList(name)
    status.setValue("Saved " .. name .. ".")
end

function preview()
    if not manual then return end
    local config, name = readManual()
    if not config then return status.setValue(name) end
    local opened, reason = PF1SpellTargeting.startManual(manual.map, manual.paths[manualSource.getValue()], config, name)
    if opened then close() else status.setValue(reason) end
end
