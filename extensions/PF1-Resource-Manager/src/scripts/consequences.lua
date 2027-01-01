-- The native ruleset owns modifiers, stacking, immunities and effect expiry.
local labels={abilityDamage="Ability Damage",abilityDrain="Ability Drain",abilityPenalty="Ability Penalty"}
local stats={STR=true,DEX=true,CON=true,INT=true,WIS=true,CHA=true}
function validate(item)
    if labels[item.kind] then
        assert(stats[item.ability],"Use STR, DEX, CON, INT, WIS or CHA")
        RMFormula.sample(item.amount,true)
    elseif item.kind=="condition" then
        assert(item.name:match("^[%a %-]+$") and ActionCore.isCondition(item.name:lower()),"Expected native condition")
    elseif item.kind=="damage" then
        RMFormula.sample(item.amount,true)
        assert(not item.damageType or item.damageType:match("^[%a ,%-]+$"),"Invalid damage type")
    else error("Unknown consequence") end
    if item.duration then
        assert(item.kind=="abilityPenalty" or item.kind=="condition","Only temporary modifiers may have a duration")
        RMFormula.rounds(item.duration,true)
    end
end

function submit(w,item)
    validate(item)
    local target=ActorManager.resolveActor(w.target.ct)
    local faces=labels[item.kind] and {}
    local amount=item.amount and RMFormula.sample(item.amount,false,faces)
    if item.kind=="damage" then
        local actor=w.source and ActorManager.resolveActor(w.source.ct) or target
        local roll=ActionDamageD20.getRoll(actor,{label=w.profile.name,bOngoing=true,modifier=amount,
            dmgtype=item.damageType or "",tActionTags=RMSaves.tags(w.profile)})
        roll.sPF1RMRequest=w.request
        ActionsManager.actionDirect(actor,"damage",{roll},{{target}})
        return
    end
    -- Never enqueue an unacknowledged delayed add then retry it.
    assert(not EffectManager.isDelayedUpdate(),"Native effect batch in progress. Adjudicate component.")
    local text="STACK; "..w.profile.name.."; "
    if labels[item.kind] then text=text..labels[item.kind].."; "..item.ability..": -"..amount
    else text=text..item.name end
    local duration=item.duration and RMFormula.rounds(item.duration) or 0
    local node=EffectManager.addEffectByTable(target,{sName=text,nDuration=duration,
        nInit=DB.getValue(DB.findNode(w.target.ct),"initresult",0),sSource=w.source and w.source.ct or "",
        nGMOnly=w.profile.secret and 1 or 0})
    assert(node,"Effect was not confirmed. Check immunity or prevention.")
    if faces and #faces>0 and ActionsManager.createActionMessage and Comm and Comm.deliverChatMessage then
        local sum=0
        for i=1,#faces do sum=sum+faces[i].result end
        local roll={sType="dice",sDesc=w.profile.name.." - "..item.ability.." "..labels[item.kind].." ("..item.amount..")",
            aDice=faces,nMod=amount-sum,bSecret=w.profile.secret}
        Comm.deliverChatMessage(ActionsManager.createActionMessage(target,roll))
    end
    RMAffliction.resolve(w.request,"applied",{node=DB.getPath(node),amount=amount,duration=duration})
end

function damageResolved(_,target,roll)
    if not roll or not roll.sPF1RMRequest then return end
    local w=RMStore.extra().pending
    if w and w.request==roll.sPF1RMRequest and w.items and w.items[w.index].kind=="damage"
        and target and ActorManager.getCreatureNodeName(target)==w.target.owner then
        RMAffliction.resolve(w.request,"applied","Native health resolved")
    end
end
function onInit()
    if Session.IsHost then GameManager.addEventFunction("onDamagePostResolve",damageResolved) end
end
