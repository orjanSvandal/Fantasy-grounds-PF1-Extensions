-- Host-only inspector. Selection is explicit even for identically named NPCs.
local mode,actor,buttons,actions
local offset,total,size=0,0,30
local function add(text,kind,data)
    entries.createWindow().setup(text,{kind=kind,data=data})
end
local function show(text) status.setValue(text or "") end
local function button(i,label,fn)
    local b=buttons[i]
    b.setVisible(label~=nil)
    if label then b.setText(label) end
    actions[i]=fn
end
local function number() return assert(tonumber(value.getValue()),"Enter a number in Value") end
local function json() return assert(Utility.decodeJSON(definition.getValue()),"Invalid JSON") end
local function target() return assert(actor,"Choose a combatant first") end
local function bind(label,fn) return {label,fn} end
local function tools(list)
    for i=1,6 do
        local pair=list[i] or {}
        button(i,pair[1],pair[2])
    end
end
function filterCatalog()
    if mode=="definitions" then list("definitions") end
end
function page(direction)
    local start=offset+direction*size
    if start>=0 and start<total then
        offset=start
        tools({})
        definition.setValue("")
        value.setValue("")
        show("Select a catalog row.")
        list()
    end
end
local function catalog(rm)
    local result=rm.searchDefinitions(query.getValue(),offset,size)
    if not result.ok then show(result.reason); return end
    total=result.total
    if offset>0 and offset>=total then offset=0; return catalog(rm) end
    position.setValue(total==0 and "No matches" or ((offset+1).."-"..(offset+#result.rows).." / "..total))
    earlier.setVisible(offset>0)
    later.setVisible(offset+size<total)
    for _,r in RMStore.ordered(result.rows) do
        local dc=r.creature and r.creature.baseDC or r.baseDC
        local label=r.creature and (r.creature.name.." / "..r.name) or r.label
        add((r.manual and "Manual" or "Auto").."   "..label.."   "..r.kind.."   "..(r.method or "")
            ..(dc and "   DC "..dc or "").."   "..r.origin,mode,r)
    end
end
function list(tab)
    if tab then tools({}) end
    mode=tab or mode
    entries.closeAll()
    local rm=PF1ResourceManager
    local browsing=mode=="definitions"
    if tab then
        chosen.setVisible(not browsing)
        filterlabel.setVisible(browsing)
        query.setVisible(browsing)
        position.setVisible(browsing)
        earlier.setVisible(false)
        later.setVisible(false)
        jlabel.setValue(browsing and "Catalog reference / profile JSON" or "Definition (JSON)    /    Select a row to load its settings")
        if browsing then
            definition.setValue("")
            value.setValue("")
            offset=0
            show("Search by name, source, delivery, poison, disease, variant, standard, custom, manual or automated.")
        else show("") end
    end
    if browsing then return catalog(rm) end
    local state=rm.getAfflictions()
    if not state.ok then return end
    if mode=="actors" then
        for _,node in RMStore.ordered(DB.getChildList(DB.findNode("combattracker.list"))) do
            local path=DB.getPath(node)
            add(DB.getValue(node,"name","").."    "..path,mode,path)
        end
    elseif mode=="resources" then
        for owner in pairs(RMStore.all()) do
            for _,item in RMStore.ordered(rm.listResources(owner).resources) do
                local r=item.resource
                local count=item.ok and (item.value.." / "..item.maximum) or "Formula error"
                local due=r.deadline and ("   Recharge "..math.max(0,r.deadline.due-RMStore.extra().timeline.tick).." rounds") or ""
                add(r.name.."   "..count..due.."   "..owner.."   "..r.id,mode,r)
            end
        end
    elseif mode=="cases" then
        local t=RMStore.extra().timeline
        for _,c in pairs(t.finished or {}) do
            add("Checked this round   "..c.name.."   "..c.target.."   DC "..c.dc.."   "..c.status,"history",c)
        end
        for _,c in pairs(state.cases) do
            local label=c.profile.name.."   "..c.target.ct.."   DC "..c.dc
            if c.level then
                local when=c.level=="temporary" and ("   "..math.max(0,c.due-t.tick).." rounds") or ""
                add(c.level.."   "..label..when.."   from "..c.source.ct,"level",c)
            else
                local status=c.suspended and "Paused" or RMPoison.status(c,t) or ("due in "..(c.due-t.tick))
                add(status.."   "..label.."   doses "..c.doses.."   checks "..(c.remaining or "-")
                    .."   saves "..c.successes.."   streak "..c.streak,mode,c)
            end
        end
    else
        local w=state.pending
        if w then
            local task=w.drain and "installing levels" or w.items and ("component "..w.index) or ("save DC "..w.dc)
            add((w.ability or w.profile.name).."   "..w.target.ct.."   "..task.."   "..(w.review or "Awaiting result"),mode,w)
        end
        for _,q in RMStore.ordered(state.queue) do add((q.ability or q.profile.name).."   "..q.target.ct.."   Queued","queued",q) end
        for _,hold in RMStore.ordered(rm.listReservations().holds) do
            add("Reserved   "..hold.owner.."   "..hold.actionId.."   "..hold.id,"hold",hold)
        end
    end
end
function choose(row)
    local r,rm=row.data,PF1ResourceManager
    value.setValue("")
    show("")
    if row.kind=="actors" then
        actor=r
        chosen.setValue(DB.getValue(DB.findNode(r),"name","").."    "..actor)
        definition.setValue('{"key":"gm:uses","name":"Uses","maximum":3,"rules":[{"event":"long"}]}')
        tools({bind("Register",function()
            local p=json()
            local key=p.key
            p.key=nil
            return rm.registerResource(actor,key,p)
        end),bind("Save profile",function() return rm.defineAffliction(json()) end)})
        show("Edit the JSON to register a resource or save an affliction profile.")
    elseif row.kind=="resources" then
        local m=r.managed
        definition.setValue(Utility.encodeJSON(m and m.spec or r))
        value.setValue(tostring(r.current))
        local function deadline(clear)
            return rm.adjustRecharge(r.owner,r.id,clear and {clear=true} or {amount=number()},m.revision)
        end
        tools({bind("Set value",function() return rm.setResource(r.owner,r.id,number()) end),
            bind("Reset",function() return rm.resetResource(r.owner,r.id) end),
            bind("Use",function()
                if not m then return rm.consumeResource(r.owner,r.id) end
                local q=rm.reserveUse({actionId=rm.newActionId(),actor=target(),uses={{owner=r.owner,id=r.id}}})
                if not q.reserved or q.duplicate then return q end
                return rm.commitUse(q.ticket,q.phase)
            end),
            m and bind("Set rounds",function() return deadline(false) end),
            m and bind("Clear timer",function() return deadline(true) end),
            m and bind("Save edits",function() return rm.updateResource(r.owner,r.id,json(),m.revision) end)})
        show("Use confirms the configured cost now. Set rounds uses Value. Reset changes the balance only.")
    elseif row.kind=="definitions" then
        tools({})
        local detail=rm.getReference(r.key)
        if not detail.ok then show(detail.reason); return end
        local ref,p=detail.reference,detail.definition
        local function read()
            local lines={ref.name.."  /  "..ref.kind.."  /  "..ref.method.."  /  "..ref.save,
                "Onset "..(ref.onset or "not listed").."    Frequency "..(ref.frequency or "not listed"),
                (ref.secondary and "Initial " or "Effect ")..ref.effect}
            if ref.secondary then lines[#lines+1]="Secondary "..ref.secondary end
            lines[#lines+1]="Cure "..(ref.cure or "not listed")
            if ref.special then lines[#lines+1]=ref.special end
            if ref.aliases then lines[#lines+1]="Also listed as (number = source DC) "..ref.aliases end
            lines[#lines+1]=ref.source
            definition.setValue(table.concat(lines,"\n"))
            buttons[2].setVisible(false)
        end
        if not p then
            read()
            show("Manual only. Adjudicate "..ref.manual..". No saves or effects scheduled.")
            return
        end
        local function edit()
            definition.setValue(Utility.encodeJSON(p))
            buttons[2].setVisible(true)
        end
        if detail.origin=="standard" then read() else edit() end
        value.setValue(tostring(r.creature and r.creature.baseDC or p.baseDC))
        local function view(label,fn)
            return bind(label,function() fn(); return {ok=true,display=true} end)
        end
        tools({bind("Expose",function()
            return rm.exposeAffliction({target=target(),key=p.key,verified=true,actionId=rm.newActionId(),overrides={baseDC=number()}})
        end),bind("Save profile",function() return rm.defineAffliction(json()) end),
            detail.origin=="standard" and view("Edit JSON",edit),
            detail.origin=="standard" and view("Reference",read)})
        buttons[2].setVisible(detail.origin~="standard")
        show("Expose at DC in Value to "..(actor and chosen.getValue() or "a selected combatant")..". Change JSON key to copy.")
    elseif row.kind=="level" then
        definition.setValue(Utility.encodeJSON(r))
        local function change(label,op)
            return bind(label,function() return rm.controlAffliction(r.id,op) end)
        end
        tools({change("Remove","remove"),r.level=="temporary" and change("Permanent","permanent")
            or change("Temporary","temporary"),r.suspended and change("Recheck","resume"),
            r.suspended and change("Forget","forget")})
        show(r.problem or (r.ability.."   "..r.id.."   Check HP, Hit Dice and restoration limits separately."))
    elseif row.kind=="cases" then
        definition.setValue(Utility.encodeJSON(r.profile))
        local function adjust(name,op,read)
            return bind(name,function() return rm.controlAffliction(r.id,op,read and read()) end)
        end
        local due=not r.turnPoison or RMPoison.due(r,RMStore.extra().timeline)
        tools({due and adjust("Resolve now","now"),adjust(r.suspended and "Resume" or "Pause",r.suspended and "resume" or "pause"),
            adjust("Set DC","dc",number),adjust("Set checks","remaining",number),adjust("Cure","cure"),
            r.suspended and adjust("Rebind","rebind",target) or adjust("Remove","remove")})
        show("Pause before rebinding to the selected actor. Cure leaves persistent effects in place.")
    elseif row.kind=="hold" then
        tools({bind("Release",function() return rm.cancelTransaction(r.id,"GM released") end)})
    elseif row.kind=="pending" and r.drain then
        definition.setValue(Utility.encodeJSON(r))
        tools({})
        show("Waiting for native effect updates. Resume after the batch completes.")
    elseif row.kind=="pending" then
        definition.setValue(Utility.encodeJSON(r.items and r.items[r.index] or r.profile))
        local function settle(label,result)
            return bind(label,function() return rm.adjudicate(r.id,result) end)
        end
        tools({settle(r.items and "Applied" or "Passed",r.items and "applied" or "success"),
            settle(r.items and "Waive" or "Failed",r.items and "waived" or "failure"),
            r.exposure and not r.items and settle("Cancel","cancel"),r.profile.kind=="energydrain" and r.review and r.request and settle("Retry","retry")
                or settle("Drop source","source"),settle("Remove","remove"),
            r.review and r.profile.kind=="energydrain" and settle("Forget","forget")})
        show(r.review or "Only adjudicate a lost result after checking native rolls and effects.")
    else tools({}) end
end
function run(i)
    local ok,r=pcall(actions[i])
    if not ok or not r or not r.ok then show(tostring(ok and r and r.reason or r)); return end
    if r.display then return end
    tools({})
    show("Recorded. Select a row for the next change.")
    list()
end
function onInit()
    if not Session.IsHost then close(); return end
    buttons={b1,b2,b3,b4,b5,b6}
    actions={}
    tools({})
    chosen.setValue("Choose a combatant before using a resource or confirming exposure.")
    list("actors")
    PF1ResourceManager.subscribeState("gm.panel",function() list() end)
end
function onClose()
    if Session.IsHost then PF1ResourceManager.unsubscribeState("gm.panel") end
end
function resume()
    RMAffliction.pump()
    list()
end
