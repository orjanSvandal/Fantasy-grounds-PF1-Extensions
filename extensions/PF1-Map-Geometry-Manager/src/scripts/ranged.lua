-- A transient GM preview. Never publish wall/occupancy data to clients or
-- replace an actor's melee profile, threats, or a staged movement route.
local active
local previewCap=110 -- feet, applied after weapon and editor limits
function color(kind)
    return kind=="none" and "A309766D" or kind=="partial" and "AB48C9BE" or kind=="cover" and "AFB6F6EB" or nil
end

function limit(node)
    if not node or DB.getValue(node,"type",0)~=1 then return end
    local increment=DB.getValue(node,"rangeincrement",0)
    if increment<=0 then return end
    local steps=DB.getValue(node,"mg_range_steps",0)
    if steps<=0 then
        local props=DB.getValue(node,"properties",""):lower()
        local _,path=DB.getValue(node,"shortcut","","")
        local item=path and path~="" and DB.findNode(path)
        local subtype=item and DB.getValue(item,"subtype",""):lower() or ""
        -- CharManager creates a second ranged entry for melee weapons
        -- which also have a range increment.
        local thrown=props:match("%f[%a]thrown%f[%A]") or subtype:find("melee",1,true)
            or subtype:find("thrown",1,true)
        steps=thrown and 5 or 10
    end
    return math.min(previewCap,increment*steps)
end

function hide(owner)
    if not Session.IsHost then return MGPlayerRange.hide(owner) end
    if not active or active.owner~=owner then return end
    local id=active.map
    active=nil
    MGOverlay.changed(id)
end

function show(node,owner)
    if not Session.IsHost then return MGPlayerRange.show(node,owner) end
    if not MGNative.ready or not MGOverlay.enabled() then return end
    local distance=limit(node)
    if not distance then return end
    local char=DB.getChild(node,"...")
    local ct=char and ActorManager.getCTNode(char)
    local a=ct and PF1MapGeometry.getActor(DB.getPath(ct))
    if not a or a.faction~="friend" then return end
    MGDoors.review(a,distance)
    local m=MGRegistry.maps[a.map]
    if not m or m.problem or m.actors[a.id]~=a then return end
    local old=active
    active={map=m.id,actor=a.id,owner=owner,limit=distance}
    if old and old.map~=m.id then MGOverlay.changed(old.map) end
    MGOverlay.changed(m.id)
end

function current(m)
    if not active or active.map~=m.id then return end
    local a=m.actors[active.actor]
    if not a or a.faction~="friend" or m.problem then active=nil; return end
    return a,active.limit
end

function clear(id)
    if active and (not id or active.map==id) then active=nil end
end

-- Evaluate only cells intersecting the map viewport. Cache the last
-- rectangle per map across hover events until movement or geometry changes.
function rows(m,a,limit,cx,cy,z,w,h)
    limit=math.min(previewCap,limit)
    local b=m.bounds
    local n=math.floor(limit/m.units)
    local l=math.max(b.left,a.x-n,math.floor((cx-w/(2*z)-m.ox)/m.grid))
    local r=math.min(b.right-1,a.x+a.size-1+n,math.ceil((cx+w/(2*z)-m.ox)/m.grid)-1)
    local t=math.max(b.top,a.y-n,math.floor((cy-h/(2*z)-m.oy)/m.grid))
    local bottom=math.min(b.bottom-1,a.y+a.size-1+n,math.ceil((cy+h/(2*z)-m.oy)/m.grid)-1)
    local key=table.concat({a.id,a.x,a.y,a.size,limit,m.epoch,m.revision,l,r,t,bottom,
        tostring(a.config.ignoreAllies)},"/")
    if m.shotKey==key then return m.shots end
    local out,opt={}, {ranged=true,limit=limit,shadeOnly=true}
    for y=t,bottom do
        local run
        for x=l,r do
            local p=MGGrid.point(x,y)
            local color
            if not MGGrid.covers(a,x,y) and MGGrid.distance(m,a,p)<=limit then
                -- A large target does not give itself soft cover.
                local occupied=m.occupied[MGGrid.key(x,y)]
                if occupied then p.id=next(occupied) end
                local result=MGCover.test(m,a,p,opt)
                if result and result.kind~="total" then color=result.kind end
            end
            -- Merge matching neighbors into horizontal strips, avoiding
            -- one native bitmap allocation per square on longbow maps.
            if not color then run=nil
            elseif run and run.color==color then run.width=run.width+1
            else
                run={x=x,y=y,color=color,width=1}
                out[#out+1]=run
            end
        end
    end
    m.shotKey,m.shots=key,out
    MGGrid.count("rangedBuilds")
    return out
end
