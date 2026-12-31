-- Saved routines contain only actor-relative references and overrides.
-- Compile an ordered plan once. Rebuild native actions at each dispatch.
local ordered=ipairs or function(t) return PF1AutoDamageRecords.ordered(t) end
function rows(parent,key)
    local list=DB.getChildList(parent,key)
    table.sort(list,function(a,b)
        local x,y=DB.getValue(a,"order",0),DB.getValue(b,"order",0)
        if x==y then return DB.getPath(a)<DB.getPath(b) end
        return x<y
    end)
    return list
end

local function number(node,key,default)
    local v=DB.getValue(node,key,"")
    assert(PF1AutoDamagePlayer.valid(key,v),"Invalid "..key)
    return tonumber(v) or default
end

local function resolve(sheet,node,kind,key)
    local ref=DB.getValue(node,key or "action","")
    assert(ref:match("^[%w_.:%-]+$") and not ref:find("..",1,true),"Choose a valid "..kind.." action")
    local records=PF1AutoDamageRecords
    local route=records.rollResult({path=DB.getPath(sheet)..".routine"},ref)
    assert(route and route.kind==kind,"Missing "..kind.." action: "..ref)
    return route
end

local function options(node)
    local spec=PF1AutoDamagePlayer.settings(node)
    for _,k in ordered({"ability","pamult","offmult","base"}) do
        assert(not spec[k] or PF1AutoDamagePlayer.valid(k,spec[k]),"Invalid "..k)
    end
    return spec
end

function attack(source,step)
    local node=assert(PF1AutoDamagePlayer.weapon(source,step.weaponPath),"Missing or incompatible weapon")
    local a=assert(PF1AutoDamageRecords.weaponAttack(node,step.slot),"Cannot build weapon attack")
    if a.cm and a.range~="R" then a.range="M" end
    a.modifier=(a.modifier or 0)+step.modifier+step.offset
    return a
end

-- Show only values available before selecting a target. Do not roll, query
-- consumable bonuses or change the sheet while previewing a routine.
local function describe(source,step,route,row)
    if not route then return "no link" end
    if route.kind~="damage" then return route.kind.." / "..route.label end
    local node=DB.findNode(route.path)
    if PF1AutoDamageRecords.recordKind(node)~="weapon" then
        return route.label..string.format(" %+d",row and row.modifier or 0)
    end
    local _,action=CharManager.getWeaponDamageRollStructures(node)
    assert(action and action.clauses and action.clauses[1],"Missing damage for "..route.label)
    local damage=PF1AutoDamageRecords.copy(action)
    local settings={ability=step.settings.ability,base=step.settings.base}
    if row and row.extra and not row.weapon then return route.label end
    if PF1AutoDamagePlayer.pf() and not settings.base then
        settings.base=DB.getValue(DB.findNode(step.weaponPath),"pf1ad_offense.base","")
    end
    PF1AutoDamagePlayer.adjustDamage({source=source,step={settings=settings},row=row},damage)
    local parts={}
    for _,clause in ordered(damage.clauses) do
        local dice={}
        for _,die in ordered(clause.dice or {}) do
            dice[#dice+1]=type(die)=="table" and die.type or tostring(die)
        end
        local amount=table.concat(dice,"+")
        if amount=="" then amount=tostring(clause.modifier or 0)
        elseif (clause.modifier or 0)~=0 then amount=amount..string.format("%+d",clause.modifier) end
        parts[#parts+1]=amount.." "..(clause.dmgtype or "")
    end
    return route.label.."  "..table.concat(parts," + ")
end

local function component(sheet,record,node)
    local path=resolve(sheet,node,"attack").path
    local step={weaponPath=path,componentId=DB.getName(node),settings=options(node),
        modifier=number(node,"modifier",0),offset=number(node,"offset",0),slot=number(node,"slot",1),
        link=DB.getValue(node,"link","inherit"),routineRecord=DB.getPath(record)}
    if DB.getValue(record,"compact",0)==1 then
        step.common=number(record,"common",0)
        step.modifier=step.common
        step.slot=1
        step.link="inherit"
    end
    assert(step.slot<=4 and (step.slot==1 or step.offset==0),"Choose native slot OR iterative offset")
    return step
end

-- Sheet display only. Never construct damage, query effects or run grants.
function bonuses(source,record)
    local sheet=ActorManager.getCreatureNode(source)
    local result={}
    for _,node in ordered(rows(record,"components")) do
        local ok,a=pcall(function() return attack(source,component(sheet,record,node)) end)
        local count=tonumber(DB.getValue(node,"count","1")) or 1
        for i=1,math.min(20,math.max(1,count)) do
            result[#result+1]={selection=DB.getName(node)..":"..i,value=ok and a.modifier or nil,label=ok and a.label or "Missing or invalid attack"}
        end
    end
    return result
end

function inherited(source,step)
    local path=step.weaponPath
    if PF1AutoDamageLinks and PF1AutoDamageLinks.route(DB.findNode(path),"hit") then
        return PF1AutoDamageRecords.characterRoute(source,path)
    end
    local link=DB.getValue(DB.findNode(path),"pf1ad_damage_link","")
    -- Empty is the implicit weapon damage link on normal weapons only.
    if link=="off" or (step.maneuver and link=="") then return end
    return assert(PF1AutoDamageRecords.characterRoute(source,path),"Broken On Hit link for "..step.label)
end

local function compileSteps(source,record,selection)
    local sheet=ActorManager.getCreatureNode(source)
    local root=DB.getPath(sheet)
    assert(ActorManager.isPC(source) and DB.getPath(record):match("^(.-)%.pf1ad_routines%.[^.]+$")==root,"Invalid routine owner")
    local list,preview={},{}
    local suggested,chosen
    local components=rows(record,"components")
    local repetition
    if selection then
        -- Bind to the saved row, never its position or a client-supplied bonus.
        local id,index=selection:match("^(id%-%d+):(%d+)$")
        local selected
        for _,node in ordered(components) do
            if DB.getName(node)==id then selected=node; break end
        end
        repetition=tonumber(index)
        assert(selected and repetition and repetition>=1 and repetition<=number(selected,"count",1),"Attack no longer available")
        components={selected}
    end
    for i,node in ordered(components) do
        local step=component(sheet,record,node)
        local path=step.weaponPath
        local a=attack(source,step)
        step.label=a.label
        step.maneuver=not not a.cm
        local times=selection and 1 or number(node,"count",1)
        local desc=string.format("%d. %dx %s %+d",i,times,a.label or "Attack",a.modifier)
        if step.link=="replace" then
            step.damageRows={}
            for _,child in ordered(rows(node,"damageactions")) do
                local route=resolve(sheet,child,"damage")
                assert(not PF1AutoDamageRecords.loopAction(route),"Circular damage link")
                local row={route=route,weapon=route.path==path,
                    settings=options(child),modifier=number(child,"modifier",0),
                    critical=DB.getValue(child,"critical","on")~="off",original=DB.getValue(child,"original","off")=="on"}
                local times=number(child,"count",1)
                assert(#step.damageRows+times<=40,"Too many damage rolls")
                for j=1,times do table.insert(step.damageRows,row) end
                desc=desc..string.format("\n    %dx %s",times,describe(source,step,route,row))
                    ..(row.critical and "" or " [no crit]")..(row.original and " [original only]" or "")
                    ..(row.settings.precision=="off" and " [no auto precision]" or "")
            end
            assert(#step.damageRows>0,"Replace requires damage actions")
        else
            assert(step.link=="inherit" or step.link=="disabled","Invalid link mode")
            local route=step.link=="inherit" and inherited(source,step)
            if step.link=="inherit" then
                assert(not PF1AutoDamageRecords.loopAction(route),"Circular On Hit link")
            end
            desc=desc.."\n    "..describe(source,step,route)
            if step.common then
                local links=rows(node,"extradamage")
                if DB.getValue(node,"extra","")~="" then table.insert(links,1,node) end
                assert(#links<40,"Too many extra damage links")
                for _,link in ordered(links) do
                    local extra=resolve(sheet,link,"damage","extra")
                    local weapon=DB.findNode(extra.path)
                    assert(PF1AutoDamageRecords.recordKind(weapon)=="weapon" and not PF1AutoDamageRecords.loopAction(extra),"Invalid extra damage")
                    if not step.damageRows then
                        step.damageRows={}
                        if route then step.damageRows[1]={route=route,weapon=route.path==path or route.kind=="links",settings={},critical=true,modifier=0} end
                    end
                    local combined=DB.getValue(link,"extracombined",0)==1
                    local row={route=extra,weapon=extra.path==path,extra=true,settings={precision="off"},
                        critical=DB.getValue(link,"extracritical",0)==1,original=true,modifier=0}
                    if combined then
                        local first=step.damageRows[1]
                        assert(first and first.weapon and not first.extra,"Combined damage requires the original weapon damage")
                        first.combined=first.combined or {}
                        table.insert(first.combined,row)
                    else
                        table.insert(step.damageRows,row)
                    end
                    desc=desc.." + "..describe(source,step,extra,row)..(combined and " [combined]" or " [separate]")..(row.critical and "" or " [no crit]")
                end
            end
        end
        local haste=DB.getValue(node,"haste","auto")
        if haste=="template" then
            assert(not chosen,"Choose only one Haste template")
            chosen=#list+1
        elseif haste=="auto" and not suggested then
            local role=step.settings.role or DB.getValue(DB.findNode(path),"pf1ad_offense.role","mainhand")
            if not step.maneuver and role=="mainhand" and step.slot==1 and step.offset==0 then suggested=#list+1 end
        end
        preview[i]=desc
        assert(#list+times<=60,"Too many attacks")
        for j=1,times do
            local copy={}
            for key,v in pairs(step) do copy[key]=v end
            copy.repetition=repetition or j
            list[#list+1]=copy
        end
    end
    assert(#list>0,"Add an attack first")
    if selection then return list,preview end
    if DB.getValue(record,"full","yes")=="yes" then
        list.full=true
        if PF1AutoDamagePlayer.pf() then list.template=chosen or suggested end
        if list.template then
            local template=list[list.template]
            local bonus=attack(source,{weaponPath=template.weaponPath,slot=1,modifier=template.modifier,offset=0})
            preview[#preview+1]=string.format("If hasted: %s %+d (after attack %d)",template.label,bonus.modifier,list.template)
        end
    else
        assert(#list==1,"Single attack requires exactly one attack")
    end
    return list,preview
end

function compile(source,record,selection)
    local ok,list,preview=pcall(compileSteps,source,record,selection)
    if not ok then return nil,tostring(list) end
    return list,preview
end

function open(sheet)
    if DB.isReadOnly(sheet) then return end
    local w=Interface.openWindow("pf1ad_builder","")
    if w then w.loadSheet(sheet) end
end

-- The character's owner writes a request on that same character. No
-- unauthenticated OOB actor, target, bonus or roll is accepted.
function request(sheet,record,target,selection)
    if Session.IsHost then return PF1AutoDamage.runBuilder(ActorManager.resolveActor(sheet),record,target,selection) end
    if not DB.isOwner(sheet) then return nil,"Only the character owner can run this routine" end
    local suffix=""
    if target then
        local ct=ActorManager.getCTNode(target)
        if not ct then return nil,"Missing drop target" end
        suffix=" "..DB.getPath(ct)
    end
    if selection then suffix=suffix.." "..selection end
    DB.setValue(sheet,"pf1ad_request","string",DB.getName(record).." "..PF1AutoDamage.nextId()..suffix)
    return true,"Requested host execution"
end

local function receive(field)
    if not Session.IsHost then return end
    local sheet=DB.getParent(field)
    if not sheet then return end
    local value=DB.getValue(sheet,"pf1ad_request","")
    if type(value)~="string" or value=="" then return end
    DB.setValue(sheet,"pf1ad_request","string","")
    local base,selection=value:match("^(.-) (id%-%d+:%d+)$")
    value=base or value
    local id=value:match("^(id%-%d+) [%w%-]+$")
    local path
    if not id then id,path=value:match("^(id%-%d+) [%w%-]+ (combattracker%.list%.[%w_%-]+)$") end
    local user=DB.getOwner(sheet)
    if not id or not user or user=="" then return end
    local active=false
    for _,identity in ordered(User.getActiveIdentities(user) or {}) do
        if identity==DB.getName(sheet) or identity==DB.getPath(sheet) then active=true end
    end
    if not active then return end
    local record=DB.getChild(sheet,"pf1ad_routines."..id)
    if not record then return end
    local target
    if path then
        local ct=DB.findNode(path)
        if not ct or CombatManager.isCTHidden(ct) then return end
        target=ActorManager.resolveActor(ct)
        if not target then return end
    end
    local ok,why=PF1AutoDamage.runBuilder(ActorManager.resolveActor(sheet),record,target,selection)
    if not ok then PF1AutoDamage.tell(why) end
end

function onTabletopInit()
    if Session.IsHost then
        DB.addHandler("charsheet.*.pf1ad_request","onUpdate",receive)
        DB.addHandler("charsheet.*.pf1ad_request","onAdd",receive)
    end
end
function onClose()
    if Session.IsHost then
        DB.removeHandler("charsheet.*.pf1ad_request","onUpdate",receive)
        DB.removeHandler("charsheet.*.pf1ad_request","onAdd",receive)
    end
end

function hasted(source)
    if not PF1AutoDamagePlayer.pf() then return false end
    local api=PF1AutoDamageMechanics
    local facts=api.snapshot(source,nil,{mode="melee"})
    local result=api.evaluateRoutine({ruleset="PFRPG",facts=facts,routine={full=true}})
    return #result.grants>0
end

function grant(source,steps)
    if not steps.template or not hasted(source) then return end
    local template=steps[steps.template]
    local extra={}
    for key,v in pairs(template) do extra[key]=v end
    extra.grant,extra.slot,extra.offset="haste",1,0
    if template.damageRows then
        extra.damageRows={}
        for _,row in ordered(template.damageRows) do
            if not row.original then
                if row.combined then
                    row=PF1AutoDamageRecords.copy(row)
                    row.combined=nil
                end
                table.insert(extra.damageRows,row)
            end
        end
    end
    table.insert(steps,steps.template+1,extra)
end
