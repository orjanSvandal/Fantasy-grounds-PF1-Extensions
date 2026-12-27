-- Use real Geo movement and TR's movement adapter. Simulate FGU token callbacks
-- and TR dispatch only. The count is candidate deliveries, not attacks spent.
local root="extensions/PF1-"
local function script(path,env)
    env=setmetatable(env or {},{__index=_G})
    setfenv(assert(loadfile(root..path..".lua")),env)()
    return env
end
local function run(kind,expected)
    local add,ct,events,m=dofile(root.."Map-Geometry-Manager/tests/token_fixture.lua")
    local A,p=PF1MapGeometry,MGGrid.point
    local who,guard,key="runner","guard","pf1tr.watch"
    add(who,4,5,1)
    add(guard,5,4,1)
    ct[guard].friendfoe="foe"
    events.onAdd(ct[guard].token)
    local deliveries,committed,before={},{},{}
    local api={available={movement=true},has=function(_,phase) return phase=="leave" end,
        publish=function(e,done)
            if e.phase=="leave" then
                assert(e.candidates.watch and e.source==who)
                deliveries[#deliveries+1]=e.transition.index
                if done then done() end
            end
        end}
    local records=script("Trigger-Reaction-Manager/src/scripts/records")
    ActorManager.getCTNodeName=function(id) return id end
    local space=script("Trigger-Reaction-Manager/src/scripts/space",{TRRecords=records,PF1TR={api=api}})
    space.sync()
    local reaction=assert(records.opportunity("movement","watch",guard))
    assert(reaction.costs.aoo==1)
    reaction.enabled=true
    space.reach(reaction,true)
    local path={p(4,5),p(5,5),p(6,5),p(7,5)}
    local opt={execution="move/1",type="normal",delayMs=0}
    local function tactical(mode,policy)
        return assert(A.tacticalSearch(who,{speed=15,targets={guard},execution=opt.execution,
            profiles={{id="sword",type="melee",max=5}},objectives={{id="attack",movement=mode,
            threatPolicy=policy,profile="sword",target=guard}}}))
    end
    local function hit(set) return set[guard] and set[guard][key]=="watch" or false end
    assert(hit(A.threats(m.id,{path[1]},true)))
    assert(not A.path(who,path[4],15,{safe=true}))
    assert(tactical("normal","safe").status=="impossible")
    local lease,release
    if kind=="step" then
        local row=assert(tactical("step","safe").results[1])
        assert(row.options.type=="step" and hit(row.exposure) and not next(row.movementExposure))
        path,opt=row.path,row.options
        opt.delayMs=0
    elseif kind=="withdraw" then
        opt.type="withdraw"
        lease=assert(A.suppressThreat(m.id,{mover=who,execution=opt.execution,initial=true}))
    elseif kind=="success" or kind=="failure" then
        local function allow(_,g,k) return g.id==guard and k==key end
        local row=assert(tactical("normal",allow).results[1])
        assert(hit(row.conditionalExposure) and not next(row.movementExposure))
        local v=A.validatePath(who,path,{safe=true,conditional=allow,execution=opt.execution})
        local indices={}
        for _,tr in ipairs(v.transitions) do
            if hit(tr.conditionalExposure) then indices[#indices+1]=tr.index end
        end
        assert(table.concat(indices,",")=="1,2,3")
        -- Model the external skill result. No roll, rule or cost is owned by Geo.
        if kind=="success" then
            lease=assert(A.suppressThreat(m.id,{source=guard,registration=key,mover=who,
                execution=opt.execution,transitions=indices}))
            assert(not A.isCurrent(row))
            assert(hit(A.threats(m.id,{path[1]},true,{mover=who,execution="other",index=1})))
            assert(not hit(A.threats(m.id,{path[1]},true,{mover=who,execution=opt.execution,index=1})))
            local safe=assert(A.path(who,path[4],15,{safe=true,execution=opt.execution}))
            assert(not next(safe.movementExposure) and tactical("normal","safe").status=="feasible")
            path=safe.path
        end
    elseif kind=="expired" then
        lease=assert(A.suppressThreat(m.id,{mover=who,execution=opt.execution}))
        opt.safe=true
    end
    local v=assert(A.validatePath(who,path,opt))
    local trace=assert(A.traceMovement(who,path,opt))
    assert(v.valid and v.freshness=="valid")
    A.subscribe("test",function(e) committed[#committed+1]=e end)
    A.beforeMovement("test",function(e,resume)
        before[#before+1]=e
        if e.index==2 and (kind=="success" or kind=="expired") then
            release=resume
            return "suspend"
        end
    end)
    local done=0
    local id,s=A.executeMovement(who,path,opt,function() done=done+1 end)
    assert(id,s)
    if release then
        assert(s.status=="suspended" and #committed==1 and done==0)
        if kind=="expired" then assert(A.releaseSuppression(lease)); lease=nil end
        assert(release(true) and not release(true))
    end
    if kind=="expired" then
        assert(s.status=="interrupted" and s.cost==5 and #committed==1)
    else
        assert(s.status=="completed" and #committed==#path-1 and #before==#committed)
    end
    assert(done==1 and table.concat(deliveries,",")==expected,kind.." "..table.concat(deliveries,","))
    for i,e in ipairs(committed) do
        assert(e.index==i and e.type==opt.type and e.execution==opt.execution)
        local predicted=hit(v.transitions[i].movementExposure)
        for _,ev in ipairs({before[i],trace.transitions[i],e,e.transitions[1]}) do
            assert(hit(ev.movementExposure)==predicted and not next(ev.conditionalExposure))
        end
    end
    if lease then assert(A.releaseSuppression(lease) and not A.releaseSuppression(lease)) end
    assert(hit(A.threats(m.id,{path[1]},true,{mover=who,execution=opt.execution,index=1})))
    space.disconnect()
end
run("normal","1,2,3")
run("step","")
run("withdraw","2,3")
run("success","")
run("failure","1,2,3")
run("expired","")
print("Passed indexed enemy threats, step, Withdraw, scoped Acrobatics outcomes, paused safety and TR candidate delivery")
