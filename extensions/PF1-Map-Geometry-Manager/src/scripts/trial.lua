-- Explicit host test harness. A preview never starts movement.
local staged,lastID,continuation
local delayMs=100
local function say(s) Comm.addChatMessage({font="chatfont",text="[MG] "..s}) end
local function xy(p) return "("..p.x..","..p.y..")" end
function clearPreview() staged=nil end
local function stage(a,path,opt)
    local m=MGRegistry.maps[a.map]
    MGOverlay.show(nil,a.map,path,true)
    staged={actor=a.id,path=path,options=opt,map=a.map,mapRef=m,epoch=m.epoch,revision=m.revision}
    say(opt.type.." to "..xy(path[#path]).." | /mgvalidate then /mgmove or /mgmove pause")
end
local function inspect(s)
    if s then
        local detail=s.reason or (s.transition and ("before "..xy(s.transition.to)))
        local timing=""
        if s.timing=="timer" then timing=" | "..s.delayMs.." ms via Timer.start"
        elseif s.timing=="instant" then timing=" | instant ("..(s.timingReason or "0 ms")..")" end
        say(s.movementID.." "..s.status.." | cost "..s.cost..(detail and " | "..detail or "")..timing)
    else say("No movement to inspect.") end
end
local function setup(a)
    local b=MGDebug.target(a)
    return {speed=30,maxCandidates=6,steps=true,charges=true,targets=b and {b.id} or nil,
        profiles={{id="near",type="melee",max=5},{id="reach",type="melee",min=10,max=10},
            {id="short",type="ranged",increment=30,increments=5},
            {id="long",type="ranged",increment=100,increments=10}},
        combinations={{id="pair",components={"near","reach"}}}}
end
local function show(r,i)
    local info={}
    for _,id in ipairs(r.validTargets) do
        local row=r.targets[id]
        info[#info+1]=MGRegistry.actors[id].name.." "..row.distance.." ["..table.concat(row.valid,",").."]"
    end
    say(i.." "..(r.mode or r.kind).." "..xy(r.destination).." | cost "..r.cost.." | "..table.concat(info," / "))
end
local function run(cmd,args)
    if not Session.IsHost then return end
    local api=PF1MapGeometry
    local first,second=(args or ""):match("^%s*(%S*)%s*(%S*)")
    if cmd=="move" and first=="speed" then
        local ms=tonumber(second)
        if not ms or ms<0 or ms>60000 or ms%1~=0 then return say("/mgmove speed 0-60000 (milliseconds)") end
        delayMs=ms
        local available,why=MGNative.hasTimer()
        local mode=ms==0 and "instant" or (available and "try Timer.start" or "instant, "..why)
        return say("Test movement interval "..ms.." ms ("..mode.."). Preview a route, then /mgmove.")
    end
    if cmd=="movestatus" then return inspect(api.getMovementStatus(lastID)) end
    if cmd=="cancelmove" then
        if not api.cancelMovement(lastID) then say("No active test movement.") end
        return
    end
    if cmd=="resume" then
        local fn=continuation
        continuation=nil
        if fn then fn(true)
        elseif not api.advanceMovement(lastID) then return say("No clock step or GM test pause.") end
        local s=api.getMovementStatus(lastID)
        if s and s.waitingFor then inspect(s) end
        return
    end
    if cmd=="move" or cmd=="validate" then
        if not staged or not api.isCurrent(staged) then return say("Preview a fresh route first.") end
        local a=MGDebug.selection(false)
        if not a or a.id~=staged.actor then return say("Select the previewed mover.") end
        local r,err=api.validatePath(a.id,staged.path,staged.options)
        if not r or not r.valid then return say(err or r.reason) end
        if cmd=="validate" then return say("Valid | cost "..r.cost.." | "..r.terrainStatus.." terrain | "..r.freshness) end
        if first~="" and first~="pause" then return say("/mgmove or /mgmove pause") end
        local prior=api.getMovementStatus(lastID)
        if prior and (prior.status=="running" or prior.status=="suspended") then return say("Finish or /mgcancelmove first.") end
        continuation=nil
        staged.options.delayMs=delayMs
        if first=="pause" then
            staged.options.before=function(e,resume)
                if e.index==1 then continuation=resume; return "suspend" end
            end
        end
        local id,s=api.executeMovement(a.id,staged.path,staged.options,inspect)
        if not id then return say(s) end
        lastID,staged=id,nil
        if s.waitingFor then inspect(s) end
        return
    end
    local a,why=MGDebug.selection(false)
    if not a then return say(why) end
    local o=cmd~="route" and setup(a)
    if cmd=="flank" then
        if not o.targets then return say("Target one actor.") end
        if first~="" then o.position={x=tonumber(first),y=tonumber(second)} end
        local f,err=api.flanking(a.id,o.targets[1],o)
        if not f then return say(err) end
        local names={}
        for id in pairs(f.partners) do names[#names+1]=MGRegistry.actors[id].name end
        return say(f.flanking and table.concat(names,", ") or "No geometric flank")
    end
    staged=nil
    if cmd=="route" then
        local budget=60
        if MGStartup.portable() then
            local supplied=(args or ""):match("^%s*%S+%s+%S+%s+(%S+)")
            budget=supplied and tonumber(supplied) or a.speed or budget
            if supplied and not tonumber(supplied) then return say("/mgroute X Y [budget]") end
        end
        local path,err=api.path(a.id,{x=tonumber(first),y=tonumber(second)},budget)
        if not path then return say(err) end
        return stage(a,path.path,{type="normal",budget=budget})
    end
    local fn=cmd=="step" and api.fiveFootSteps or cmd=="charge" and api.chargeOptions or api.evaluateProfiles
    o.steps,o.charges=nil,nil
    local stamp=MGGrid.clock()
    local report,err=fn(a.id,o)
    if not report then return say(err) end
    say(string.format("%s | %.2f ms | %s | /mgstats for counters",cmd,MGGrid.clock()-stamp,report.freshness))
    if cmd=="profiles" then
        say("Test profiles: melee 5 and 10 only, ranged 30 x 5 and 100 x 10")
        show(report.stationary,0)
        return
    end
    local rows=report.steps or report.charges or report.positions
    local points={}
    for i,r in ipairs(rows) do
        if r.available==false then say(i.." "..r.profile.." | "..r.reason)
        else
            points[#points+1]=r.destination
            show(r,i)
        end
    end
    local selected=rows[tonumber(first)]
    if selected and selected.destination then
        local path,problem=api.candidatePath(report,selected)
        if not path then return say(problem) end
        stage(a,path,selected.options)
    else
        MGOverlay.show(nil,a.map,points,false)
        say("Preview one route with /mg"..cmd.." NUMBER. Sample speed 30.")
    end
end
function install()
    local commands={"route","validate","move","movestatus","cancelmove","resume"}
    if MGStartup.usesD20Bindings() then
        for _,cmd in ipairs({"step","charge","profiles","positions","flank"}) do commands[#commands+1]=cmd end
    end
    for _,name in ipairs(commands) do
        local cmd=name
        Comm.registerSlashHandler("mg"..cmd,function(_,args) run(cmd,args) end)
    end
    PF1MapGeometry.subscribeMovement("mg.diagnostics",function(stage,id,e)
        if MGDebug.logging() then say(id.." "..stage.." "..(e.transitionID or "")) end
    end)
end
