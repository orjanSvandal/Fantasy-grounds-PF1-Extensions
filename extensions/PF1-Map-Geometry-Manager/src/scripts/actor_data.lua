-- Read-only PFRPG / 3.5E inputs. No DB lookups during named-script load.
-- Keep token sampling, map transforms and relationship writes in their owners.
function excluded(ct)
    if MGStartup and MGStartup.portable() then return false end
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
    if m.portable then
        -- CoreRPG updateSizeHelper sizes the token in system grid units.
        -- Convert its space to this image's units only after sizing it.
        local unit=GameSystem.getDistanceUnitsPerGrid()
        if not unit or unit<=0 then unit=m.units end
        local space=DB.getValue(ct,"space",0)
        if space<=0 then
            local native=m.five and ActorCommonManager and ActorCommonManager.getSpaceReach
            space=native and native(ct) or unit
        end
        local ratio=space/unit
        local n=TokenManager.calcTokenSpace and TokenManager.calcTokenSpace(space) or ratio
        return ratio*m.units,math.max(1,math.ceil(n)),m.units/unit
    end
    local space=DB.getValue(ct,"space",m.units)
    local size=math.max(1,math.ceil(space/m.units))
    if GameSystem.getDistanceUnitsPerGrid()==m.units and TokenManager.calcTokenSpace then
        size=math.ceil(TokenManager.calcTokenSpace(space))
    end
    return space,size
end

-- Same dimension convention as Spell Targeting. Resolve once during CT sync.
local tSizeHeight = { fine = 0.5, diminutive = 1, tiny = 2.5, small = 5, medium = 5,
    large = 10, huge = 15, gargantuan = 20, colossal = 30 }
local tSizeShort = { f = "fine", d = "diminutive", t = "tiny", s = "small", m = "medium", l = "large",
    h = "huge", g = "gargantuan", c = "colossal" }

function creatureHeight(ct, space, creature, actor)
    -- The tracker usually records the creature's exact space. Read the size
    -- when that value is missing or 5 ft, which can be a single-cell default
    -- for creatures smaller than Small. This never changes their XY footprint.
    if space > 0 and space ~= 5 then return space end
    actor = actor or ActorManager.resolveActor(ct)
    creature = creature or ct
    local size = tostring(DB.getValue(creature, "size", "")):lower():match("^%s*(%a+)%s*$")
    local height = tSizeHeight[tSizeShort[size] or size]
    if height then return height end
    local creatureType = DB.getValue(creature, "type", ""):lower():gsub("%b()", " ")
    for word in creatureType:gmatch("%a+") do
        if tSizeHeight[word] then return tSizeHeight[word] end
    end
    local legacy = ActorManager35E or ActorManager2
    local isSize = (ActorCommonManager and ActorCommonManager.isCreatureSizeDnD3) or (legacy and legacy.isSize)
    if actor and isSize then
        for category, feet in pairs(tSizeHeight) do
            if isSize(actor, category) then return feet end
        end
    end
    return 5
end

-- Build the same single registry record for a CT update. CT space and reach
-- already reflect native size effects. Read only the profile from the PC sheet.
function read(m,ct)
    local actor=ActorManager.resolveActor(ct)
    local pc=ActorManager.getRecordType(actor)=="charsheet"
    local record=pc and ActorManager.getCreatureNode(actor) or ct
    local space,size,scale=tokenSize(m,ct)
    if size>32 then return end
    if m.portable then
        -- A private CT override cannot change the ruleset's native reach.
        local default=m.five and m.units/scale or 0
        local reach=tonumber(DB.getValue(ct,"mg_mapreach",-1)) or -1
        if reach<0 then reach=(tonumber(DB.getValue(ct,"reach",default)) or default)*scale end
        local row={config={enabled=true,active=1,{},{}},bodyHeight=space>0 and space or size*m.units,space=space,size=size,
            record=record,pc=pc,name=DB.getValue(ct,"name",""),base=math.max(0,reach),
            faction=DB.getValue(ct,"friendfoe","neutral"),owner=ActorManager.getOwner(actor) or ""}
        if m.five then row.speed=MGFive.speed(record,pc) end
        return row
    end
    return {bodyHeight=creatureHeight(ct,space,record,actor),space=space,size=size,record=record,pc=pc,name=DB.getValue(ct,"name",""),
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
