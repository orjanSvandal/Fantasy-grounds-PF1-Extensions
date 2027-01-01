-- The GM has to confirm that printed statistics are pre-rage and that
-- the classic PF1 mode applies. Never infer a class level from hit dice.
local rage="Rage; STR: 4 morale; CON: 4 morale; SAVE: 2 morale will; AC: -2"
local function existing(node,name)
    for _,effect in ipairs(DB.getChildList(node,"effects")) do
        if DB.getValue(effect,"isactive",1)~=0 and DB.getValue(effect,"label",""):lower():match("^"..name.."%f[%A]") then return effect end
    end
end
local function actor(node)
    return {id=DB.getPath(node),native=ActorManager.resolveActor(node),generated=MCMGeneration.read(node)}
end
local function add(n,label,target,duration)
    local e=EffectManager.addEffectByTable(n.native,{sName=label,sSource=n.id,sTargets=target,
        nDuration=duration or 0,nInit=DB.getValue(DB.findNode(n.id),"initresult",0)})
    assert(e,"Effect not confirmed. Check the Combat Tracker")
    return DB.getPath(e)
end
local function permitted(n,a)
    if not a or not a.price or not MCMActive.ready(n,a) then return false end
    local state=MCMEconomy.state(n)
    return state.free and not state.conditions.Fatigued and not state.conditions.Exhausted
end
local function owned(node)
    local path=DB.getValue(node,"mcmabilities.rage.effect","")
    local e=path~="" and DB.findNode(path)
    return e and DB.getParent(DB.getParent(e))==node and DB.getValue(e,"label","")==rage and e
end
local function stop(node,n)
    local effect=owned(node)
    if not effect then return end
    local rounds=DB.getValue(node,"mcmabilities.rage.used",1)
    EffectManager.removeEffectByNode(n.native,effect)
    DB.setValue(node,"mcmabilities.rage.effect","string","")
    if not MCMEconomy.condition(n,"Fatigued") and not MCMEconomy.condition(n,"Exhausted") then
        add(n,"Fatigued",nil,2*rounds)
    end
end
local function debit(node,n,a,round,count)
    MCMActive.pay(n,a)
    DB.setValue(node,"mcmabilities.rage.round","number",round)
    DB.setValue(node,"mcmabilities.rage.used","number",count)
end
function upkeep(node)
    if not node or DB.getValue(node,"mcmabilities.rage.effect","")=="" then return end
    local round=DB.getValue("combattracker.round",0)
    if round==DB.getValue(node,"mcmabilities.rage.round",-1) or not owned(node) then return end
    local n=actor(node)
    local a=n.generated and n.generated.rage
    if not a or not PF1ResourceManager then return MCMTurn.tell("Rage upkeep needs GM review") end
    if MCMActor.incapacitated(node) or not MCMActive.ready(n,a) then return stop(node,n) end
    debit(node,n,a,round,DB.getValue(node,"mcmabilities.rage.used",1)+1)
end
function offer(plan,t,item)
    local n=plan.npc
    local a=n.generated and n.generated.rage
    if item.opening or item.release or not a or not item.attack.hasMelee or not plan.template or plan.template.allowMelee~=1 then return end
    if plan.rageReady==nil then
        plan.rageReady=permitted(n,a) and not existing(DB.findNode(n.id),"rage") or false
    end
    if not plan.rageReady then return end
    -- Optional mode with a bounded estimate of the two points of
    -- additional Strength bonus on a conventional primary melee attack.
    local value=0
    for i,p in ipairs(item.attack.profiles) do
        local step=item.attack.steps[i]
        local result=item.outcome.components[i]
        if p.type=="melee" and not step.noWeaponDamage and step.attack.stat=="strength" and result then
            value=value+result.hit*(step.scale or 2)
        end
    end
    if value<=0 then return end
    local option={}
    for k,v in pairs(item) do option[k]=v end
    option.rage=true
    option.control=(option.control or 0)+math.min(plan.base,value)
    option.availability="Rage (estimate, one round now)"
    return option
end
function activate(node)
    local n=actor(node)
    local a=n.generated and n.generated.rage
    assert(not (EffectManager.isDelayedUpdate and EffectManager.isDelayedUpdate()),"Effects pending")
    assert(permitted(n,a) and not existing(node,"rage") and not MCMActor.incapacitated(node),"Rage unavailable")
    debit(node,n,a,DB.getValue("combattracker.round",0),1)
    DB.setValue(node,"mcmabilities.rage.effect","string",add(n,rage))
end

function command(node,id)
    assert(node==CombatManager.getActiveCT() and not MCMRun.running() and not MCMManual.busy()
        and not MCMTurn.suspended(),"Finish the current action first")
    assert(not MCMActor.incapacitated(node),"Actor unavailable")
    local n=actor(node)
    if id=="calm" then return stop(node,n) end
    if id=="rage" then return activate(node) end
    -- Only an explicitly printed fixed-bonus smite. The GM confirms
    -- swift availability and adjudicates DR and exceptional first hits.
    local a=n.generated and n.generated.smite
    assert(a and a.price and MCMEconomy.state(n).swift and not existing(node,"smite evil"),"Smite unavailable")
    local targets=TargetingManager.getFullTargets(n.native)
    assert(#targets==1,"Select one evil target")
    local ct=ActorManager.getCTNode(targets[1])
    local sheet=ActorManager.getCreatureNode(targets[1])
    assert(ct and ct~=node and sheet and not ActorHealthManager.isDyingOrDead(ct),"Invalid target")
    local alignment=DB.getValue(sheet,"alignment",""):lower():gsub("^%s+",""):gsub("%s+$","")
    assert(alignment:match("^[lnc]e$") or alignment=="lawful evil" or alignment=="neutral evil" or alignment=="chaotic evil" or alignment=="evil","Confirm evil alignment")
    MCMActive.pay(n,a)
    add(n,string.format("Smite Evil; ATK: %d; DMG: %d; AC: %d deflection",a.attack,a.damage,a.ac),DB.getPath(ct))
end
