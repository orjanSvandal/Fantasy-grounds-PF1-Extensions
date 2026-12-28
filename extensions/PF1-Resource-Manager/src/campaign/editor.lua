local owner,id,confirm
function addRule(rule)
    local w=rules.createWindow()
    w.event.setValue(rule and rule.event or "manual")
    w.amount.setValue(tostring(rule and rule.amount or ""))
end
function setData(data)
    owner=data.owner
    local r=data.row or {}
    id=r.id
    confirm=false
    heading.setValue(id and "Edit resource  /  "..id or "New resource")
    title.setValue(r.name or "")
    maximum.setValue(tostring(r.maximum or 1))
    minimum.setValue(tostring(r.minimum or 0))
    initial.setValue(tostring(r.initial or ""))
    description.setValue(r.description or "")
    boxes.setValue(r.boxes and 1 or 0)
    remove.setVisible(id~=nil)
    applyvalue.setVisible(id~=nil)
    current.setVisible(id~=nil)
    current.setValue(tostring(r.current or ""))
    for _,rule in RMStore.ordered(r.rules or {}) do addRule(rule) end
end
local function submit(q)
    q.id=id
    RMBridge.send(owner,q,function(r) if r.ok then close() end end)
end
function save()
    local spec={name=title.getValue(),minimum=minimum.getValue(),maximum=maximum.getValue(),
        description=description.getValue(),boxes=boxes.getValue()==1,rules={}}
    if initial.getValue()~="" then spec.initial=initial.getValue() end
    for _,w in RMStore.ordered(rules.getWindows()) do
        spec.rules[#spec.rules+1]={event=w.event.getValue(),amount=w.amount.getValue()}
    end
    submit({cmd="save",spec=spec})
end
function erase()
    if confirm then submit({cmd="delete"})
    else confirm=true; remove.setText("Confirm") end
end
function assign() submit({cmd="set",value=current.getValue()}) end
