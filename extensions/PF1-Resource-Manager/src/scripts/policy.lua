-- Both rulesets currently share the d20 adapter. Never infer a policy from an NPC name.
local pf={name="PFRPG", poisonDoses=true}
local dnd={name="3.5E", poisonDoses=false}
function current()
    return DataCommon.isPFRPG() and pf or dnd
end

function owner(ct)
    assert(type(ct)=="string" and ct:match("^combattracker%.list%.id%-%d+$"),"Expected CT path")
    local node=assert(DB.findNode(ct),"Missing combatant")
    local actor=assert(ActorManager.resolveActor(node),"Invalid combatant")
    if ActorManager.isPC(actor) then
        local pc=ActorManager.getCreatureNodeName(actor)
        assert(RMStore.sheet(pc),"Missing PC link")
        return pc
    end
    return ct
end

-- Including the path prevents an entry copied from another CT node inheriting its identity.
function identify(ct,create)
    local path=owner(ct)
    local node=DB.findNode(ct)
    local stamp=DB.getValue(node,"pf1rmidentity","")
    local prefix=ct.."|"
    if stamp:sub(1,#prefix)~=prefix then
        assert(create and Session.IsHost,"Unknown combatant identity")
        stamp=prefix..RMStore.uid()
        DB.setValue(node,"pf1rmidentity","string",stamp)
    end
    return {ct=ct,owner=path,stamp=stamp}
end

function valid(ref)
    if not ref then return true end
    local ok,value=pcall(identify,ref.ct,false)
    return ok and ref.stamp==value.stamp and ref.owner==value.owner
end
