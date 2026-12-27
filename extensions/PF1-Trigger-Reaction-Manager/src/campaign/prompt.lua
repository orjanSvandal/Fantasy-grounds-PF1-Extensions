local current
function selectTarget(row,index,initial)
    row.selected=index
    local label=index=="ct" and "CT / map" or row.names[index]
    local text=label and "Target: "..label or "Choose one enemy"
    row.chosen.setValue(text)
    row.chosen.setTooltipText(text)
    if not initial then
        row.yes.setValue(1)
        summary.setValue(current.summary)
    end
    for _,option in TRSpace.ordered(row.targets.getWindows()) do
        option.pick.setText((option.index==index and "[Selected]  " or "")..option.label)
    end
end
function setData(data)
    if TRPrompt.isClosed(data.key) then close(); return end
    current=data
    summary.setValue(data.summary)
    for _,item in TRSpace.ordered(data.rows) do
        local row=choices.createWindow()
        row.reaction=item.id
        row.yes.setValue(item.yes and 1 or 0)
        row.title.setValue(item.name.."    "..item.cost)
        row.targets.setVisible(item.targets~=nil)
        row.targetscroll.setVisible(item.targets~=nil and #item.targets>2)
        row.chosen.setVisible(item.targets~=nil)
        row.ctpick.setVisible(item.targets~=nil)
        row.detail.setVisible(item.targets==nil)
        if item.targets then
            row.needsTarget=true
            for i,label in TRSpace.ordered(item.targets) do
                local option=row.targets.createWindow()
                option.index,option.label=i,label
                option.pick.setTooltipText(label)
            end
            row.names=item.targets
            selectTarget(row,#item.targets==1 and 1 or nil,true)
        else row.detail.setValue(item.description or "") end
    end
end
function dismiss(key)
    if current and current.key==key then current=nil; close() end
end
function submit(action)
    local data=current
    if not data then return end
    local selected,targets={},{}
    for _,row in TRSpace.ordered(choices.getWindows()) do
        if action=="reset" then row.yes.setValue(0) end
        selected[row.reaction]=action~="decline" and row.yes.getValue()==1
        if action=="confirm" and selected[row.reaction] and row.needsTarget then
            if not row.selected then
                summary.setValue("Choose an enemy for "..row.title.getValue().." before confirming.")
                return
            end
            targets[row.reaction]=row.selected
        end
    end
    local save=action=="save" or action=="reset"
    if not save then current=nil end
    local ok=TRPrompt.choose(data,selected,save,targets)
    if not save then
        if ok then close() else current=data end
    end
end
function onClose()
    local data=current
    current=nil
    if data then TRPrompt.choose(data,{},false) end
end
