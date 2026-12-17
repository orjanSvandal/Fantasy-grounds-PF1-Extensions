-- The table is a local draft. The enclosing Action Links dialog validates
-- the complete action graph before committing the selected link and table.
local nodeRecord, sStage, fAccept
local tChoices, tLabels

local function appendRow(row)
    local entry = results.createWindow()
    if entry then entry.loadResult(row, tChoices, tLabels) end
end

function loadResults(node, stage, config, accept)
    nodeRecord, sStage, fAccept = node, stage, accept
    tChoices, tLabels = PF1AutoDamageRecords.rollChoices(node, stage), {}
    for _, choice in ipairs(tChoices) do tLabels[choice.value] = choice.label end
    dice.setValue(config and config.dice.text or "1d8")
    if config then
        for _, row in ipairs(config.rows) do appendRow(row) end
    else
        addResult()
    end
end

function addResult()
    local entries, nextValue = results.getWindows(), 1
    if #entries >= 100 then
        status.setValue("A table can contain up to 100 result rows.")
        return
    end
    for _, entry in ipairs(entries) do nextValue = math.max(nextValue, entry.result_to.getValue() + 1) end
    appendRow({ first = nextValue, last = nextValue, link = "off", extra = 2 })
end

function acceptResults()
    local rows = {}
    for _, entry in ipairs(results.getWindows()) do rows[#rows + 1] = entry.getResult() end
    local encoded, reason = PF1AutoDamageRecords.makeRollConfiguration(nodeRecord, sStage, dice.getValue(), rows)
    if not encoded then
        status.setValue(reason or "The result table could not be saved.")
        return
    end
    fAccept(encoded)
    close()
end

function onClose()
    local picker = Interface.findWindow("pf1ad_pick_link", "")
    if picker then picker.close() end
end
