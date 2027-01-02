-- Ordered lists are source-local. No live tickets, receipts or actors are serialized.
version=1
consequenceVersion=1
local ordered=ipairs or function(t) return PF1AutoDamageRecords.ordered(t) end
local function field(stage) return "pf1ad_links_"..stage end
local function read(node,stage)
    local raw=DB.getValue(node,field(stage),"")
    if raw=="" then return end
    local ok,rows=pcall(Utility.decodeJSON,raw)
    if ok and type(rows)=="table" then
        for _,row in ordered(rows) do
            if type(row)~="table" or type(row.value)~="string" then return {} end
        end
        return rows
    end
    return {}
end
function clear(node,stage)
    if PF1AutoDamageConditional then PF1AutoDamageConditional.deleting(node,stage) end
    if DB.getValue(node,field(stage),"")~="" then DB.setValue(node,field(stage),"string","") end
end

-- Lazy migration avoids writes on a roll, on read-only modules or on a client.
function get(node,stage)
    local rows=read(node,stage)
    if rows then return rows end
    local after=stage=="after"
    local value=DB.getValue(node,after and "pf1ad_after_damage" or "pf1ad_damage_link",after and "off" or "")
    local kind=PF1AutoDamageRecords.recordKind(node)
    if value=="" and kind=="weapon" and DB.getValue(node,"type",0)==2 then return {} end
    local shortcut=after and ({fortitude=true,reflex=true,will=true,headshot=true})[value]
    if value=="off" or (value=="" and kind~="weapon" and kind~="npc") then return {} end
    return {{value=value,legacy=true,disabled=shortcut,roll=DB.getValue(node,after and "pf1ad_roll_after" or "pf1ad_roll_hit",""),
        percent=after and DB.getValue(node,"pf1ad_after_percent",0) or 0,
        onSaveSuccess=not after and PF1AutoDamageRecords.linkOnSaveSuccess(node)}}
end

local function list(path,stage,rows)
    local result={kind="links",label="Action Links",origin=path,stage=stage,links=rows,percent=0}
    local seen={}
    for _,r in ordered(rows) do
        if type(r)~="table" then return end
        if r.linkId then
            if seen[r.linkId] then
                result.ambiguous=result.ambiguous or {}
                result.ambiguous[r.linkId]=true
            end
            seen[r.linkId]=true
        end
    end
    for _,row in ordered(rows) do
        if type(row)~="table" or type(row.value)~="string" then return end
        if not row.disabled and row.value~="off" then
            if row.conditional or row.triggerId then result.conditional=true else result.active=true end
            if row.onSaveSuccess then result.onSaveSuccess=true end
        end
    end
    return result
end
function route(node,stage)
    local rows=read(node,stage)
    if rows then
        local route=list(DB.getPath(node),stage,rows)
        if stage=="after" then
            for _,row in ordered(rows) do
                if row.legacy and not row.conditional and not row.triggerId and not row.disabled then route.percent=row.percent or 0; break end
            end
        end
        return route
    end
end

-- Trusted NPC input only. Freeze the profile and timeline before rolling.
energyDrainVersion=1
local function provider()
    local rm=PF1ResourceManager
    if Session.IsHost and rm and rm.API_VERSION==2 and rm.hasCapability
        and rm.hasCapability("energyDrain") and rm.getDrainEpoch and rm.applyNegativeLevels then
        return rm
    end
end

local function drainRow(profile,replay)
    local rm=provider()
    local row={value="energyDrain",name="Energy Drain"}
    if type(profile)=="table" then
        row.name,row.protected=profile.name or row.name,not replay and profile.protected==true
        row.levels,row.dc,row.criticalMultiplier=profile.levels,profile.dc,profile.criticalMultiplier
    end
    if rm then row.epoch=rm.getDrainEpoch() end
    return row
end

-- An explicit rider selects the position. Otherwise append the recognized
-- component profile. Never mutate a reusable routine or replay other riders.
local function consequences(component,replay)
    local rows,explicit={},false
    for _,row in ordered(component.riders or {}) do
        if row.value=="energyDrain" then
            if not explicit and not row.disabled then rows[#rows+1]=drainRow(row.levels and row or component.energyDrain,replay) end
            explicit=true
        elseif not replay then rows[#rows+1]=row end
    end
    if component.energyDrain and not explicit then rows[#rows+1]=drainRow(component.energyDrain,replay) end
    return rows
end

function npc(source,base,component,links,stage,replay)
    stage=stage or "hit"
    if not Session.IsHost or not component then return end
    local ct=ActorManager.getCTNode(source)
    local node=ct or ActorManager.getCreatureNode(source)
    if not node then return end
    local path=DB.getPath(node)
    local _,linked=DB.getValue(node,"link","","")
    local sheet=linked and linked~="" and DB.findNode(linked) or ActorManager.getCreatureNode(source)
    local spec
    if not replay then
        spec=links and list(path..".external",stage,links) or route(node,stage)
        if not spec and sheet and sheet~=node then spec=route(sheet,stage) end
    end
    -- Append host-provided riders without replacing the GM's list, or
    -- exposing arbitrary consequences through player-editable saved rows.
    local riders=stage=="hit" and (component.riders or component.energyDrain) and consequences(component,replay)
    if riders and #riders>0 then
        local rows={}
        for _,row in ordered(spec and spec.links or {{value=""}}) do
            if not ((component.noWeaponDamage or not base) and row.value=="") then rows[#rows+1]=row end
        end
        for _,row in ordered(riders) do
            local duplicate=false
            for _,prior in ordered(rows) do
                if row.value=="affliction" and row.key==prior.key and prior.value==row.value and
                    (not prior.attack or prior.attack=="" or prior.attack==component.attack.label) then duplicate=true end
            end
            if not duplicate then rows[#rows+1]=row end
        end
        spec=list(path..".external",stage,rows)
        spec.trusted=riders
    end
    if spec then
        spec.component,spec.base=component,base
        spec.attack=component.attack and component.attack.label
        return spec
    end
end

function resolveRow(spec,row)
    local records=PF1AutoDamageRecords
    local value=row.value
    if value=="instant" or value=="energyDrain" then
        for _,trusted in ordered(spec.trusted or {}) do
            if row==trusted then return {kind=value,spec=row,label=row.name} end
        end
        return
    end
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
    local checked={}
    local function visit(p,stage,trail,depth)
        local key=stage..":"..p
        if trail[key] or depth>20 then return "Circular or excessively deep Action Links" end
        if checked[key] and checked[key]>=depth then return end
        trail[key]=true
        local n=DB.findNode(p)
        local rows=p==path and stages[stage] or get(n,stage)
        local spec=list(p,stage,rows)
        if not spec then return "Invalid link" end
        for _,row in ordered(rows) do
            if not row.disabled then
                if row.value=="affliction" then
                    if not row.key or row.key=="" then return "Choose an affliction" end
                    for _,v in ordered({row.dc or "",row.cost or ""}) do
                        if v~="" and (not tonumber(v) or tonumber(v)<1 or tonumber(v)%1~=0) then return "Use a positive integer for DC and cost" end
                    end
                elseif row.value~="off" and not (row.value=="" and PF1AutoDamageRecords.recordKind(n)=="npc") then
                    local dest=resolveRow(spec,row)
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
        trail[key],checked[key]=nil,depth
    end
    local encoded,removed={},{}
    for stage,rows in pairs(stages) do
        if (stage~="hit" and stage~="after") or type(rows)~="table" then return nil,"Invalid stage" end
        local err=visit(path,stage,{},1)
        if err then return nil,err end
        if PF1AutoDamageConditional then
            -- A caller may reuse the same Lua table for several links.
            rows=PF1AutoDamageRecords.copy(rows)
            local refs,why=PF1AutoDamageConditional.reconcile(node,stage,rows)
            if not refs then return nil,why end
            removed[stage]=refs
        end
        encoded[stage]=Utility.encodeJSON(rows)
    end
    for stage,text in pairs(encoded) do DB.setValue(node,field(stage),"string",text) end
    for _,refs in pairs(removed) do PF1AutoDamageConditional.remove(refs) end
    return true
end

function nextRoute(ticket,index,preview)
    local spec=ticket.route
    local row=spec.links[index]
    if not row then return end
    if (spec.ambiguous and spec.ambiguous[row.linkId]) or row.conditional or row.triggerId or row.disabled or row.value=="off" or (spec.saved and not row.onSaveSuccess)
        or (row.attack and row.attack~="" and row.attack~=spec.attack) then return false end
    if spec.stage=="after" and row.legacy and spec.rule and not spec.approved then return false end
    if spec.stage=="after" and row.value~="affliction" then
        if (spec.actual or 0)<=0 then return false end
        local percent=tonumber(row.percent) or 0
        if not (row.legacy and spec.rule) and percent>0 and (not spec.hp or spec.hp<=0 or spec.actual*100<percent*spec.hp) then return false end
    end
    local target=resolveRow(spec,row)
    if target and target.kind=="affliction" then
        target.once=spec.origin..":"..spec.stage..":"..index
    end
    if not target and not preview then PF1AutoDamage.tell("Missing action in link "..index) end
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

-- RM 2.3 owns installation, immunity, persistence and all later saves.
-- Hold the existing child lease until the matching terminal receipt.
function drain(ticket,finish)
    local hit,row=ticket.receipt,ticket.route.spec
    if not hit or hit.hit~=true or not hit.attackId or hit.drainSent then return finish() end
    hit.drainSent=true
    local rm=provider()
    local function fail(reason)
        ticket.problem="Energy Drain: "..tostring(reason)
        PF1AutoDamage.tell(ticket.problem)
        finish()
    end
    if not rm or not row.epoch then
        PF1AutoDamage.tell("Energy Drain unavailable. Resolve manually with the GM. Requires PFRPG and Resource Manager 2.3.")
        if ticket.verdict then ticket.verdict.energyDrain={ok=false,status="unavailable"} end
        return finish()
    end
    local data=PF1AutoDamageData
    local function current()
        if not data.isActive(ticket.context) then return false end
        if restoring() or rm.getDrainEpoch()~=row.epoch then
            data.cancel(ticket.context)
            return false
        end
        return true
    end
    if not current() then return end
    local mult=row.criticalMultiplier or 2
    if type(row.levels)~="number" or row.levels<1 or row.levels%1~=0
        or (mult~=1 and mult~=2) or type(row.dc)~="number" or row.dc<1 or row.dc%1~=0 then
        return fail("Invalid printed level count, critical rule or DC")
    end
    local levels=row.levels*(hit.critical and mult or 1)
    if levels>100 then return fail("Final count exceeds 100 levels") end
    local source,target=ActorManager.getCTNodeName(ticket.source),ActorManager.getCTNodeName(ticket.target)
    local delivery=hit.attackId..":"..target..":energyDrain"
    local request={epoch=row.epoch,deliveryId=delivery,contextId=ticket.context,attackId=hit.attackId,
        source=source,target=target,profile={kind="energyDrain",name=row.name,levels=levels,
            dc=row.dc,save="fortitude",delay={amount=24,unit="hour"}},
        verdict={hit=true,critical=hit.critical,protected=row.protected}}
    local answer,inline,done
    local function settled(result)
        if done or not current() then return end
        if not answer then inline=result; return end
        done=true
        if type(result)~="table" or not result.receiptId or result.receiptId~=answer.receiptId
            or result.deliveryId~=delivery or result.contextId~=ticket.context or result.attackId~=hit.attackId then
            return fail("Mismatched receipt. Inspect the tracker before correcting.")
        end
        if ticket.verdict then ticket.verdict.energyDrain=result end
        if not result.ok or result.status=="error" then
            return fail((result.reason or "Installation failed")..". Inspect the tracker for partial levels.")
        end
        if result.status~="applied" and result.status~="immune" and result.status~="cancelled" then
            return fail("Unknown receipt status")
        end
        finish()
    end
    ticket.lease.exposure=true
    local ok,response=pcall(rm.applyNegativeLevels,request,settled)
    answer=response
    if not ok or not answer or not answer.ok or not answer.receiptId then
        done=true
        return fail(ok and answer and answer.reason or "Submission failed")
    end
    if inline or answer.result then return settled(inline or answer.result) end
    if answer.duplicate then
        -- RM never calls back a duplicate. Do not release dependent work
        -- as if the original had succeeded or retry with another ID.
        done=true
        return fail("Outstanding duplicate receipt "..answer.receiptId)
    end
end

function immediate(ticket,finish)
    local rm=manager()
    local row=ticket.route.spec
    local done=false
    local function settled(result)
        if done or not PF1AutoDamageData.isActive(ticket.context) then return end
        done=true
        if not result.ok then ticket.problem=result.reason or "Consequence failed" end
        finish()
    end
    if restoring() or not rm or not rm.resolveImmediate then
        return settled({reason="Immediate consequence provider unavailable"})
    end
    local result=rm.resolveImmediate({actionId=rm.newActionId(),source=ActorManager.getCTNodeName(ticket.source),
        target=ActorManager.getCTNodeName(ticket.target),name=row.name,items=row.items,save=row.save,
        dc=row.dc,tags=row.tags,verified=true},settled)
    if not result.ok or result.duplicate then settled({reason=result.reason}) end
    if not done and ticket.lease then ticket.lease.exposure=true end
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
    local def
    if rm.getDefinition then def=rm.getDefinition(row.key).definition
    else def=rm.listDefinitions().definitions[row.key] end
    if not def then PF1AutoDamage.tell("Affliction unavailable in catalog") return finish() end
    local delivery=def.method=="injury" and "injury" or row.delivery or "injury"
    local status={action=true,hit=receipt.hit,damage=receipt.damage,injury=receipt.injury and receipt.injury.status=="injury"}
    local deliver=status[delivery]
    if not deliver and not (row.resource and row.resource~="" and status[row.consume]) then return finish() end
    local dc=tonumber(row.dc)
    if dc and (dc<1 or dc%1~=0) then return finish() end
    if ticket.begin and not ticket.begin() then return finish() end
    local id=rm.newActionId()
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
    if ticket.lease then ticket.lease.exposure=true end
    if inline then settled() end
end

-- Only the host reads the private catalog. Return names/keys to the active
-- sheet owner, never the consequences, transactions or identities of other actors.
local message="pf1ad_choices"
local waiting,seen,seenOrder={},{},{}
local function catalog(sheet,key)
    local items={}
    local rm=manager()
    if not rm then return items end
    if key=="catalog" then
        local choices=rm.listDefinitionChoices or rm.listDefinitions
        for id,def in pairs(choices().definitions or {}) do
            table.insert(items,{value=id,label=def.name.." ("..def.kind..")",injury=def.method=="injury"})
        end
    elseif key=="resource" then
        local actor=ActorManager.resolveActor(sheet)
        local path=actor and owner(actor)
        if path and path~="" then
            for _,item in ordered(rm.listResources(path).resources or {}) do
                table.insert(items,{value=item.resource.id,label=item.resource.name})
            end
        end
    end
    table.sort(items,function(a,b) return a.label<b.label end)
    if key=="resource" then table.insert(items,1,{label="No resource",value=""}) end
    return items
end

local function send(sheet,q)
    q.id,q.user=PF1AutoDamage.nextId(),Session.UserName
    local box=DB.getChild(sheet,"pf1ad_queue") or DB.createChild(sheet,"pf1ad_queue")
    DB.setValue(DB.createChild(box),"body","string",Utility.encodeJSON(q))
end

function options(node,key,callback)
    local path=DB.getPath(node)
    local sheet=DB.findNode(path:match("^(charsheet%.[^.]+)") or path:match("^(npc%.[^.]+)") or path:match("^(combattracker%.list%.[^.]+)"))
    if key=="attack" then
        local items={{label="All attacks"}}
        local used={}
        local actor=ActorManager.resolveActor(sheet)
        for _,line in ordered(PF1AutoDamageRecords.attackLines(actor)) do
            for _,routine in ordered(PF1AutoDamageRecords.npcChoices(actor,line)) do
                for _,step in ordered(routine.steps) do
                    if not used[step.label] then
                        used[step.label]=true
                        table.insert(items,{value=step.label,label=step.label})
                    end
                end
            end
        end
        return callback(items)
    end
    if Session.IsHost then return callback(catalog(sheet,key)) end
    if not manager() or not DB.isOwner(sheet) then return callback({}) end
    local q={kind=key}
    send(sheet,q)
    waiting={ [q.id]=callback }
end

-- Rebuild a configured player attack on the host. Never accept a client
-- verdict, roll, resource owner, link destination, DC or damage receipt.
function request(source,rolls,targets)
    if Session.IsHost or not source or not rolls or not rolls[1] or not ActorManager.isPC(source)
        or not PF1AutoDamage.enabled() then return end
    local sheet=ActorManager.getCreatureNode(source)
    if not sheet or not DB.isOwner(sheet) then return end
    local q={kind="execute",actions={},targets={}}
    local configured=false
    for _,roll in ordered(rolls) do
        local path=roll.sPF1ADEffect or (roll.sType=="attack" and (roll.sDesc or ""):match("%[PF1AD W ([%w._%-]+)%]"))
        if not path or path:sub(1,#DB.getPath(sheet)+1)~=DB.getPath(sheet).."." then return end
        local node=DB.findNode(path)
        local kind=node and PF1AutoDamageRecords.recordKind(node)
        if kind~="weapon" and kind~="effect" then return end
        local hit,after=route(node,"hit"),route(node,"after")
        if hit and (hit.active or hit.conditional) or after and (after.active or after.conditional) then configured=true end
        table.insert(q.actions,{path=path,slot=tonumber(roll.sPF1ADSlot or roll.nOrder) or 1})
    end
    -- Serialize tracked Next Hit requests with GM attacks and routines.
    -- Only transmit references. The host reads the current mode at resolution.
    if not configured and PF1AutoDamagePlayer.pf() and ActorManager.getCTNode(source)
        and PF1AutoDamageMechanics.sneakMode(sheet)=="next" then
        for _,ref in ordered(q.actions) do
            local node=DB.findNode(ref.path)
            if PF1AutoDamageRecords.recordKind(node)~="weapon" or DB.getValue(node,"type",0)==2 then return end
        end
        q.sneak=true
    end
    if not configured and not q.sneak then return end
    local function collect(t)
        if type(t)~="table" then return end
        if t[1] then for _,v in ordered(t) do collect(v) end
        else
            local ct=ActorManager.getCTNodeName(t)
            if ct and ct~="" then table.insert(q.targets,ct) end
        end
    end
    collect(targets or TargetingManager.getFullTargets(source))
    if #q.targets==0 then return end
    send(sheet,q)
    return true
end

local function execute(sheet,q)
    local actor=ActorManager.resolveActor(sheet)
    if not actor or not ActorManager.getCTNode(actor) or not PF1AutoDamage.enabled() then return end
    local targets,rolls,used={},{},{}
    if #q.actions>60 or #q.targets>100 then return end
    for _,id in ordered(q.targets) do
        local ct=id:match("^combattracker%.list%.id%-%d+$") and DB.findNode(id)
        if not ct or used[id] or CombatManager.isCTHidden(ct) then return end
        used[id]=true
        table.insert(targets,{assert(ActorManager.resolveActor(ct))})
    end
    if not targets[1] then return end
    local records=PF1AutoDamageRecords
    local configured=false
    for _,ref in ordered(q.actions) do
        local node=DB.findNode(ref.path)
        if not node or DB.getPath(node)~=ref.path or ref.path:sub(1,#DB.getPath(sheet)+1)~=DB.getPath(sheet).."." then return end
        local hit,after=route(node,"hit"),route(node,"after")
        if hit and (hit.active or hit.conditional) or after and (after.active or after.conditional) then configured=true end
        local kind=records.recordKind(node)
        local roll
        if kind=="effect" and #q.actions==1 then
            local selected={}
            for _,group in ordered(targets) do table.insert(selected,group[1]) end
            roll=ActionEffect.getRoll(actor,SpellManager.getSpellAction(actor,node),selected)
            if not roll then return end
            if roll.bSelfTarget then targets={{actor}} end
            roll.sPF1ADEffect=ref.path
        elseif kind=="weapon" and ref.slot>=1 and ref.slot<=10 and ref.slot%1==0 then
            -- An earlier queued hit may already have reset the mode. Still
            -- run this owned attack, without trusting a client eligibility flag.
            if q.sneak==true and PF1AutoDamagePlayer.pf()
                and DB.getValue(sheet,"pf1ad_combat.sneakmode","")~="" then configured=true end
            local action=records.weaponAttack(node,ref.slot)
            if not action or action.cm then return end
            roll=records.attackManager().getRoll(actor,action)
            if #q.actions>1 then roll.sDesc=roll.sDesc.." [FULL]" end
        else return end
        table.insert(rolls,roll)
    end
    if configured and rolls[1] then ActionsManager.actionDirect(actor,rolls[1].sType,rolls,targets) end
end
local function receive(node)
    local path=DB.getPath(node):match("^(charsheet%.id%-%d+)%.pf1ad_queue%.id%-%d+%.body$")
    local sheet=path and DB.findNode(path)
    local user=sheet and DB.getOwner(sheet)
    if not Session.IsHost or not user or user=="" or restoring() then return end
    local active=false
    for _,id in ordered(User.getActiveIdentities(user) or {}) do
        if id==DB.getName(sheet) or id==path then active=true end
    end
    local body=DB.getValue(node)
    if not active or type(body)~="string" or #body>32768 then return end
    local ok,q=pcall(Utility.decodeJSON,body)
    if not ok or type(q)~="table" or q.user~=user or type(q.id)~="string" or #q.id>64 then return end
    local token=path.."|"..user.."|"..q.id
    if seen[token] then return end
    seen[token]=true
    table.insert(seenOrder,token)
    if #seenOrder>2048 then seen[table.remove(seenOrder,1)]=nil end
    DB.deleteNode(DB.getParent(node))
    if q.kind=="execute" then
        local success,err=pcall(execute,sheet,q)
        if not success then PF1AutoDamage.tell("Invalid sheet request: "..tostring(err)) end
    elseif q.kind=="resource" or q.kind=="catalog" then
        Comm.deliverOOBMessage({type=message,id=q.id,body=Utility.encodeJSON(catalog(sheet,q.kind))},user)
    end
end
-- Extend the existing participant. Only tracked PCs belong to a checkpoint.
local function captureState()
    local data={pending=PF1AutoDamage.linksBusy(),modes={}}
    local list=DB.findNode("combattracker.list")
    if list and PF1AutoDamagePlayer.pf() then
        for _,ct in ordered(DB.getChildList(list)) do
            local actor=ActorManager.resolveActor(ct)
            local sheet=actor and ActorManager.isPC(actor) and ActorManager.getCreatureNode(actor)
            if sheet then data.modes[DB.getPath(sheet)]=PF1AutoDamageMechanics.sneakMode(sheet) end
        end
    end
    return data
end
local function restoreState(data)
    if PF1AutoDamageConditional then PF1AutoDamageConditional.invalidate() end
    for path,value in pairs(data and data.modes or {}) do
        local sheet=DB.findNode(path)
        if not sheet then return false end
        if PF1AutoDamageMechanics.sneakMode(sheet)~=value then
            DB.setValue(sheet,"pf1ad_combat.sneakmode","string",value)
            if PF1AutoDamageMechanics.sneakMode(sheet)~=value then return false end
        end
    end
    return true
end

local function added(_,node) if DB.getName(node)=="body" then receive(node) end end
function onTabletopInit()
    if Session.IsHost then
        DB.addHandler("charsheet.*.pf1ad_queue.*.body","onUpdate",receive)
        DB.addHandler("charsheet.*.pf1ad_queue.*","onChildAdded",added)
        local rw=PF1CombatRewind
        if rw and rw.registerParticipant then
            rw.registerParticipant("pf1ad",{
                capture=captureState,
                busy=PF1AutoDamage.linksBusy,
                validate=function(data) return not data.pending,"Checkpoint has unfinished Action Links" end,
                restore=restoreState})
        end
    elseif OOBManager then
        OOBManager.registerOOBMsgHandler(message,function(msg)
            local fn=waiting[msg.id]
            if fn then waiting[msg.id]=nil; fn(Utility.decodeJSON(msg.body)) end
        end)
    end
end
function onClose()
    if Session.IsHost then
        DB.removeHandler("charsheet.*.pf1ad_queue.*.body","onUpdate",receive)
        DB.removeHandler("charsheet.*.pf1ad_queue.*","onChildAdded",added)
        if PF1CombatRewind and PF1CombatRewind.unregisterParticipant then PF1CombatRewind.unregisterParticipant("pf1ad") end
    end
end
