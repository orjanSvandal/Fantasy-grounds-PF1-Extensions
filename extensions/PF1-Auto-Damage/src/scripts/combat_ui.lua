local ordered=ipairs or function(t) return PF1AutoDamageRecords.ordered(t) end
function text(button,value,hint)
    button.setText(value,value,value)
    button.setTooltipText(hint and value.." — "..hint or value)
end

function editEffect(node)
    -- CoreRPG selects power_action_editor_effect from the action type.
    if DB.getValue(node,"type","")~="effect" then
        if DB.isReadOnly(node) then return end
        DB.setValue(node,"type","string","effect")
    end
    local editor=Interface.openWindow("power_action_editor",node)
    local content=editor and (editor.content or editor.main)
    local view=content and content.subwindow
    -- The native caption normally comes from a parent spell record.
    if view and view.name then view.name.setValue(DB.getValue(node,"name","")) end
end

function edit(node)
    if DB.getValue(node,"compact",0)==1 then
        Interface.openWindow("pf1ad_compact",node)
    else
        local w=Interface.openWindow("pf1ad_builder","")
        if w then w.loadSheet(DB.getChild(node,"..."),node) end
    end
end

function add(sheet)
    if DB.isReadOnly(sheet) then return end
    local group=DB.getChild(sheet,"pf1ad_routines") or DB.createChild(sheet,"pf1ad_routines")
    local record=DB.createChild(group)
    DB.setValue(record,"compact","number",1)
    DB.setValue(record,"name","string","Full Attack")
    DB.setValue(record,"common","string","0")
    edit(record)
end

function run(record,target,selection)
    local ok,msg=PF1AutoDamageBuilder.request(DB.getChild(record,"..."),record,target,selection)
    if not ok then PF1AutoDamage.tell(msg) end
end

function addRow(record)
    local count=#DB.getChildList(record,"components")
    local rows=DB.getChild(record,"components") or DB.createChild(record,"components")
    local node=DB.createChild(rows)
    DB.setValue(node,"order","number",count+1)
    DB.setValue(node,"offset","string","0")
    DB.setValue(node,"haste","string",count==0 and "template" or "exclude")
    return node
end

function move(node,delta)
    local rows=PF1AutoDamageBuilder.rows(DB.getChild(node,"..."),"components")
    for i,v in ordered(rows) do
        if DB.getPath(v)==DB.getPath(node) then
            if delta==0 then table.remove(rows,i); DB.deleteNode(node)
            elseif rows[i+delta] then rows[i],rows[i+delta]=rows[i+delta],rows[i] end
            break
        end
    end
    for i,v in ordered(rows) do DB.setValue(v,"order","number",i) end
end

function selectHaste(node)
    local was=DB.getValue(node,"haste","")=="template"
    for _,v in ordered(DB.getChildList(DB.getChild(node,".."))) do
        DB.setValue(v,"haste","string","exclude")
    end
    if not was then DB.setValue(node,"haste","string","template") end
end

function multiplier(node,key,button,cycle)
    local weapon=key=="pf1ad_offense.offmult"
    local ranged=weapon and DB.getValue(node,"type",0)==1
    local title=weapon and (ranged and "Deadly Aim Multiplier" or "Power Attack Multiplier")
        or key=="ability" and "Ability multiplier" or "Offensive multiplier"
    local fallback=weapon and (ranged and "1" or DB.getValue(node,"pf1ad_offense.pamult","1")) or ""
    if weapon and fallback=="" then fallback="1" end
    local value=DB.getValue(node,key,fallback)
    local items=weapon and {"0","0.5","1","1.5","Custom"} or {"","0","0.5","1","1.5","Custom"}
    if cycle then
        local index=0
        for i,v in ordered(items) do if value==v then index=i end end
        value=index==0 and "Custom" or items[index%#items+1]
        if value=="Custom" then
            local w=Interface.openWindow("pf1ad_custom","")
            if w then w.setup(node,key,button) end
            return
        end
        DB.setValue(node,key,"string",value)
    end
    text(button,(weapon and title.."   " or "")..(value=="" and "Inherit" or value),title)
end

function pickWeapon(sheet,node,key,refresh)
    local items={}
    if key=="extra" then items[1]={label="None",value=""} end
    for _,item in PF1AutoDamageRecords.ordered(PF1AutoDamageRecords.listActions(ActorManager.resolveActor(sheet))) do
        if item.kind=="weapon" and (item.value:match("^attack:")~=nil)==(key=="action") then
            table.insert(items,item)
        end
    end
    PF1AutoDamage.chooseLink(items,function(item)
        DB.setValue(node,key,"string",item.value)
        refresh()
    end)
end
