-- Read-only PFRPG / 3.5E inputs. No DB lookups during named-script load.
-- Keep token sampling, map transforms and relationship writes in their owners.
function excluded(ct)
    return DB.getValue(ct,"pf1at_marker",0)==1 or DB.getValue(ct,"pf1wd_wall","")~=""
end

function config(node)
    local cfg={ignoreAllies=DB.getValue(node,"mg_ignore_allies",0)==1,enabled=DB.getValue(node,"mg_disabled",0)==0,
        active=DB.getValue(node,"mg_profile","")=="2" and 2 or 1}
    for i=1,2 do
        cfg[i]={mode=DB.getValue(node,"mg_mode"..i,""),value=DB.getValue(node,"mg_value"..i,0),
            minimum=DB.getValue(node,"mg_min"..i,0)}
    end
    return cfg
end

-- An off-tracker sheet can still display its native base reach.
function sheetReach(node)
    local ct=ActorManager.getCTNode(node)
    local _,base=ActorCommonManager.getSpaceReach(node)
    if ct then base=DB.getValue(ct,"reach",base) end
    return base or GameSystem.getDistanceUnitsPerGrid()
end

-- Native calcTokenSpace uses system units. Preserve map-unit rounding
-- on images whose scale differs from the game system.
function tokenSize(m,ct)
    local space=DB.getValue(ct,"space",m.units)
    local size=math.max(1,math.ceil(space/m.units))
    if GameSystem.getDistanceUnitsPerGrid()==m.units and TokenManager.calcTokenSpace then
        size=math.ceil(TokenManager.calcTokenSpace(space))
    end
    return space,size
end

-- Build the same single registry record for a CT update. CT space and reach
-- already reflect native size effects. Read only the profile from the PC sheet.
function read(m,ct)
    local actor=ActorManager.resolveActor(ct)
    local pc=ActorManager.getRecordType(actor)=="charsheet"
    local record=pc and ActorManager.getCreatureNode(actor) or ct
    local space,size=tokenSize(m,ct)
    if size>32 then return end
    return {space=space,size=size,record=record,pc=pc,name=DB.getValue(ct,"name",""),
        owner=ActorManager.getOwner(actor) or "",faction=DB.getValue(ct,"friendfoe","neutral"),
        base=DB.getValue(ct,"reach",m.units),config=config(record)}
end

-- Weapon hover uses zero for an unknown speed. Mounted mode discovery
-- preserves nil and can fall back to the special movement text.
function sheetSpeed(record,default)
    return DB.getValue(record,"speed.final",DB.getValue(record,"speed.total",default))
end

function speeds(a)
    local modes={}
    if not a.record or not DB then return modes end
    local function read(k,d) return DB.getValue(a.record,k,d) end
    local text=tostring(read("speed.special",""))
    if a.pc then modes.land=tonumber(sheetSpeed(a.record,nil))
    else text=tostring(read("speed","")).." "..text end
    modes.land=modes.land or tonumber(text:match("^%s*(%d+)"))
    for mode,n in text:lower():gmatch("(%a+)%s+(%d+)") do
        if mode=="fly" or mode=="swim" or mode=="climb" or mode=="burrow" or mode=="land" then modes[mode]=tonumber(n) end
    end
    return modes
end

function canContinue(id)
    if not ActorHealthManager or not ActorHealthManager.isDyingOrDead then return true end
    local actor=ActorManager.resolveActor(id)
    return actor and not ActorHealthManager.isDyingOrDead(actor)
end

function partnerHealthAvailable()
    return ActorHealthManager and ActorHealthManager.getHealthStatus and ActorHealthManager.isDyingOrDeadStatus
end
function incapacitated(id)
    local status=ActorHealthManager.getHealthStatus(id)
    return status and (ActorHealthManager.isDyingOrDeadStatus(status)
        or status==ActorHealthManager.STATUS_UNCONSCIOUS)
end
