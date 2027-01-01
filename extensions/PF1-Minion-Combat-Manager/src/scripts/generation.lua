-- CT-only generation. Never repair definitions, effects or balances during planning.
local function allowed(node)
    return Session.IsHost and node and DB.getPath(node):match("^combattracker%.list%.[^.]+$")
        and ActorManager.isRecordType(node,"npc") and not ActorManager.isPC(node)
        and not (PF1CombatRewind and PF1CombatRewind.isRestoring and PF1CombatRewind.isRestoring())
end
local function resource()
    local rm=PF1ResourceManager
    return rm and rm.API_VERSION==2 and rm
end
local function fingerprint(v)
    if type(v)~="table" then return tostring(v) end
    local parts={}
    for k,x in pairs(v) do
        if k~="key" and k~="revision" and k~="family" then parts[#parts+1]=k.."="..fingerprint(x) end
    end
    table.sort(parts)
    return "{"..table.concat(parts,",").."}"
end
function registerProfile(rm,p)
    local canonical=fingerprint(p)
    local hash=0
    for i=1,#canonical do hash=(hash*31+canonical:byte(i))%2147483647 end
    local key="mcm:"..p.kind..":"..hash
    -- Prefer an existing campaign binding. Older providers expose one combined list.
    local defs=rm.listDefinitions(rm.matchDefinition~=nil).definitions
    for k,v in pairs(defs) do
        if fingerprint(v)==canonical then return k end
    end
    if defs[key] then return nil,"Existing profile changed. Check catalog" end
    if rm.matchDefinition then
        local found=rm.matchDefinition(p)
        if found.ok then return found.key,nil,found.overrides.baseDC end
    end
    p.key=key
    local result=rm.defineAffliction(p)
    if result.ok then return key end
    return nil,result.reason
end
local function set(node,fields)
    for k,v in pairs(fields) do DB.setValue(node,k,type(v),v) end
end
local function findSpell(node,name)
    for _,class in ipairs(DB.getChildList(node,"spellset")) do
        for _,level in ipairs(DB.getChildList(class,"levels")) do
            for _,spell in ipairs(DB.getChildList(level,"spells")) do
                local title=DB.getValue(spell,"name",""):lower():gsub("^%s+",""):gsub("%s+$","")
                if title==name:lower() or title:gsub("%s*%b()$","")==name:lower() then return spell end
            end
        end
    end
end
local function generated(node,a)
    local path="spellset.mcmabilities.levels.level0.spells."..a.id
    local spell=DB.getChild(node,path) or findSpell(node,a.name)
    if a.id=="trample" and not spell then spell=findSpell(node,"Trample") end
    if spell then return spell,false end
    local group=DB.getChild(node,"spellset.mcmabilities") or DB.createChild(node,"spellset.mcmabilities")
    if DB.getValue(group,"label","")=="" then set(group,{label="NPC abilities",cl=1,availablelevel0=1}) end
    spell=DB.createChild(node,path)
    set(spell,{name=a.name,mcmid=a.id,prepared=1,shortdescription=a.text})
    return spell,true
end
local function castAction(node,a,rm)
    if (a.id=="breath" and not PF1SpellTargeting) or not PF1AutoDamageLinks then return "Requires Spell Targeting and Auto Damage" end
    local spell,new=generated(node,a)
    if not new and DB.getValue(spell,"mcmid","")~=a.id then return "Existing spell retained" end
    local cast=DB.getChild(spell,"actions.id-00001")
    if new then
        cast=DB.createChild(spell,"actions.id-00001")
        set(cast,{type="cast",order=1,savetype=a.save,savedctype="fixed",savedcmod=a.dc,
            srnotallowed=1,onmissdamage=a.half and "half" or ""})
        if a.id=="breath" then
            set(cast,{["pf1at.shape"]=a.shape,["pf1at.origin"]="caster",
            ["pf1at.sizeMode"]="fixed",["pf1at.sizeFixed"]=a.range,["pf1at.excludeSelf"]=1,
            ["pf1at.rangeMode"]="fixed",["pf1at.rangeFixed"]=a.range})
        end
        local damage=DB.createChild(spell,"actions.id-00002")
        set(damage,{type="damage",order=2})
        local d=DB.createChild(damage,"damagelist.base")
        local dice={}
        for i=1,a.dice do dice[i]="d"..a.sides end
        DB.setValue(d,"dice","dice",dice)
        set(d,{type=a.damageType,bonus=a.mod})
        local relative=DB.getPath(damage):sub(#DB.getPath(node)+2)
        local ok,why=PF1AutoDamageLinks.save(cast,{hit={{value=relative,onSaveSuccess=a.half}}})
        if not ok then return why end
    end
    if not cast then return "Edited spell retained" end
    a.path=DB.getPath(cast)
    if a.price and DB.getValue(cast,"pf1rmbound",0)~=1 then
        local b=rm.bindAction(DB.getPath(node),a.path,a.price.owner,a.price.id)
        if not b.ok then return b.reason end
    end
end
-- A changed manual action belongs to the GM. Never plan using obsolete
-- dice or dispatch an edited link graph under the old tactical estimate.
function unchanged(a)
    local prefix=a.path:match("^(.*%.actions%.)id%-00001$")
    if not prefix then return false end
    local c=DB.findNode(a.path)
    local path=prefix.."id-00002"
    local damage=DB.findNode(path)
    local d=DB.findNode(path..".damagelist.base")
    local links=PF1AutoDamageLinks and PF1AutoDamageLinks.route(c,"hit")
    if not d or not damage or not links or #links.links~=1 then return false end
    local row=links.links[1]
    local dice=DB.getValue(d,"dice",{})
    if row.disabled or row.value~=path:match("^combattracker%.list%.[^.]+%.(.+)$")
        or (row.onSaveSuccess or false)~=a.half or DB.getValue(c,"onmissdamage","")~=(a.half and "half" or "")
        or DB.getValue(c,"savedctype","")~="fixed" or DB.getValue(c,"srnotallowed",0)~=1
        or DB.getValue(c,"atktype","")~="" or DB.getValue(c,"pf1at.origin","")~="caster"
        or DB.getValue(c,"pf1at.saveFilter","normal")~="normal" or DB.getValue(c,"pf1rmlinks","")~=""
        or DB.getValue(c,"pf1at.rangeFixed",0)~=a.range or DB.getValue(c,"pf1at.rangeMode","")~="fixed"
        or DB.getValue(c,"pf1at.coneAngle",90)~=90 or DB.getValue(c,"pf1at.sizeMode","")~="fixed"
        or DB.getValue(c,"pf1at.faction","all")~="all" or DB.getValue(c,"pf1at.excludeSelf",0)~=1
        or DB.getValue(c,"type","")~="cast" or DB.getValue(damage,"type","")~="damage"
        or #DB.getChildList(damage,"damagelist")~=1 or DB.getValue(d,"type","")~=a.damageType
        or DB.getValue(d,"bonus",0)~=a.mod or #dice~=a.dice or DB.getValue(d,"dicestat","")~="" then return false end
    for _,die in ipairs(dice) do if die~="d"..a.sides then return false end end
    return true
end
-- GM confirms the individual targets, exemptions and (for fear) immunity.
-- The native save button intentionally has no link to an assumed outcome.
local function reviewSave(node,a)
    local spell,new=generated(node,a)
    if not new then
        if DB.getValue(spell,"mcmid","")~=a.id then return "Existing action retained" end
        local c=DB.getChild(spell,"actions.id-00001")
        if not c or DB.getValue(c,"savedcmod",0)~=a.dc or DB.getValue(c,"savetype","")~=a.save then
            return "Edited save retained for manual use"
        end
        return
    end
    set(DB.createChild(spell,"actions.id-00001"),{type="cast",order=1,savetype=a.save,
        savedctype="fixed",savedcmod=a.dc,srnotallowed=1})
end
local function prepare(node,a)
    if a.owner=="weapon" or a.owner=="declaration" or a.owner=="component" then
        if not (resource() and resource().resolveImmediate and PF1AutoDamageLinks and PF1AutoDamageLinks.consequenceVersion==1) then
            return "Requires Resource Manager 2.1 and Auto Damage 1.12"
        end
    end
    if a.owner=="review save" then return reviewSave(node,a) end
    if a.owner=="after trample" then return castAction(node,a) end
    local rm=resource()
    if a.owner=="rider" then
        if not rm or not PF1AutoDamageLinks or not PF1AutoDamageLinks.consequenceVersion then return "Requires Resource Manager and Auto Damage" end
        local key,why,dc=registerProfile(rm,a.profile)
        if not key then return why end
        a.link={value="affliction",key=key,dc=dc,delivery=a.profile.method=="injury" and "injury" or "hit"}
    end
    if a.owner=="mode" or a.owner=="cast" or a.owner=="declaration" or a.owner=="weapon" or a.owner=="rider" then
        if a.uses or a.recharge then
            if not rm then return "Requires Resource Manager v2" end
            local spec={name=a.name,maximum=a.uses or 1,cost=1,spendAt="declare"}
            if a.uses then spec.rules={{event="long"}}
            else spec.recharge={amount=a.recharge,unit="round",restore="reset"} end
            local price=rm.registerResource(DB.getPath(node),"mcm:"..a.id,spec)
            if not price.ok then return price.reason or "Check existing resource" end
            a.price={owner=price.owner,id=price.id}
        end
        if a.owner=="cast" then
            local problem=castAction(node,a,rm)
            if problem then return problem end
            if not unchanged(a) then return "Edited action retained for manual use" end
        end
        if a.owner=="rider" then
            local prefix="mcmabilities."..a.id.."."
            local dose=DB.getValue(node,prefix.."dose","")
            if dose~="" or a.price then
                a.link.resource=dose~="" and dose or a.price.id
                a.link.consume=DB.getValue(node,prefix.."consume","delivery")
            end
        end
    end
end

local function enabled(node,id)
    return DB.getValue(node,"mcmabilities."..id..".disabled",0)~=1
end
function generate(node,original,report)
    if not allowed(node) then return end
    if report and ((MCMRun and MCMRun.running()) or (MCMManual and MCMManual.busy()) or MCMTurn.suspended()) then
        return MCMTurn.tell("Finish or cancel the current action before refreshing abilities")
    end
    local rows,fields=MCMCatalog.fromCT(node,original)
    if MCMCatalog.hasLoss(fields) then
        rows.loss={id="loss",name="Direct ability loss",owner="component"}
    end
    local names,ids={},{}
    for id in pairs(rows) do ids[#ids+1]=id end
    table.sort(ids)
    for _,id in ipairs(ids) do
        local a=rows[id]
        if (id=="gaze" or id=="fear") and a.save and a.dc and a.range and not a.uses and not a.recharge then
            a.review=a.reason
            a.owner,a.reason="review save",nil
            a.remind=DB.getValue(node,"mcmabilities."..id..".confirmed",0)==1
        end
        if DB.getValue(node,"mcmabilities."..id..".confirmed",0)==1 then
            if id=="trample" and a.derived and not a.uses and not a.recharge then
                a.owner,a.reason,a.name="after trample",nil,"Trample (one victim after movement)"
            elseif id=="swallow" and a.internal and not a.limit then
                a.owner,a.reason="grapple",nil
            elseif id=="rage" and a.rounds and not a.variant then
                a.owner,a.reason,a.uses="mode",nil,a.rounds
            elseif id=="smite" and a.uses and a.attack and a.damage and a.ac then
                a.owner,a.reason="mode",nil
            end
        end
        if not enabled(node,id) then a.reason="Disabled"
        elseif not a.reason then
            local ok,why=pcall(prepare,node,a)
            a.reason=why
            if not ok then a.reason="Review setup: "..tostring(why) end
        end
        if a.owner~="native" and a.owner~="routine" then
            local path="mcmabilities."..id..".definition"
            local value=Utility.encodeJSON(a)
            if DB.getValue(node,path,"")~=value then DB.setValue(node,path,"string",value) end
        end
        local label=a.reason or a.owner
        if a.price and not a.reason then
            local _,status=MCMActive.ready({id=DB.getPath(node)},a)
            label=label..", "..(status or "check resources")
        end
        names[#names+1]=id.." ("..label..")"
    end
    for _,row in ipairs(DB.getChildList(node,"mcmabilities")) do
        if not rows[DB.getName(row)] then DB.setValue(row,"definition","string","") end
    end
    reminders(node,rows)
    table.sort(names)
    if report then MCMTurn.tell("NPC abilities - "..(#names>0 and table.concat(names,", ") or "none detected")) end
    return rows
end
function added(node,record)
    if not OptionsManager or OptionsManager.getOption("MCM_GENERATE")=="off" then return end
    local ok,why=pcall(generate,node,record)
    if not ok then MCMTurn.tell("Check generated NPC abilities - "..tostring(why)) end
end
function onInit()
    if Session.IsHost and OptionsManager and OptionsManager.registerOptionData then
        OptionsManager.registerOptionData({sKey="MCM_GENERATE",sGroup="Minion Combat Manager",sLabel="Generate abilities on NPC add",
            bLocal=false,sType="option_entry_cycler",tCustom={labels="Off|On",values="off|on",default="on"}})
    end
end
function read(node)
    if not DB or not DB.getChildList or not Utility or not Utility.decodeJSON then return end
    local rows={}
    for _,row in ipairs(DB.getChildList(node,"mcmabilities")) do
        local raw=DB.getValue(row,"definition","")
        if raw~="" and DB.getValue(row,"disabled",0)==0 then
            local ok,a=pcall(Utility.decodeJSON,raw)
            if ok and type(a)=="table" and not a.reason then rows[a.id]=a end
        end
    end
    return next(rows) and rows
end
function attach(n,ref,step,p,text)
    local rows=n.generated
    if not rows or not PF1AutoDamageLinks or not PF1AutoDamageLinks.consequenceVersion or not resource() then return end
    local links={}
    for _,kind in ipairs({"poison","disease"}) do
        local a=rows[kind]
        if a and a.link and (text:find("%f[%a]"..kind.."%f[%A]") or
            (a.attacks and p.name and a.attacks[p.name:gsub("s$","")])) then links[#links+1]=a.link end
    end
    if p.web and rows.web and resource().resolveImmediate then
        ref.web=true
        step.attack.touch=true
        step.noWeaponDamage=true
        step.damage={label=step.label,range="R",clauses={{modifier=0,dice={},mult=1,dmgtype=""}}}
        links[#links+1]=rows.web.link
    end
    if rows.loss and resource().resolveImmediate then
        local direct=MCMCatalog.direct(text)
        if direct then
            step.lossBound=true
            table.insert(links,1,direct)
            -- Match native numeric clauses in printed order. Ignore non-dice
            -- riders such as 'plus poison' which have no HP clause.
            local i=1
            for part in (text:gsub("^%s*%(","").." plus "):gmatch("(.-)%s+plus%s+") do
                if part:match("^%s*%d") and step.damage and step.damage.clauses then
                    if MCMCatalog.direct(part) then
                        if step.damage.clauses[i] then table.remove(step.damage.clauses,i) end
                    else i=i+1 end
                end
            end
            if not step.damage or not step.damage.clauses or #step.damage.clauses==0 then
                step.noWeaponDamage=true
                step.damage={label=step.label,range=step.attack.range,clauses={{modifier=0,dice={},mult=1,dmgtype=""}}}
            end
        end
    end
    if #links>0 then
        step.riders=step.riders or {}
        for _,row in ipairs(links) do step.riders[#step.riders+1]=row end
        step.mcmPrepared=n.id
        ref.riders=true
    end
end
-- Opt-in host adapter for a provider holding a parsed native NPC step.
-- No UI, action, target change or persistent state. Call before dispatch.
function prepareNPCStep(source,step,line)
    local node=source and ActorManager.getCTNode(source)
    if not Session.IsHost or not node or ActorManager.isPC(source) or not ActorManager.isRecordType(node,"npc")
        or (PF1CombatRewind and PF1CombatRewind.isRestoring and PF1CombatRewind.isRestoring()) then
        return nil,"Missing live NPC source"
    end
    local id=DB.getPath(node)
    if not step or not step.attack or type(line)~="string" then return nil,"Missing native component" end
    local out=PF1AutoDamageRecords.copy(step)
    if out and out.mcmPrepared then
        if out.mcmPrepared~=id then return nil,"Source changed" end
        return out
    end
    local d=step and step.damage
    if not d or not d.startpos or not d.endpos or d.startpos<1 or d.endpos<d.startpos or d.endpos>#line+1 then
        return nil,"Missing native component span"
    end
    local text=line:sub(d.startpos,d.endpos):lower()
    local n={id=id,generated=read(node)}
    local p={name=MCMWeapons.normalize(step.attack.label or "")}
    if text:find("energy%s+drain") then
        MCMCatalog.bindEnergy(out,text,MCMActor.energyProfile(node))
    end
    attach(n,{},out,p,text)
    if MCMCatalog.hasLoss({atk=text}) and not out.lossBound then return nil,"Ability loss unavailable" end
    out.mcmPrepared=id
    return out
end

function command(node,text)
    if node and Session.IsHost and text=="abilities escape" then return escape(node) end
    if not allowed(node) then return MCMTurn.tell("Select an active NPC") end
    if MCMTurn.suspended() or MCMRun.running() or MCMManual.busy() then return MCMTurn.tell("Finish the current action first") end
    local mode=text:match("^abilities use (%w+)$")
    if mode=="rage" or mode=="smite" or mode=="calm" then return MCMModes.command(node,mode) end
    local kind,dose,when=text:match("^abilities dose (%w+) (%S+) (%w+)$")
    if (kind=="poison" or kind=="disease") and (when=="hit" or when=="delivery") then
        DB.setValue(node,"mcmabilities."..kind..".dose","string",dose=="clear" and "" or dose)
        DB.setValue(node,"mcmabilities."..kind..".consume","string",when)
    end
    local family,name=text:match("^abilities family (%w+) (.+)$")
    if family=="poison" or family=="disease" then DB.setValue(node,"mcmabilities."..family..".family","string",name) end
    local op,id=text:match("^abilities%s+(%a+)%s+(%w+)$")
    if op and (op=="disable" or op=="enable") then
        if id=="rage" or id=="smite" or id=="fear" or id=="gaze" or id=="swallow" or id=="trample" then DB.setValue(node,"mcmabilities."..id..".confirmed","number",op=="enable" and 1 or 0) end
        DB.setValue(node,"mcmabilities."..id..".disabled","number",op=="disable" and 1 or 0)
    end
    generate(node,nil,true)
end

-- Escape is an explicit, GM-initiated full-round check. Only remove the
-- particular effect that supplied the DC. A rewind makes its callback stale.
local pending
function cancel(node)
    if node and pending and pending.node~=node then return end
    local job=pending
    pending=nil
    if job and job.stop then job.stop() end
end
function escape(node)
    if pending or MCMTurn.suspended() or MCMRun.running() or MCMManual.busy() then
        return MCMTurn.tell("Finish the current action first")
    end
    local actor=ActorManager.resolveActor(node)
    local unable,disabled=MCMActor.incapacitated(node)
    if unable or not MCMEconomy.state({native=actor,id=DB.getPath(node),disabled=disabled}).full then
        return MCMTurn.tell("Escape requires a full-round action")
    end
    local skill=PF1SkillChecks
    if not skill or skill.apiVersion~=1 or not skill.execute then return MCMTurn.tell("Requires Skill Checks") end
    for _,effect in ipairs(DB.getChildList(node,"effects")) do
        local label=DB.getValue(effect,"label","")
        local dc=label:match("^STACK; Web DC (%d+); Entangled$")
        if dc and DB.getValue(effect,"isactive",0)==1 then
            local path="effects."..DB.getName(effect)
            local job={node=node}
            pending=job
            local function done(v)
                if pending~=job then return end
                pending=nil
                if v.status=="resolved" and v.success and CombatManager.getActiveCT()==node
                    and DB.getChild(node,path)==effect and DB.getValue(effect,"label","")==label then
                    EffectManager.removeEffectByNode(actor,effect)
                end
            end
            local ok,stop=pcall(skill.execute,{source=actor,skill="Escape Artist",dc=tonumber(dc),opposed=false},done)
            if ok and type(stop)=="function" then job.stop=stop
            else pending=nil; MCMTurn.tell("Could not start Escape Artist") end
            return
        end
    end
    MCMTurn.tell("No generated Web effect on this combatant")
end

-- Optional GM review gates, never an automatic failed save. Keep these
-- session registrations out of the player's persistent trigger list.
local registered={}
function reminders(node,rows)
    local api=PF1TR and PF1TR.api
    if not api or not api.register or not api.remove then return end
    local path=DB.getPath(node)
    for _,kind in ipairs({"fear","gaze"}) do
        local key="mcm:"..kind..":"..path
        if registered[key] then api.remove(key); registered[key]=nil end
        local def=rows and rows[kind]
        if def and def.remind and not def.reason and def.range and def.dc then
            local gaze=kind=="gaze"
            local r={id=key,owner=path,event=gaze and "combat" or "attack",phase=gaze and "turnStart" or "before",
                source=gaze and "enemy" or "self",enabled=true,auto=false,mode="none",destination="manual",
                name=def.name.." DC "..def.dc.." - "..(gaze and "check gaze defenses" or "check HD, range and immunity"),
                costs=gaze and {} or {turn=1}}
            if gaze then r.range,r.base,r.sight="static",def.range,true end
            api.register(r)
            registered[key]=true
        end
    end
end
function reconcile()
    local api=PF1TR and PF1TR.api
    for key in pairs(registered) do
        if api and api.remove then api.remove(key) end
        registered[key]=nil
    end
    if Session.IsHost and CombatManager and CombatManager.getAllCombatantNodes then
        for _,node in pairs(CombatManager.getAllCombatantNodes("npc")) do
            if DB.getValue(node,"mcmabilities.gaze.confirmed",0)==1 or DB.getValue(node,"mcmabilities.fear.confirmed",0)==1 then
                reminders(node,read(node))
            end
        end
    end
end
function onTabletopInit()
    if Session.IsHost then reconcile() end
end
function onTabletopClose()
    cancel()
    local api=PF1TR and PF1TR.api
    if api and api.remove then for key in pairs(registered) do api.remove(key) end end
    registered={}
end
