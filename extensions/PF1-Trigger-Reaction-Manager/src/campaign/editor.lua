local function choose(title,items,fn,filter)
    local w=Interface.openWindow("pf1tr_picker","")
    w.loadOptions(title,items,fn,filter)
end
local function set(field,value)
    DB.setValue(getDatabaseNode(),field,"string",value)
end
local function actions(r,producerOnly)
    local items,seen={},{}
    if not PF1AutoDamageRecords or not PF1AutoDamageRecords.listActions then return items end
    local function add(path)
        if not path or path=="" or seen[path] then return end
        seen[path]=true
        local actor=ActorManager.resolveActor(path)
        if not actor or not (Session.IsHost or ActorManager.isOwner(actor)) then return end
        if producerOnly and path~=TRManager.executor(r) then return end
        local relationship=TRRecords.relation(r.owner,path) or "other"
        for _,choice in TRSpace.ordered(PF1AutoDamageRecords.listActions(actor)) do
            if choice.value~="off" and (not producerOnly or choice.value:find("^%a+:")) then
                local text=ActorManager.getDisplayName(actor).."   /   "..choice.label
                items[#items+1]={label=text,side=relationship,actor=path,value=choice.value}
            end
        end
    end
    if producerOnly then add(TRManager.executor(r)); return items end
    add(r.owner)
    for _,node in pairs(CombatManager.getCombatantNodes()) do add(TRRecords.owner(node)) end
    return items
end
local function beforeResult(phase)
    return phase=="before" or phase=="beforeRoll"
end
local function initialize(control,values,default)
    local s=table.concat(values,"|")
    control.initialize(s,s,default)
    control.refreshSourceData()
    control.refreshDisplay()
end
local ready=false
local selectors={ranks="Select stat",ability="Select ability",caster="Select class"}
local function showRange(r)
    local label=selectors[r.range]
    local limited=r.range~="unlimited" and r.range~="reach"
    baselabel.setVisible(limited)
    base.setVisible(limited)
    ratelabel.setVisible(limited and r.range~="static")
    rate.setVisible(limited and r.range~="static")
    statisticbutton.setVisible(label~=nil)
    statname.setVisible(label~=nil)
    if not label then return end
    statisticbutton.setText(label)
    local text=r.stat
    if text=="" then text="Choose a value"
    elseif r.range=="ability" then text=text:gsub("^%l",string.upper)
    elseif r.range=="caster" then
        local cls=DB.findNode(r.owner.."."..text)
        text=cls and DB.getValue(cls,"label","Class").." (CL "..DB.getValue(cls,"cl",0)..")" or "Missing class"
    end
    statname.setValue(text)
    statname.setTooltipText(text.."  "..r.stat)
end
function refreshRange()
    if ready then showRange(TRRecords.readReaction(getDatabaseNode())) end
end
local function showResults(r)
    local phases=PF1TR.catalog[r.event]
    local ops=phases and phases[r.phase]
    local allow=not r.external and (r.event=="attack" and r.phase=="before" or type(ops)=="table" and next(ops)~=nil)
    resultlabels.setVisible(allow)
    mode.setVisible(allow)
    local conditional=allow and r.mode=="conditional"
    for _,control in TRSpace.ordered({passlabel,faillabel,pass,fail}) do control.setVisible(conditional) end
    local linked=allow and r.mode~="none" and r.link~=""
    producer.setVisible(linked)
    producername.setVisible(linked)
end
function refreshResults()
    if ready then showResults(TRRecords.readReaction(getDatabaseNode())) end
end
function refresh()
    local r=TRRecords.readReaction(getDatabaseNode())
    local phases=PF1TR.catalog[r.event]
    local ops=phases and phases[r.phase]
    local options={}
    if type(ops)=="table" then for op in pairs(ops) do options[#options+1]=op end end
    table.sort(options)
    local defense=r.event=="attack" and r.phase=="before"
    local allow=#options>0
    ready=false
    local state=r.event=="state"
    local named=state and r.category=="condition"
    propertylabel.setVisible(named)
    property.setVisible(named)
    local alternate=r.destination=="otherReach" or state and r.phase=="after" and TRSpace.canSelectOther()
    TRSpace.rolePicker(destination,getDatabaseNode(),"destination","Event source",
        "Reaction owner|Event target|Original targets|No target|Manual CT selection"..(alternate and "|Other enemy in reach" or ""),
        "owner|target|original|none|manual"..(alternate and "|otherReach" or ""))
    mode.initialize(state and "Conditional" or defense and "Raise AC to check" or "Replace result|Conditional",
        state and "conditional" or defense and "defense" or "replace|conditional","Do not modify")
    mode.refreshSourceData()
    mode.refreshDisplay()
    local label,flow=TRNative.triggerLabel(r.event,r.phase,ops)
    if state then
        label=TRState.title(r)
        flow=r.phase=="before" and "Proposed change. Waits before commit." or "Committed change. Only cooperating producers wait."
        flow=flow.." Source is responsible if known. Target is affected."
    end
    if sourcelabel then
        sourcelabel.setValue(state and "Responsible" or "Event source")
        targetlabel.setValue(state and "Affected" or "Event target")
        conditionhint.setValue(state and "All required. Power Words State uses BEFORE and "..(r.phase=="before" and "PROPOSED" or "AFTER").."."
            or "All rows required   /   Subject, condition and value (e.g. Ride>=5)")
    end
    selected.setValue(label)
    selected.setTooltipText(label.."   /   "..flow)
    showResults(r)
    showRange(r)
    origlabel.setVisible(not beforeResult(r.phase) and (r.event=="attack" or r.event=="cmb" or r.event=="manual" or r.event=="save"))
    initialize(pass,options,"Unchanged")
    initialize(fail,options,"Unchanged")
    local results={}
    if r.event=="attack" or r.event=="cmb" or r.event=="manual" then results={"hit","miss"} end
    if r.event=="save" or r.event=="manual" then results[#results+1]="success"; results[#results+1]="failure" end
    if beforeResult(r.phase) and not defense then results={} end
    outcome.setVisible(#results>0)
    original.setVisible(#results>0 and not defense)
    if r.phase=="preliminary" and r.event=="attack" then
        outcome.initialize("Hit|Miss|Always","hit|miss|always","Any result")
        outcome.refreshSourceData()
        outcome.refreshDisplay()
    else initialize(outcome,results,(defense or r.event=="cmb") and "Always" or "Any result") end
    ready=true
    local link=r.link~="" and r.link or "Manual"
    local value=r.producer~="" and r.producer or "Linked record"
    eventbutton.setVisible(not r.afterrecord)
    actionbutton.setVisible(not r.afterrecord)
    targeting.setVisible(not r.afterrecord)
    destination.setVisible(not r.afterrecord)
    if r.external then
        local x=r.external
        link="Linked Action — "..x.label
        source.setVisible(false)
        sourcelabel.setValue("Source: Self")
        destination.setVisible(false)
        targeting.setValue("Event target")
        actionbutton.setVisible(false)
        eventbutton.setVisible(x.stage=="damage")
        original.setVisible(false)
        origlabel.setVisible(false)
        outcome.setVisible(false)
        local timing=x.stage=="hit" and "Hit only / before chat" or x.stage=="cast" and "After Cast / per target" or label
        selected.setValue(timing)
        selected.setTooltipText(timing.."   /   "..x.origin)
        if x.stage=="damage" then
            conditionhint.setValue(r.phase=="final" and "Power Words State: [ACTION.DAMAGEAPPLIED] and [AFTER.T.HP]"
                or "Applied damage and AFTER values require After resolution.")
        end
        if r.draft then
            done.setText("Save","Save","Save")
            cancelnew.setVisible(true)
        end
    elseif r.afterrecord then link="After Damage link / "..r.afterrecord
    elseif r.link=="@attack" then link="Repeat source weapon attack"
    elseif r.link~="" then
        for _,item in TRSpace.ordered(actions(r,true)) do
            if item.value==r.producer then value=item.label end
            if item.value==r.link then link=item.label end
        end
    end
    linkname.setValue(link)
    linkname.setTooltipText(link)
    producername.setValue(value)
    producername.setTooltipText(value)
    notice.setValue(TRManager.unavailable(r) or (r.external and "Runs this link for the current event target." or defense and "Decision before comparison. Use one linked check for AC." or allow and "Override requires one designated verdict" or "No outcome changes for this phase"))
end
function refreshProperty()
    if ready then refresh() end
end
function onInit()
    local node=getDatabaseNode()
    TRSpace.rolePicker(source,node,"source","All","Self|Ally|Enemy","self|ally|enemy","source")
    TRSpace.rolePicker(target,node,"target","All","Self|Ally|Enemy","self|ally|enemy","target")
    TRSpace.rolePicker(endpoint,node,"endpoint","Source","Target|Location","target|location")

    ready=true
    refresh()
end
-- Always is the existing blind gate. Keep legacy unrestricted preliminary
-- rows at their original timing until the user explicitly chooses Always.
function changeOutcome(value)
    if not ready then return end
    local r=TRRecords.readReaction(getDatabaseNode())
    if r.external or r.event~="attack" then return end
    if r.phase=="preliminary" and value=="always" or
        r.phase=="before" and (value=="hit" or value=="miss") then
        ready=false
        set("phase",value=="always" and "before" or "preliminary")
        set("outcome",value=="always" and "" or value)
        set("mode","")
        refresh()
    end
end
function finishEdit()
    local n=getDatabaseNode()
    if DB.getPath(n):find("%.pf1trdraft%.") then
        local id,why=TRExternal.save(n)
        if not id then return TRManager.report(why) end
    end
    close()
end
function onClose()
    local n=getDatabaseNode()
    if n and DB.getPath(n):find("%.pf1trdraft%.") then DB.deleteNode(n) end
end
function triggerPicker()
    local r=TRRecords.readReaction(getDatabaseNode())
    if r.external then
        if r.external.stage~="damage" then return end
        local timings={}
        for _,phase in TRSpace.ordered({"before","apply","final"}) do
            local label=TRNative.triggerLabel("damage",phase)
            timings[#timings+1]={label=label,phase=phase,flow="Linked action",sort=tostring(#timings)}
        end
        return choose("Damage timing",timings,function(item) set("phase",item.phase); refresh() end)
    end
    local rows=TRState.options()
    for kind,phases in pairs(PF1TR.catalog) do
        for phase,ops in pairs(kind~="state" and phases or {}) do
            local label,flow,sort=TRNative.triggerLabel(kind,phase,ops)
            local legacy=type(ops)=="table" and "pauses" or "notification"
            rows[#rows+1]={label=label,event=kind,phase=phase,flow=flow,sort=sort,
                search=kind.." / "..phase.." "..kind.." "..phase.." "..legacy.." "..flow}
        end
    end
    choose("Choose when to react",rows,function(item)
        ready=false
        local old=TRRecords.readReaction(getDatabaseNode())
        set("category",item.category or "")
        set("property",item.property or "")
        if item.event~="state" or item.phase~="after" then
            if old.link=="@attack" then set("link","") end
            if old.destination=="otherReach" then set("destination","") end
        end
        set("event",item.event)
        set("phase",item.phase)
        for _,k in TRSpace.ordered({"pass","fail","mode","outcome"}) do set(k,"") end
        refresh()
    end)
end
function selectAction(output)
    local r=TRRecords.readReaction(getDatabaseNode())
    local rows=actions(r,output)
    table.insert(rows,{label=output and "Use linked record" or "Manual resolution",actor=r.owner,value=""})
    if not output and r.event=="state" and r.phase=="after" and TRState.canRepeat() then
        rows[#rows+1]={label="Repeat source weapon attack",actor=r.owner,value="@attack"}
    end
    local filter=r.target=="ally" and "ally" or ""
    if output or r.source=="enemy" or r.source=="self" then filter="" end
    choose(output and "Return verdict from" or "Action owner / linked action",rows,function(item)
        if output then set("producer",item.value)
        else
            set("link",item.value)
            set("executor",item.actor~=r.owner and item.actor or "")
            set("producer","")
        end
        refresh()
    end,filter)
end
function addCondition()
    local r=TRRecords.readReaction(getDatabaseNode())
    local rows={}
    for k,def in pairs(PF1TR.conditions) do
        local outcomeField=k=="result" or k=="originalResult"
        if (not def.events or def.events[r.event] or r.external and k=="powerwords_state" and TRState.hasHistory()) and (not outcomeField or not beforeResult(r.phase) and outcome.isVisible())
            and (not TRState.factLabels()[k] or k=="mechanism" or TRState.hasProducer())
            and (not def.available or def.available())
            and not (k=="critical" and beforeResult(r.phase)) then
            rows[#rows+1]={label=def.label or k,value=k}
        end
    end
    choose("Add condition",rows,function(item)
        local def=PF1TR.conditions[item.value]
        if not def or (def.available and not def.available()) then
            return TRManager.report(item.label.." unavailable")
        end
        local node=DB.createChild(DB.createChild(getDatabaseNode(),"conditions"))
        DB.setValue(node,"kind","string",item.value)
    end)
end
function statistic()
    local r=TRRecords.readReaction(getDatabaseNode())
    local rows={}
    local title
    if r.range=="ability" then
        title="Choose an ability modifier"
        for index,key in TRSpace.ordered(DataCommon.abilities) do
            local bonus=TRSpace.abilityModifier(r.owner,key)
            local value=bonus and string.format("%+d",bonus) or "unavailable"
            local name=key:gsub("^%l",string.upper)
            rows[#rows+1]={label=name.."  ("..value..")",value=key,sort=index,
                search=DataCommon.ability_ltos[key]}
        end
    elseif r.range=="caster" then
        title="Choose a spellcasting class"
        for _,node in TRSpace.ordered(DB.getChildList(r.owner..".spellset") or {}) do
            local path="spellset."..DB.getName(node)
            rows[#rows+1]={label=DB.getValue(node,"label","Class").."   CL "..DB.getValue(node,"cl",0).." / "..path,value=path}
        end
    elseif r.range=="ranks" then
        title="Choose a skill for its ranks"
        for _,node in TRSpace.ordered(DB.getChildList(r.owner..".skilllist") or {}) do
            local text=DB.getValue(node,"label","")
            local sub=DB.getValue(node,"sublabel","")
            if sub~="" then text=text.." ("..sub..")" end
            rows[#rows+1]={label=text,value=text}
        end
    else return end
    choose(title,rows,function(item)
        set("stat_"..r.range,item.value)
        refreshRange()
    end)
end
