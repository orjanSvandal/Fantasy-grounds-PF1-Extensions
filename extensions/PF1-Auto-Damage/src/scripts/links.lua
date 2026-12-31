-- Ordered lists are source-local. No live tickets, receipts or actors are serialized.
version=1
local ordered=ipairs or function(t) return PF1AutoDamageRecords.ordered(t) end
local function field(stage) return "pf1ad_links_"..stage end
local function read(node,stage)
    local raw=DB.getValue(node,field(stage),"")
    if raw=="" then return end
    local ok,rows=pcall(UtilityManager.decodeStringToTable,raw)
    if ok and type(rows)=="table" then return rows end
    return {}
end
function clear(node,stage)
    if DB.getValue(node,field(stage),"")~="" then DB.setValue(node,field(stage),"string","") end
end

-- Lazy migration avoids writes on a roll, on read-only modules or on a client.
function get(node,stage)
    local rows=read(node,stage)
    if rows then return rows end
    local after=stage=="after"
    local value=DB.getValue(node,after and "pf1ad_after_damage" or "pf1ad_damage_link",after and "off" or "")
    local kind=PF1AutoDamageRecords.recordKind(node)
    if value=="off" or (value=="" and kind~="weapon" and kind~="npc") then return {} end
    return {{value=value,legacy=true,roll=DB.getValue(node,after and "pf1ad_roll_after" or "pf1ad_roll_hit",""),
        percent=after and DB.getValue(node,"pf1ad_after_percent",0) or 0,
        onSaveSuccess=not after and PF1AutoDamageRecords.linkOnSaveSuccess(node)}}
end

local function list(path,stage,rows)
    local result={kind="links",label="Action Links",origin=path,stage=stage,links=rows,percent=0}
    for _,row in ordered(rows) do
        if row.onSaveSuccess and not row.disabled then result.onSaveSuccess=true end
    end
    return result
end
function route(node,stage)
    local rows=read(node,stage)
    if rows then
        local route=list(DB.getPath(node),stage,rows)
        if stage=="after" and rows[1] and rows[1].legacy then route.percent=rows[1].percent or 0 end
        return route
    end
end

function npc(source,base,component,links)
    if not Session.IsHost or not component then return end
    local ct=ActorManager.getCTNode(source)
    local node=ct or ActorManager.getCreatureNode(source)
    if not node then return end
    local path=DB.getPath(node)
    local _,linked=DB.getValue(node,"link","","")
    local sheet=linked and linked~="" and DB.findNode(linked) or ActorManager.getCreatureNode(source)
    local spec=links and list(path..".external","hit",links) or route(node,"hit")
    if not spec and sheet and sheet~=node then spec=route(sheet,"hit") end
    if spec then
        spec.component,spec.base=component,base
        spec.attack=component.attack and component.attack.label
        return spec
    end
end

local function resolve(spec,row)
    local records=PF1AutoDamageRecords
    local value=row.value
    if value=="affliction" then return {kind="affliction",spec=row,label="Affliction"} end
    if value=="roll" then
        local config=PF1AutoDamageRoll.decode(row.roll or "")
        if config then return {kind="roll",path=spec.origin,stage=spec.stage,config=config,label="Roll & Link"} end
        return
    end
    if value=="" and spec.component then return spec.base end
    local path=spec.origin
    if path:match("^npc%.[^.]+$") or path:match("^combattracker%.list%.[^.]+$") then path=path..".external" end
    return records.rollResult({path=path},value)
end

function save(node,stages)
    if DB.isReadOnly(node) then return nil,"Read-only source" end
    local path=DB.getPath(node)
    local function visit(p,stage,trail,depth)
        local key=stage..":"..p
        if trail[key] or depth>20 then return "Circular or excessively deep Action Links" end
        trail[key]=true
        local n=DB.findNode(p)
        local rows=p==path and stages[stage] or get(n,stage)
        local spec=list(p,stage,rows)
        for _,row in ordered(rows) do
            if not row.disabled then
                if row.value=="affliction" then
                    if not row.key or row.key=="" then return "Choose an affliction" end
                    for _,v in ordered({row.dc or "",row.cost or ""}) do
                        if v~="" and (not tonumber(v) or tonumber(v)<1 or tonumber(v)%1~=0) then return "Use a positive integer for DC and cost" end
                    end
                elseif row.value~="off" and not (row.value=="" and PF1AutoDamageRecords.recordKind(n)=="npc") then
                    local dest=resolve(spec,row)
                    if not dest then return "Choose an available action" end
                    local function check(target)
                        if target then return visit(target.path,target.kind=="damage" and "after" or "hit",trail,depth+1) end
                    end
                    if dest.kind=="roll" then
                        for _,result in ordered(dest.config.rows) do
                            local err=check(PF1AutoDamageRecords.rollResult(dest,result.link))
                            if err then return err end
                        end
                    else
                        local err=check(dest)
                        if err then return err end
                    end
                end
            end
        end
        trail[key]=nil
    end
    local encoded={}
    for stage,rows in pairs(stages) do
        local err=visit(path,stage,{},1)
        if err then return nil,err end
        encoded[stage]=UtilityManager.encodeTableToString(rows)
    end
    for stage,text in pairs(encoded) do DB.setValue(node,field(stage),"string",text) end
    return true
end

function nextRoute(ticket,index)
    local spec=ticket.route
    local row=spec.links[index]
    if not row then return end
    if row.disabled or row.value=="off" or (spec.saved and not row.onSaveSuccess)
        or (row.attack and row.attack~="" and row.attack~=spec.attack) then return false end
    if spec.stage=="after" and row.legacy and spec.rule and not spec.approved then return false end
    if spec.stage=="after" and row.value~="affliction" then
        if (spec.actual or 0)<=0 then return false end
        local percent=tonumber(row.percent) or 0
        if not (row.legacy and spec.rule) and percent>0 and (not spec.hp or spec.hp<=0 or spec.actual*100<percent*spec.hp) then return false end
    end
    local target=resolve(spec,row)
    if target and target.kind=="affliction" then
        target.once=spec.origin..":"..spec.stage..":"..index
    end
    if not target then PF1AutoDamage.tell("Missing action in link "..index) end
    return target or false
end

function manager()
    local rm=PF1ResourceManager
    if rm and rm.API_VERSION==2 and rm.hasCapability and rm.hasCapability("afflictions") then return rm end
end
local function owner(source)
    return ActorManager.isPC(source) and ActorManager.getCreatureNodeName(source) or ActorManager.getCTNodeName(source)
end

local function reserve(rm,source,row,id)
    local cost=tonumber(row.cost=="" and 1 or row.cost or 1)
    if not cost or cost<1 or cost%1~=0 then return false end
    local ct=ActorManager.getCTNodeName(source)
    local hold=rm.reserveTransaction({owner=owner(source),actionId=id,actor=ct,context={actor=ct},durable=true,
        reason="Action Link",operations={{op="consume",id=row.resource,amount=cost}}})
    if not hold.reserved or hold.duplicate then return end
    return hold.transactionId
end
local function commit(rm,tx)
    local result=rm.commitTransaction(tx)
    if not result.committed or result.duplicate then
        rm.cancelTransaction(tx)
        return false
    end
    return true
end

function restoring()
    return (PF1CombatRewind and PF1CombatRewind.isRestoring and PF1CombatRewind.isRestoring())
        or (PF1ResourceManager and PF1ResourceManager.isRewinding and PF1ResourceManager.isRewinding())
end

function expose(ticket,finish)
    local rm=manager()
    if not Session.IsHost or not rm then
        PF1AutoDamage.tell("Affliction unavailable. Resource Manager v2 and host execution required.")
        return finish()
    end
    if restoring() then return finish() end
    local row=ticket.route.spec
    local receipt=ticket.receipt or {}
    receipt.seen=receipt.seen or {}
    if receipt.seen[ticket.route.once] then return finish() end
    receipt.seen[ticket.route.once]=true
    local def=rm.listDefinitions().definitions[row.key]
    if not def then PF1AutoDamage.tell("Affliction unavailable in catalog") return finish() end
    local delivery=def.method=="injury" and "injury" or row.delivery or "injury"
    local status={hit=receipt.hit,damage=receipt.damage,injury=receipt.injury and receipt.injury.status=="injury"}
    local deliver=status[delivery]
    local id=rm.newActionId()
    local dc=tonumber(row.dc)
    if dc and (dc<1 or dc%1~=0) then return finish() end
    local tx
    if row.resource and row.resource~="" then
        local condition=row.consume or "delivery"
        if not ((condition=="delivery" and deliver) or status[condition]) then
            if deliver then PF1AutoDamage.tell("Missing payment condition. Exposure skipped.") end
            return finish()
        end
        tx=reserve(rm,ticket.source,row,id)
        if not tx or (condition~="delivery" and not commit(rm,tx)) then
            PF1AutoDamage.tell("Dose unavailable. Exposure skipped.")
            return finish()
        end
        if condition~="delivery" then tx=nil end
    end
    if not deliver then return finish() end
    local done,submitted,inline=false,false,false
    local function settled()
        if not submitted then inline=true; return end
        if done then return end
        done=true
        if PF1AutoDamageData.isActive(ticket.context) then finish() end
    end
    local overrides=dc and {baseDC=dc} or nil
    local function submit()
    if def.method=="injury" then
        return PF1AutoDamage.withInjury(ticket,receipt.injury,function(handle)
            return rm.exposeInjury(handle,row.key,overrides,settled)
        end)
    else
        return rm.exposeAffliction({actionId=id,target=ActorManager.getCTNodeName(ticket.target),
            source=ActorManager.getCTNodeName(ticket.source),key=row.key,verified=true,overrides=overrides},settled)
    end
    end
    local ok,result=pcall(submit)
    submitted=true
    if not ok or not result or not result.ok or result.duplicate then
        if tx then rm.cancelTransaction(tx) end
        PF1AutoDamage.tell(result and result.reason or "Exposure not accepted")
        return settled()
    end
    if tx and not commit(rm,tx) then PF1AutoDamage.tell("Accepted exposure with failed debit. GM review required.") end
    if inline then settled() end
end
