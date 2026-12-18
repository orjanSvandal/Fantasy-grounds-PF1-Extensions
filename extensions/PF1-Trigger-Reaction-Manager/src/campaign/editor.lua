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
        for _,choice in ipairs(PF1AutoDamageRecords.listActions(actor)) do
            if choice.value~="off" and (not producerOnly or choice.value:find("^%a+:")) then
                local text=ActorManager.getDisplayName(actor).."   /   "..choice.label
                items[#items+1]={label=text,side=relationship,actor=path,value=choice.value}
            end
        end
    end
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
function refresh()
    local r=TRRecords.readReaction(getDatabaseNode())
    selected.setValue(r.event.." / "..r.phase)
    local phases=PF1TR.catalog[r.event]
    local ops=phases and phases[r.phase]
    local options={}
    if type(ops)=="table" then for op in pairs(ops) do options[#options+1]=op end end
    table.sort(options)
    local allow=#options>0
    resultlabels.setVisible(allow)
    origlabel.setVisible(not beforeResult(r.phase) and (r.event=="attack" or r.event=="cmb" or r.event=="manual" or r.event=="save"))
    for _,control in ipairs({mode,pass,fail,producer,producername}) do control.setVisible(allow) end
    initialize(pass,options,"Unchanged")
    initialize(fail,options,"Unchanged")
    local results={}
    if r.event=="attack" or r.event=="cmb" or r.event=="manual" then results={"hit","miss"} end
    if r.event=="save" or r.event=="manual" then results[#results+1]="success"; results[#results+1]="failure" end
    if beforeResult(r.phase) then results={} end
    outcome.setVisible(#results>0)
    original.setVisible(#results>0)
    initialize(outcome,results,"Any result")
    local link=r.link~="" and r.link or "Manual"
    local value=r.producer~="" and r.producer or "Linked record"
    if r.link~="" then
        for _,item in ipairs(actions(r,true)) do
            if item.value==r.producer then value=item.label end
            if item.value==r.link then link=item.label end
        end
    end
    linkname.setValue(link)
    linkname.setTooltipText(link)
    producername.setValue(value)
    producername.setTooltipText(value)
    notice.setValue(TRManager.unavailable(r) or (allow and "Override requires one designated verdict" or "No outcome changes for this phase"))
end
function onInit() refresh() end
function triggerPicker()
    local rows={}
    for kind,phases in pairs(PF1TR.catalog) do
        for phase,ops in pairs(phases) do
            local note=type(ops)=="table" and "   (pauses)" or "   (notification)"
            if phase=="before" and type(ops)=="table" then note="   (pauses after dice, before chat)" end
            if kind=="movement" and phase=="leave" then note="   (pauses executor moves only)" end
            rows[#rows+1]={label=kind.."   /   "..phase..note,event=kind,phase=phase}
        end
    end
    choose("Choose trigger",rows,function(item)
        set("event",item.event)
        set("phase",item.phase)
        for _,k in ipairs({"pass","fail","mode","outcome"}) do set(k,"") end
        refresh()
    end)
end
function selectAction(output)
    local r=TRRecords.readReaction(getDatabaseNode())
    local rows=actions(r,output)
    table.insert(rows,{label=output and "Use linked record" or "Manual resolution",actor=r.owner,value=""})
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
        if (not def.events or def.events[r.event]) and (not outcomeField or outcome.isVisible())
            and not (k=="critical" and beforeResult(r.phase)) then
            rows[#rows+1]={label=def.label or k,value=k}
        end
    end
    choose("Add condition",rows,function(item)
        local node=DB.createChild(DB.createChild(getDatabaseNode(),"conditions"))
        DB.setValue(node,"kind","string",item.value)
    end)
end
function statistic()
    local r=TRRecords.readReaction(getDatabaseNode())
    local rows={}
    if r.range=="caster" then
        for _,node in ipairs(DB.getChildList(r.owner..".spellset") or {}) do
            local path="spellset."..DB.getName(node)
            rows[#rows+1]={label=DB.getValue(node,"label","Class").."   CL "..DB.getValue(node,"cl",0).." / "..path,value=path}
        end
    else
        for _,node in ipairs(DB.getChildList(r.owner..".skilllist") or {}) do
            local text=DB.getValue(node,"label","")
            local sub=DB.getValue(node,"sublabel","")
            if sub~="" then text=text.." ("..sub..")" end
            rows[#rows+1]={label=text,value=text}
        end
    end
    choose("Caster row or skill",rows,function(item) set("stat",item.value) end)
end
