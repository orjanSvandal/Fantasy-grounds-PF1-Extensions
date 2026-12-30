-- Policy is independent of the options and the native roll adapter.
local handlers={}
local fiveCategories={none=true,half=true,threeQuarters=true,total=true}
local categories={none=true,partial=true,cover=true,soft=true,total=true}
local function copy(t)
    if type(t)~="table" then return t end
    local out={}
    for k,v in pairs(t) do out[k]=copy(v) end
    return out
end
function register(key,priority,fn)
    if type(key)~="string" or key=="" then return nil,"invalid handler key" end
    if fn==nil then handlers[key]=nil; return true end
    if type(fn)~="function" or type(priority)~="number" or priority%1~=0 then return nil,"invalid handler" end
    handlers[key]={key=key,priority=priority,fn=fn}
    return true
end
-- Shared validation for hypothetical attack and range queries.
function position(a,p,m)
    if not p then return MGGrid.point(a.x,a.y,a.size) end
    if type(p)~="table" or (p.map and p.map~=m.id) or (p.size and p.size~=a.size)
        or (p.epoch and (p.epoch~=m.epoch or p.mapRef~=m)) or (p.id and p.id~=a.id)
        or type(p.x)~="number" or type(p.y)~="number" or p.x%1~=0 or p.y%1~=0
        or not MGGrid.validHeight(p) or not MGGrid.inside(m,p.x,p.y,a.size) then return end
    return {x=p.x,y=p.y,size=a.size,elevation=p.elevation,z=p.z}
end
local function actor(ref)
    local id=type(ref)=="string" and ref or MGNative.resolve(ref)
    return MGRegistry.actors[id]
end
local function distance(n) return n==nil or (type(n)=="number" and n>=0 and n<math.huge) end
function evaluate(source,target,opt)
    if not Session.IsHost then return nil,"host only" end
    if type(opt)~="table" or (opt.type~="melee" and opt.type~="ranged")
        or not distance(opt.min) or not distance(opt.max) then return nil,"invalid attack" end
    local a,b=actor(source),actor(target)
    if not a or not b or a==b or a.map~=b.map then return nil,"invalid actors" end
    local m=MGRegistry.maps[a.map]
    if not m or MGRegistry.freshness(m)~="valid" then return nil,"geometry not current" end
    local from,to=position(a,opt.position,m),position(b,opt.targetPosition,m)
    if not from or not to then return nil,"invalid position" end
    local properties={}
    if opt.properties~=nil then
        if type(opt.properties)~="table" then return nil,"invalid properties" end
        for k,v in pairs(opt.properties) do
            if type(k)~="string" or (type(v)~="boolean" and type(v)~="number" and type(v)~="string") then
                return nil,"expected scalar attack properties"
            end
            properties[k]=v
        end
    end
    local weapon
    if m.five and opt.weapon then
        local why
        weapon,why=MGFive.weapon(a,opt.weapon)
        if not weapon then return nil,why end
        if weapon.type~=opt.type then return nil,"attack type mismatch" end
        if weapon.reach and not opt.max then
            local q={}
            for k,v in pairs(opt) do q[k]=v end
            q.max=weapon.reach
            opt=q
        end
    end
    local raw,why=MGPlans.attackGeometry(a,b,opt,from,to)
    if not raw then return nil,why end
    local cover=raw.cover.kind
    if cover=="cover" and raw.cover.hard~="cover" then cover="soft" end
    local ctx={attacker=a.id,target=b.id,map=m.id,position=from,targetPosition=to,type=opt.type,
        hypothetical=not not (opt.position or opt.targetPosition),properties=properties,
        geometry=raw,effective={cover=cover,flanking=raw.flanking.flanking},errors={}}
    if weapon and weapon.type=="ranged" then
        ctx.range=MGFive.bands(a,weapon,raw.distance,raw.distanceSource)
    end
    local allowed=m.five and fiveCategories or categories
    if not m.portable and opt.type=="ranged" and MGWeapons then
        MGWeapons.bonuses(ctx.effective,not properties.spell and MGWeapons.hasPointBlank(a),raw.distance)
    end
    local list={}
    for _,h in pairs(handlers) do list[#list+1]=h end
    table.sort(list,function(x,y)
        if x.priority~=y.priority then return x.priority<y.priority end
        return x.key<y.key
    end)
    for _,h in ipairs(list) do
        local ok,c,f=pcall(function()
            local patch=h.fn(copy(ctx))
            if patch==nil then return end
            if type(patch)~="table" or (patch.cover~=nil and not allowed[patch.cover])
                or (patch.flanking~=nil and type(patch.flanking)~="boolean") then error("invalid patch") end
            return patch.cover,patch.flanking
        end)
        if not ok then ctx.errors[#ctx.errors+1]=h.key
        else
            if c then ctx.effective.cover=c end
            if f~=nil then ctx.effective.flanking=f and raw.flanking.flanking end
        end
    end
    return ctx
end
