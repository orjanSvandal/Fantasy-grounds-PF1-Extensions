local debugOn,movement,last=false,false,nil
local commands={"teleport","help","watch","barriers","coverdebug","cover","debug","status","refresh","reach","overlay","active","distance","los","loe","spread",
    "movementdebug","path","reachable","combat","show","stats"}
local function say(text) Comm.addChatMessage({font="chatfont",text="[MG] "..tostring(text)}) end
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
        .." | Entered "..points(e.entered).." | Potential reactions "..(e.freshness=="valid" and names(e.exposure) or e.freshness)
        .." | Departure height "..e.fromHeight..(MGStartup.portable() and " | Registered exits " or " | Movement AoO ")..(e.freshness=="valid" and names(e.movementExposure) or e.freshness))
end
local pairCommands={cover=true,distance=true,los=true,loe=true,spread=true}
local function selectedActors(strict)
    local selected,seen={},{}
    for _,image in pairs(MGNative.controls()) do
        for _,t in ipairs(image.getSelectedTokens()) do
            local a=PF1MapGeometry.getActor(t)
            if strict and not a then return {} end
            if a and not seen[a.id] then
                seen[a.id]=true
                selected[#selected+1]=a
            end
        end
    end
    return selected
end
function selection(pair)
    local selected=selectedActors()
    if #selected==0 then return nil,"Select a CT token on an open square grid." end
    if #selected==1 then return selected[1] end
    if #selected==2 and pair and selected[1].map==selected[2].map then
        return selected[1],selected[2]
    end
    return nil,"Select one source token across all open maps."
end

-- FG returns map-local token IDs from getTargets. Target arrows can point
-- either way relative to the selected token. CT rows cover nonvisual links.
function target(a)
    local m=MGRegistry.maps[a.map]
    local indexed={}
    for _,b in pairs(m.actors) do indexed[tostring(b.instance.getId())]=b end
    local function links(source)
        local out={}
        if source.instance.getTargets then
            for _,id in ipairs(source.instance.getTargets() or {}) do
                local b=indexed[tostring(id)]
                if b and b~=source then out[b.id]=b end
            end
        end
        if not next(out) then
            local ct=DB.findNode and DB.findNode(source.id) or source.id
            local rows=DB.getChildList and DB.getChildList(ct,"targets") or DB.getChildren(ct,"targets")
            for _,row in pairs(rows or {}) do
                local b=m.actors[DB.getValue(row,"noderef","")]
                if b and b~=source then out[b.id]=b end
            end
        end
        return out
    end
    local out=links(a)
    if not next(out) then
        for id,b in pairs(m.actors) do
            if b~=a and links(b)[a.id] then out[id]=b end
        end
    end
    if count(out)==1 then local _,b=next(out); return b end
    if next(out) then return nil,"Multiple target links. Keep one arrow or select two tokens for distance." end
    return nil,"No target link. Target one CT token or select both tokens for a measurement."
end

local function movementPreview(a,words,path)
    MGOverlay.show(nil)
    local m=MGRegistry.maps[a.map]
    local safe=words[path and 1 or 2]=="safe"
    if safe and m.portable then say("Only registered reach exits are checked.") end
    local budget=tonumber(words[path and 4 or 1] or (path and "300" or "30"))
    if not budget or budget<0 or budget==math.huge then return say("Use a nonnegative movement budget.") end
    if path and words[1] and words[1]~="shortest" and words[1]~="safe" then
        return say("/mgpath shortest or /mgpath safe, optionally followed by X Y and budget.")
    end
    if not path and words[2] and not safe then return say("/mgreachable 30 or /mgreachable 30 safe") end
    if safe and MGRegistry.freshness(m)~="valid" then
        return say("Safe preview needs current reach and live walls. Try /mgstatus or a normal preview.")
    end
    local destination,other
    if path then
        if words[2] or words[3] then
            local x,y=tonumber(words[2]),tonumber(words[3])
            if not x or not y or x%1~=0 or y%1~=0 then return say("Use grid coordinates, e.g. /mgpath shortest 9 4 30") end
            destination=MGGrid.point(x,y)
        else
            local why
            other,why=target(a)
            if not other then return say(why.." Or use /mgpath shortest X Y [budget].") end
        end
    end
    local map,warning=MGNative.previewMap(m)
    if warning then say(warning) end
    local opt={safe=safe}
    local result,err
    if not path then
        result,err=MGPath.search(MGPath.context(map,a,opt),budget,safe)
        if not result then return say(err) end
        MGOverlay.show(nil,a.map,result.order,false,warning)
        return say(#result.order..(warning and " estimated stops" or " legal stops | "..result.freshness)
            ..(result.truncated and " (partial)" or ""))
    end
    if destination then
        result,err=MGPath.find(map,a,destination,budget,opt)
    else
        -- The target's own anchor is occupied. Stop at the cheapest
        -- adjacent footprint with a clear connection to the target.
        local search
        search,err=MGPath.search(MGPath.context(map,a,opt),budget,safe,0,function(n)
            local d=MGGrid.distance(map,n,other)
            return d>0 and d<=1.5*map.units and MGCover.test(map,n,other,{any=true,limit=1.5*map.units})
        end)
        if not search then return say(err) end
        if not search.found then
            return say(search.truncated and "Search limit reached." or "No adjacent stop found in budget.")
        end
        result=MGPath.reconstruct(search.found)
        result.freshness=search.freshness
    end
    if not result then return say(err) end
    MGOverlay.show(nil,a.map,result.path,true,warning)
    local label=other and (a.name.." toward "..other.name.." | ") or ""
    local risk=warning and "unverified" or ((m.portable and "registered exits " or "movement AoO ")..names(result.movementExposure).." | "..result.freshness)
    say(label..coords(result.destination).." | cost "..result.cost.." | distance "..result.distance.." | "..risk)
end
local function coverText(r)
    if r.kind=="total" then return "total cover | no line of effect" end
    if r.obstruction then
        return r.kind.." | "..r.clearSamples.."/"..r.sampleCount.." clear"
    end
    local soft=""
    if r.softAlly then soft=r.ignoreAllies and " | ally ignored" or " | ally soft cover" end
    if r.softOther then soft=soft.." | other creature soft cover" end
    if r.softVisible and (r.softAlly or r.softOther) then
        soft=soft.." | "..r.softVisible.."/"..r.softRays.." creature-clear"
    end
    if r.combinedVisible and (r.softAlly or r.softOther) then
        soft=soft.." | "..r.combinedVisible.."/"..r.rays.." clear ("..r.kind..")"
    end
    local hard=r.hard=="none" and "no wall cover" or r.hard=="partial" and "partial cover (GM call)" or "cover"
    if r.samples then
        soft=soft.." | "..r.exposed.."/"..r.samples.." area samples clear ("..r.kind..")"
    end
    return hard..soft.." | AC +"..r.ac.." Reflex +"..r.reflex
end
local function display(i,r)
    local label=i.." "..MGCombat.names[math.ceil(i/2)]..(i%2==0 and " safe" or " normal")
    if not r.available then return label.." - "..r.reason end
    local range=r.increment and (" | increment "..r.increment.." ("..r.penalty..")") or ""
    if r.cover and r.cover.kind~="none" then range=range.." | "..coverText(r.cover) end
    if r.freshness=="estimated" then
        return label.." (estimate) "..coords(r.destination).." | cost "..r.cost.." | target "..r.targetDistance..range
    end
    if r.increment then range=range.." | fire "..names(r.attackExposure) end
    return label.." "..coords(r.destination).." | cost "..r.cost.." | target "..r.targetDistance
        .." | leave "..names(r.movementExposure)..range
end
local function status()
    local timer,why=MGNative.hasTimer()
    say(count(MGRegistry.maps).." maps, "..count(MGRegistry.actors).." actors. "
        ..(timer and "Timer.start detected. Long reach updates after 1 second."
            or why..". Instant steps and immediate reach updates."))
    for id,m in pairs(MGRegistry.maps) do
        local saved=MGNative.savedMap(m)
        say(id.." | "..m.units.." "..(m.suffix or "").." | "..count(m.actors).." actors | "
            ..(saved and count(saved.walls).." saved segments" or m.problem and "wall count unknown" or count(m.walls).." segments").." | "
            ..(m.problem or m.source).." | "..MGRegistry.freshness(m)
            ..(m.boundsSource and (" | "..m.boundsSource.." ["..m.bounds.left..","..m.bounds.right..
                ") x ["..m.bounds.top..","..m.bounds.bottom..")"..(m.bounds.spans and " rotated" or "")) or "")
            ..(m.boundsWarning and " ("..m.boundsWarning..")" or ""))
        if m.trace and (debugOn or m.problem) then say("Image export | "..m.trace) end
        if saved then say("Saved walls only. Reach and combat are estimates. Safe routes and reactions unavailable.")
        elseif m.problem then say("Raw reach only. Normal movement previews are grid estimates. Try /mgrefresh.") end
    end
    say(MGNative.watch and "Image watch on." or "Walls cached. Run /mgrefresh after wall or door changes.")
    for id,err in pairs(MGNative.problems()) do say(id.." "..err) end
end

-- Group nearby segments by exported flags. Include open barriers, which
-- are deliberately absent from the collision index. Never export on inspection.
local function barriers(m,a,saved)
    if m.problem and not saved then
        return say(m.problem..(m.trace and " | "..m.trace or ""))
    end
    if saved and m.trace then say("Image export | "..m.trace) end
    local x,y=a.x+a.size/2,a.y+a.size/2
    local nearest,rows={},{}
    for _,s in pairs((saved or m).walls) do
        local dx,dy=s.bx-s.ax,s.by-s.ay
        local t=math.max(0,math.min(1,((x-s.ax)*dx+(y-s.ay)*dy)/(dx*dx+dy*dy)))
        local u,v=s.ax+t*dx,s.ay+t*dy
        local d=(x-u)^2+(y-v)^2
        local label=(s.kind or "wall").." | reach "..((s.open or s.effect==false) and "passes" or "blocked")
            .." | sight "..((s.open or s.sight==false) and "passes" or "blocked")
            .." | "..((s.flags or "")~="" and s.flags:sub(1,160) or "no flags")
        if not nearest[label] or nearest[label].d>d then nearest[label]={d=d,u=u,v=v,label=label} end
    end
    for _,row in pairs(nearest) do rows[#rows+1]=row end
    table.sort(rows,function(l,r) return l.d<r.d end)
    say((saved and "Saved estimate" or "Cached walls").." near "..coords(a).." | "..#rows.." flag groups. /mgrefresh after edits.")
    for i=1,math.min(6,#rows) do
        local r=rows[i]
        say(string.format("(%.2f,%.2f) ",r.u,r.v)..r.label)
    end
end

local function teleportHelp()
    say("/mgteleport list | calc|check|go INDEX xy X Y [radius] or dir FEET BEARING [radius]")
    say("Use 0 north, 90 east, 180 south, 270 west. For individual positions use each X1 Y1 X2 Y2 ... [radius] in list order.")
end
local function teleport(words)
    local group=selectedActors(true)
    if #group==0 then return say("Select one or more CT tokens on the same map.") end
    table.sort(group,function(a,b) return a.id<b.id end)
    local mode,index,kind=words[1],tonumber(words[2]),words[3]
    if mode=="list" then
        for i,a in ipairs(group) do say(i.." | "..a.name.." "..coords(a).." "..a.id) end
        return
    end
    local count=kind=="each" and #group or 1
    local last=3+2*count
    if not group[index] or (mode~="calc" and mode~="check" and mode~="go")
        or (kind~="xy" and kind~="dir" and kind~="each") or #words<last or #words>last+1 then
        return teleportHelp()
    end
    local q={anchor=group[index].id,tokens={},radius=tonumber(words[last+1])}
    if words[last+1] and not q.radius then return teleportHelp() end
    for i,a in ipairs(group) do q.tokens[i]=a.id end
    if kind=="each" then q.destinations={} end
    for i=1,count do
        local x,y=tonumber(words[2*i+2]),tonumber(words[2*i+3])
        if not x or not y then return teleportHelp() end
        if kind=="each" then q.destinations[q.tokens[i]]={x=x,y=y}
        elseif kind=="xy" then q.position={x=x,y=y}
        else q.distance,q.direction=x,y end
    end
    local function report(r)
        say("Teleport "..(r.status or "projection").." "..(r.reason or r.search or ""))
        for _,t in ipairs(r.tokens) do
            local line=(t.name or t.id).." "..coords(t.original).." to "..coords(t.requested).." | "..#t.footprint.." cells"
            if t.valid~=nil then line=line.." | "..(t.valid and "valid" or table.concat(t.conflicts,", ")) end
            if t.found then line=line.." | nearest "..coords(t.alternative).." offset "..t.alternativeDistance end
            if t.actual then line=line.." | actual "..coords(t.actual) end
            say(line)
        end
    end
    if mode=="go" then
        local id,err=PF1MapGeometry.requestTeleport(q,report)
        if not id then say(err) end
        return
    end
    local query=mode=="check" and PF1MapGeometry.validateTeleport or PF1MapGeometry.calculateTeleport
    local r,err=query(q)
    if r then report(r) else say(err) end
end

function run(cmd,args)
    if not Session.IsHost then return end
    if cmd~="refresh" and cmd~="watch" then MGNative.pump() end
    local api=PF1MapGeometry
    local words={}
    for word in (args or ""):lower():gmatch("%S+") do words[#words+1]=word end
    local arg=words[1]
    if cmd=="coverdebug" then
        if not MGRays.configure(arg) then return say("/mgcoverdebug on|off|1-16") end
        if arg=="off" then return say("Cover rays off.") end
        cmd,arg,words="cover",nil,{}
    end
    if cmd=="teleport" then return teleport(words) end
    if cmd=="help" then
        teleportHelp()
        if MGStartup.portable() then
            say("/mgrefresh, /mgstatus, /mgbarriers, /mgdistance, /mglos, /mgloe, /mgcover, /mgspread")
            say("/mgreach [number|reset], /mgoverlay hover|selected|all|off, /mgreachable budget")
            return say("/mgroute X Y [budget], /mgvalidate, /mgmove speed 100|0, /mgmove, /mgcancelmove")
        end
        say("/mgcoverdebug on|off|1-16 for adjacent melee. Select attacker and target.")
        say("/mgstep, /mgcharge, /mgprofiles, /mgpositions, /mgflank, /mgvalidate, /mgmove speed 100|0, /mgmove, /mgcancelmove")
        say("/mgstatus, /mgrefresh, /mgwatch on|off|probe|check, /mgdebug on|off, /mgstats [reset], /mgmovementdebug on|off")
        say("Select one token. /mgbarriers, /mgreach, /mgactive on|off, /mgoverlay hover|selected|all|raw|geometric|active|off")
        say("/mgcover [melee|ranged] [ignoreallies] | Select attacker and target one token.")
        say("Select two linked CT tokens or use one target arrow. /mgdistance, /mglos, /mgloe, /mgspread")
        say("/mgpath shortest|safe [X Y [budget]], /mgreachable 30 [safe], /mgcombat 30 0 5 80 10, /mgshow 1 2")
        return
    elseif cmd=="watch" then
        if arg=="probe" then
            local id=next(MGRegistry.maps)
            if not id then return say("Open a square-grid map first.") end
            if next(MGRegistry.maps,id) then
                local a,why=selection(false)
                if not a then return say(why) end
                id=a.map
            end
            return say(MGNative.beginProbe(id))
        end
        if arg=="check" then return say(MGNative.checkProbe()) end
        if arg~="on" and arg~="off" then return say("/mgwatch on|off|probe|check") end
        MGNative.stopProbe()
        MGNative.watch=arg=="on"
        return say(MGNative.watch and "Image watch enabled. Image updates may export the map."
            or "Image watch off. Use /mgrefresh after wall or door changes.")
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
        if not ({off=true,hover=true,all=true,selected=true,raw=true,geometric=true,active=true})[arg] then
            return say("Use hover, selected, all, raw, geometric, active or off.")
        end
        local before=MGOverlay.enabled()
        MGOverlay.show(arg)
        if before~=MGOverlay.enabled() then MGNative.refreshUnderlays() end
        if arg~="off" then
            for _,m in pairs(MGRegistry.maps) do
                if m.problem and arg~="raw" then
                    local normal=arg~="active"
                    if MGNative.savedMap(m) and arg~="active" then
                        say(m.id.." | Cyan estimates geometric reach using saved walls. Doors may have changed.")
                    else
                        say(m.id..(normal and " | Gold shows raw reach only. Walls unavailable."
                            or " | Live walls required. Try /mgoverlay raw."))
                    end
                end
            end
            if arg=="selected" then
                local a=selection(false)
                if a and a.minimum>a.effective then say("No cells. Minimum exceeds effective reach. Check /mgreach.") end
            end
        end
        return say("Overlay "..arg)
    elseif cmd=="show" then
        local id=last and last.order[tonumber(arg)]
        local r=id and last.targets[id][tonumber(words[2])]
        if not r or not r.available then return say("Choose an available /mgcombat target and option number.") end
        local m=MGRegistry.maps[last.map]
        local view=m and (MGNative.savedMap(m) or m)
        if not view or view.problem or last.revision~=view.revision or last.mapRef~=view or (last.epoch and last.epoch~=m.epoch) then
            return say("Map changed or walls unavailable. Rerun /mgcombat after /mgrefresh.")
        end
        MGOverlay.show(nil,last.map,r.path,true,view.estimated)
        return say(display(tonumber(words[2]),r))
    end
    local a,second=selection(pairCommands[cmd])
    if not a then return say(second) end
    if debugOn then say(a.id.." "..a.map.." "..coords(a).." | "..a.status) end
    local m=MGRegistry.maps[a.map]
    local saved=MGNative.savedMap(m)
    if cmd=="barriers" then return barriers(m,a,saved) end
    if cmd=="reach" and m.portable then
        if arg then
            local n=arg=="reset" and -1 or tonumber(arg)
            if not n or (n<0 and arg~="reset") or not (n<=64*m.units) then return say("/mgreach number|reset") end
            DB.setValue(DB.findNode(a.id),"mg_mapreach","number",n)
            -- Native CT handlers refresh the index.
            return say(arg=="reset" and "Using native reach." or "Map reach set to "..n)
        end
        return say(a.name.." | reach "..a.effective.." | "..a.status)
    end
    if cmd=="reach" then
        local p=a.config[a.config.active]
        local mode=p.mode=="add" and "base + value" or p.mode=="static" and "static" or "default (value unused)"
        local note=a.minimum>a.effective and " | No cells. Minimum exceeds maximum." or ""
        local geometric=a.geometric and #a.geometric or "unknown"
        if saved and a.status=="unavailable" then
            geometric=#MGRegistry.filterReach(saved,a).." estimated from saved walls"
        end
        return say(a.name.." "..coords(a).." "..a.size.."x"..a.size.." | profile "..a.config.active
            .." | "..mode.." | base "..a.base.." | min "..a.minimum.." | effective "..a.effective
            .." | raw "..#a.raw.." | geometric "..geometric.." | live "..a.status
            .." | registrations "..count(a.registrations).." | height "..MGRegistry.elevation(m,a)..note)
    elseif cmd=="active" then
        if arg=="on" then api.registerReaction(a.id,"mg.test") else api.unregisterReaction(a.id,"mg.test") end
        MGOverlay.changed(a.map)
        return say("Test reaction "..(arg=="on" and "on" or "off").." | "..a.status)
    elseif cmd=="path" or cmd=="reachable" then
        return movementPreview(a,words,cmd=="path")
    elseif cmd=="combat" then
        last=nil
        MGOverlay.show(nil)
        if #words~=5 then return say("/mgcombat speed min max increment count") end
        for i,w in ipairs(words) do
            local n=tonumber(w)
            if not n or not (n>=0 and n<math.huge) then return say("Use five nonnegative numbers.") end
            words[i]=n
        end
        if words[5]%1~=0 or words[5]>=1000000 then return say("Invalid increment count.") end
        local opt={speed=words[1],meleeMin=words[2],meleeMax=words[3],increment=words[4],increments=words[5]}
        local report,why
        if saved then
            local targets={}
            for id,t in pairs(m.actors) do
                if id~=a.id and t.faction=="friend" then targets[#targets+1]=t end
            end
            table.sort(targets,function(x,y) return x.id<y.id end)
            say("Combat estimate using saved walls. Doors may have changed. Safe options and reactions unavailable.")
            report,why=MGCombat.evaluate(saved,a,opt,targets)
        else
            report,why=api.evaluate(a.id,opt)
        end
        if not report then return say(why) end
        last=report
        last.map=a.map
        last.mapRef=saved or m
        if #last.order==0 then return say("No allied targets. Select a hostile CT token as the mover.") end
        say(#last.order.." allied targets | "..report.freshness.." | /mgshow TARGET OPTION")
        for i,id in ipairs(last.order) do
            say("Target "..i.." - "..MGRegistry.actors[id].name)
            for j=1,12,(saved and 2 or 1) do say(display(j,last.targets[id][j])) end
        end
        return
    end
    local b,why=second,nil
    if not b then b,why=target(a) end
    if not b then return say(why) end
    if cmd=="cover" then
        if #words>2 or (arg and arg~="melee" and arg~="ranged") or (words[2] and words[2]~="ignoreallies") then
            return say("/mgcover [melee|ranged] [ignoreallies]")
        end
        local opt={ranged=arg=="ranged",ignoreAllies=words[2]=="ignoreallies" or nil}
        if MGRays.enabled then
            MGRays.clear()
            if not opt.ranged and a.size==1 and b.size==1 and math.max(math.abs(a.x-b.x),math.abs(a.y-b.y))==1 then
                opt.trace={}
            else say("Rays require two adjacent one-square creatures and melee.") end
        end
        local r,err=MGCover.test(saved or m,a,b,opt)
        if r and opt.trace then MGRays.draw(a,opt.trace,r,say) end
        if not r then return say(err) end
        local point=r.origin and (" | from "..coords(r.origin)) or ""
        local rule=m.portable and "obstruction" or r.adjacent and "adjacent melee" or opt.ranged and "ranged" or "reach"
        return say(a.name.." to "..b.name.." | "..rule..(saved and " (saved wall estimate)" or "")
            ..point.." | "..r.visible.."/"..r.rays.." wall-clear rays | "..coverText(r)
            ..(not m.portable and r.kind~="none" and " | No AoO through cover" or ""))
    end
    local kind=({los="sight",loe="effect"})[cmd] or cmd
    local value,why
    if saved and kind~="distance" then
        if kind=="spread" then value,why=MGPath.spread(saved,a,b,100*m.units)
        elseif kind=="effect" then value,why=MGCover.test(saved,a,b,{any=true})
        else value,why=MGGrid.clear(saved,a,b,kind) end
        kind=kind.." (saved wall estimate)"
    else
        value,why=api.measure(a.map,a.id,b.id,kind)
    end
    local native=""
    if cmd=="distance" and Token.getDistanceBetween then
        local ok,d=pcall(Token.getDistanceBetween,a.instance,b.instance)
        if ok then native=" | native "..tostring(d) end
    end
    say(a.name.." to "..b.name.." | "..kind.." "..(why or tostring(value))..native)
end

function invalidate(map)
    if last and last.map==map then last=nil end
end

function install()
    MGRegistry.listeners["mg.debug"]=reportMove
    for _,key in ipairs(commands) do
        local cmd=key
        if MGStartup.usesD20Bindings() or (cmd~="combat" and cmd~="show" and cmd~="coverdebug" and cmd~="watch") then
            Comm.registerSlashHandler("mg"..cmd,function(_,args) run(cmd,args) end)
        end
    end
end
function logging() return movement end
