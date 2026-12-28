-- Only the host reads/writes the authoritative ledger. Sheet mirrors are for display.
local records, combat, epoch, serial = {}, {}, 0, 0
local path = "pf1rm.ledger"

-- Some named FG script environments lack ipairs.
local function advance(list,index)
    index=index+1
    if list[index]~=nil then return index,list[index] end
end
function ordered(list)
    return advance,list,0
end

function copy(v)
    if type(v)=="undefined" then return nil end
    if type(v) ~= "table" then return v end
    local t = {}
    for k,item in pairs(v) do t[k] = copy(item) end
    return t
end

function uid()
    serial = serial + 1
    return "r"..epoch.."_"..serial
end

function sheet(owner)
    return type(owner)=="string" and owner:match("^charsheet%.id%-%d+$") and DB.findNode(owner)
end

function all()
    return records
end
function clock()
    return combat
end
function read(owner)
    if Session.IsHost then return records[owner] or {} end
    local pc = sheet(owner)
    if pc then return Utility.decodeJSON(DB.getValue(pc,"pf1rmview","{}")) or {} end
    return {}
end

local function mirror(owner)
    local pc = sheet(owner)
    if not pc then return end
    local view = {}
    for id,r in pairs(records[owner] or {}) do
        if not r.pool then view[id]=r end
    end
    DB.setValue(pc,"pf1rmview","string",Utility.encodeJSON(view))
end

function save()
    local permanent = {}
    for owner,rows in pairs(records) do
        for id,r in pairs(rows) do
            if not r.temporary then
                permanent[owner] = permanent[owner] or {}
                permanent[owner][id] = r
            end
        end
    end
    local json = assert(Utility.encodeJSON({records=permanent,combat=combat}))
    DB.setValue(path,"string",json)
end

function publish(owners)
    for owner in pairs(owners) do
        local ok,err = pcall(mirror,owner)
        if not ok then ChatManager.SystemMessage("Resource view update failed: "..tostring(err)) end
    end
end

function snapshot()
    return copy({version=1,records=records,combat=combat})
end

function replace(data)
    local old, oldCombat = records, combat
    records,combat = copy(data.records),copy(data.combat)
    local ok,err = pcall(save)
    if not ok then records,combat=old,oldCombat; error(err,0) end
    publish(old)
    publish(records)
end

function onInit()
    if not Session.IsHost then return end
    epoch = DB.getValue("pf1rm.epoch",0)+1
    DB.setValue("pf1rm.epoch","number",epoch)
    local data = assert(Utility.decodeJSON(DB.getValue(path,"{}")), "Invalid resource ledger")
    records,combat = data.records or {},data.combat or {}
    publish(records)
end
