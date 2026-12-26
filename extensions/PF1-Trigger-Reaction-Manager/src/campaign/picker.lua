local accept,showTiming
function loadOptions(title,items,callback,filter)
    accept=nil
    matches.closeAll()
    search.setValue("")
    caption.setValue(title)
    showTiming=items[1] and items[1].flow~=nil or false
    flowheader.setVisible(showTiming)
    side.setVisible(filter~=nil)
    if filter then side.setValue(filter) end
    table.sort(items,function(a,b) return (a.sort or a.label)<(b.sort or b.label) end)
    for _,item in TRSpace.ordered(items) do
        local row=matches.createWindow()
        row.item=item
        row.select.setVisible(not showTiming)
        row.timing.setVisible(showTiming)
        row.flow.setVisible(showTiming)
        local button=showTiming and row.timing or row.select
        button.setText(item.label)
        button.setTooltipText(item.label.."  "..(item.flow or item.value or ""))
        if showTiming then row.flow.setValue(item.flow) end
    end
    accept=callback
    refresh()
    search.setFocus()
end
function matchesFilter(item)
    if not item or not accept then return true end
    local kind=side.getValue()
    local text=item.label.." "..(item.search or "")
    return (not item.side or kind=="" or item.side==kind) and text:lower():find(search.getValue():lower(),1,true)~=nil
end
function refresh()
    if accept then
        matches.applyFilter(true)
        status.setValue(showTiming and "Choose one trigger. The right column shows what the action does."
            or #matches.getWindows(true).." matches")
    end
end
function pick(item)
    local callback=accept
    close()
    callback(item)
end
