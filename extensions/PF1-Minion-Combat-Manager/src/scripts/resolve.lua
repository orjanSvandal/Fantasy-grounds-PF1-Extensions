-- Host-only native actions. Keep the listener until a target-specific verdict
-- (or the damage application receipt) arrives. No inference from elapsed time.
function available()
    local d=PF1AutoDamageData
    return d and d.actorId and d.getValue and d.onResolved and d.offResolved and d.onContextClosed and
        ActionsManager and ActionsManager.actionDirect and ActionAttack and ActionAttack.getGrappleRoll
        and EffectManager and EffectManager.addEffectByTable
end

local function add(actor,label,n,rounds,targets)
    local node=assert(EffectManager.addEffectByTable(actor.native,{sName=label,sSource=n.id,
        nDuration=rounds or 0,nInit=n.init or 0,sTargets=targets}),"Cannot apply "..label)
    return DB.getPath(node)
end

local function field(id,key)
    return DB.getValue(DB.findNode(id),"mcm."..key,"")
end
local function set(id,key,value)
    DB.setValue(DB.findNode(id),"mcm."..key,"string",value or "")
end

function held(n,t)
    return field(n.id,"holding")==t.id and n.state.bound and t.state.bound and
        DB.findNode(field(n.id,"grip")) and DB.findNode(field(n.id,"held"))
end

local function remove(actor,path,source,label)
    local node=path~="" and DB.findNode(path)
    if not node or DB.getValue(node,"label","")~=label then return end
    if DB.getValue(node,"source_name",source)~=source then return end
    for _,record in ipairs(DB.getChildList(DB.findNode(actor.id),"effects")) do
        if DB.getPath(record)==path then return EffectManager.removeEffectByNode(actor.native,node) end
    end
end

function release(n)
    local target=field(n.id,"holding")
    if target=="" then return end
    remove(n,field(n.id,"grip"),n.id,"Grappled")
    if DB.findNode(target) then
        local t={id=target,native=ActorManager.resolveActor(target)}
        remove(t,field(n.id,"held"),n.id,"Grappled")
        remove(t,field(n.id,"pin"),n.id,"Pinned")
    end
    for _,k in ipairs({"grip","held","pin","holding"}) do set(n.id,k) end
end

-- A stand declaration applies only to the Prone records that were
-- present before the reaction. Never remove a newly applied knockdown.
function proneRecords(n)
    local query=EffectQueryManager and EffectQueryManager.getEffectsDataByText
    if not query then return end
    local ids={}
    for _,record in ipairs(query(n.native,"Prone",{bIgnoreExpire=true})) do
        if record.node then ids[#ids+1]=DB.getPath(record.node) end
    end
    table.sort(ids)
    return table.concat(ids,"|")
end

function stand(n)
    assert(n.state.stand,"Cannot stand")
    EffectManager.removeCondition(n.native,"Prone")
    assert(not MCMActor.read(n.id).state.prone,"Prone is still active")
end

local function native(e,n,t,roll,callback)
    local d=PF1AutoDamageData
    local source,target=d.actorId(n.native),d.actorId(t.native)
    e.nativeSequence=(e.nativeSequence or 0)+1
    local marker="[MCM "..e.id.."."..e.nativeSequence.."."..roll.sType.."]"
    roll.sDesc=roll.sDesc.." "..marker
    local listening=true
    local receive
    local function stop()
        listening=false
        d.offResolved(receive)
    end
    receive=function(id,s,v)
        if not listening or source~=s or target~=v then return end
        local function read(k) return d.getValue(id,s,k,v) end
        if read("TYPE")~=roll.sType or not (read("DESCRIPTION") or ""):find(marker,1,true) then return end
        local result=read("RESULT")
        if roll.sType=="damage" then
            if read("DAMAGEAPPLIED")==nil then return end
            result="success"
        elseif not result then return end
        stop()
        local won=result=="hit" or result=="critical hit" or result=="success"
        if not won and result~="miss" and result~="failure" and result~="fumble" then
            return callback({status="error",message="Uncertain native result "..result})
        end
        -- Capture the target verdict before data expiry. A child or reaction
        -- may still own the context after onResolved.
        local receipt={status="resolved",success=won,total=read("TOTAL"),dc=roll.nDefenseVal}
        local waiting=true
        local unsubscribe=d.onContextClosed(id,function(closed,problem)
            if not waiting or closed~=id then return end
            waiting=false
            callback(problem and {status="error",message=problem} or receipt)
        end)
        if waiting then
            if not unsubscribe then return callback({status="error",message="Native context unavailable"}) end
            e.cancelCheck=function() waiting=false; unsubscribe() end
        end
    end
    assert(d.onResolved(receive),"Action data unavailable")
    e.cancelCheck=stop
    if e.manual then ActionsManager.actionDirect(n.native,roll.sType,{roll},{{t.native}})
    else MCMModifiers.call(n.native,roll.sType,ActionsManager.actionDirect,n.native,roll.sType,{roll},{{t.native}}) end
end

function dispatch(e,n,t,m,callback)
    if m.kind=="Feint" then
        assert(MCMSpecial.feintDC(t)==m.dc and MCMSpecial.feintModifier(t)==m.modifier and n.bluff,"Feint data changed")
        local done=false
        local stop=MCMModifiers.skill({source=n.native,target=t.native,skill="Bluff",dc=m.dc,
            modifier=m.modifier,opposed=false},function(result)
            if not done then done=true; callback(result) end
        end)
        if not done then e.cancelCheck=assert(stop,"No Feint handle") end
        return
    end
    assert(available() and t.cmd and n.cmb==e.npc.cmb,"Maneuver data changed")
    if m.maintain then assert(held(n,t),"Grapple ended") end
    if m.kind=="Grapple" then assert(t.caster and not t.state.bound and not n.state.bound,"Invalid grapple") end
    local ref,_,s=MCMPlan.recheck(n,e.action,m.afterHit and m.slot or nil)
    local base,stat=MCMCMB.base(n,ref,m,MCMEconomy.options())
    MCMTurn.log(e,"Native CMB",m.kind.." base="..base.." stat="..stat.." planned="..m.bonus)
    local fx=MCMEffects.snapshot({},n,t,{type="melee"})
    -- Geo 0.10.3's automatic modifier hook explicitly handles sType
    -- "attack" only. Native CMB uses "grapple".
    MCMFeats.activate(n,e.action)
    local delta,offense=MCMFeats.maneuver(n,t,fx,e.action.feat,e.action.activated)
    local mod=base+delta+(s[m.slot].flank and not fx.noFlank and 2 or 0)-math.max(0,s[m.slot].cover-fx.cover)
    -- The ruleset reads the generic CT/sheet CMD, not printed exceptions.
    mod=mod+(t.nativeCMD or t.cmd)-m.baseDC
    local roll=ActionAttack.getGrappleRoll(n.native,{modifier=mod,stat=stat,range="M",label=m.kind})
    if PF1AutoDamage and PF1AutoDamage.annotateNPC then PF1AutoDamage.annotateNPC(roll,offense) end
    native(e,n,t,roll,callback)
end

function apply(e,n,t,m,result,callback)
    local a=e.action
    local margin=result.margin or result.total and result.total-(result.dc or t.nativeCMD or t.cmd or m.dc)
    if result.success and MCMSpecial.redundant(m,t) then
        MCMTurn.log(e,"Condition already resolved",m.kind)
        return callback(result)
    end
    if not result.success then
        if m.backfire and margin and margin<=-10 and not n.state.prone then add(n,"Prone",n) end
        if m.maintain then release(n) end
    elseif m.kind=="Trip" then
        add(t,"Prone",n)
    elseif m.kind=="Blind" then
        local duration=1
        if m.greater then duration=DiceManager.evalDie("d4") end
        add(t,"Blinded",n,duration+math.floor(math.max(0,margin or 0)/5))
    elseif m.kind=="Feint" then
        a.feinted,a.extended=true,m.extended
        if m.shared then add(t,"@CA",n,1) end
        if m.alone and not m.shared then
            set(n.id,"feint",t.id)
            set(n.id,"feintUntil",tostring(DB.getValue("combattracker.round",0)+1))
        end
    elseif m.kind=="Grapple" then
        set(n.id,"holding",t.id)
        set(n.id,"grip",add(n,"Grappled",n))
        set(n.id,"held",add(t,"Grappled",n))
    elseif m.kind=="Pin" then
        set(n.id,"pin",add(t,"Pinned",n,1))
    elseif m.kind=="Damage" then
        local ref=MCMPlan.recheck(n,a)
        local dmg=ref.steps[1].damage
        local fx=MCMEffects.snapshot({},n,t,ref.profiles[1])
        local adjustment=MCMFeats.evaluate(n,ref,1,t,{},fx,a.feat,true,a.activated).damage.modifier
        dmg.clauses[1].modifier=(dmg.clauses[1].modifier or 0)+adjustment
        dmg.label=dmg.label or ref.label
        return native(e,n,t,ActionDamageD20.getRoll(n.native,dmg),callback)
    end
    callback(result)
end

function start(n,a)
    local id=field(n.id,"feint")
    if id~="" then
        if n.feintTarget==id and id==a.target and a.attack and a.attack.hasMelee then a.feinted=true end
        set(n.id,"feint")
        set(n.id,"feintUntil")
    end
    if not (a.special and a.special.maintain) and field(n.id,"holding")~="" then release(n) end
end
