-- Saved definitions are indexed by stable record ID. Buckets only contain
-- enabled entries with resources left, including outstanding reservations.
local function set(index, key, id, value)
    local bucket = index[key]
    if not bucket and value then bucket = {}; index[key] = bucket end
    if bucket then
        bucket[id] = value
        if not next(bucket) then index[key] = nil end
    end
end

function new(env)
    local a = { saved={}, owners={}, available={}, enabled={}, events={}, conditions={}, resources={} }
    local pools, periods, locked = {}, {}, {}
    local function pool(r)
        return r.owner .. "/" .. (r.pool and r.pool ~= "" and r.pool or r.id)
    end
    local function resourceKey(r, kind, e)
        if kind == "aoo" then return r.owner .. "/aoo" end
        local key = pool(r) .. "/" .. kind
        if kind == "once" then return key .. "/" .. e.source end
        return key
    end
    for _, kind in TRSpace.ordered({"day","round","turn","once"}) do
        local period = kind
        a.resources[kind] = {
            count=function(r,e) return env.count(pool(r),period,e and e.source) end,
            spend=function(r,e) env.spend(pool(r),period,e and e.source) end,
            reset=function(r,source) env.reset(pool(r),period,source) end
        }
    end
    a.resources.aoo = { count=env.aoo, spend=env.useAoO }
    function a.registerResource(kind, provider)
        assert(type(provider.count)=="function" and type(provider.spend)=="function")
        a.resources[kind]=provider
    end
    function a.registerEvent(name, phases)
        assert(type(name)=="string" and type(phases)=="table")
        a.events[name] = phases
        for _, r in pairs(a.saved) do if r.event==name then a.refresh(r) end end
    end
    function a.registerCondition(name, def)
        assert(type(def.test)=="function")
        a.conditions[name]=def
    end
    function a.has(event,phase)
        local group=a.available[event]
        return group and group[phase]~=nil or false
    end
    -- Host API registrations can opt into one RM ticket for all managed
    -- requirements and charges. Other providers retain their original semantics.
    local function resourceRequest(r)
        local rm=PF1ResourceManager
        if not (rm and rm.API_VERSION==2) then return end
        return rm,{actor=TRRecords.ct(r.owner),source=r.id,actionId=rm.newActionId(),
            uses=r.resourceUse.uses,operations=r.resourceUse.operations}
    end
    function a.usage(r,e,own)
        if r.resourceUse and not own then
            local rm,q=resourceRequest(r)
            if not rm then return false,"Resource Manager v2 unavailable" end
            local check=rm.validateUse(q)
            if not check.ok then return false,check.reason end
        end
        local left, reason = {}, nil
        for kind,limit in pairs(r.costs or {}) do
            if limit>0 then
                local provider=a.resources[kind]
                if not provider then return false,"Unknown resource "..kind end
                if kind=="once" and not (e and e.source) then
                    if e then return false,"Missing triggering actor" end
                    left[#left+1]="1/source"
                else
                    local used,max=provider.count(r,e)
                    if used==nil then return false,max or ("Missing "..kind) end
                    local key=resourceKey(r,kind,e)
                    local remaining=(max or limit)-used-(locked[key] or 0)+(own and own[key] and 1 or 0)
                    left[#left+1]=tostring(math.max(0,remaining)).."/"..kind
                    if remaining<=0 then reason=kind.." exhausted" end
                end
            end
        end
        table.sort(left)
        return not reason,reason or (#left>0 and table.concat(left,"  ") or "Unlimited")
    end
    function a.refresh(r,remove)
        local valid=not remove and r.enabled and a.events[r.event] and a.events[r.event][r.phase]
        if r.event=="state" and (not r.category or r.needsProperty) then valid=false end
        local ok,why
        if valid then
            if env.present and not env.present(r) then why="Owner outside CT"
            else ok,why=a.usage(r) end
        end
        local ready=ok and true or nil
        if env.status and not remove then env.status(r,why or "Disabled") end
        -- Linked rows use the producer's exact ID set, never native buckets.
        local group=not r.external and a.available[r.event]
        if ready and not r.external and not group then group={}; a.available[r.event]=group end
        if group then
            set(group,r.phase,r.id,ready and r)
            if not next(group) then a.available[r.event]=nil end
        end
        if r.ready~=ready then
            r.ready=ready
            if r.external and env.linkReady then env.linkReady(r,ready) end
            if r.event=="state" and env.stateReady then env.stateReady(r,ready) end
            if env.reach then env.reach(r,ready) end
        end
    end
    function a.refreshOwner(owner)
        for _,r in pairs(a.owners[owner] or {}) do a.refresh(r) end
    end
    local function refreshPool(r)
        for _,other in pairs(pools[pool(r)] or {}) do a.refresh(other) end
        if (r.costs.aoo or 0)>0 then a.refreshOwner(r.owner) end
    end
    local function index(r,add)
        local entry=add and r or nil
        a.saved[r.id]=entry
        a.enabled[r.id]=r.enabled and entry or nil
        set(a.owners,r.owner,r.id,entry)
        set(pools,pool(r),r.id,entry)
        for k,v in pairs(r.costs) do if v>0 then set(periods,k,r.id,entry) end end
        a.refresh(r,not add)
    end
    function a.remove(id)
        if a.saved[id] then index(a.saved[id],false) end
    end
    function a.register(r)
        assert(r.id and r.owner and r.event and r.phase)
        a.remove(r.id)
        local copy={}
        for k,v in pairs(r) do copy[k]=v end
        r=copy
        if r.event=="attack" and r.outcome=="always" and (r.phase=="preliminary" or r.phase=="before") then
            r.phase,r.outcome="before",""
        end
        r.ready=nil
        r.conditionErrors=nil
        r.costs=r.costs or {}
        index(r,true)
        return r
    end
    function a.enable(id,on)
        local r=a.saved[id]
        if not r then return false end
        if env.enable and env.enable(r,on) then return true end
        r.enabled=on
        a.enabled[id]=on and r or nil
        a.refresh(r)
        return true
    end
    function a.reset(kind,owner,id,source)
        local provider=a.resources[kind]
        if not provider or not provider.reset then return false end
        local seen={}
        for _,r in pairs(id and {a.saved[id]} or periods[kind] or {}) do
            if (not owner or r.owner==owner) and not seen[pool(r)] then
                seen[pool(r)]=true
                provider.reset(r,source)
                refreshPool(r)
            end
        end
        return true
    end
    function a.reserve(r,e)
        if a.saved[r.id]~=r or not r.ready or not a.usage(r,e) then return end
        local token={r=r,e=e,keys={}}
        if r.resourceUse then
            local rm,q=resourceRequest(r)
            local result=rm.reserveUse(q)
            if not result.reserved or result.duplicate then return end
            if result.phase~="declare" and result.phase~="dispatch" then rm.cancelUse(result.ticket); return end
            token.payment=result
        end
        for k,n in pairs(r.costs) do
            if n>0 then
                local key=resourceKey(r,k,e)
                locked[key]=(locked[key] or 0)+1
                token.keys[key]=k
            end
        end
        refreshPool(r)
        return token
    end
    function a.release(t)
        if not t or t.done then return false end
        t.done=true
        if t.payment then PF1ResourceManager.cancelUse(t.payment.ticket) end
        for key in pairs(t.keys) do
            locked[key]=locked[key]-1
            if locked[key]==0 then locked[key]=nil end
        end
        refreshPool(t.r)
        return true
    end
    function a.consume(t)
        if not t or t.done or t.committing then return false end
        if a.saved[t.r.id]~=t.r or not t.r.enabled or not a.usage(t.r,t.e,t.keys) then
            a.release(t)
            return false
        end
        t.committing=true
        if t.payment then
            local result=PF1ResourceManager.commitUse(t.payment.ticket,t.payment.phase)
            t.payment=nil
            if not result.committed or result.duplicate then a.release(t); return false end
            t.resourceActionId=result.actionId
        end
        local ok,err=pcall(function()
            for _,kind in pairs(t.keys) do a.resources[kind].spend(t.r,t.e) end
        end)
        a.release(t)
        if not ok then env.error(err) end
        return ok
    end
    local filters={"source","target"}
    function a.eligible(r,e,token)
        if a.saved[r.id]~=r or not r.enabled or (not r.ready and not token) then return false,"disabled, changed or exhausted" end
        if r.external then
            local ok,why=TRExternal.eligible(r,e)
            if not ok then return false,why end
        end
        if e.event=="state" then
            if not e.candidates or e.candidates[r.id]~=r then return false,"not a state candidate" end
        elseif e.candidates and not e.candidates[r.id] then return false,"outside active reach" end
        for _,key in TRSpace.ordered(filters) do
            local filter=r[key]
            if filter and filter~="all" then
                local match,reason
                if filter:find("_",1,true) then match,reason=TRSpace.matchRole(filter,e[key],r,e) end
                if match==nil then match=e[key] and env.relation(r.owner,e[key])==filter end
                if not match then return false,reason or key.." relationship" end
            end
        end
        if r.outcome and r.outcome~="" and r.outcome~=(r.original and e.originalResult or e.result) then
            return false,"result changed or unavailable"
        end
        if not env.live(r.owner,e) then return false,"actor unavailable" end
        local ok,why=a.usage(r,e,token and token.keys)
        if not ok then return false,why end
        for _,c in TRSpace.ordered(r.conditions or {}) do
            local def=a.conditions[c.kind]
            if not def or (def.events and not def.events[e.event] and not (r.external and c.kind=="powerwords_state")) then return false,"unsupported "..c.kind end
            local pass,detail=def.test(c,r,e)
            if def.reportErrors then
                if pass==nil and detail then
                    r.conditionErrors=r.conditionErrors or {}
                    if r.conditionErrors[c]~=detail then
                        env.error((r.name or r.id).." / "..def.label..": "..detail)
                        r.conditionErrors[c]=detail
                    end
                elseif r.conditionErrors then r.conditionErrors[c]=nil end
            end
            if not pass then return false,detail or (pass==nil and "missing "..c.kind or "failed "..c.kind) end
        end
        local origin
        if r.link=="@attack" then
            origin=TRState.repeatable(r,e)
            if not origin then return false,"Missing owner attack or direct weapon key (Auto Damage 1.6.4)" end
        end
        if r.destination=="otherReach" then
            if r.executor and r.executor~="" and r.executor~=r.owner then return false,"Requires owner reach" end
            local ids,why=TRSpace.otherTargets(r,e,origin)
            if #ids==0 then return false,why or "No visible enemy in reach" end
            e.alternates=e.alternates or {}
            e.alternates[r.id]=ids
        end
        if TRSpace.roleBase(r.destination) then
            local dest,reason=TRSpace.resolveRole(r.destination,r,e)
            if not dest then return false,reason end
        end
        if env.geometry then return env.geometry(r,e,token) end
        return true
    end
    function a.query(e,seen)
        local list={}
        if not e.linkRows and not a.has(e.event,e.phase) then return list end
        local group=a.available[e.event]
        local bucket=group and group[e.phase]
        if e.linkRows then
            local merged={}
            if not e.candidates then
                for id,r in pairs(bucket or {}) do merged[id]=r end
            end
            for id,r in pairs(e.linkRows) do merged[id]=r end
            bucket=merged
        end
        for id in pairs(e.candidates or bucket) do
            local r=bucket[id]
            if r and not (seen and seen[id]) then
                local ok,pass,why=pcall(a.eligible,r,e)
                if not ok then env.error(pass)
                elseif pass then list[#list+1]=r
                elseif env.debug then env.debug(id.." skipped: "..why) end
            end
        end
        table.sort(list,function(x,y)
            if (x.priority or 0)~=(y.priority or 0) then return (x.priority or 0)>(y.priority or 0) end
            if (x.order or 0)~=(y.order or 0) then return (x.order or 0)<(y.order or 0) end
            return x.id<y.id
        end)
        return list
    end
    return a
end
