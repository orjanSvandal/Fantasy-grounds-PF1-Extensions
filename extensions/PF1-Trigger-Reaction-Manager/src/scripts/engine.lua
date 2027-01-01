-- Single-threaded, re-entrant queue. No native stack or global "last roll"
-- survives a yield to a player, dice tower or child context.
version=1
function new(env)
    local a=TRRegistry.new(env)
    local pending,listeners,recent,ring={},{},{},{}
    local serial,cursor=0,0
    local function uid()
        serial=serial+1
        return "tr"..serial
    end
    a.id=uid
    function a.statsReset() a.stats={published=0,empty=0,offered=0,executed=0,skipped=0,finished=0} end
    a.statsReset()
    function a.subscribe(key,fn) listeners[key]=fn end
    local function emit(stage,e,r,why)
        if env.debug then env.debug(e.id.." "..stage.." "..(r and r.id or "").." "..(why or "")) end
        for _,fn in pairs(listeners) do
            local ok,err=pcall(fn,stage,e,r,why)
            if not ok then env.error(err) end
        end
    end
    function a.context(id) return pending[id] end
    function a.parent(id) return pending[id] and pending[pending[id].parent] end
    function a.pending() return pending end
    local pump,executing
    function a.executing() return executing end
    local function clear(e)
        for key in pairs(e.prompts) do
            e.prompts[key]=nil
            if env.close then pcall(env.close,key) end
        end
    end
    local function clearJob(e)
        local job=e.job
        e.job=nil
        if job.manual and env.closeManual then pcall(env.closeManual,job.key) end
    end
    local function finish(e)
        if e.finished or next(e.children) then return end
        e.finished=true
        pending[e.id]=nil
        clear(e)
        e.finalResult=e.cancelled and "cancel" or e.result
        a.stats.finished=a.stats.finished+1
        emit("finished",e)
        if e.continue then
            local ok,err=pcall(e.continue,e)
            if not ok then env.error("Continuation failed, check native results before retry: "..tostring(err)) end
        end
        if e.event=="state" and env.releaseState then env.releaseState(e.id) end
        local parent=pending[e.parent]
        if parent then parent.children[e.id]=nil; pump(parent) end
    end
    function a.modify(id,operation)
        local e=pending[id]
        if not e or not e.continue or e.cancelled then return false,"Not suspendable" end
        if not operation or operation=="unchanged" or operation=="" then return true end
        local phases=a.events[e.event]
        local allowed=phases and phases[e.phase]
        if type(allowed)~="table" or not allowed[operation] or not e.validate
            or not e.validate(e,operation) then return false,"Unsupported override "..tostring(operation) end
        if operation=="cancel" then e.cancelled=true else e.result=operation end
        e.modified=true
        emit("modified",e,nil,operation)
        return true
    end
    local function apply(e,r,result)
        if not result or not r.mode or r.mode=="none" then return end
        local op
        if r.mode=="defense" and result=="unchanged" then return end
        if r.mode=="defense" then
            if e.event=="attack" and e.phase=="before" and e.target and e.continue
                and type(result)=="number" and math.abs(result)<math.huge then
                e.minimumAC=math.max(e.minimumAC or result,result)
                emit("modified",e,r,"minimum AC")
            else env.error("Defence requires a numeric check on a targeted attack before comparison") end
            return
        end
        if r.mode=="replace" then op=result
        elseif r.mode=="conditional" then
            if result=="success" or result=="hit" then op=r.pass
            elseif result=="failure" or result=="miss" then op=r.fail end
        end
        local ok,why=a.modify(e.id,op)
        if not ok then env.error(why) end
    end
    function a.submit(id,key,result,err)
        local e=pending[id]
        local job=e and e.job
        if not job or job.key~=key or job.returned or not job.started and not err then return false end
        if not job.started then a.release(job.token) end
        job.returned=true
        job.result,job.error=result,err
        pump(e)
        return true
    end
    local function start(e,r)
        e.seen[r.id]="accepted"
        local token=a.reserve(r,e)
        if not token then return end
        local job={r=r,key=uid(),token=token}
        e.job=job
        local function begin()
            if job.started or job.returned or e.job~=job then return false end
            job.started=a.consume(token)
            if job.started then
                e.seen[r.id]="executed"
                a.stats.executed=a.stats.executed+1
                emit("executing",e,r)
            end
            return job.started
        end
        local function done(value,err) return a.submit(e.id,job.key,value,err) end
        local outer=executing
        executing=e.id
        local ok,why=pcall(env.execute,r,e,job,begin,done)
        executing=outer
        if not ok or not job.started and not job.manual then
            a.release(token)
            done(nil,not ok and tostring(why) or why or "Execution did not start")
        end
    end
    function a.answer(id,key,user,choices,save,gm,targets)
        local e=pending[id]
        local p=e and e.prompts[key]
        if not p or p.answering or (not gm and user~=p.user) then return false end
        for _,r in TRSpace.ordered(p.rows) do
            if not gm and env.user(r)~=user then return false end
        end
        local selected={}
        if not save then
            for _,r in TRSpace.ordered(p.rows) do
                local ids=p.alternates and p.alternates[r.id]
                if ids and choices[r.id]==true then
                    local index=type(targets)=="table" and targets[r.id] or nil
                    if index==nil and #ids==1 then index=1 end
                    if index=="ct" then
                        selected[r.id]=TRSpace.selectedOther(r,e,ids)
                        if not selected[r.id] then
                            choices[r.id]=false
                            if env.debug then env.debug(r.id.." declined: choose one eligible CT target") end
                        end
                    else
                        if type(index)~="number" or not ids[index] then return false end
                        selected[r.id]=ids[index]
                    end
                end
            end
            p.answering=true
        end
        for _,r in TRSpace.ordered(p.rows) do
            local yes=choices[r.id]==true
            if save then env.save(r,p.user,yes)
            elseif yes then
                e.selectedTargets[r.id]=selected[r.id]
                e.accepted[r.id]=r
                e.seen[r.id]="accepted"
            else e.seen[r.id]="declined"; emit("declined",e,r) end
        end
        if not save then
            e.prompts[key]=nil
            if env.close then pcall(env.close,key) end
            pump(e)
        end
        return true
    end
    local away={}
    function a.isAway(user) return away[user]==true end
    function a.setAway(user,on)
        if not user or user=="" then return false end
        away[user]=on and true or nil
        return true
    end
    local function deliver(e,p)
        local ok,err=pcall(env.prompt,e,p)
        if not ok then env.error(err); a.answer(e.id,p.key,p.user,{},false,true) end
    end
    -- Snapshot keys before answering. Resuming a child may synchronously
    -- produce a new prompt which was not part of the GM's selection.
    function a.declinePlayers(user,key,index)
        local batch={}
        for _,e in pairs(pending) do
            for k,p in pairs(e.prompts) do
                if not p.answering and p.user~="" and (not user or user==p.user) and (not key or k==key and p.rows[index]) then
                    batch[#batch+1]={e=e,p=p}
                end
            end
        end
        table.sort(batch,function(x,y) return x.p.key<y.p.key end)
        local count=0
        for _,item in TRSpace.ordered(batch) do
            local e,p=item.e,item.p
            if e.prompts[p.key]==p then
                if key and #p.rows>1 then
                    local r=table.remove(p.rows,index)
                    e.prompts[key]=nil
                    if env.close then pcall(env.close,key) end
                    e.seen[r.id]="declined"
                    local remaining={key=uid(),user=p.user,rows=p.rows,alternates=p.alternates}
                    e.prompts[remaining.key]=remaining
                    emit("declined",e,r)
                    if e.prompts[remaining.key] then
                        for _,row in TRSpace.ordered(remaining.rows) do
                            if env.user(row)~=p.user then remaining.user=""; break end
                        end
                        deliver(e,remaining)
                    end
                    count=count+1
                elseif a.answer(e.id,p.key,p.user,{},false,true) then count=count+#p.rows end
            end
        end
        return count
    end
    local function automatic(e,r)
        local ids=e.alternates[r.id]
        return r.auto and (not ids or #ids==1)
    end
    local function offer(e,list)
        local groups={}
        for _,r in TRSpace.ordered(list) do
            if not automatic(e,r) and not e.seen[r.id] then
                local user=env.user(r)
                local p=groups[user]
                if not p then
                    p={key=uid(),user=user,rows={},alternates={}}
                    groups[user]=p
                    e.prompts[p.key]=p
                end
                p.rows[#p.rows+1]=r
                p.alternates[r.id]=e.alternates[r.id]
                e.seen[r.id]="offered"
                a.stats.offered=a.stats.offered+1
                emit("offered",e,r)
            end
        end
        for _,p in pairs(groups) do
            if away[p.user] then a.answer(e.id,p.key,p.user,{},false,true)
            else deliver(e,p) end
        end
    end
    local function step(e)
        if next(e.children) or next(e.prompts) then return end
        if e.job then
            local job=e.job
            if not job.returned then return end
            clearJob(e)
            if job.error then env.error((job.started and "After start: " or "Before start: ")..job.error)
            elseif job.started then apply(e,job.r,job.result) end
            emit("completed",e,job.r,job.error)
        end
        if e.abort or e.cancelled then finish(e); return end
        -- Rebuild the small eligible set after each result. Never revisit
        -- declined or executed entries, even if an outcome switches back.
        local skip={}
        for id in pairs(e.seen) do if not e.accepted[id] then skip[id]=true end end
        e.reachPending=nil
        local list=a.query(e,skip)
        -- Geometry defers reach rebuilds for one second after motion.
        -- Retry once on the same event, before offering or spending.
        if e.reachPending and not e.reachRetried and Timer and Timer.start then
            e.reachRetried=true
            local armed,inline=false,false
            local ok,accepted=pcall(Timer.start,1.1,function()
                if not armed then inline=true; return end
                armed=false
                if pending[e.id]==e then pump(e) end
            end)
            armed=ok and accepted~=false and not inline
            if armed then return end
        end
        local eligible={}
        for _,r in TRSpace.ordered(list) do eligible[r.id]=r end
        for id,r in pairs(e.accepted) do
            if eligible[id]~=r then
                e.accepted[id]=nil
                e.seen[id]="skipped"
                a.stats.skipped=a.stats.skipped+1
                emit("skipped",e,r,"eligibility changed")
                env.error((r.name or id).." skipped after selection (changed or no longer eligible)")
                return true
            end
        end
        local r=list[1]
        if not r then finish(e); return end
        if automatic(e,r) or e.accepted[r.id] then
            if not e.accepted[r.id] and e.alternates[r.id] then
                e.selectedTargets[r.id]=e.alternates[r.id][1]
            end
            e.accepted[r.id]=nil
            start(e,r)
        else offer(e,list) end
        return true
    end
    pump=function(e)
        if e.busy or e.finished then return end
        e.busy=true
        local ok,err=pcall(function()
            while not e.finished and step(e) do end
        end)
        e.busy=nil
        if not ok then
            if e.job then a.release(e.job.token); clearJob(e) end
            env.error(err)
            e.abort=true
            finish(e)
        end
    end
    function a.resume(id,action)
        local e=pending[id]
        if not e then return false end
        if action=="cancel" then
            local ok,why=a.modify(id,"cancel")
            if not ok then return false,why end
        end
        if action=="decline" then
            for _,p in pairs(e.prompts) do for _,r in TRSpace.ordered(p.rows) do e.seen[r.id]="declined" end end
        else
            e.abort=action~="abort"
            if e.job then
                a.release(e.job.token)
                clearJob(e)
            end
        end
        clear(e)
        pump(e)
        return true
    end
    local function claim(id)
        if recent[id] or pending[id] then return false end
        cursor=cursor%2048+1
        if ring[cursor] then recent[ring[cursor]]=nil end
        ring[cursor]=id
        recent[id]=true
        return true
    end
    env.claimLink=claim
    function a.publish(e,continuation)
        a.stats.published=a.stats.published+1
        e.id=e.id or uid()
        if not claim(e.id) then return nil,"Duplicate event" end
        e.action=e.action or e.id
        if pending[e.parent] then e.parentAction=pending[e.parent].action end
        e.originalResult=e.result
        e.originalTotal=e.total
        e.originalDefense=e.defense
        e.continue=continuation
        e.prompts,e.children,e.seen,e.accepted={},{},{},{}
        e.alternates,e.selectedTargets={},{}
        local inherited=e.ancestors
        e.ancestors={}
        for id in pairs(inherited or {}) do e.seen[id],e.ancestors[id]="ancestor",true end
        local parent=pending[e.parent]
        e.depth=parent and parent.depth+1 or 0
        if (e.parent and not parent) or e.depth>=8 then
            env.error("Missing parent or nesting limit")
            e.parent=nil
            finish(e)
            return e.id
        end
        if (not e.linkRows and not a.has(e.event,e.phase)) or a.state and a.state.suppressed() then
            a.stats.empty=a.stats.empty+1
            finish(e)
            return e.id
        end
        if parent then
            parent.children[e.id]=true
            for id in pairs(parent.ancestors) do e.seen[id],e.ancestors[id]="ancestor",true end
            local ancestor=parent
            while ancestor do
                if ancestor.job then
                    local id=ancestor.job.r.id
                    e.seen[id],e.ancestors[id]="ancestor",true
                end
                ancestor=pending[ancestor.parent]
            end
        end
        pending[e.id]=e
        emit("published",e)
        pump(e)
        return e.id
    end
    return a
end
