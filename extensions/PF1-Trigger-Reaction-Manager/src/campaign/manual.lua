local current
function setData(data)
    current=data
    refresh(data.key)
end
function refresh(key)
    if not current or current.key~=key then return end
    local data=TRPrompt.manualInfo(current.id,key)
    if not data then current=nil; close(); return end
    heading.setValue("Manual reaction   /   "..current.id)
    subject.setValue(data.title)
    subject.setTooltipText(data.title)
    summary.setValue(data.summary)
    hint.setValue(data.hint)
    start.setVisible(not data.started)
    skip.setVisible(not data.started)
    proceed.setVisible(data.started==true)
    for action,button in pairs({success=success,failure=failure,hit=hit,miss=miss}) do
        button.setVisible(data.started==true and data.options[action]==true)
    end
end
function submit(action)
    if not current then return end
    TRManager.manualAction(current.id,current.key,action)
end
function onClose()
    local data=current
    current=nil
    if data then TRManager.manualAction(data.id,data.key,"skip") end
end
