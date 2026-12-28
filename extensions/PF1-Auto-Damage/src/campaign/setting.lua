local choices, index, picker
function setup(label,value,list,selectAction)
    choices,picker,index=list,selectAction,1
    caption.setValue(label)
    local button=list~=nil or picker~=nil
    entry.setVisible(not button)
    option.setVisible(button)
    if list then
        for i=1,#list do if value==list[i] then index=i end end
        option.setText(list[index])
        option.setTooltipText(label.." — "..list[index])
    elseif picker then option.setText(value)
    else entry.setValue(value) end
end
function change()
    if picker then return picker() end
    index=index%#choices+1
    option.setText(choices[index])
    option.setTooltipText(caption.getValue().." — "..choices[index])
end
function read()
    return choices and choices[index] or entry.getValue()
end
