-- Claim only the initial synchronous dispatch and its bound native children.
-- Never empty the global stack. Let Geo set roll-local keys in a private view.
local pending,previous,wrapper
local owners={}
local scopes,serial={},0

function skillReady()
    local api=PF1SkillChecks
    return api and api.apiVersion==1 and api.rollScopeVersion==1 and type(api.execute)=="function"
end

-- Skill Checks may dispatch after execute returns. Never claim the next
-- roll by actor and type alone during that interval.
function skill(request,callback)
    assert(skillReady(),"Skill Checks 1.6.3 required")
    serial=serial+1
    local key="mcm."..serial
    local claim={actor=request.source,kind="skill"}
    scopes[key]=claim
    request.rollScope=key
    local function deliver()
        if claim.done or claim.open or not claim.result then return end
        claim.done=true
        if claim.problem then return callback({status="error",message=claim.problem}) end
        callback(claim.result)
    end
    claim.closed=function(problem)
        claim.open,claim.problem=false,problem
        deliver()
    end
    local ok,stop,why=pcall(PF1SkillChecks.execute,request,function(result)
        scopes[key]=nil
        if claim.result then return end
        claim.result=result
        deliver()
    end)
    if not ok or type(stop)~="function" then
        scopes[key]=nil
        if not ok then error(stop,0) end
        return nil,why
    end
    return function() scopes[key]=nil; claim.done=true; stop() end
end
local function restore(request,ok,...)
    pending=request
    if not ok then error((...),0) end
    return ...
end

function ownCast(id,actor)
    owners[id]=PF1AutoDamageData.actorId(actor)
    PF1AutoDamageData.onContextClosed(id,function() owners[id]=nil end)
end

function call(source,kind,fn,...)
    local prior=pending
    pending={actor=source,kind=kind}
    return restore(prior,pcall(fn,...))
end

function ready()
    return wrapper and ActionsManager.applyModifiers==wrapper and ModifierManager and ModifierManager.getRawKey
end

function busy()
    for id in pairs(owners) do
        if PF1AutoDamageData.isActive(id) then return true end
    end
    return false
end

local manual
local function view()
    return {ModifierManager.getKey,ModifierManager.getRawKey,ModifierManager.setKey,Input and Input.isShiftPressed}
end
local function use(v)
    ModifierManager.getKey,ModifierManager.getRawKey,ModifierManager.setKey=v[1],v[2],v[3]
    if Input and Input.isShiftPressed~=v[4] then Input.isShiftPressed=v[4] end
end

local function apply(source,target,roll,skip)
    local d=PF1AutoDamageData
    local scope=roll.sPF1SkillScope
    local claim=scopes[scope] or pending
    if not claim and not next(owners) and not manual then return previous(source,target,roll,skip) end
    local id=d and d.getRollContext and d.getRollContext(roll)
    local actor=(claim or owners[id]) and d and d.actorId and d.actorId(source)
    local own=id and actor and owners[id]==actor and
        (roll.sType=="cast" or roll.sType=="castclc" or roll.sType=="castsave" or roll.sType=="damage" or roll.sType=="critconfirm" or roll.sType=="misschance" or roll.sType:find("mirror",1,true))
    if claim and claim.kind==roll.sType and (claim.actor==source or actor and d.actorId(claim.actor)==actor) then
        if claim==pending then pending=nil else scopes[scope]=nil end
        own=true
        if actor and id and not owners[id] then
            owners[id]=actor
            if claim.closed then claim.open=true end
            d.onContextClosed(id,function(_,problem)
                owners[id]=nil
                if claim.closed then claim.closed(problem) end
            end)
        end
    end
    if not own then
        if not manual then return previous(source,target,roll,skip) end
        -- A manual reaction can be invoked synchronously by a mod handler.
        local saved,outer=view(),manual
        manual=nil
        use(outer)
        local ok,result=pcall(previous,source,target,roll,skip)
        use(saved)
        manual=outer
        if not ok then error(result,0) end
        return result
    end
    local saved,outer=view(),manual
    manual=manual or saved
    local keys={}
    local function read(k) return keys[k] end
    local function write(k,v) keys[k]=v end
    local function run()
        assert(id and actor,"Missing Auto Damage roll identity")
        local shift=saved[4]
        if shift and shift() then shift=function() return false end end
        use({read,read,write,shift})
        previous(source,target,roll,true)
    end
    local ok,err=pcall(run)
    manual=outer
    use(saved)
    if not ok then
        -- CoreRPG does not unwind the modifier batch on a handler error.
        if ActionsManager.unlockModifiers then ActionsManager.unlockModifiers(false) end
        error(err,0)
    end
    return false
end

function onTabletopInit()
    if not Session.IsHost or wrapper or not ActionsManager or not ActionsManager.applyModifiers then return end
    previous=ActionsManager.applyModifiers
    wrapper=apply
    ActionsManager.applyModifiers=wrapper
end

function onTabletopClose()
    if wrapper and ActionsManager.applyModifiers==wrapper then ActionsManager.applyModifiers=previous end
    owners,pending,wrapper,scopes={},nil,nil,{}
end
