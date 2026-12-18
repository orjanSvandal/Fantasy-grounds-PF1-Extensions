-- Drive the real persistence adapter with a CT link and native AoO receipt.
local sheet="charsheet.id-00001"
local ct="combattracker.list.id-00002"
local id=sheet..".pf1tr.id-00003"
local nodes,handlers,callbacks={},{},{}
local function node(path)
    if not nodes[path] then nodes[path]={path=path} end
    return nodes[path]
end
local function path(n) return type(n)=="table" and n.path or n end
node(sheet)
node(ct)
node(id)
local values={[id..".enabled"]=1,[id..".day"]=2,[id..".turn"]=1,[id..".aoo"]=1,[ct..".aoo"]=0,[ct..".aoomax"]=1}
DB={
    getPath=path,getName=function(v) return path(v):match("[^.]+$") end,
    getChildList=function(n,name)
        local p=path(n)..(name and "."..name or "")
        if p=="charsheet" then return {node(sheet)} end
        if p=="combattracker.list" then return {node(ct)} end
        if p==sheet..".pf1tr" then return {node(id)} end
        return {}
    end,
    findNode=function(p) return nodes[p] end,
    getValue=function(n,key,default)
        if type(n)=="table" then
            if n.path==ct and key=="link" then return "charsheet",sheet end
            return values[n.path.."."..key] or default
        end
        return values[n] or key
    end,
    getChild=function(n,key)
        local p=n.path.."."..key
        if values[p]~=nil then return node(p) end
    end,
    setValue=function(p,_,v) node(p); values[p]=v end,
    deleteNode=function(n) values[n.path]=nil; nodes[n.path]=nil end,
    addHandler=function(p,event,fn) handlers[p..event]=fn end}
ActorManager={resolveActor=function(v) return v end,isPC=function() return true end,
    getCreatureNodeName=function() return sheet end}
ActionAttack={handleApplyAoO=function(msg)
    assert(msg.sSourceNode==ct)
    values[ct..".aoo"]=values[ct..".aoo"]+1
    handlers["combattracker.list.*.aooonUpdate"](node(ct..".aoo"))
end}
CombatManager={getCombatantNodes=function() return {node(ct)} end}
for _,name in ipairs({"AddCombatantEffectHandler","DeleteCombatantEffectHandler","TurnStart","TurnEnd","RoundStart"}) do
    local key=name
    CombatManager["setCustom"..key]=function(fn) callbacks[key]=fn end
end
local env={error=error}
for _,key in ipairs({"count","spend","reset","aoo","useAoO","present","live","relation","status"}) do
    env[key]=TRRecords[key]
end
local api=PF1TR.new(env)
TRNative.catalog(api)
TRRecords.install(api)
local r=assert(api.saved[id])
assert(r.ready and TRRecords.ct(sheet)==ct)
assert(api.consume(api.reserve(r,{source=ct})))
assert(not r.ready and values[ct..".aoo"]==1)
values[ct..".aoo"]=0
callbacks.TurnStart(node(ct))
assert(r.ready)
assert(api.consume(api.reserve(r,{source=ct})))
values[ct..".aoo"]=0
callbacks.TurnStart(node(ct))
assert(not r.ready)
api.reset("day",sheet)
assert(r.ready)
values[id..".event"]="attack"
values[id..".phase"]="preliminary"
handlers["charsheet.*.pf1tr.*onChildUpdate"](node(id))
assert(api.has("attack","preliminary") and not api.has("manual","test"))
handlers["combattracker.list.*onDelete"](node(ct))
assert(not api.has("attack","preliminary"))
handlers["combattracker.list.*.linkonUpdate"](node(ct..".link"))
assert(api.has("attack","preliminary"))
handlers["charsheet.*.pf1tr.*onDelete"](node(id))
assert(not next(api.saved))
print("DB indexing, CT relinking, native AoO receipt and turn callbacks passed")
