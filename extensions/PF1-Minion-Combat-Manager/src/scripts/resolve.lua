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

-- Require live effect identities, not just a pair of Grappled flags.
local function record(actor,label,source,path)
    local found
    for _,node in ipairs(DB.getChildList(DB.findNode(actor.id),"effects")) do
        local owner=DB.getValue(node,"source_name","")
        if (not path or DB.getPath(node)==path) and DB.getValue(node,"label","")==label
            and DB.getValue(node,"isactive",1)==1
            and (owner==source or path and owner=="") then
            if found then return nil end
            found=DB.getPath(node)
        end
    end
    return found
end

function held(n,t)
    return n.state.bound and t.state.bound and field(n.id,"holding")==t.id
        and record(n,"Grappled",n.id,field(n.id,"grip"))
        and record(t,"Grappled",n.id,field(n.id,"held"))
end

function controller(t,n)
    if held(t,n) then
        return {owned=true,grip=field(t.id,"grip"),victim=field(t.id,"held"),pin=field(t.id,"pin")}
    end
    -- A manually linked pair can identify an opposing controller. Never
    -- guess from proximity, a lone label, or ambiguous sources.
    if not (t.state.bound and n.state.bound) or field(t.id,"holding")~="" then return end
    local grip=record(t,"Grappled",t.id)
    local victim=record(n,"Grappled",t.id)
    local pin=record(n,"Pinned",t.id)
    if grip and victim and (not n.state.conditions.Pinned or pin) then
        return {grip=grip,victim=victim,pin=pin}
    end
end

local function samePair(pair,prior)
    return pair and prior and pair.owned==prior.owned and pair.grip==prior.grip
        and pair.victim==prior.victim and pair.pin==prior.pin
end

local function remove(actor,path,source,label)
    local node=path~="" and DB.findNode(path)
    if not node or DB.getValue(node,"label","")~=label then return end
    local owner=DB.getValue(node,"source_name","")
    if owner~="" and owner~=source then return end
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
    for _,k in ipairs({"grip","held","pin","holding","mouth"}) do set(n.id,k) end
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
    local marker="[MCM "..(e.manual and "manual-" or "")..e.id.."."..e.nativeSequence.."."..roll.sType.."]"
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
    if m.cost=="replace" then
        assert(MCMWeapons.replaceable(e.action.attack,m.slot),"Invalid maneuver substitution")
    end
    if m.skill=="Escape Artist" then
        assert(n.escapeArtist==m.bonus and samePair(controller(t,n),m.pair),"Escape changed")
        local done=false
        local stop=MCMModifiers.skill({source=n.native,target=t.native,skill=m.skill,defense="CMD",
            defenseModifier=MCMCMB.defense(t,"grapple",0)-(t.nativeCMD or t.cmd),opposed=false},
            function(result)
                if done then return end
                done=true
                callback(result)
            end)
        if not done then e.cancelCheck=assert(stop,"No escape handle") end
        return
    end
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
    if m.kind=="Swallow Whole" then assert(canSwallow(n,t),"Mouth hold changed") end
    if m.kind=="Grapple" then assert(not t.state.bound and not n.state.bound,"Invalid grapple") end
    local ref,s
    if m.kind=="Escape" or m.kind=="Reverse" then
        assert(m.kind~="Reverse" or not n.state.conditions.Pinned,"Pinned")
        assert(samePair(controller(t,n),m.pair),"Grapple ended")
    else
        local ignored
        ref,ignored,s=MCMPlan.recheck(n,e.action,m.afterHit and m.slot or nil,m.afterHit)
    end
    local base,stat=MCMCMB.base(n,ref,m,MCMEconomy.options())
    MCMTurn.log(e,"Native CMB",m.kind.." base="..base.." stat="..stat.." planned="..m.bonus)
    local fx=MCMEffects.snapshot({},n,t,{type="melee"})
    -- Geo 0.10.3's automatic modifier hook explicitly handles sType
    -- "attack" only. Native CMB uses "grapple".
    MCMFeats.activate(n,e.action)
    local delta,offense=MCMFeats.maneuver(n,t,fx,e.action.feat,e.action.activated)
    local mod=base+delta
    if s then mod=mod+(s[m.slot].flank and not fx.noFlank and 2 or 0)-math.max(0,s[m.slot].cover-fx.cover) end
    -- The ruleset reads the generic CT/sheet CMD, not printed exceptions.
    local name=m.kind=="Trip" and "trip" or m.kind=="Blind" and "dirty trick" or "grapple"
    mod=mod+(t.nativeCMD or t.cmd)-MCMCMB.defense(t,name,m.legs or 0)
    local roll=ActionAttack.getGrappleRoll(n.native,{modifier=mod,stat=stat,range="M",label=m.kind})
    if PF1AutoDamage and PF1AutoDamage.annotateNPC then PF1AutoDamage.annotateNPC(roll,offense) end
    native(e,n,t,roll,callback)
end

-- A second native damage context must close before the owning check
-- can return. The original check verdict remains authoritative.
local function applyResult(e,n,t,m,result,callback)
    local a=e.action
    local margin=result.margin or result.total and result.total-(result.dc or t.nativeCMD or t.cmd or m.dc)
    if result.success and MCMSpecial.redundant(m,t) then
        MCMTurn.log(e,"Condition already resolved",m.kind)
        return callback(result)
    end
    if not result.success then
        if m.backfire and margin and margin<=-10 and not n.state.prone then add(n,"Prone",n) end
        if m.maintain and m.cost~="swift" then release(n) end
    elseif m.kind=="Reverse" then
        local pair=controller(t,n)
        assert(samePair(pair,m.pair) and not n.state.conditions.Pinned,"Grapple changed")
        local owner=DB.findNode(n.id)
        -- Swap controller on the two original effects, retaining duration
        -- and identity. No release, new initiation or opportunity event.
        EffectManager.setEffectSource(DB.findNode(pair.victim),owner)
        EffectManager.setEffectSource(DB.findNode(pair.grip),owner)
        if pair.owned then
            for _,key in ipairs({"grip","held","pin","holding","mouth"}) do set(t.id,key) end
        end
        set(n.id,"holding",t.id)
        set(n.id,"grip",pair.victim)
        set(n.id,"held",pair.grip)
        set(n.id,"pin")
        assert(held(n,t),"Ownership transfer failed")
    elseif m.kind=="Escape" then
        local pair=controller(t,n)
        assert(samePair(pair,m.pair),"Grapple changed")
        if pair.owned then release(t)
        else
            if pair.pin then remove(n,pair.pin,t.id,"Pinned") end
            remove(n,pair.victim,t.id,"Grappled")
            remove(t,pair.grip,t.id,"Grappled")
        end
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
        local p=m.grab and a and a.attack and a.attack.profiles[m.slot]
        set(n.id,"mouth",p and p.name=="bite" and t.id or "")
        set(n.id,"holding",t.id)
        set(n.id,"grip",add(n,"Grappled",n))
        set(n.id,"held",add(t,"Grappled",n))
    elseif m.kind=="Pin" then
        set(n.id,"pin",add(t,"Pinned",n,1))
    elseif m.kind=="Damage" or m.kind=="Swallow Whole" then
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

function apply(e,n,t,m,result,callback,continueDamage)
    local eligible=result.success and (m.kind=="Grapple" or m.kind=="Reverse" or m.maintain)
        and n.abilities and n.abilities.constrict
    if not eligible then return applyResult(e,n,t,m,result,callback) end
    local once=false
    applyResult(e,n,t,m,result,function(receipt)
        if once then return end
        once=true
        if receipt.status~="resolved" then return callback(receipt) end
        local function dispatchDamage()
            if not MCMActor.opponent(t.id,n.map) then return callback(result) end
            local actor=MCMActor.read(n.id)
            if actor.state.blocked or not held(actor,MCMActor.target(t.id,actor)) then return callback(result) end
            local damage=PF1AutoDamageRecords.copy(eligible)
            local roll=ActionDamageD20.getRoll(actor.native,damage)
            native(e,actor,t,roll,function(final)
                callback(final.status=="resolved" and result or final)
            end)
        end
        if continueDamage then return continueDamage(dispatchDamage) end
        dispatchDamage()
    end)
end

-- A mouth hold is different from any other Grab. A restored checkpoint
-- without positive start-of-turn evidence must wait for another turn.
function canSwallow(n,t)
    return n.generated and n.generated.swallow and n.generated.swallow.internal
        and n.sizeCategory and t.sizeCategory and n.sizeCategory>t.sizeCategory
        and not t.state.conditions.Pinned and not n.grappleRake
        and field(n.id,"mouth")==t.id and MCMAbilities.heldAtStart(n,t)
end
function swallow(n,t)
    assert(canSwallow(n,t),"Mouth hold changed")
    local a=n.generated.swallow
    local label="Swallowed (AC "..a.ac..", cut "..a.cut.." hp); Grappled; DMGO: "..a.internal
    -- Source and victim are retained by the native effect. Replace only
    -- the two original owned grip effects after all immediate damage.
    local path=add(t,label,n)
    release(n)
    MCMTurn.tell("Swallowed. GM handles containment, escape and cutting free. Remove the Swallowed effect on exit.")
    return path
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
