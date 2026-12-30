-- Percentages are stored as integers. Choice fields use zero-based codes.
fields={
 {"rule","Target rule",2,0,{"Utility","Raw damage","Nearest"},"Strict priority before scoring"},
 {"eff","Damage efficiency",100,0,nil,"Percent of damage capped at remaining HP"},
 {"finish","Defeat value",200,0,nil,"Percent of a reference turn for reaching -1 HP"},
 {"knee","Defeat threshold",100,1,nil,"Chance at which defeat receives full proportional weight"},
 {"persist","Persistence",100,0,nil,"Maximum switching cost in percent of one turn"},
 {"style","Combat style",2,0,{"Adaptive","Melee","Ranged"},"Approach or keep distance from the closest enemy"},
 {"position","Style strength",100,0,nil,"Value of a complete positional improvement"},
 {"policy","Route policy",2,0,{"Prefer safe","Calculated","Free"},"Prefer safe routes but retain legal exposed alternatives"},
 {"limit","Fall tolerance",100,0,nil,"Extra cost for each percentage point above this risk"},
 {"protect","Self protection",300,0,nil,"Price of losing all current HP, in percent of a turn"},
 {"team","Teamwork",100,0,nil,"Share of extra allied damage"},
 {"control","Control",100,0,nil,"Share of enemy output prevented"},
 {"horizon","Forecast",2,0,{"Now","Response","Next turn"},"Include allies and enemy response, then own follow-up"},
 {"single","Single attacks",1},{"full","Full attacks",1},{"step","Five-foot steps",1},
 {"move","Move and attack",1},{"approach","Approach",1},{"away","Move away",1},
 {"allowMelee","Allow melee",1},{"allowRanged","Allow ranged",1},{"count","Visible groups",20,1}
}
local order={"High","Moderate","Low","Animal","Mindless","Rogue","Ranged","Skirmisher","Defensive","Aggressive"}
local presets={
 High={0,100,95,60,6,0,0,1,12,100,85,90,2},
 Moderate={0,65,35,70,30,1,20,1,15,100,35,40,1},
 Low={0,15,8,85,75,1,20,1,20,80,5,10,1},
 Animal={1,0,0,70,0,0,0,0,0,0,0,0,0},
 Mindless={2,0,0,70,0,0,0,2,100,0,0,0,0},
 Rogue={0,90,65,65,12,0,0,1,10,110,70,65,2},
 Ranged={0,75,45,70,15,2,80,1,8,120,30,45,1},
 Skirmisher={0,70,40,70,10,2,95,1,12,110,30,45,2},
 Defensive={0,85,35,75,25,0,0,0,5,180,60,90,1},
 Aggressive={0,35,55,60,10,1,55,1,30,45,15,20,1}
}
local function copy(name,settings,base)
    local result={name=name}
    base=base or presets[name] or presets.Moderate
    for i,f in ipairs(fields) do
        local v=tonumber(settings[f[1]]) or base[i] or (f[1]=="count" and 5 or 1)
        result[f[1]]=math.max(f[4] or 0,math.min(f[3],math.floor(v)))
    end
    return result
end

function default(n)
    local i=n.intelligence or 0
    return i>=16 and "High" or i>=10 and "Moderate" or i>=3 and "Low" or i>=1 and "Animal" or "Mindless"
end

-- Convert in memory. Leave the original string untouched until an explicit save.
function migrate(name,v)
    local b=v.nearest==1 and "Mindless" or v.exposed==0 and "Defensive" or
        v.acro==1 and "Rogue" or presets[name] and name or "Moderate"
    local sum=(v.damage or 0)+(v.effective or 0)
    if sum>0 then
        v.eff=math.floor(100*(v.effective or 0)/sum+.5)
        v.finish=math.floor(100*(v.kill or 0)/(10*sum)+.5)
    end
    local diff=(v.melee or 0)-(v.ranged or 0)
    v.style=diff>0 and 1 or diff<0 and 2 or 0
    v.position=math.min(100,math.abs(diff)*10)
    if v.exposed==0 then v.policy=0 end
    local t=copy(name,v,presets[b])
    t.legacy=true
    return t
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
    local data={t.name,"schema=2"}
    for _,f in ipairs(fields) do data[#data+1]=f[1].."="..t[f[1]] end
    return table.concat(data,"|")
end
local function read(node,key)
    local data=node and DB.getValue(node,key or "settings","") or ""
    local name=data:match("^([^|]+)|")
    if name then
        local values={}
        for k,v in data:gmatch("|(%a+)=(%d+)") do values[k]=tonumber(v) end
        assert(not values.schema or values.schema<=2,"Unsupported tactical template schema")
        if values.schema~=2 then return migrate(name,values) end
        return copy(name,values)
    end
end
function get(name)
    if name=="Standard Melee" then name="Moderate" end
    if presets[name] then return copy(name,{}) end
    local t=read(DB.findNode(path("custom",name)))
    if not t and name:match(" %- legacy$") then
        t=read(DB.findNode(path("custom",name:gsub(" %- legacy$",""))))
        if t then t.name=name end
    end
    return t
end
function resolve(n)
    local node=DB.findNode(n.id)
    local group=typePath(node)
    return read(node,"mcm.tactics") or (group and read(DB.findNode(group))) or get(default(n))
end
function names()
    local list={}
    for _,name in ipairs(order) do list[#list+1]=name end
    local root=DB.findNode("pf1mcm.custom")
    local custom={}
    if root then
        for _,node in ipairs(DB.getChildList(root)) do
            local t=read(node)
            if t then custom[#custom+1]=presets[t.name] and t.name.." - legacy" or t.name end
        end
    end
    table.sort(custom)
    for _,name in ipairs(custom) do list[#list+1]=name end
    return list
end
local function write(node,key,data)
    local old=DB.getValue(node,key,"")
    if old~="" and not old:find("|schema=2|",1,true) and DB.getValue(node,key.."_v1","")=="" then
        DB.setValue(node,key.."_v1","string",old)
    end
    DB.setValue(node,key,"string",data)
end
function save(name,settings)
    assert(Session.IsHost and name~="Standard Melee" and not presets[name] and #name<=32 and name:match("^%w[%w _%-]*$"),"Use a unique custom name (1-32 letters, digits, spaces or dashes)")
    local t=copy(name,settings)
    write(assert(DB.createNode(path("custom",name))),"settings",encode(t))
    return t
end
function remember(n,t,group)
    assert(Session.IsHost)
    local node=assert(DB.findNode(n.id))
    local data=t and encode(copy(t.name,t)) or ""
    if group then
        local key=assert(typePath(node),"No NPC identity")
        write(assert(DB.createNode(key)),"settings",data)
        if t then write(node,"mcm.tactics","") end
    else write(node,"mcm.tactics",data) end
end

-- Only a choice identifier is persistent. No targets, checks or actions.
function attackPreference(node,kind,value,group)
    local key="mcm.manual_"..kind
    local path=typePath(node)
    if value==nil then
        local own=DB.getValue(node,key,"")
        if own~="" then return own end
        local shared=path and DB.findNode(path)
        return shared and DB.getValue(shared,key,"") or ""
    end
    if group and path then
        DB.setValue(DB.createNode(path),key,"string",value)
        value=""
    end
    DB.setValue(node,key,"string",value)
end
