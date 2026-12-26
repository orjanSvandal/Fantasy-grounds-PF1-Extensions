local current
function setData(data)
    if TRPrompt.isClosed(data.key) then close(); return end
    current=data
    summary.setValue(data.summary)
    for _,item in TRSpace.ordered(data.rows) do
        local row=choices.createWindow()
        row.reaction=item.id
        row.yes.setValue(item.yes and 1 or 0)
        row.title.setValue(item.name.."    "..item.cost)
        row.detail.setValue(item.description or "")
    end
end
function dismiss(key)
    if current and current.key==key then current=nil; close() end
end
function submit(action)
    local data=current
    if not data then return end
    local selected={}
    for _,row in TRSpace.ordered(choices.getWindows()) do
        if action=="reset" then row.yes.setValue(0) end
        selected[row.reaction]=action~="decline" and row.yes.getValue()==1
    end
    local save=action=="save" or action=="reset"
    if not save then current=nil end
    local ok=TRPrompt.choose(data,selected,save)
    if not save then
        if ok then close() else current=data end
    end
end
function onClose()
    local data=current
    current=nil
    if data then TRPrompt.choose(data,{},false) end
end
