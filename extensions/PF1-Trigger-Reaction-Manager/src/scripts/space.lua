local registrations={}
local provider
function service()
    if PF1MapGeometry and PF1MapGeometry.version==1 then return PF1MapGeometry end
end
local function register(r,g)
    local actor=TRRecords.ct(r.owner)
    if not g or not actor or actor=="" then return end
    local current=g.getActor(actor)
    local key="pf1tr."..r.id
    if current and (not current.registrations or not current.registrations[key]) then
        if g.registerReaction(actor,key,r.id) then r.registered=actor end
    end
end
function reach(r,ready)
    if not (r.event=="movement" and r.phase~="move" or r.range=="reach") then return end
    if ready then
        registrations[r.id]=r
        local ok,why=pcall(register,r,service())
        if not ok then TRManager.report(why) end
    else
        registrations[r.id]=nil
        if provider and r.registered then pcall(provider.unregisterReaction,r.registered,"pf1tr."..r.id) end
        r.registered=nil
    end
end
function distance(r)
    local base=tonumber(r.base) or 0
    if r.range=="static" then return base end
    local node=DB.findNode(r.owner)
    local stat
    if r.range=="bab" then stat=DB.getValue(node,"attackbonus.base")
    elseif r.range=="level" then stat=DB.getValue(node,"level")
    elseif r.range=="ranks" then stat=TRRecords.ranks(r.owner,r.stat)
    elseif r.range=="caster" then
        -- Exact spell class row, e.g. spellset.id-00002.
        if (r.stat or ""):match("^%a+%.id%-%d+$") then stat=DB.getValue(node,r.stat..".cl") end
    end
    local rate=tonumber(r.rate)
    if not stat or not rate then return nil,"Missing statistic or multiplier" end
    return math.floor(base+stat*rate)
end
function required(r)
    return r.event=="movement" or r.sight or r.effect or (r.minimum or 0)>0 or r.range and r.range~="unlimited"
end
function geometry(r,e,token)
    if not required(r) then return true end
    local g=service()
    if not g then return false,"Map & Geometry Manager v1 unavailable" end
    local owner=TRRecords.ct(r.owner)
    local a,why=g.getActor(owner)
    if not a then return false,why or "Owner not mapped" end
    if e.map and e.map~=a.map then return false,"Different maps" end
    local fresh,detail=g.freshness(a.map)
    if fresh~="valid" then return false,detail or fresh or "Map unavailable" end
    if e.event=="movement" and e.phase~="move" then
        if a.status~="valid" or not token and not a.registrations["pf1tr."..r.id] then return false,"Reach unavailable" end
    end
    if not r.sight and not r.effect and (r.minimum or 0)==0 and (not r.range or r.range=="unlimited") then return true end
    local dest=e[r.endpoint or "source"]
    if not dest then return false,"Missing endpoint" end
    if type(dest)=="string" then dest=TRRecords.ct(dest)
    elseif not e.map then return false,"Location needs map" end
    if r.range=="reach" then
        local cells,problem=g.squares(a.map,dest)
        if not cells then return false,problem end
        local hits,state=g.threats(a.map,cells,not token)
        if not hits or state~="valid" or not hits[owner] or not token and not hits[owner]["pf1tr."..r.id] then
            return false,"Outside active reach or pending"
        end
    end
    if (r.minimum or 0)>0 or r.range and r.range~="unlimited" and r.range~="reach" then
        local d,err=g.measure(a.map,owner,dest,"distance")
        if not d then return false,err end
        if d<(r.minimum or 0) then return false,"Below minimum distance" end
        if r.range and r.range~="unlimited" and r.range~="reach" then
            local max,reason=distance(r)
            if not max or d>max then return false,reason or "Outside range" end
        end
    end
    for _,kind in ipairs({"sight","effect"}) do
        if r[kind] then
            local pass,err=g.measure(a.map,owner,dest,kind)
            if not pass then return false,err or "Blocked "..kind end
        end
    end
    return true
end

function movement(m)
    local api=PF1TR.api
    if not api.available.movement then return end
    local function send(phase,candidates,location)
        if api.has("movement",phase) and (not candidates or next(candidates)) then
            api.publish({event="movement",phase=phase,source=m.id,map=m.map,location=location,
                candidates=candidates,metadata=m})
        end
    end
    send("move",nil,m.position)
    if not m.exact or m.freshness~="valid" then return end
    if not (api.has("movement","enter") or api.has("movement","leave") or api.has("movement","through")) then return end
    local seen={enter={},leave={},through={}}
    for _,step in ipairs(m.transitions) do
        local sets={enter={},leave={},through={}}
        local g=service()
        if not g then return end
        for _,phase in ipairs({"enter","leave"}) do
            if api.has("movement",phase) or api.has("movement","through") then
                local cells=phase=="enter" and step.entered or step.departed
                local hits,status=g.threats(m.map,cells,true)
                if not hits or status~="valid" then return end
                -- The service can discount cover from the mover itself.
                if phase=="leave" then
                    local merged={}
                    for actor,keys in pairs(hits) do merged[actor]=keys end
                    for actor,keys in pairs(step.exposure or {}) do merged[actor]=keys end
                    hits=merged
                end
                for actor,keys in pairs(hits) do
                    if actor~=m.id then
                        for key,id in pairs(keys) do
                            if type(id)=="string" and key=="pf1tr."..id and registrations[id] then
                                if phase=="leave" and seen.enter[id] and not seen.through[id] then
                                    sets.through[id],seen.through[id]=true,true
                                end
                                if not seen[phase][id] then sets[phase][id],seen[phase][id]=true,true end
                            end
                        end
                    end
                end
            end
        end
        send("leave",sets.leave,step.from)
        send("enter",sets.enter,step.to)
        send("through",sets.through,step.from)
    end
end

function sync()
    local g=service()
    if provider~=g then
        if provider then
            pcall(provider.subscribe,"pf1tr.move",nil)
            for _,r in pairs(registrations) do
                if r.registered then pcall(provider.unregisterReaction,r.registered,"pf1tr."..r.id) end
            end
        end
        provider=g
        if g then g.subscribe("pf1tr.move",movement) end
    end
    if g then for _,r in pairs(registrations) do register(r,g) end end
end
