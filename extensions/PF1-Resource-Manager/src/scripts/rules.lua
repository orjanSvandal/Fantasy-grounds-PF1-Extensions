local abilities = { str="strength", dex="dexterity", con="constitution",
    int="intelligence", wis="wisdom", cha="charisma" }

local function named(node, kind, name)
    local list = ({class="classes", ranks="skilllist", cl="spellset"})[kind]
    if not list then return end
    local value
    for _,row in RMStore.ordered(DB.getChildList(node,list)) do
        local label = DB.getValue(row,kind=="class" and "name" or "label","")
        local sub = DB.getValue(row,"sublabel","")
        if sub ~= "" then label = label.." ("..sub..")" end
        if label:lower() == name then
            assert(not value, "Ambiguous "..kind.." "..name)
            value = DB.getValue(row,kind=="class" and "level" or kind,0)
        end
    end
    return value
end

function stat(owner, key, ctx)
    local name = key:lower()
    local kind, arg = name:match("^(%a+):(.+)$")
    if kind == "var" then return (ctx.variables or {})[arg] end
    if name == "cl" and ctx.casterLevel then return ctx.casterLevel end
    if name == "slvl" then return ctx.spellLevel end
    local actor = ActorManager.resolveActor(ctx.actor or owner)
    assert(actor, "No actor for "..key)
    if kind == "pw" then
        assert(PF1StatEffects and PF1StatEffects.API_VERSION == 1, "Power Words v1 unavailable")
        local n, err = PF1StatEffects.resolveStat(actor, key:sub(4))
        return assert(n,err)
    end
    local node = ActorManager.getCreatureNode(actor)
    if kind then return named(node,kind,arg) end
    if name == "hd" and not ActorManager.isPC(actor) then
        return tonumber(tostring(DB.getValue(node,"hd","")):match("^%d+"))
    end
    if name == "level" or name == "hd" or name == "bab" then
        return ActorManager35E.getAbilityScore(actor,name=="hd" and "level" or name)
    end
    if abilities[name] then return ActorManager35E.getAbilityScore(actor,abilities[name]) end
    local ability = abilities[name:match("^(%a%a%a)mod$")]
    if ability then return ActorManager35E.getAbilityBonus(actor,ability) end
end

-- The native shared flag is cleared by CombatManager2 at turn END.
function native(owner, name)
    assert(name=="swift" or name=="immediate" or name=="aoo", "Unknown native action")
    local actor = ActorManager.resolveActor(owner)
    local ct = actor and ActorManager.getCTNode(actor)
    assert(ct, "No combat tracker entry for "..owner)
    local aoo = name=="aoo"
    local field = aoo and "aoo" or "immediate"
    local limit = aoo and DB.getValue(ct,"aoomax",0) or 1
    local used = DB.getValue(ct,field,0)
    local available = math.max(0,limit-used)
    local reason
    if name=="swift" and not CombatManager.isActive(ct) then
        available,reason = 0,"Swift requires the owner's turn"
    elseif available == 0 then
        reason = aoo and "No attacks of opportunity left" or "Swift/Immediate already used"
    end
    return {key=DB.getPath(ct,field), ct=ct, actor=actor, field=field, used=used,
        value=available, maximum=limit, reason=reason, name=name}
end

function spend(info, amount)
    assert(DB.getValue(info.ct,info.field,0)==info.used, "Native action changed")
    if info.field=="aoo" then
        local msg = {sSourceNode=ActorManager.getCreatureNodeName(info.actor)}
        for i=1,amount do ActionAttack.handleApplyAoO(msg) end
    else
        DB.setValue(info.ct,"immediate","number",1)
    end
    assert(DB.getValue(info.ct,info.field,0)==info.used+amount, "Native action update failed")
end

function undo(info)
    DB.setValue(info.ct,info.field,"number",info.used)
end

-- This is the *notification* sent by the ruleset after an opportunity
-- attack, not an attack picker. It has no correlated success reply.
function notifyAoO(owner)
    assert(ActionAttack and type(ActionAttack.notifyApplyAoO)=="function","Native AoO notification unavailable")
    ActionAttack.notifyApplyAoO(ActorManager.resolveActor(owner))
end
