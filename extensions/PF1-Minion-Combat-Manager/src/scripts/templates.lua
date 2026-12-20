-- Numeric switches make the same bounded schema usable in the editor and DB.
fields={
    {"kill","Defeat probability",100},{"damage","Raw damage",10},{"effective","Effective damage",10},
    {"near","Proximity",10},{"melee","Prefer melee",10},{"ranged","Prefer ranged",10},
    {"flank","Seek flank",1},{"sneak","Seek precision",1},{"cover","Avoid cover",10},
    {"risk","Avoid exposure",10},{"distance","Preferred ft",120},{"minimum","Min skill %",100},
    {"single","Single attacks",1},{"full","Full attacks",1},{"step","Five-foot steps",1},
    {"move","Move and attack",1},{"approach","Approach",1},{"away","Move away",1},
    {"exposed","Allow exposure",1},{"acro","Acrobatics",1},{"fast","Full speed",1},
    {"allowMelee","Allow melee",1},{"allowRanged","Allow ranged",1},{"count","Choices",20,1},
    {"charge","Charge preview only",1},{"nearest","Nearest priority",1}
}
local standard={kill=15,damage=1,effective=3,near=1,melee=2,ranged=0,flank=1,sneak=1,
    cover=1,risk=3,distance=0,minimum=70,single=1,full=1,step=1,move=1,approach=1,away=0,
    exposed=1,acro=0,fast=0,allowMelee=1,allowRanged=1,count=5,charge=0,nearest=0}
local presets={
    Mindless={nearest=1,risk=0,flank=0,sneak=0,cover=0},
    ["Standard Melee"]={},Aggressive={risk=0,damage=4,kill=25,charge=1},
    Defensive={risk=8,exposed=0,away=1,cover=5},
    Rogue={acro=1,fast=1,minimum=60,kill=25},
    Ranged={ranged=8,melee=0,distance=30,away=1,cover=4},
    Skirmisher={ranged=4,distance=20,away=1,acro=1,risk=6,fast=1}
}
local function copy(name,settings)
    local result={name=name}
    for _,f in ipairs(fields) do
        local k=f[1]
        result[k]=math.max(f[4] or 0,math.min(f[3],math.floor(tonumber(settings[k]) or standard[k])))
    end
    return result
end

local function default(n)
    if n.intelligence and n.intelligence<=2 then return "Mindless" end
    if n.sneak then return "Rogue" end
    if n.ranged and not n.melee then return "Ranged" end
    return "Standard Melee"
end

local function path(group,key)
    return "pf1mcm."..group..".k"..key:gsub(".",function(c) return string.format("%02x",c:byte()) end)
end
local function typePath(node)
    local source,name=MCMActor.identity(node)
    if source=="" and name=="" then return end
    return path("types",source~="" and "record/"..source or "name/"..name)
end
local function encode(t)
    local data={t.name}
    for _,f in ipairs(fields) do data[#data+1]=f[1].."="..t[f[1]] end
    return table.concat(data,"|")
end
local function read(node,key)
    local data=node and DB.getValue(node,key or "settings","") or ""
    local name=data:match("^([^|]+)|")
    if name then
        local values={}
        for k,v in data:gmatch("|(%a+)=(%d+)") do values[k]=v end
        return copy(name,values)
    end
end
function get(name)
    if presets[name] then return copy(name,presets[name]) end
    return read(DB.findNode(path("custom",name)))
end
function resolve(n)
    local node=DB.findNode(n.id)
    local group=typePath(node)
    return read(node,"mcm.tactics") or (group and read(DB.findNode(group))) or get(default(n))
end
function names()
    local list={"Mindless","Standard Melee","Aggressive","Defensive","Rogue","Ranged","Skirmisher"}
    local root=DB.findNode("pf1mcm.custom")
    local custom={}
    if root then
        for _,node in ipairs(DB.getChildList(root)) do
            local t=read(node)
            if t then custom[#custom+1]=t.name end
        end
    end
    table.sort(custom)
    for _,name in ipairs(custom) do list[#list+1]=name end
    return list
end
function save(name,settings)
    assert(Session.IsHost and not presets[name] and #name<=32 and name:match("^%w[%w _%-]*$"),"Use a unique custom name (1-32 letters, digits, spaces or dashes)")
    local t=copy(name,settings)
    DB.setValue(assert(DB.createNode(path("custom",name))),"settings","string",encode(t))
    return t
end
function remember(n,t,group)
    assert(Session.IsHost)
    local node=assert(DB.findNode(n.id))
    local data=t and encode(copy(t.name,t)) or ""
    if group then
        local key=assert(typePath(node),"No NPC identity")
        DB.setValue(assert(DB.createNode(key)),"settings","string",data)
        if t then DB.setValue(node,"mcm.tactics","string","") end
    else DB.setValue(node,"mcm.tactics","string",data) end
end
