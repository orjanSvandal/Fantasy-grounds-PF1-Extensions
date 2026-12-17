local tChoices, tLabels, sLink

local function refresh()
    local label = tLabels[sLink] or "Choose a replacement"
    selection.setValue(label)
    selection.setTooltipText(label)
    draws.setVisible(sLink == "draw")
end

function loadResult(row, choices, labels)
    tChoices, tLabels, sLink = choices, labels, row.link
    result_from.setValue(row.first)
    result_to.setValue(row.last)
    draws.setValue(row.extra > 0 and row.extra or 2)
    refresh()
end

function pickResult()
    PF1AutoDamage.chooseLink(tChoices, function(item)
        sLink = item.value
        refresh()
    end)
end

function getResult()
    return { first = result_from.getValue(), last = result_to.getValue(), link = sLink,
        extra = draws.getValue() }
end

function removeResult()
    local picker = Interface.findWindow("pf1ad_pick_link", "")
    if picker then picker.close() end
    close()
end
