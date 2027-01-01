local api
-- Resolve PC links once per CT change. Native getCTFromNode scans the CT.
local linked,bySheet={},{}
function ct(path)
    if not path then return end
    if path:match("^combattracker%.list%.") then return path end
    if api then return bySheet[path] end
    return ActorManager.getCTNodeName(path)
end
local function read(node,key,default)
    local v=DB.getValue(node,key,default)
    if v=="" then return default end
    return v
end
function owner(v)
    if type(v)=="string" then
        if v:match("^charsheet%.") then return v end
        if linked[v] then return linked[v] end
    end
    local actor=v and ActorManager.resolveActor(v)
    if not actor then return end
    if ActorManager.isPC(actor) then return ActorManager.getCreatureNodeName(actor) end
    return ActorManager.getCTNodeName(actor)
end
function relation(a,b)
    if not a or not b then return end
    if a==b then return "self" end
    local left,right=ct(a),ct(b)
    if left and left==right then return "self" end
    local x,y=ActorManager.getFaction(left),ActorManager.getFaction(right)
    if x and x~="" and x==y then return "ally" end
    if x=="friend" and y=="foe" or y=="friend" and x=="foe" then return "enemy" end
end
function present(r)
    local id=ct(r.owner)
    return id~=nil and id~=""
end
function status(r,why)
    local node=r.owner:match("^charsheet%.") and DB.findNode(r.id)
    if not node then return end
    local path=r.owner..".pf1trstatus."..DB.getName(node)
    if DB.getValue(path,"")~=why then DB.setValue(path,"string",why) end
end
function live(path,e)
    local id=ct(path)
    return id and DB.findNode(id) and
        (not e.source or DB.findNode(e.source)) and (not e.target or DB.findNode(e.target))
end
function key(value)
    return "k"..tostring(value):gsub(".",function(c) return string.format("%02x",string.byte(c)) end)
end
local function counter(pool,kind,source)
    local base="pf1trdata.counters."..key(pool).."."..kind
    if kind=="once" and source then return base.."."..key(source) end
    return base
end
function count(pool,kind,source)
    return DB.getValue(counter(pool,kind,source),0)
end
function spend(pool,kind,source)
    DB.setValue(counter(pool,kind,source),"number",count(pool,kind,source)+1)
end
function reset(pool,kind,source)
    local node=DB.findNode(counter(pool,kind,source))
    if node then DB.deleteNode(node) end
end
function aoo(r)
    local node=ct(r.owner) and DB.findNode(ct(r.owner))
    if not node or not DB.getChild(node,"aoomax") then return nil,"No native AoO tracker" end
    return DB.getValue(node,"aoo",0),DB.getValue(node,"aoomax",0)
end
function useAoO(r)
    ActionAttack.handleApplyAoO({sSourceNode=ct(r.owner)})
end
function ranks(path,name)
    for _,node in TRSpace.ordered(DB.getChildList(path..".skilllist") or {}) do
        local label=DB.getValue(node,"label","")
        local sub=DB.getValue(node,"sublabel","")
        if sub~="" then label=label.." ("..sub..")" end
        if label:lower()==name:lower() then
            local n=DB.getValue(node,"ranks",ActorManager.isPC(path) and 0 or -1)
            if n>=0 then return n end
        end
    end
end
function readReaction(node)
    local id=DB.getPath(node)
    local r={id=id,owner=id:match("^(.-)%.pf1tr%."),conditions={},costs={}}
    if id:find("%.pf1trdraft%.") then
        r.owner=id:match("^(.-)%.pf1trdraft%.")
        r.draft=true
    end
    if r.draft or id:find("%.pf1tr%.trx_") or DB.getValue(node,"ext_provider","")~="" then
        TRExternal.read(node,r)
    end
    for k,v in pairs({name="Reaction",description="",event="manual",phase="test",source="all",target="all",
        outcome="",mode="none",pass="unchanged",fail="unchanged",link="",executor="",producer="",pool="",
        destination="source",range="unlimited",stat="",rate="1",endpoint="source",base=0,minimum=0,priority=0,order=0}) do
        r[k]=read(node,k,v)
    end
    if r.event=="state" then
        r.category=read(node,"category",nil)
        r.property=read(node,"property",nil)
        r.needsProperty=r.category=="condition" and not r.property
        r.afterrecord=read(node,"afterrecord",nil)
    end
    -- Previously skill and class shared a single field. Read that field
    -- only for its matching mode and keep each new selection independently.
    if r.range=="ranks" or r.range=="caster" or r.range=="ability" then
        local class=r.stat:match("^spellset%.id%-%d+$")
        local old=(r.range=="caster" and class) or (r.range=="ranks" and not class and r.stat)
        r.stat=read(node,"stat_"..r.range,old or "")
    end
    for _,k in TRSpace.ordered({"enabled","auto","original","effect","sight"}) do r[k]=read(node,k,0)==1 end
    for _,k in TRSpace.ordered({"day","round","turn","once","aoo"}) do
        local n=read(node,k,0)
        if n>0 then r.costs[k]=n end
    end
    for _,row in TRSpace.ordered(DB.getChildList(node,"conditions") or {}) do
        local kind=read(row,"kind","")
        if kind=="powerwords_state" and r.category=="health" and not r.afterrecord then r.captureOwnerHealth=true end
        table.insert(r.conditions,{kind=kind,who=read(row,"who","owner"),value=read(row,"value","")})
    end
    return r
end
local opportunities={
    movement={"Movement","movement","leave"},
    ranged={"Ranged Attack","attack","before"},
    stand={"Stand Up from Prone","mcm_provoke","stand"},
}
function opportunity(kind,id,path,link)
    local spec=opportunities[kind]
    if not spec then return nil,"Unknown opportunity" end
    local r={id=id,owner=path,name="AoO - "..spec[1],enabled=false,auto=false,
        event=spec[2],phase=spec[3],source="enemy",target="all",destination="source",
        range="reach",endpoint="source",costs={aoo=1},link=link or "",
        description="Choose your melee weapon attack or resolve manually."}
    if kind=="movement" then r.costs.once=1; r.pool="Movement AoO"
    elseif kind=="ranged" then r.conditions={{kind="attack",value="ranged"}} end
    return r
end

function cleavingFinish(id,path)
    return {id=id,owner=path,name="Cleaving Finish",event="state",phase="after",category="health",
        property="hp",source="self",target="enemy",link="@attack",destination="otherReach",
        costs={round=1},conditions={
            {kind="powerwords_state",value="[BEFORE.T.HP] >= 0"},
            {kind="powerwords_state",value="[AFTER.T.HP] < 0"},
            {kind="powerwords_state",value="[ACTION.VALUE:MELEE] = 1"}}}
end
function saveConditions(item,rows)
    local list=DB.createChild(item,"conditions")
    for _,c in TRSpace.ordered(rows) do
        local node=DB.createChild(list)
        DB.setValue(node,"kind","string",c.kind)
        DB.setValue(node,"value","string",c.value)
    end
end
function enable(r,on)
    if not DB.findNode(r.id) then return false end
    DB.setValue(r.id..".enabled","number",on and 1 or 0)
    return true
end

local function hp(actor)
    return GameManager.getRecordFieldValue(actor,"hptotal",0)-GameManager.getRecordFieldValue(actor,"wounds",0)
end
function conditions(a)
    if TRConditions then TRConditions.register(a) end
    local attack={attack=true,cmb=true,confirmation=true}
    for key,events in pairs({attack=attack,critical={attack=true,confirmation=true},skill={skill=true},save={save=true},level={spell=true},
        damage={damage=true},status={health=true}}) do
        local field=key
        a.registerCondition(key,{events=events,test=function(c,r,e)
            if field=="damage" then
                if not e.types or not next(e.types) then return nil end
                return e.types[c.value:lower()]==true
            end
            if e[field]==nil then return nil end
            return tostring(e[field]):lower()==c.value:lower()
        end})
    end
    for _,k in TRSpace.ordered({"required","forbidden","hp","ranks","actor","condition","originalResult","result"}) do
        local field=k
        a.registerCondition(field,{test=function(c,r,e)
            if field=="originalResult" or field=="result" then
                if not e[field] then return nil end
                return e[field]==c.value:lower()
            end
            local path,why=TRSpace.resolveRole(c.who or "owner",r,e)
            if not path then return nil,why end
            local actor=path and ActorManager.resolveActor(path)
            if not actor or c.value=="" then return nil end
            if field=="actor" then return path==c.value or owner(path)==c.value end
            if field=="condition" then return EffectManager.hasCondition(actor,c.value,{bIgnoreExpire=true})==true end
            if field=="hp" then return tonumber(c.value) and hp(actor)<=tonumber(c.value) end
            if field=="ranks" then
                local name,n=c.value:match("^(.-)%s*>=%s*(%d+)$")
                local value=name and ranks(owner(path),name)
                if not value or value<0 then return nil end
                return value>=tonumber(n)
            end
            local present=EffectManager.hasText(actor,c.value,{bIgnoreExpire=true})
                or EffectManager.hasCondition(actor,c.value,{bIgnoreExpire=true})
            return (not not present)==(field=="required")
        end})
    end
end
local function update(node,scanning)
    local id=DB.getPath(node)
    local root=id:match("^(.-%.pf1tr%.[^.]+)")
    if root and DB.findNode(root) then
        local old=api.saved[root]
        local r=api.register(readReaction(DB.findNode(root)))
        if r.external and scanning~=true then TRExternal.changed(old,r) end
    end
end
-- A converted row authorizes only its own producer-held route. The original
-- roll table, chain guard, target, visibility and lease stay with Auto Damage.
function afterDamageRule(path,percent)
    if not Session.IsHost or not TRState.hasHistory() or not DB.createChild then return end
    local node=DB.findNode(path)
    local root=path:match("^(charsheet%.[^.]+)") or path:match("^(combattracker%.list%.[^.]+)")
    if not root or not node or DB.getValue(node,"pf1ad_after_percent")==nil then return end
    local marker=DB.getValue(node,"pf1ad_after_rule","")
    if marker~="" then return root..".pf1tr."..marker end
    local relative=path:sub(#root+2)
    local rows={{kind="powerwords_state",value="ACTION.DAMAGEAPPLIED > 0"}}
    if percent>0 then
        rows[2]={kind="powerwords_state",value="ACTION.HPBEFORE > 0"}
        rows[3]={kind="powerwords_state",value="ACTION.DAMAGEAPPLIED * 100 >= ACTION.HPBEFORE * "..percent}
    end
    local item=DB.createChild(DB.createChild(DB.findNode(root),"pf1tr"))
    for key,value in pairs({event="state",phase="after",category="health",destination="target",
        name="After Damage / "..DB.getValue(node,"name",relative),afterrecord=relative}) do
        DB.setValue(item,key,"string",value)
    end
    DB.setValue(item,"auto","number",1)
    saveConditions(item,rows)
    local r=readReaction(item)
    assert(r.auto and r.category=="health" and r.phase=="after" and r.afterrecord==relative and #r.conditions==#rows)
    local expected={}
    for _,row in TRSpace.ordered(rows) do expected[row.value]=true end
    for _,row in TRSpace.ordered(r.conditions) do
        assert(row.kind=="powerwords_state" and expected[row.value])
        expected[row.value]=nil
    end
    DB.setValue(item,"enabled","number",1)
    PF1TR.api.register(readReaction(item))
    DB.setValue(node,"pf1ad_after_rule","string",DB.getName(item))
    return r.id
end
local function migrate(path)
    local ad=PF1AutoDamageRecords
    if not (ad and ad.listActions and PF1AutoDamageAfter and PF1AutoDamageAfter.stateRoutes and TRState.hasHistory()) then return end
    local actor=ActorManager.resolveActor(path)
    if not actor or owner(path)~=path then return end
    for _,choice in TRSpace.ordered(ad.listActions(actor)) do
        if not choice.value:find(":") then
            local full=path.."."..choice.value
            local node=DB.findNode(full)
            if node and DB.getValue(node,"pf1ad_after_percent")~=nil and DB.getValue(node,"pf1ad_after_rule","")=="" then
                local route=ad.afterDamageRoute(actor,full)
                if route then afterDamageRule(full,route.percent) end
            end
        end
    end
end
local function scan(path)
    local ok,why=pcall(migrate,path)
    if not ok then TRManager.report("After Damage migration: "..tostring(why)) end
    for _,node in TRSpace.ordered(DB.getChildList(path..".pf1tr") or {}) do update(node,true) end
end
local lastHealth={}
local function health(node)
    if not api.available.health then return end
    local path=DB.getPath(node)
    local id=path:match("^(charsheet%.[^.]+)") or path:match("^(combattracker%.list%.[^.]+)")
    if not id or owner(id)~=id then return end
    local actor=ActorManager.resolveActor(id)
    local value,status=hp(actor),ActorHealthManager.getHealthStatus(actor)
    local prev=lastHealth[id] or {}
    lastHealth[id]={value=value,status=status}
    for phase,changed in pairs({changed=value~=prev.value,status=status~=prev.status}) do
        if changed and api.has("health",phase) then
            api.publish({event="health",phase=phase,source=id,hp=value,status=status,previous=prev,parent=TRManager.parentFor()})
        end
    end
end
local function mapActor(path,remove)
    local old=linked[path]
    if old and bySheet[old]==path then bySheet[old]=nil end
    linked[path]=nil
    if not remove then
        local _,sheet=DB.getValue(DB.findNode(path),"link","","")
        if sheet and sheet:match("^charsheet%.") then
            linked[path],bySheet[sheet]=sheet,path
        end
    end
    if old and old~=linked[path] then api.refreshOwner(old) end
    if linked[path] then api.refreshOwner(linked[path]) end
end
local function ctChanged(node)
    local path=DB.getPath(node):match("^(combattracker%.list%.[^.]+)")
    if not path then return end
    if DB.getName(node)=="link" then mapActor(path); return end
    api.refreshOwner(linked[path] or path)
end
local function fire(event,phase,node)
    if api.has(event,phase) then api.publish({event=event,phase=phase,source=node and DB.getPath(node),parent=TRManager.parentFor()}) end
end
function install(a)
    api=a
    for _,node in pairs(CombatManager.getCombatantNodes()) do mapActor(DB.getPath(node)) end
    for _,prefix in TRSpace.ordered({"charsheet","combattracker.list"}) do
        local base=prefix..".*"
        local list=base..".pf1tr"
        DB.addHandler(list,"onChildAdded",function(_,node) update(node) end)
        DB.addHandler(list..".*","onChildUpdate",update)
        DB.addHandler(list..".*","onDelete",function(node)
            local id=DB.getPath(node)
            local old=a.saved[id]
            a.remove(id)
            if old and old.external then TRExternal.changed(old,nil) end
        end)
        DB.addHandler(base,"onDelete",function(node)
            local id=DB.getPath(node)
            for key in pairs(a.owners[id] or {}) do a.remove(key) end
            lastHealth[id]=nil
            if linked[id] then mapActor(id,true) end
        end)
        for _,node in TRSpace.ordered(DB.getChildList(prefix) or {}) do scan(DB.getPath(node)) end
    end
    DB.addHandler("combattracker.list.*.link","onAdd",ctChanged)
    for _,field in TRSpace.ordered({"aoo","aoomax","link"}) do DB.addHandler("combattracker.list.*."..field,"onUpdate",ctChanged) end
    for _,field in TRSpace.ordered({"combattracker.list.*.wounds","combattracker.list.*.hp","combattracker.list.*.nonlethal",
        "charsheet.*.hp.wounds","charsheet.*.hp.total","charsheet.*.hp.nonlethal"}) do DB.addHandler(field,"onUpdate",health) end
    CombatManager.setCustomAddCombatantEffectHandler(function(node) fire("effect","added",node) end)
    CombatManager.setCustomDeleteCombatantEffectHandler(function(node) fire("effect","removed",node) end)
    CombatManager.setCustomTurnStart(function(node)
        a.reset("once")
        local who=owner(node)
        if who then a.reset("turn",who) end
        fire("combat","turnStart",node)
    end)
    CombatManager.setCustomTurnEnd(function(node) fire("combat","turnEnd",node) end)
    CombatManager.setCustomRoundStart(function(round)
        if round and round>1 then fire("combat","roundEnd") end
        a.reset("round")
        fire("combat","roundStart")
    end)
end

-- A template only. The standard linked action returns the verdict.
function mountedCombat(id,path,link)
    return {id=id,owner=path,name="Mounted Combat",enabled=false,auto=false,
        event="attack",phase="preliminary",source="enemy",target="owner_mount",outcome="hit",
        costs={round=1},destination="source",mode="conditional",pass="miss",fail="unchanged",
        link=link or "",producer=""}
end
