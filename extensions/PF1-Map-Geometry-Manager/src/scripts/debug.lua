local debugOn,movement,last=false,false,nil
local commands={"help","debug","status","refresh","reach","overlay","active","distance","los","loe","spread",
    "movementdebug","path","reachable","combat","show","stats"}
local function say(text) Comm.addChatMessage({font="systemfont",text="[MG] "..tostring(text)}) end
local function count(t) local n=0; for _ in pairs(t or {}) do n=n+1 end; return n end
local function coords(p) return "("..p.x..","..p.y..")" end
local function points(list)
    local names={}
    for _,p in ipairs(list) do names[#names+1]=coords(p) end
    return table.concat(names," ")
end
local function names(set)
    local out={}
    for id in pairs(set or {}) do
        local a=MGRegistry.actors[id]
        out[#out+1]=a and a.name or id
    end
    return #out>0 and table.concat(out,", ") or "none"
end
local function reportMove(e)
    if not movement then return end
    say(MGRegistry.actors[e.id].name.." "..coords(e.previous).." to "..coords(e.position)
        ..(e.exact and "" or " (endpoints only)").." | Left "..points(e.departed)
        .." | Entered "..points(e.entered).." | Potential reactions "..names(e.exposure))
end
local function selected()
    local actor
    for _,image in pairs(MGNative.controls()) do
        for _,t in ipairs(image.getSelectedTokens()) do
            local a=PF1MapGeometry.getActor(t)
            if a then
                if actor then return nil,"Select just one CT token across open maps." end
                actor=a
            end
        end
    end
    return actor,"Select a CT token on an open square grid."
end
local function target(a)
    local out
    for _,row in pairs(DB.getChildren(a.id,"targets")) do
        local b=MGRegistry.actors[DB.getValue(row,"noderef","")]
        if b and b.map==a.map then
            if out then return end
            out=b
        end
    end
    return out
end
local function display(i,r)
    local label=i.." "..MGCombat.names[math.ceil(i/2)]..(i%2==0 and " safe" or " normal")
    if not r.available then return label.." - "..r.reason end
    local range=r.increment and (" | increment "..r.increment.." ("..r.penalty..") | fire "..names(r.attackExposure)) or ""
    return label.." "..coords(r.destination).." | cost "..r.cost.." | target "..r.targetDistance
        .." | leave "..names(r.exposure)..range
end
local function status()
    say(count(MGRegistry.maps).." maps, "..count(MGRegistry.actors).." actors. Timers "
        ..(Timer and Timer.start and "detected" or "unavailable, refresh on demand"))
    for id,m in pairs(MGRegistry.maps) do
        say(id.." | "..m.units.." "..(m.suffix or "").." | "..count(m.actors).." actors | "
            ..count(m.walls).." segments | "..(m.problem or m.source).." | "..MGRegistry.freshness(m))
    end
    for id,err in pairs(MGNative.problems()) do say(id.." "..err) end
end

function run(cmd,args)
    if not Session.IsHost then return end
    MGNative.pump()
    local api=PF1MapGeometry
    local words={}
    for word in (args or ""):lower():gmatch("%S+") do words[#words+1]=word end
    local arg=words[1]
    if cmd=="help" then
        say("/mgstatus, /mgrefresh, /mgdebug on|off, /mgstats [reset], /mgmovementdebug on|off")
        say("Select one token. /mgreach, /mgactive on|off, /mgoverlay selected|all|raw|geometric|active|off")
        say("Target one other CT actor. /mgdistance, /mglos, /mgloe, /mgspread")
        say("/mgpath shortest|safe X Y [budget], /mgreachable 30 [safe], /mgcombat 30 0 5 80 10, /mgshow 1 2")
        return
    elseif cmd=="status" then return status()
    elseif cmd=="refresh" then MGNative.refresh(); return status()
    elseif cmd=="stats" then
        if arg=="reset" then MGGrid.reset(); return say("Counters reset.") end
        local rows={}
        for k,v in pairs(MGGrid.measurements()) do rows[#rows+1]=string.format("%s %.3f",k,v) end
        table.sort(rows)
        return say(#rows>0 and table.concat(rows," | ") or "No samples.")
    elseif cmd=="debug" or cmd=="movementdebug" then
        if cmd=="debug" then debugOn=arg=="on" else movement=arg=="on" end
        return say(cmd..(arg=="on" and " enabled" or " disabled"))
    elseif cmd=="overlay" then
        if not ({off=true,all=true,selected=true,raw=true,geometric=true,active=true})[arg] then
            return say("Use selected, all, raw, geometric, active or off.")
        end
        MGOverlay.show(arg)
        return say("Overlay "..arg)
    elseif cmd=="show" then
        local id=last and last.order[tonumber(arg)]
        local r=id and last.targets[id][tonumber(words[2])]
        if not r or not r.available then return say("Choose an available /mgcombat target and option number.") end
        if not MGRegistry.maps[last.map] then return say("Map closed.") end
        MGOverlay.show(nil,last.map,r.path,true)
        return say(display(tonumber(words[2]),r))
    end
    local a,err=selected()
    if not a then return say(err) end
    if debugOn then say(a.id.." "..a.map.." "..coords(a).." | "..a.status) end
    if cmd=="reach" then
        return say(a.name.." "..coords(a).." "..a.size.."x"..a.size.." | profile "..a.config.active
            .." | base "..a.base.." | min "..a.minimum.." | effective "..a.effective
            .." | raw "..#a.raw.." | geometric "..count(a.geometric).." | "..a.status
            .." | registrations "..count(a.registrations))
    elseif cmd=="active" then
        if arg=="on" then api.registerReaction(a.id,"mg.test") else api.unregisterReaction(a.id,"mg.test") end
        MGOverlay.changed(a.map)
        return say("Test reaction "..(arg=="on" and "on" or "off").." | "..a.status)
    elseif cmd=="path" then
        local p=MGGrid.point(tonumber(words[2]),tonumber(words[3]))
        if not p.x or not p.y then return say("/mgpath shortest|safe X Y [budget]. /mgreach shows current X Y.") end
        local r,why=api.path(a.id,p,tonumber(words[4]) or 300,{safe=arg=="safe"})
        if not r then return say(why) end
        MGOverlay.show(nil,a.map,r.path,true)
        return say("Cost "..r.cost.." | distance "..r.distance.." | exposure "..names(r.exposure).." | "..r.freshness)
    elseif cmd=="reachable" then
        local r,why=api.reachable(a.id,tonumber(arg),{safe=words[2]=="safe"})
        if not r then return say(why) end
        MGOverlay.show(nil,a.map,r.order,false)
        return say(#r.order.." legal destinations | "..r.freshness..(r.truncated and " (partial)" or ""))
    elseif cmd=="combat" then
        if #words~=5 then return say("/mgcombat speed min max increment count") end
        for _,w in ipairs(words) do if not tonumber(w) then return say("Use five numbers.") end end
        local report,why=api.evaluate(a.id,{speed=tonumber(arg),meleeMin=tonumber(words[2]),
            meleeMax=tonumber(words[3]),increment=tonumber(words[4]),increments=tonumber(words[5])})
        if not report then return say(why) end
        last=report
        last.map=a.map
        say(#last.order.." allied targets | "..report.freshness.." | /mgshow TARGET OPTION")
        for i,id in ipairs(last.order) do
            say("Target "..i.." - "..MGRegistry.actors[id].name)
            for j,r in ipairs(last.targets[id]) do say(display(j,r)) end
        end
        return
    end
    local b=target(a)
    if not b then return say("Target one other actor on the same map.") end
    local kind=({los="sight",loe="effect"})[cmd] or cmd
    local value,why=api.measure(a.map,a.id,b.id,kind)
    local native=""
    if cmd=="distance" and Token.getDistanceBetween then
        local ok,d=pcall(Token.getDistanceBetween,a.instance,b.instance)
        if ok then native=" | native "..tostring(d) end
    end
    say(a.name.." to "..b.name.." | "..kind.." "..(why or tostring(value))..native)
end

function install()
    MGRegistry.listeners["mg.debug"]=reportMove
    for _,key in ipairs(commands) do
        local cmd=key
        Comm.registerSlashHandler("mg"..cmd,function(_,args) run(cmd,args) end)
    end
end
