-- Work on detached drafts. The native picker and Roll & Link editor modify
-- just the selected row. Closing without Save never rewrites the source.
local node,kind,stage,rows,choices,selected
local current
local function text(button,value)
    button.setText(value,value,value)
    button.setTooltipText(value)
end
local function store()
    if current and current.value=="affliction" then
        current.dc=dc.getValue()
        current.cost=cost.getValue()
    end
end
local function titleFor(row)
    if row.value=="affliction" then return "Affliction — "..(row.name or row.key or "Choose") end
    if row.value=="roll" then
        local config=PF1AutoDamageRoll.decode(row.roll or "")
        return "Roll & Link — "..(config and config.dice.text or "Choose")
    end
    for _,option in PF1AutoDamageRecords.ordered(choices[stage]) do
        if option.value==row.value then return option.label end
    end
    return "Missing action"
end
local function refresh()
    current=rows[stage][selected]
    local aff=current and current.value=="affliction"
    for _,v in PF1AutoDamageRecords.ordered({delivery,dc,dc_label,resource,cost,cost_label,consume}) do v.setVisible(not not aff) end
    save_success.setVisible(kind=="cast" and current~=nil)
    filter_attack.setVisible(kind=="npc" and current~=nil)
    edit_damage.setVisible(current~=nil and PF1AutoDamageRecords.linkedDamageRecord(node,current.value)~=nil)
    status.setValue("")
    if current then
        text(save_success,(current.onSaveSuccess and "[X]" or "[ ]").." Also on successful save")
        text(filter_attack,"For "..(current.attack or "all attacks"))
        if aff then
            text(delivery,"Deliver on "..(current.delivery or "injury"))
            text(resource,current.resourceName or "No resource")
            text(consume,"Spend on "..(current.consume or "delivery"))
            dc.setValue(tostring(current.dc or ""))
            cost.setValue(tostring(current.cost or 1))
            if not PF1AutoDamageLinks.manager() then status.setValue("Resource Manager v2 unavailable. Saved links will be retained.") end
        elseif stage=="after" then
            status.setValue("Positive applied damage required. Edit migrated conditions in Reactions.")
        end
    end
    entries.closeAll()
    for i,row in PF1AutoDamageRecords.ordered(rows[stage]) do
        local w=entries.createWindow()
        w.bind(i,(i==selected and "> " or "")..i..".  "..titleFor(row),row.disabled)
    end
    entries.applySort()
end
function selectStage(key)
    store()
    stage,selected=key,1
    text(hit,kind=="cast" and "After Cast" or kind=="effect" and "After Effect" or "On Hit")
    text(after,"After Damage")
    local down,up="pf1ad_dialog_button_pressed_frame","pf1ad_dialog_button_frame"
    hit.setFrame(key=="hit" and down or up)
    after.setFrame(key=="after" and down or up)
    refresh()
end
function loadLinks(source)
    node=source
    local records=PF1AutoDamageRecords
    kind=records.recordKind(node)
    local a,_,name=records.linkChoices(node)
    local b,_,other=records.afterDamageChoices(node)
    choices={hit=a,after=b}
    rows={}
    for key in pairs(choices) do rows[key]=PF1AutoDamageLinks.get(node,key) end
    subject.setValue(name or other or "")
    hit.setVisible(a~=nil)
    after.setVisible(b~=nil)
    selectStage(a and "hit" or "after")
end
function change(index,op)
    store()
    local items=rows[stage]
    if op=="add" then items[#items+1]={value="off"}; index=#items
    elseif op=="delete" then table.remove(items,index)
    elseif op=="toggle" then items[index].disabled=not items[index].disabled
    elseif op=="up" or op=="down" then
        local j=index+(op=="up" and -1 or 1)
        if items[j] then items[j],items[index]=items[index],items[j]; index=j end
    end
    selected=math.max(1,math.min(#items,index))
    refresh()
end
local function ready()
    if not current then change(1,"add") end
    store()
    return current
end
function chooseAction()
    local row=ready()
    PF1AutoDamage.chooseLink(choices[stage],function(item)
        row.value=item.value
        refresh()
    end)
end
function openRoll()
    local row=ready()
    local old=Interface.findWindow("pf1ad_roll_links","")
    if old then old.close() end
    local w=Interface.openWindow("pf1ad_roll_links","")
    if w then w.loadResults(node,stage,PF1AutoDamageRoll.decode(row.roll or ""),function(encoded)
        row.roll,row.value=encoded,"roll"
        refresh()
    end) end
end
function choose(key)
    local row=ready()
    PF1AutoDamageLinks.options(node,key,function(items)
        if not items or #items==0 then status.setValue("Resource Manager v2 unavailable or no choices for this actor."); return end
        PF1AutoDamage.chooseLink(items,function(item)
            if key=="catalog" then
                row.value,row.name,row.key="affliction",item.label,item.value
                row.delivery=item.injury and "injury" or stage=="after" and "damage"
                    or (kind=="cast" or kind=="effect") and "action" or "hit"
                row.injury=item.injury
            elseif key=="resource" then
                row.resource,row.resourceName=item.value,item.label
            else row.attack=item.value end
            refresh()
        end)
    end)
end
function cycle(key)
    if not current then return end
    store()
    if key=="delivery" then
        if current.injury then status.setValue("This catalog definition requires injury."); return end
        current.delivery=({hit="damage",damage="injury",injury="action",action="hit"})[current.delivery or "injury"]
    elseif key=="consume" then
        current.consume=({hit="injury",injury="delivery",delivery="hit"})[current.consume or "delivery"]
    else current.onSaveSuccess=not current.onSaveSuccess end
    refresh()
end
function saveLinks(edit)
    store()
    local ok,why=PF1AutoDamageLinks.save(node,rows)
    if not ok then status.setValue(why); return end
    local linked=edit and PF1AutoDamageRecords.linkedDamageRecord(node,current.value)
    close()
    if linked then PF1AutoDamage.editLink(linked) end
end
function onClose()
    for _,class in PF1AutoDamageRecords.ordered({"pf1ad_roll_links","pf1ad_pick_link"}) do
        local editor=Interface.findWindow(class,"")
        if editor then editor.close() end
    end
end
