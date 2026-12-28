-- One page per selected record. Navigation saves edits before changing
-- records. Keep references by DB node even when the display order changes.
local sheet,actor,level,selected,inputs,action
local groups={"pf1ad_routines","components","damageactions"}
local titles={"Routine","Attack","Damage"}
local switches={"inherit","on","off"}
local roles={"inherit","mainhand","offhand","primary","secondary"}
local function node() return selected[level] end
local function list()
    local rows=PF1AutoDamageBuilder.rows(selected[level-1],groups[level])
    if level==1 then
        for i=#rows,1,-1 do
            if DB.getValue(rows[i],"compact",0)==1 then table.remove(rows,i) end
        end
    end
    return rows
end
local function index(rows)
    for i=1,#rows do if DB.getPath(rows[i])==DB.getPath(node()) then return i end end
end
local function field(key,label,options,default)
    local w=fields.createWindow()
    w.setup(label,DB.getValue(node(),key,default or ""),options)
    inputs[#inputs+1]={key=key,control=w,options=options}
end

local function choose()
    local choices={}
    for _,item in PF1AutoDamageRecords.ordered(PF1AutoDamageRecords.listActions(actor)) do
        if level==2 and item.value:match("^attack:") or level==3 and not item.value:find(":") then
            choices[#choices+1]=item
        end
    end
    local current=node()
    PF1AutoDamage.chooseLink(choices,function(item)
        if current==node() then
            action=item.value
            actionbutton.setText(item.label)
            actionbutton.setTooltipText(item.label)
        end
    end)
end

local function display()
    fields.closeAll()
    inputs={}
    local current=node()
    local rows=list()
    local i=current and index(rows) or 0
    title.setValue("Full Attack Builder   /   "..titles[level].."  "..i.." of "..#rows)
    actionbutton.setVisible(current~=nil and level>1)
    deeper.setVisible(current~=nil and level<3)
    deeper.setText(level==1 and "Attacks" or "Damage rows")
    back.setVisible(level>1)
    if not current then status.setValue("Use Add to create a "..titles[level]:lower().."."); return end
    if level==1 then
        field("name","Routine name",nil,"Full Attack")
        field("full","Full Attack (eligible for Haste)",{"yes","no"})
        status.setValue("Use Attacks to edit this routine. Previous and Next switch saved routines. Navigation saves the current page.")
        return
    end
    action=DB.getValue(current,"action","")
    actionbutton.setText("Choose "..titles[level]:lower().." action")
    actionbutton.setTooltipText("Select a linked "..titles[level]:lower().." action")
    for _,item in PF1AutoDamageRecords.ordered(PF1AutoDamageRecords.listActions(actor)) do
        if item.value==action then actionbutton.setText(item.label)
            actionbutton.setTooltipText(item.label) end
    end
    field("count","Repetitions",nil,"1")
    field("modifier",level==2 and "Attack adjustment (also granted)" or "Damage adjustment",nil,"0")
    if level==2 then
        field("slot","Native slot (1 = highest)",{"1","2","3","4"})
        field("offset","Iterative offset (slot 1 only)",nil,"0")
        field("link","On Hit link mode",{"inherit","replace","disabled"})
        field("role","Weapon role",roles)
    else
        field("critical","Multiply on critical",{"on","off"})
        field("original","Original only (exclude grants)",{"off","on"})
        field("base","Base clause override")
    end
    field("ability","Ability multiplier override")
    if PF1AutoDamagePlayer.pf() then
        field("pamult","Power Attack multiplier override")
        field("pa","Power Attack applicable",switches)
        field("aim","Deadly Aim applicable",switches)
        field("precision","Precision allowed",switches)
        if level==2 then
            field("haste","Haste template",{"auto","template","exclude"})
            field("sneak","Automatic Sneak",switches)
            field("manual","Sneak opening override",{"inherit","force","skip"})
        end
    end
    status.setValue(level==2 and "Replace uses only the Damage rows. Inherit uses the existing On Hit link. Blank multipliers inherit. Use slot 1 with an offset OR a native iterative slot." or "Weapon actions support offensive adjustments. Spell damage uses its own native clauses and the flat adjustment.")
end

function loadSheet(owner,record)
    sheet,actor,level=owner,ActorManager.resolveActor(owner),1
    selected={[0]=owner}
    selected[1]=record or list()[1]
    display()
end

local function save()
    if DB.isReadOnly(sheet) then return false end
    if not node() then return true end
    for _,r in PF1AutoDamageRecords.ordered(inputs) do
        if not r.options and r.key~="name" and not PF1AutoDamagePlayer.valid(r.key,r.control.read()) then
            status.setValue("Invalid "..r.key..". Check the number and multiplier range.")
            return false
        end
    end
    if level>1 then DB.setValue(node(),"action","string",action) end
    for _,r in PF1AutoDamageRecords.ordered(inputs) do DB.setValue(node(),r.key,"string",r.control.read()) end
    return true
end

function navigate(op)
    if op=="pick" then return choose() end
    if not save() then return end
    local rows=list()
    local i=node() and index(rows)
    if op=="preview" or op=="run" then
        if not selected[1] then return end
        local steps,preview=PF1AutoDamageBuilder.compile(actor,selected[1])
        if not steps then return status.setValue(preview) end
        if op=="run" then
            local _,msg=PF1AutoDamageBuilder.request(sheet,selected[1])
            return status.setValue(msg)
        end
        local w=Interface.openWindow("pf1ad_summary","")
        if w then w.summary.setValue(DB.getValue(selected[1],"name","Routine").."  /  Before effects\n\n"..table.concat(preview,"\n\n")) end
        return status.setValue("Saved. Preview excludes active effects and target-specific modifiers.")
    elseif op=="back" then level=level-1
    elseif op=="deeper" and i then
        level=level+1
        selected[level]=list()[1]
    elseif op=="add" or op=="duplicate" and i then
        local parent=selected[level-1]
        local group=DB.getChild(parent,groups[level]) or DB.createChild(parent,groups[level])
        local new=DB.createChild(group)
        if op=="duplicate" then DB.copyNode(node(),new) end
        DB.setValue(new,"order","number",#rows+1)
        selected[level]=new
    elseif i and op=="remove" then
        DB.deleteNode(node())
        table.remove(rows,i)
        selected[level]=rows[i] or rows[i-1]
        for j=1,#rows do DB.setValue(rows[j],"order","number",j) end
    elseif i and (op=="up" or op=="down") then
        local j=i+(op=="up" and -1 or 1)
        if rows[j] then
            rows[i],rows[j]=rows[j],rows[i]
            for k=1,#rows do DB.setValue(rows[k],"order","number",k) end
        end
    elseif i and (op=="next" or op=="previous") then
        selected[level]=rows[(i-1+(op=="next" and 1 or -1))%#rows+1]
    end
    display()
end
