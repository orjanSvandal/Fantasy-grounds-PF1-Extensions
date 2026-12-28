local row
function display(item)
    row=item.resource
    title.setValue(row.name)
    title.setTooltipText(row.description.."  ["..row.id.."]")
    local slots=item.ok and item.maximum-row.minimum or 0
    local boxes=row.boxes and slots>0 and slots<=8
    ticks.setVisible(boxes)
    if boxes then
        ticks.setMaxValue(slots)
        ticks.setCurrentValue(item.value-row.minimum)
    end
    amount.setVisible(not boxes)
    amount.setValue(item.ok and (item.value.." / "..item.maximum) or "Check formula")
    amount.setTooltipText(item.reason or ("Minimum "..row.minimum))
    manual.setVisible(false)
    for _,rule in RMStore.ordered(row.rules) do
        if rule.event=="manual" then manual.setVisible(true) end
    end
end
function step(cmd)
    RMBridge.send(row.owner,{cmd=cmd,id=row.id})
end
function edit() windowlist.window.edit(row) end
