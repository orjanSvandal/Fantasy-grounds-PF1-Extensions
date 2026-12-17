-- A list item can have the same display name as another action. Make those
-- labels unique in the UI and use the selected item, never its display name.
local tByLabel
local fnAccept

function loadChoices(heading, detail, help, items, selected, confirmLabel, onAccept)
    title.setValue(heading)
    subtitle.setValue(detail)
    hint.setValue(help)
    accept.setText(confirmLabel, confirmLabel, confirmLabel)
    fnAccept = onAccept
    tByLabel = {}
    local labels, current = {}, nil
    for _, item in ipairs(items) do
        local label = item.label
        local index = 2
        while tByLabel[label] do
            label = string.format("%s (%d)", item.label, index)
            index = index + 1
        end
        tByLabel[label] = item
        labels[#labels + 1] = label
        if selected and item.value == selected then current = label end
    end
    choice.addItems(labels)
    choice.setValue(current or (selected and "Choose a replacement" or labels[1]) or "")
end

function acceptChoice()
    local item = tByLabel and tByLabel[choice.getValue()]
    if not item or not fnAccept then return end
    local callback = fnAccept
    close()
    callback(item)
end
