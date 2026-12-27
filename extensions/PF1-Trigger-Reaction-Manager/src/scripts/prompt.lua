local routes,closed={},{}
local closedOrder,slot={},0
local message="pf1tr_prompt_v1"
local function preference(r,user)
    return "pf1trdata.choices."..TRRecords.key(user).."."..TRRecords.key(r.id)
end
function save(r,user,yes)
    DB.setValue(preference(r,user),"number",yes and 1 or 0)
end
function user(r)
    if not r.owner:match("^charsheet%.") then return "" end
    local who=DB.getOwner(DB.findNode(r.owner))
    if who and PF1TR.api and PF1TR.api.isAway(who) then return who end
    for _,name in TRSpace.ordered(User.getActiveUsers() or {}) do if name==who then return name end end
    return ""
end
local function display(data)
    DialogManager.openDialog("pf1tr_prompt",data)
end
local function dismiss(key)
    slot=slot%512+1
    if closedOrder[slot] then closed[closedOrder[slot]]=nil end
    closedOrder[slot],closed[key]=key,true
    local w=Interface.findWindow("pf1tr_prompt","")
    if w and w.dismiss then w.dismiss(key) end
end
function isClosed(key) return closed[key] end
function close(key)
    local route=routes[key]
    routes[key]=nil
    if route then
        if route.mail then
            local node=DB.findNode(route.mail)
            if node then DB.deleteNode(node) end
            Comm.deliverOOBMessage({type=message,closed=key},route.user)
        end
        dismiss(key)
    end
end
local function summary(e,gm)
    local label=TRNative.triggerLabel(e.event,e.phase)
    if e.event=="state" and gm then label=label.." / "..e.category end
    local state=e.continue and "Action paused" or (e.phase=="final" and "Already resolved" or "Action continues")
    local fields={label,state}
    local visible=gm or (not e.secret and ActionsManager.getShowResultToPlayer(e.source,e.target)
        and (not e.source or ActorManager.isVisible(e.source)) and (not e.target or ActorManager.isVisible(e.target)))
    if visible then
        for _,key in TRSpace.ordered({"source","target"}) do
            if e[key] then fields[#fields+1]=key.." "..ActorManager.getDisplayName(e[key]) end
        end
        if e.phase~="before" and (gm or not OptionsManager.isOption("REVL","off")) then
            if e.total then fields[#fields+1]="total "..e.total end
            if e.result then fields[#fields+1]=e.result:upper() end
        end
        if gm and e.defense then fields[#fields+1]="defence/DC "..e.defense end
    end
    return table.concat(fields,"  |  ")
end
local function model(e,p,gm)
    local data={key=p.key,id=e.id,summary=summary(e,gm),rows={}}
    for _,r in TRSpace.ordered(p.rows) do
        local _,cost=PF1TR.api.usage(r,e)
        local ids=p.alternates and p.alternates[r.id]
        local names
        if ids then
            names={}
            for i,id in TRSpace.ordered(ids) do
                local name=TRSpace.visibleTarget(id) and ActorManager.getDisplayName(id)
                names[i]=name and name~="" and name or "Unavailable"
            end
        end
        data.rows[#data.rows+1]={id=r.id,name=r.name,description=r.description,cost=cost,targets=names,
            yes=DB.getValue(preference(r,p.user),0)==1}
    end
    return data
end
function offer(e,p)
    routes[p.key]=p
    p.id=e.id
    if p.user=="" then return display(model(e,p,true)) end
    -- OOB messages have no authenticated sender parameter. Only the owner
    -- of a fresh host-created mailbox can write a reply accepted by the GM.
    local box=DB.createChild(DB.createNode("pf1trmail"))
    p.mail=DB.getPath(box)
    DB.setValue(box,"reply","string","")
    DB.setOwner(box,p.user)
    local data=model(e,p,false)
    data.mail=p.mail
    Comm.deliverOOBMessage({type=message,data=Utility.encodeJSON(data)},p.user)
end
function inspect(id)
    local e=PF1TR.api.context(id)
    if not e then return end
    if e.job and e.job.manual and not e.job.returned then openManual(e,e.job) end
    for _,p in pairs(e.prompts) do display(model(e,p,true)) end
end
function choose(data,choices,persist,targets)
    if Session.IsHost then
        return PF1TR.api.answer(data.id,data.key,"",choices,persist,true,targets)
    end
    if not data.mail or not data.mail:match("^pf1trmail%.id%-%d+$") or not DB.findNode(data.mail) or not DB.isOwner(DB.findNode(data.mail)) then
        TRManager.report("Decision mailbox unavailable. Ask the GM to inspect "..data.id)
        return false
    end
    DB.setValue(data.mail..".reply","string",Utility.encodeJSON({key=data.key,choices=choices,save=persist,targets=targets}))
    return true
end
local function receive(node)
    local text=DB.getValue(node)
    if type(text)~="string" or text=="" then return end
    local ok,msg=pcall(Utility.decodeJSON,text)
    if not ok or type(msg)~="table" or type(msg.choices)~="table" then return end
    local p=routes[msg.key]
    local parent=DB.getParent(node)
    if not p or p.mail~=DB.getPath(parent) or DB.getOwner(parent)~=p.user then return end
    PF1TR.api.answer(p.id,p.key,p.user,msg.choices,msg.save==true,false,msg.targets)
end
function install()
    if Session.IsHost then
        for _,node in TRSpace.ordered(DB.getChildList("pf1trmail") or {}) do DB.deleteNode(node) end
        DB.addHandler("pf1trmail.*.reply","onUpdate",receive)
    else
        OOBManager.registerOOBMsgHandler(message,function(msg)
            if msg.closed then dismiss(msg.closed); return end
            local ok,data=pcall(Utility.decodeJSON,msg.data)
            if ok and type(data)=="table" and data.key and type(data.rows)=="table" then display(data) end
        end)
    end
end

-- Manual results stay on the host. Queue IDs only, so a stale dialog
-- cannot submit for a later job on the same suspended action.
local manualQueue={}
function openManual(e,job)
    if not Session.IsHost or manualQueue[job.key] then return end
    if DialogManager and DialogManager.openDialog then
        manualQueue[job.key]=true
        local ok,err=pcall(DialogManager.openDialog,"pf1tr_manual",{id=e.id,key=job.key})
        if ok then return end
        manualQueue[job.key]=nil
        TRManager.report(err)
    end
    TRManager.report(e.id.." "..(job.r.name or job.r.id).." | "..job.reason..". "..
        (job.started and "" or "GM /trbegin "..e.id.." then ").."/trresult "..e.id.." unchanged|success|failure|hit|miss")
end
function manualInfo(id,key)
    local api=Session.IsHost and PF1TR.api
    local e=api and api.context(id)
    local j=e and e.job
    if not j or not j.manual or j.key~=key or j.returned then return end
    local r=j.r
    local ops=api.events[e.event][e.phase]
    local options={}
    if e.continue and type(ops)=="table" and next(ops) then
        if r.mode=="conditional" then options={success=true,failure=true}
        elseif r.mode=="replace" then options=ops end
    end
    local cost=(r.costs.aoo or 0)>0 and (j.started and "1 AoO spent. " or "Costs 1 AoO. ") or ""
    local hint="Resolve the reaction manually, then continue."
    if next(options) then hint="Resolve the reaction manually and select the outcome, or continue unchanged." end
    return {title=(r.name or r.id).."   /   "..ActorManager.getDisplayName(r.owner),
        summary=summary(e,true),started=j.started,options=options,
        hint=cost..(j.started and hint
            or j.reason..". Start to spend the use, or skip without spending.")}
end
function refreshManual(key)
    local w=Interface and Interface.findWindow("pf1tr_manual","")
    if w and w.refresh then w.refresh(key) end
end
function closeManual(key)
    manualQueue[key]=nil
    refreshManual(key)
end
