-- Host CT double-clicks only. No initiative, target list or modifier ownership.
local current
function busy() return current and current.running end
function discard()
    local job=current
    current=nil
    if job and job.cancelCheck then job.cancelCheck() end
    if job and job.window then job.window.close() end
end
function removed(id)
    if current and (current.action.actor==id or current.action.target==id) then discard() end
end
function closed()
    if current and not current.running then current=nil end
end

local function targets(n)
    if ModifierStack and ModifierStack.getTargeting and not ModifierStack.getTargeting() then return end
    local list=TargetingManager.getFullTargets(n.native)
    if list and #list==1 then
        local node=ActorManager.getCTNode(list[1])
        local id=node and DB.getPath(node)
        if id and MCMActor.opponent(id,n.map) then return id end
    end
end

local function protect(job,fn)
    if current~=job then return end
    local ok,why=pcall(fn)
    if not ok then
        discard()
        MCMTurn.tell("NPC attack stopped. "..tostring(why))
    end
end

local function dispatch(job,index)
    local a=job.action
    if index>#a.attack.steps then return discard() end
    local n=MCMActor.read(a.actor)
    assert(not MCMTurn.suspended() and CombatManager.getActiveCT()==job.node,"Turn changed")
    if index>1 and not MCMActor.opponent(a.target,n.map) then return discard() end
    assert(targets(n)==a.target,"Target changed")
    assert(n.x==a.destination.x and n.y==a.destination.y,"Position changed")
    assert(not n.missingVerdict,"NPC verdict API unavailable")
    local r=MCMPlan.routine(n,a)
    if index==a.attack.haste and r.haste~=index then return discard() end
    assert(MCMEconomy.weapon(n.state,r,false,index),"Attack restricted")
    local t=MCMActor.target(a.target,n)
    local scenarios=assert(MCMPlan.details(n,r,t,n,MCMPlan.partners(n)),"Position changed")
    local fx=MCMEffects.snapshot({},n,t,r.profiles[index])
    MCMFeats.apply(n,a,r,index,t,scenarios[index],fx)
    local p=MCMAbilities.prepare(n,a.target,r,index,a.feat)
    local done=false
    local function closedStep(id,problem,verdict)
        if done or current~=job then return end
        done=true
        protect(job,function()
            assert(not problem,problem)
            assert(MCMAbilities.record(p,id,verdict),"Unknown attack outcome")
            if p and verdict.hit and r.steps[index].trip and MCMActor.opponent(a.target,n.map) then
                local now=MCMActor.read(a.actor)
                local live,target,sc=MCMPlan.recheck(now,a,index)
                local trip=MCMSpecial.onHitTrip(now,live,index,target,sc[index],nil)
                if trip then
                    job.manual,job.npc,job.id,trip.afterHit=true,now,id,true
                    return MCMResolve.dispatch(job,now,target,trip,function(result)
                        protect(job,function()
                            job.cancelCheck=nil
                            assert(result.status=="resolved","Trip unresolved")
                            MCMResolve.apply(job,now,MCMActor.target(a.target,now),trip,result,function()
                                dispatch(job,index+1)
                            end)
                        end)
                    end)
                end
            end
            dispatch(job,index+1)
        end)
    end
    -- Deliberately outside MCMModifiers.call. The GM owns manual modifiers.
    local id,why=PF1AutoDamage.executeNPCStep(n.native,t.native,r.steps[index],r.full,closedStep)
    assert(id,why)
end

function pick(i)
    local j=current
    if not j or j.running then return end
    if not i then return discard() end
    protect(j,function()
        local v=assert(j.list[i])
        j.action.feat=v.feat
        j.running=true
        local w=j.window
        if w then
            if w.remember.getValue()==1 then
                -- Never remember permission to treat a future roll as an Attack action.
                MCMTemplates.attackPreference(j.node,j.key,v.feat.vital and "" or "use:"..v.feat.key,w.group.getValue()==1)
            else MCMTemplates.attackPreference(j.node,j.key,"",w.group.getValue()==1) end
            j.window=nil
            w.close()
        end
        dispatch(j,1)
    end)
end

local function offer(node,row,line,combo)
    if not Session.IsHost or not MCMActor.hostile(node) or CombatManager.getActiveCT()~=node or not MCMActor.canAct(node)
        or MCMTurn.suspended() or MCMRun.running() or not PF1AutoDamage or not PF1AutoDamage.npcReady
        or not PF1AutoDamage.npcReady() or not PF1MapGeometry or not PF1AutoDamageMechanics then return false end
    if current then return true end
    local n=MCMActor.read(DB.getPath(node))
    if n.missingVerdict then MCMTurn.tell("Auto Damage 1.8.11 required for hit-dependent abilities"); return false end
    local id=targets(n)
    if not id then return false end
    local _,_,combos=CombatManager2.parseAttackLine(n.native,line)
    local key
    for i,c in ipairs(combos or {}) do
        if table.concat(c,",")==table.concat(combo,",") then key=DB.getPath(row).."/"..i end
    end
    local r
    for _,ref in ipairs(n.attacks) do if ref.key==key and ref.line==line then r=ref end end
    if not r or not MCMEconomy.weapon(n.state,r,false) then return false end
    for _,step in ipairs(r.steps) do
        if not (step.damage and step.damage.clauses and step.damage.clauses[1]) then return false end
    end
    local choices=MCMAbilities.choices(n,r,MCMFeats.alternatives(n,r))
    local relevant=r.trip or n.abilities.rend or n.abilities.tw or (r.full and n.abilities.gap)
    if #choices==1 and not (n.track and relevant) and not r.haste and not n.sneak then return false end
    local t=MCMActor.target(id,n)
    local scenarios=MCMPlan.details(n,r,t,n,MCMPlan.partners(n))
    if not scenarios then return false end
    local plan={npc=n,choices={[r.key]=choices},cache={},base=MCMStats.reference(n),template=MCMTemplates.resolve(n)}
    local list=MCMObjectives.variants(plan,t,r,scenarios)
    local j={node=node,key=r.full and "full" or "single",list=list,action={actor=n.id,target=id,attack=r,bab=n.bab,
        destination={x=n.x,y=n.y,size=n.size}}}
    local pref=MCMTemplates.attackPreference(node,j.key)
    current=j
    if #list==1 then pick(1); return true end
    for i,v in ipairs(list) do
        if not v.feat.vital and pref=="use:"..v.feat.key and not Input.isControlPressed() then pick(i); return true end
    end
    local w=assert(Interface.openWindow("mcm_manual",""))
    j.window=w
    w.heading.setValue(n.name.." / "..r.label.." vs "..DB.getValue(DB.findNode(id),"name","target"))
    for i=1,4 do
        local v=list[i]
        w["choice"..i].setVisible(v~=nil)
        if v then
            local label=v.feat.key=="" and "Printed attack" or v.feat.key
            if v.feat.vital then label="Attack action only - "..label end
            local c=v.outcome.components and v.outcome.components[1]
            if c and c.adjust then
                w["choice"..i].setTooltipText(string.format("First attack %+g net, %.1f%% hit, %.1f damage per hit. Excludes GM modifiers.",c.adjust,c.hit*100,c.perHit or 0))
            end
            w["choice"..i].setStateText(0,(i==1 and "* " or "")..label..(v.outcome.expected and string.format("   %.1f expected damage",v.outcome.expected) or ""))
        end
    end
    return true
end

function intercept(node,row,line,combo)
    local ok,handled=pcall(offer,node,row,line,combo)
    if ok then return handled end
    local owned=current~=nil
    if owned then discard() end
    if MCMTurn.debugEnabled() then Debug.console("Minion NPC options",handled) end
    return owned
end
