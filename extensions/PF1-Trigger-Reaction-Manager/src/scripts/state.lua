-- Host-only, transient facts. Never expose a producer's tables to a condition
-- or keep an actor, token, DB node or callback in the historical record.
-- Track only the current branch. Two fields may share a source table,
-- but a back edge must never enter historical data.
local function copy(v,depth,path,active)
    path=path or "state"
    local kind=type(v)
    -- FG can report an absent optional field as undefined.
    if kind=="undefined" then return nil end
    if kind=="string" or kind=="boolean" or kind=="nil" then return v end
    if kind=="number" and math.abs(v)<math.huge then return v end
    if kind~="table" or depth>=12 or (active and active[v]) then
        error("Invalid or recursive state data at "..path.."; type="..kind.."; depth="..tostring(depth))
    end
    active=active or {}
    active[v]=true
    local t={}
    for k,x in pairs(v) do
        if type(k)~="string" and not (type(k)=="number" and math.abs(k)<math.huge) then
            error("Invalid state key at "..path.."; type="..type(k))
        end
        t[k]=copy(x,depth+1,path.."."..tostring(k),active)
    end
    active[v]=nil
    return t
end

local function valid(s) return type(s)=="string" and s~="" end
local function restoring()
    return PF1CombatRewind and PF1CombatRewind.isRestoring and PF1CombatRewind.isRestoring()
end

function install(a,env)
    local state={version=1}
    local index={before={},after={}}
    local snapshots,seen,ring={},{},{}
    local cursor,depth=0,0
    local writes,ownerHealth={},{}
    env.healthOwners=function() return ownerHealth end
    a.state=state
    a.registerEvent("state",{before={cancel=true},after={}})

    -- Only ready rows enter the index. A property omitted on a definition
    -- matches any known change in that category, once per publication.
    env.conditionKeys=function() return index.after.condition or {} end
    env.stateReady=function(r,ready)
        local phase=index[r.phase]
        if not phase or not valid(r.category) then return end
        if r.captureOwnerHealth and r.phase=="after" and r.category=="health" then
            ownerHealth[r.id]=ready and r.owner or nil
        end
        local group=phase[r.category]
        local first=not group
        group=group or {}
        local key=r.property or "*"
        local fresh=not group[key]
        local bucket=group[key] or {}
        bucket[r.id]=ready and r or nil
        group[key]=next(bucket) and bucket or nil
        phase[r.category]=next(group) and group or nil
        if ready and r.phase=="after" and env.watchState and (first or fresh and r.category=="condition") then
            env.watchState(r.category,key)
        end
    end
    function state.interested(category,phase,property)
        local group=index[phase] and index[phase][category]
        return group~=nil and (not property or group["*"]~=nil or group[property]~=nil)
    end

    function state.suppressed(target,category)
        if depth>0 or restoring() then return true end
        return writes[target]~=nil and writes[target][category]~=nil
    end
    -- Synchronous dynamic scopes only. DB observers still advance baselines.
    function state.suppress(fn)
        depth=depth+1
        local ok,result=pcall(fn)
        depth=depth-1
        if not ok then error(result) end
        return result
    end
    function state.write(target,category,fn)
        assert(valid(target) and valid(category) and type(fn)=="function")
        local active=writes[target] or {}
        writes[target]=active
        active[category]=(active[category] or 0)+1
        local ok,result=pcall(fn)
        active[category]=active[category]-1
        if active[category]==0 then active[category]=nil end
        if not next(active) then writes[target]=nil end
        if not active[category] and env.rebaseState then env.rebaseState(target,category) end
        if not ok then error(result) end
        return result
    end
    function state.history(id,reaction)
        local record=snapshots[id]
        if not record then return nil,"Expired or unknown state event" end
        local owner=reaction and record.owners[reaction]
        if reaction and not owner then return nil,"Unknown state candidate" end
        local h=copy(record.data,0,"history.data")
        h.roles={SOURCE=h.source,TARGET=h.target,OWNER=owner,SELF=owner}
        h.changed=copy(record.changed,0,"history.changed")
        return h
    end
    function state.read(id,reaction,role,phase,property)
        local record=snapshots[id]
        if not record then return nil,"Expired or unknown state event" end
        if reaction and not record.owners[reaction] then return nil,"Unknown state candidate" end
        local h=record.data
        if phase~="before" and phase~="after" and phase~="proposed" or not h[phase] then
            return nil,"Unavailable endpoint"
        end
        local actor
        if role=="TARGET" then actor=h.target
        elseif role=="SOURCE" then actor=h.source
        elseif role=="SELF" or role=="OWNER" then actor=record.owners[reaction] end
        local values
        if role=="SUBJECT" or (actor and actor==h.target) then values=h[phase]
        elseif actor and h.actors and h.actors[actor] then values=h.actors[actor][phase] end
        if not values or values[property]==nil then return nil,"Uncaptured state input" end
        return copy(values[property],0,"read.property."..tostring(property))
    end

    local function snapshot(c,endpoint)
        local h=copy(c,0,"publish.envelope")
        if h.actors then
            for actor,points in pairs(h.actors) do
                if not valid(actor) or type(points)~="table" then error("Invalid historical actor") end
                for _,props in pairs(points) do
                    if type(props)~="table" then error("Invalid actor projection") end
                end
            end
        end
        local changed={}
        for k,v in pairs(h[endpoint]) do
            if not valid(k) or type(v)=="table" or type(h.before[k])=="table" then
                error("State properties must be named scalars")
            end
            if h.before[k]~=nil and h.before[k]~=v then changed[k]=true end
        end
        -- A producer can attest to a change with one unavailable endpoint.
        for k,v in pairs(h.unknown or {}) do
            if not valid(k) or not valid(v) or (h.before[k]~=nil and h[endpoint][k]~=nil) then
                error("Invalid unavailable endpoint")
            end
            changed[k]=true
        end
        return h,changed
    end
    local live={}
    env.copyAction=copy
    env.attachAction=function(id,h,owners)
        snapshots[id]={data=h,owners=owners,changed={}}
    end
    env.releaseState=function(id)
        if snapshots[id] then
            if snapshots[id].receipt then live[snapshots[id].receipt]=nil end
            snapshots[id]=nil
        end
    end
    local function claim(c)
        local key=#c.producer..":"..c.producer..c.phase..":"..#c.category..":"..c.category..#c.key..":"..c.key..(c.target or c.subject)
        if seen[key] or live[key] then return end
        cursor=cursor%2048+1
        if ring[cursor] then seen[ring[cursor]]=nil end
        ring[cursor],seen[key]=key,true
        return key
    end
    local function relevant(group,c,endpoint)
        if not group then return false end
        for key,v in pairs(c[endpoint]) do
            if (group["*"] or group[key]) and c.before[key]~=nil and c.before[key]~=v then return true end
        end
        if c.unknown then
            for key in pairs(c.unknown) do
                if group["*"] or group[key] then return true end
            end
        end
        return false
    end
    function state.publish(c,done)
        if type(c)~="table" or not valid(c.producer) or not valid(c.key) or not valid(c.category)
            or not index[c.phase] or not valid(c.target or c.subject)
            or (c.source~=nil and not valid(c.source)) or (done~=nil and type(done)~="function")
            or (c.unknown~=nil and type(c.unknown)~="table")
            or (c.total~=nil and type(c.total)~="number")
            or (c.attack~=nil and not valid(c.attack)) or (c.action~=nil and not valid(c.action))
            or (c.map~=nil and not valid(c.map))
            or (c.ancestors~=nil and type(c.ancestors)~="table")
            or (c.phase=="before" and not done) then return nil,"Invalid state envelope or continuation" end
        local endpoint=c.phase=="before" and "proposed" or "after"
        if type(c.before)~="table" or type(c[endpoint])~="table"
            or c[endpoint=="after" and "proposed" or "after"]~=nil then return nil,"Invalid state endpoints" end
        if c.parent and not a.context(c.parent) then return nil,"Unknown live parent" end
        local id=a.id()
        local function complete(status,approved)
            if done then
                local ok,why=pcall(done,status,id,approved)
                if not ok then env.error("State continuation failed: "..tostring(why)) end
            end
            return id
        end
        local group=index[c.phase][c.category]
        if not relevant(group,c,endpoint) or state.suppressed(c.target,c.category) then
            if not claim(c) then return nil,"Duplicate state publication" end
            return complete("continue")
        end
        local ok,h,changed=pcall(snapshot,c,endpoint)
        if not ok then return nil,tostring(h) end
        local receipt=claim(c)
        if not receipt then return nil,"Duplicate state publication" end
        local candidates,owners={},{}
        local function add(bucket)
            if not bucket then return end
            for rid,r in pairs(bucket) do
                -- Only the producing application may request its saved link.
                if not r.afterrecord or h.producer=="pf1ad" and h.context and h.context.afterRule==rid
                    and h.context.afterPath==r.owner.."."..r.afterrecord then
                    candidates[rid]=r
                    owners[rid]=env.stateActor and env.stateActor(r.owner) or r.owner
                end
            end
        end
        add(group["*"])
        for key in pairs(changed) do add(group[key]) end
        if not next(candidates) then return complete("continue") end
        h.parent=h.parent or a.executing()
        local parent=h.parent and a.context(h.parent)
        h.id=id
        h.parentAction=h.parentAction or (parent and parent.action)
        h.parentReaction=h.parentReaction or (parent and parent.job and parent.job.r.id)
        local e={id=id,event="state",phase=h.phase,category=h.category,candidates=candidates,
            source=h.source,target=h.target,action=h.action,parent=h.parent,ancestors=copy(h.ancestors,0,"publish.ancestors"),
            secret=h.secret~=false,total=h.total,dice=copy(h.dice,0,"publish.dice"),attack=h.attack,
            map=h.map,location=copy(h.location,0,"publish.location"),targets=h.target and {h.target} or {},
            validate=function(event,op) return event.phase=="before" and op=="cancel" end}
        live[receipt]=true
        snapshots[id]={data=h,changed=changed,owners=owners,receipt=receipt}
        local accepted,why=a.publish(e,done and function(event)
            complete(event.cancelled and "cancel" or "continue",event.approvedRoute)
        end)
        if not accepted then env.releaseState(id) end
        return accepted,why
    end
    return state
end

-- Shared by the host and client pickers. Publishers register their actual
-- timings on both peers. A title never enables interception by itself.
local choices={}
function registerProperty(category,property,label,phase)
    assert(valid(category) and valid(label) and (phase=="before" or phase=="after"))
    assert(property==nil or valid(property))
    local key=category.."/"..phase.."/"..(property or "*")
    choices[key]={category=category,property=property,label=label,phase=phase}
end
function hasProducer()
    return PF1AutoDamageAfter and type(PF1AutoDamageAfter.captureState)=="function"
        and (not PF1AutoDamage or not PF1AutoDamage.supportsState or PF1AutoDamage.supportsState())
end
function hasHistory()
    return PF1StatEffects and PF1StatEffects.STATE_API_VERSION==1
        and type(PF1StatEffects.evaluateCondition)=="function"
end
local health={hp="HP",temp="Temporary HP",wounds="Wounds",nonlethal="Nonlethal"}
local effects={present="Added or removed",active="Activation",label="Label"}
function options()
    local rows={}
    local proposals=hasProducer()
    local function add(category,key,title,phase)
        local before=phase=="before"
        local label="State / "..(before and "Before" or "After").." / "..title
        rows[#rows+1]={label=label,event="state",category=category,property=key,phase=phase,
            search="state change "..category.." "..(key or ""),sort=label,
            flow=before and "Proposed • waits" or "Committed"}
    end
    for k,label in pairs(health) do
        add("health",k,label,"after")
        if proposals then add("health",k,label,"before") end
    end
    if proposals then add("health",nil,"Any health","before") end
    add("health",nil,"Any health","after")
    add("health","status","Health status","after")
    add("health","max","Maximum HP","after")
    add("condition",nil,"Named condition","after")
    add("effect",nil,"Any effect","after")
    for k,label in pairs(effects) do add("effect",k,"Effect "..label,"after") end
    for _,item in pairs(choices) do add(item.category,item.property,item.label,item.phase) end
    return rows
end
function title(r)
    local entry=choices[(r.category or "").."/"..r.phase.."/"..(r.property or "*")]
    local text=entry and entry.label or r.category=="health" and (health[r.property]
        or r.property=="max" and "Maximum HP" or r.property=="status" and "Health status" or r.property or "Any health")
        or r.category=="condition" and ("Condition / "..(r.property or "?"))
        or r.category=="effect" and ("Effect "..(effects[r.property] or "change"))
        or r.category and (r.category.." / "..(r.property or "*"))
    return (r.phase=="before" and "Before" or "After").." / "..(text or "Unknown state")
end

local facts={weaponPath="Weapon record",spellPath="Spell record",damagePath="Damage record",
    attackLabel="Attack label",properties="Weapon properties",mechanism="Mechanism"}
function factLabels() return facts end
function evidence(c,r,e)
    local h=PF1TR.api.state.history(e.id,r.id)
    local context=h and h.context
    local v=h and c.kind=="mechanism" and h.mechanism or context and context[c.kind]
    if v==nil or not valid(c.value) then return nil,"Missing "..c.kind end
    if c.kind:match("Path$") and h.source then
        local owner=TRRecords.owner(h.source)
        if owner and v==owner.."."..c.value then return true end
    end
    return v==c.value
end
function canRepeat()
    return hasProducer() and PF1AutoDamage and PF1AutoDamage.repeatAttack and PF1AutoDamage.enabled()
end
function repeatable(r,e)
    if not canRepeat()
        or r.event~="state" or r.phase~="after" or TRRecords.ct(r.owner)~=e.source
        or not e.source or (r.executor and r.executor~="" and r.executor~=r.owner) then return end
    local h=PF1TR.api.state.history(e.id,r.id)
    if not h or h.producer~="pf1ad" or h.source~=e.source or h.target~=e.target then return end
    local x=h.context
    if not x or not valid(x.autoDamage) then return end
    -- Linked actions retain their verified key. A direct key authorizes
    -- only its own damage application and never supplies an attack verdict.
    if x.repeatable and valid(x.attackRoll) then return x,x.attackRoll end
    if h.category=="health" and h.mechanism=="damage" and not x.attackRoll
        and valid(x.weaponKey) and x.weaponKey==x.damageRoll then return x,x.weaponKey end
end
