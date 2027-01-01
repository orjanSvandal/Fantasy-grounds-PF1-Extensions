-- Round ticks bound the number of checks. CT callbacks open and close the
-- opportunity to take one. Only PF1 immediate, once-per-round poisons opt in.
function managed(p)
    return RMPolicy.current().poisonDoses and p.kind=="poison" and not p.onset
        and p.frequency.unit=="round" and tonumber(p.frequency.amount)==1
end
function due(c,t)
    return c.turnPoison and not c.suspended and c.due==t.tick and t.active==c.target.ct
        and not c.release and c.checked~=t.tick
end
function ready(c,t)
    return c.due<t.tick or (c.due==t.tick and ((t.bulk and not c.firstWindow) or c.release or (t.closed or {})[c.target.ct]))
end
function status(c,t)
    if not c.turnPoison then return end
    if c.checked==t.tick then return "Checked this round" end
    if due(c,t) then return "Due now" end
    if c.release then return "Queued" end
    return "Next turn"
end
local function publish(owner,names)
    local pc=RMStore.sheet(owner)
    if not pc then return end
    local value=table.concat(names,", ")
    if DB.getValue(pc,"pf1rmpoison","")~=value then DB.setValue(pc,"pf1rmpoison","string",value) end
end
local lastOwners={}
function refresh()
    local s=RMStore.extra()
    local owners={}
    for _,c in pairs(s.cases) do
        if c.turnPoison and c.target.owner~=c.target.ct then
            local owner=c.target.owner
            owners[owner]=owners[owner] or {}
            if due(c,s.timeline) then
                table.insert(owners[owner],c.profile.name.." DC "..c.dc)
            end
        end
    end
    for owner,names in pairs(owners) do table.sort(names); publish(owner,names) end
    for owner in pairs(s.timeline.poisonOwners or {}) do
        if not owners[owner] then publish(owner,{}) end
    end
    for owner in pairs(lastOwners) do
        if not owners[owner] then publish(owner,{}) end
    end
    lastOwners={}
    for owner in pairs(owners) do lastOwners[owner]=true end
    s.timeline.poisonOwners=lastOwners
end
function turn(path,start,fast)
    if not RMPolicy.current().poisonDoses then return end
    local s=RMStore.extra()
    local t=s.timeline
    -- Core emits many fast callbacks before one round write. Only close
    -- the current window or account for the first skipped turn here.
    if fast and ((t.closed or {})[path] or (not start and t.active~=path)) then return end
    t.closed=t.closed or {}
    t.opened=t.opened or {}
    if start then
        -- Initiative swaps may start another actor without ending the old one.
        if t.active and t.active~=path then t.closed[t.active]=true end
        if not t.opened[path] and not (t.turns or {})[path] and not t.closed[path] then
            t.active=path
            t.opened[path]=true
            local function mark(w)
                if w and w.exposure and w.target.ct==path and not w.turnAt then w.turnAt=t.tick end
            end
            mark(s.pending)
            for _,w in RMStore.ordered(s.queue) do mark(w) end
            for _,c in pairs(s.cases) do
                if c.turnPoison and c.target.ct==path and not c.suspended then
                    if c.firstTurn then
                        c.due=math.min(c.due,t.tick)
                        c.firstTurn,c.firstWindow=nil,true
                    end
                    if c.due==t.tick and OptionsManager.getOption("PF1RM_POISON")=="start" then c.release=true end
                end
            end
        elseif t.active~=path then t.active=nil end
    else
        t.closed[path]=true
        if t.active==path then t.active=nil end
    end
    if not next(s.cases) and not s.pending and not next(s.queue) then return end
    refresh()
    RMStore.save()
    if next(s.cases) then
        PF1ResourceManager.emitState("poisonTurn",{ct=path,start=start})
        RMAffliction.pump()
    end
end
function request(owner,id)
    local rm=PF1ResourceManager
    local why=rm.writeError()
    if why then return {ok=false,reason=why} end
    local s=RMStore.extra()
    if CombatManager.getActiveCT then
        local active=CombatManager.getActiveCT()
        if not active or DB.getPath(active)~=s.timeline.active then return {ok=false,reason="Turn changed"} end
    end
    local found=false
    for _,c in pairs(s.cases) do
        if (not id or id==c.id) and c.target.owner==owner and due(c,s.timeline) and RMPolicy.valid(c.target) then
            c.release=true
            found=true
        end
    end
    if not found then return {ok=false,reason="No poison saves due on this turn"} end
    refresh()
    RMStore.save()
    RMAffliction.pump()
    return {ok=true}
end
function onInit()
    if not DataCommon.isPFRPG() then return end
    OptionsManager.registerOptionData({sKey="PF1RM_POISON",sGroupRes="option_header_game",
        sLabelRes="option_label_pf1rm_poison",sType="option_entry_cycler",
        tCustom={labelsres="option_pf1rm_end|option_pf1rm_start",values="end|start",default="end"}})
end
