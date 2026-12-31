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

function stacked(profile)
    return current().poisonDoses and profile.kind=="poison" and
        (not profile.stacking or profile.stacking=="pf1-identical-poison")
end
function exposureDC(profile,active,doses)
    if not stacked(profile) then
        assert(doses==1,"Grouped doses require Pathfinder poison")
        return profile.baseDC
    end
    assert(doses==1 or profile.method=="ingested" or profile.method=="inhaled","Resolve each injury separately")
    return profile.baseDC+2*((active and active.doses or 0)+doses-1)
end
function acceptDose(case,count)
    local p=case.profile
    if case.doses>0 and not stacked(p) then
        if p.stacking=="refresh" then case.remaining=p.checks end
        return false
    end
    local extra=case.doses==0 and count-1 or count
    if case.remaining then case.remaining=case.remaining+extra*(p.extraChecks or math.floor(p.checks/2)) end
    case.doses=case.doses+count
    if stacked(p) then case.dc=case.dc+2*extra end
    if not p.keepStreak then case.streak=0 end
    return true
end
