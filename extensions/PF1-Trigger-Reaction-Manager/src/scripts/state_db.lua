-- CT fields are the common observation point for NPCs and linked PCs.
-- Keep one baseline per watched family. While an index is empty mark only
-- touched actors dirty, so a spent use never induces a full CT rescan.
local prefix="combattracker.list"
local function actorPath(node)
    return DB.getPath(node):match("^(combattracker%.list%.[^.]+)")
end
local function health(id)
    local node=DB.findNode(id)
    if not node then return end
    local max=DB.getValue(node,"hp",0)
    local wounds=DB.getValue(node,"wounds",0)
    return {hp=max-wounds,max=max,wounds=wounds,temp=DB.getValue(node,"hptemp",0),
        nonlethal=DB.getValue(node,"nonlethal",0),status=ActorHealthManager.getHealthStatus(id)}
end
local function effects(id)
    local rows={}
    for _,node in pairs(DB.getChildList(id..".effects") or {}) do
        local label=DB.getValue(node,"label","")
        local active=DB.getValue(node,"isactive",-1)
        if label~="" and active>=0 then
            rows[DB.getPath(node)]={present=true,label=label,active=active}
        end
    end
    return rows
end
local function condition(id,name)
    local actor=ActorManager.resolveActor(id)
    if actor then return EffectManager.hasCondition(actor,name,{bIgnoreExpire=true})==true end
end
local function protected(report,fn)
    return function(...)
        local ok,why=pcall(fn,...)
        if not ok then report(why) end
    end
end

function install(a,env)
    local state=a.state
    local baselines,dirty,creating={},{},{}
    local function sample(category,id)
        if category=="health" then return health(id) end
        if category=="effect" then return effects(id) end
        local values={}
        for name in pairs(env.conditionKeys()) do
            if name~="*" then values[name]=condition(id,name) end
        end
        return values
    end
    local function prime(category,id)
        baselines[category][id]=sample(category,id)
        dirty[category][id]=nil
    end
    env.watchState=protected(env.error,function(category,newName)
        if category~="health" and category~="effect" and category~="condition" then return end
        if not baselines[category] then
            baselines[category],dirty[category]={},{}
            for _,node in pairs(CombatManager.getCombatantNodes()) do
                local id=DB.getPath(node)
                if not creating[id] then prime(category,id) end
            end
        else
            for id in pairs(dirty[category]) do prime(category,id) end
            if category=="condition" and newName and newName~="*" then
                for id,values in pairs(baselines.condition) do values[newName]=condition(id,newName) end
            end
        end
    end)
    env.rebaseState=protected(env.error,function(id,category)
        if baselines[category] and not creating[id] and DB.findNode(id) then prime(category,id) end
    end)
    local function initialize(id)
        creating[id]=nil
        for category in pairs(baselines) do prime(category,id) end
    end
    DB.addHandler(prefix,"onChildAdded",function(_,node)
        if not next(baselines) then return end
        local id=DB.getPath(node)
        local token={}
        creating[id]=token
        if Timer and Timer.start then
            Timer.start(0.1,protected(env.error,function()
                if creating[id]==token and DB.findNode(id) then initialize(id) end
            end))
        end
    end)
    if CombatRecordManager and CombatRecordManager.onRecordTypePostAddEvent then
        local post=CombatRecordManager.onRecordTypePostAddEvent
        local primeActor=protected(env.error,initialize)
        CombatRecordManager.onRecordTypePostAddEvent=function(kind,data)
            local result=post(kind,data)
            if data.nodeCT then primeActor(DB.getPath(data.nodeCT)) end
            return result
        end
    end
    local function forget(node)
        local id=DB.getPath(node)
        creating[id]=nil
        for category,values in pairs(baselines) do values[id],dirty[category][id]=nil,nil end
    end
    DB.addHandler(prefix..".*","onDelete",forget)
    if CombatManager and CombatManager.setCustomPreDeleteCombatantHandler then
        CombatManager.setCustomPreDeleteCombatantHandler(forget)
    end

    local function active(category,id)
        if not baselines[category] or not id or creating[id] then return false end
        if state.interested(category,"after") then return true end
        dirty[category][id]=true
        return false
    end
    -- Let an explicit producer take the existing observation at the setter.
    -- It owns publication and the barrier only if it accepts this exact write.
    local function handedOff(change,roll,data)
        local ad=PF1AutoDamageAfter
        if not ad or not ad.captureState then return false end
        local ok,taken=pcall(ad.captureState,change,roll,data)
        if not ok then env.error(taken) end
        return ok and taken==true
    end
    local function send(id,category,before,after,instance)
        if not before or not after or state.suppressed(id,category) then return end
        local change={producer="ct",key=a.id(),category=category,phase="after",
            target=id,before=before,after=after,instance=instance}
        if not handedOff(change) then state.publish(change) end
    end
    local setting={}
    local onHealth=protected(env.error,function(node)
        if not baselines.health then return end
        local id=actorPath(node)
        if setting[id] or not active("health",id) then return end
        local old=baselines.health[id]
        prime("health",id)
        send(id,"health",old,baselines.health[id])
    end)
    for _,field in TRSpace.ordered({"wounds","hp","hptemp","nonlethal"}) do
        DB.addHandler(prefix..".*."..field,"onUpdate",onHealth)
    end

    local absent={present=false}
    local onEffects=protected(env.error,function(node)
        if not baselines.effect and not baselines.condition then return end
        local id=actorPath(node)
        local old,rows,previous,values
        if active("condition",id) then
            previous=baselines.condition[id]
            prime("condition",id)
            values=baselines.condition[id]
        end
        if active("effect",id) then
            old=baselines.effect[id]
            prime("effect",id)
            rows=baselines.effect[id]
        end
        if old and rows then
            for path,row in pairs(old) do
                local now=rows[path] or absent
                if row.label~=now.label or row.active~=now.active then send(id,"effect",row,now,path) end
            end
            for path,row in pairs(rows) do
                if not old[path] then send(id,"effect",absent,row,path) end
            end
        end
        if previous then send(id,"condition",previous,values) end
    end)
    local list=prefix..".*.effects"
    DB.addHandler(list,"onChildAdded",onEffects)
    DB.addHandler(list,"onChildDeleted",onEffects)
    for _,field in TRSpace.ordered({"label","isactive"}) do
        DB.addHandler(list..".*."..field,"onAdd",onEffects)
        DB.addHandler(list..".*."..field,"onUpdate",onEffects)
    end

    -- Intercept only the synchronous setter, inside the existing apply gate.
    -- Seal each application before a post-apply absorb can initiate a heal.
    -- Delay dispatch until the outer native stack has finished writing.
    local native=ActionHealthD20
    if not native or not native.applySetHealth or not native.apply then return end
    local apply,set=native.apply,native.applySetHealth
    local frame
    local function project(target)
        local actors
        for _,owner in pairs(env.healthOwners()) do
            local path=env.stateActor and env.stateActor(owner) or owner
            if path~=target and not (actors and actors[path]) then
                actors=actors or {}
                actors[path]={before=health(path)}
            end
        end
        return actors
    end
    local function capture(f,roll,data)
        local after=health(f.target)
        baselines.health[f.target]=after
        if not after or state.suppressed(f.target,"health") then return end
        local source=f.source and ActorManager.getCTNodeName(f.source)
        if source=="" then source=nil end
        local dice={}
        for _,die in TRSpace.ordered(roll.aDice or {}) do
            if type(die)=="table" then dice[#dice+1]={type=die.type,result=die.result,value=die.value} end
        end
        if f.actors then
            for id,points in pairs(f.actors) do points.after=health(id) end
        end
        local ad=PF1AutoDamageData
        local c={actors=f.actors,category="health",phase="after",producer="native.health",key=a.id(),
            target=f.target,before=f.before,after=after,action=roll.sTRAction,
            total=roll.nTotal,dice=dice,modifier=roll.nMod,mechanism=data.sType,
            context={reportedSource=source,autoDamage=ad and ad.getActiveContext and ad.getActiveContext(),
                adjusted=data.nAdjustedDamage,nonlethal=data.nNonlethalDamage,
                absorbed=data.nAbsorbedDamage,weapon=data.bWeapon,spell=data.bSpell},
            parent=TRManager.parentFor(roll),ancestors=TRManager.ancestry(roll)}
        if source~=f.target then c.source=source end
        if not handedOff(c,roll,data) then
            if f.queue then f.queue[#f.queue+1]=c else state.publish(c) end
        end
    end
    native.applySetHealth=function(target,roll,data)
        local f=frame
        -- A deferred Before returns through the inner apply handler after
        -- the outer native observation frame has unwound.
        if not f or f.roll~=roll then
            local ad=PF1AutoDamageAfter
            if ad and ad.applying and ad.applying(roll) then f={roll=roll} end
        end
        if not f or f.roll~=roll or roll.sSubtargetPath and roll.sSubtargetPath~="" then
            return set(target,roll,data)
        end
        local ok,id=pcall(ActorManager.getCTNodeName,target)
        if not ok or not id or id=="" or not active("health",id) then return set(target,roll,data) end
        local read,before=pcall(health,id)
        if not read or not before then return set(target,roll,data) end
        f.target,f.before=id,before
        if next(env.healthOwners()) then
            local projected,actors=pcall(project,id)
            if projected then f.actors=actors else env.error(actors) end
        end
        local outer=setting[id]
        setting[id]=true
        local written,result=pcall(set,target,roll,data)
        setting[id]=outer
        if not written then baselines.health[id]=nil; error(result) end
        local captured,why=pcall(capture,f,roll,data)
        if not captured then baselines.health[id]=nil; env.error(why) end
        return result
    end
    native.apply=function(source,target,roll,...)
        if not state.interested("health","after") then return apply(source,target,roll,...) end
        local outer=frame
        local queue=outer and outer.queue or {}
        frame={source=source,roll=roll,queue=queue}
        local ok,result=pcall(apply,source,target,roll,...)
        frame=outer
        if not outer then
            for _,c in TRSpace.ordered(queue) do
                local published,why=state.publish(c)
                if not published then env.error(why) end
            end
        end
        if not ok then error(result) end
        return result
    end
end
