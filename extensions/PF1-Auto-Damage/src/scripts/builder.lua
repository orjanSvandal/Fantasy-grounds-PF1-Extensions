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

local function resolve(sheet,node,kind)
    local ref=DB.getValue(node,"action","")
    assert(ref:match("^[%w_.:%-]+$") and not ref:find("..",1,true),"Choose a valid "..kind.." action")
    local records=PF1AutoDamageRecords
    local route=records.rollResult({path=DB.getPath(sheet)..".routine"},ref)
    assert(route and route.kind==kind,"Missing "..kind.." action: "..ref)
    return route
end

local function options(node)
    local spec=PF1AutoDamagePlayer.settings(node)
    for _,k in ordered({"ability","pamult","base"}) do
        assert(not spec[k] or PF1AutoDamagePlayer.valid(k,spec[k]),"Invalid "..k)
    end
    return spec
end

function attack(source,step)
    local node=assert(PF1AutoDamagePlayer.weapon(source,step.weaponPath),"Missing or incompatible weapon")
    local a=assert(PF1AutoDamageRecords.weaponAttack(node,step.slot),"Cannot build weapon attack")
    a.modifier=(a.modifier or 0)+step.modifier+step.offset
    return a
end

local function compileSteps(source,record)
    local sheet=ActorManager.getCreatureNode(source)
    local root=DB.getPath(sheet)
    assert(ActorManager.isPC(source) and DB.getPath(record):match("^(.-)%.pf1ad_routines%.[^.]+$")==root,"Invalid routine owner")
    local list,preview={},{}
    local suggested,chosen
    for i,node in ordered(rows(record,"components")) do
        local path=resolve(sheet,node,"attack").path
        local step={weaponPath=path,componentId=DB.getName(node),settings=options(node),
            modifier=number(node,"modifier",0),offset=number(node,"offset",0),slot=number(node,"slot",1),
            link=DB.getValue(node,"link","inherit"),routineRecord=DB.getPath(record)}
        assert(step.slot<=4 and (step.slot==1 or step.offset==0),"Choose native slot OR iterative offset")
        local a=attack(source,step)
        step.label=a.label
        local desc=string.format("%d. %s %+d",i,a.label or "Attack",a.modifier)
        if step.link=="replace" then
            step.damageRows={}
            for _,child in ordered(rows(node,"damageactions")) do
                local route=resolve(sheet,child,"damage")
                assert(not PF1AutoDamageRecords.loopAction(route),"Circular damage link")
                local row={route=route,settings=options(child),modifier=number(child,"modifier",0),
                    critical=DB.getValue(child,"critical","on")~="off",original=DB.getValue(child,"original","off")=="on"}
                local times=number(child,"count",1)
                assert(#step.damageRows+times<=40,"Too many damage rolls")
                for j=1,times do table.insert(step.damageRows,row) end
                desc=desc..string.format(" / %dx %s %+d",times,route.label,row.modifier)
            end
            assert(#step.damageRows>0,"Replace requires damage actions")
        else
            assert(step.link=="inherit" or step.link=="disabled","Invalid link mode")
            local route=step.link=="inherit" and PF1AutoDamageRecords.characterRoute(source,path)
            desc=desc.." / "..(route and route.label or "no link")
        end
        local haste=DB.getValue(node,"haste","auto")
        if haste=="template" then
            assert(not chosen,"Choose only one Haste template")
            chosen=#list+1
        elseif haste=="auto" and not suggested then
            local role=step.settings.role or DB.getValue(DB.findNode(path),"pf1ad_offense.role","mainhand")
            if role=="mainhand" and step.slot==1 and step.offset==0 then suggested=#list+1 end
        end
        local times=number(node,"count",1)
        preview[i]=desc.." ("..times.." attacks)"
        assert(#list+times<=60,"Too many attacks")
        for j=1,times do
            local copy={}
            for key,v in pairs(step) do copy[key]=v end
            copy.repetition=j
            list[#list+1]=copy
        end
    end
    assert(#list>0,"Add an attack first")
    if DB.getValue(record,"full","yes")=="yes" then
        list.template=chosen or suggested
    else
        assert(#list==1,"Single attack requires exactly one attack")
    end
    return list,preview
end

function compile(source,record)
    local ok,list,preview=pcall(compileSteps,source,record)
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
function request(sheet,record)
    if Session.IsHost then return PF1AutoDamage.runBuilder(ActorManager.resolveActor(sheet),record) end
    if not DB.isOwner(sheet) then return nil,"Only the character owner can run this routine" end
    DB.setValue(sheet,"pf1ad_request","string",DB.getName(record).." "..PF1AutoDamage.nextId())
    return true,"Requested host execution"
end

local function receive(field)
    local sheet=DB.getParent(field)
    local id=DB.getValue(field,""):match("^(id%-%d+) [%w%-]+$")
    if not id or not sheet or (DB.getOwner(sheet) or "")=="" then return end
    DB.setValue(field,"string","")
    local record=DB.getChild(sheet,"pf1ad_routines."..id)
    if not record then return end
    local ok,why=PF1AutoDamage.runBuilder(ActorManager.resolveActor(sheet),record)
    if not ok then PF1AutoDamage.tell(why) end
end

function onTabletopInit()
    if Session.IsHost then DB.addHandler("charsheet.*.pf1ad_request","onUpdate",receive) end
end
function onClose()
    if Session.IsHost then DB.removeHandler("charsheet.*.pf1ad_request","onUpdate",receive) end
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
            if not row.original then table.insert(extra.damageRows,row) end
        end
    end
    table.insert(steps,steps.template+1,extra)
end
