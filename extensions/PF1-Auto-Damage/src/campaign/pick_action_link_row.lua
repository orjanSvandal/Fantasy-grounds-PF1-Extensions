local rItem

function loadLink(item, label)
    rItem = item
    name_button.setText(label)
    name_button.setTooltipText(label)
    spell_level.setValue(item.level and ("Level " .. item.level) or "")
end

function getItem() return rItem end

function pickLink()
    windowlist.window.selectLink(rItem)
end
