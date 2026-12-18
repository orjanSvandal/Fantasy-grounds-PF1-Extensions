local accept
function loadOptions(title,items,callback,filter)
    accept=nil
    matches.closeAll()
    search.setValue("")
    caption.setValue(title)
    side.setVisible(filter~=nil)
    if filter then side.setValue(filter) end
    table.sort(items,function(a,b) return a.label<b.label end)
    for _,item in ipairs(items) do
        local row=matches.createWindow()
        row.item=item
        row.select.setText(item.label)
        row.select.setTooltipText(item.label.."  "..(item.value or ""))
    end
    accept=callback
    refresh()
    search.setFocus()
end
function matchesFilter(item)
    if not item or not accept then return true end
    local kind=side.getValue()
    return (not item.side or kind=="" or item.side==kind) and item.label:lower():find(search.getValue():lower(),1,true)~=nil
end
function refresh()
    if accept then
        matches.applyFilter(true)
        status.setValue(#matches.getWindows(true).." matches")
    end
end
function pick(item)
    local callback=accept
    close()
    callback(item)
end
