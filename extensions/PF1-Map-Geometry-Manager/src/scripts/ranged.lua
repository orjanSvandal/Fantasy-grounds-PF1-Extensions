-- The GM computes firing positions. Never publish wall/occupancy data or
-- replace an actor's melee profile, threats, or a staged movement route.
local active
local previewCap=110 -- feet, applied after weapon and editor limits
local highlight="BD24DCA2"
function color() return highlight end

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

function enabled(node)
    return node and DB.getValue(node,"mg_nearest",0)==1 and limit(node)
end

-- Only outgoing links count. An extra off-map CT target also disqualifies.
function target(a)
    local m=MGRegistry.maps[a.map]
    if not m or m.problem then return end
    local refs=a.instance and a.instance.getTargets and a.instance.getTargets() or {}
    local found
    for _,id in pairs(refs) do
        local b=MGNative.actorForToken(m.id.."#"..tostring(id))
        if not b or b==a or found then return end
        found=b
    end
    local ct=DB.findNode and DB.findNode(a.id)
    if ct then
        local rows=DB.getChildList and DB.getChildList(ct,"targets") or DB.getChildren(ct,"targets")
        for _,row in pairs(rows or {}) do
            local b=m.actors[DB.getValue(row,"noderef","")]
            if not b or b==a or (found and found~=b) then return end
            found=b
        end
    end
    return found
end

function nearest(a,t,node,view)
    local cap=enabled(node)
    if not cap or not t or t.map~=a.map then return end
    local text=DB.getValue(node,"mg_target_distance","")
    local max=tonumber(text)
    if text~="" and (not max or max<0) then return end
    local speed=DB.getValue(a.record,"speed.final",DB.getValue(a.record,"speed.total",0))
    local increment=DB.getValue(node,"rangeincrement",0)
    local function obj(mode)
        return {id=mode,movement=mode,profile="weapon",target=t.id,cover="none",maxDistance=max,allOptimal=true}
    end
    local objectives={obj("stationary")}
    if not view and speed>0 then objectives[2]=obj("normal") end
    local report=MGTactical.search(a,{speed=speed,targets={t.id},partners={},
        profiles={{id="weapon",type="ranged",increment=increment,increments=math.ceil(cap/increment),maxRange=cap}},
        objectives=objectives,maxUniqueResults=1},view)
    if not report or report.status~="feasible" then return end
    if report.results[1].cost>0 then report=MGTactical.resume(report.context) end
    local points={}
    for _,r in ipairs(report.results) do points[#points+1]=r.destination end
    return points
end

function showing(id) return active and active.map==id end
function clear(id)
    if active and (not id or active.map==id) then active=nil end
end
function cancel()
    if active then
        local id=active.map
        active=nil
        MGOverlay.changed(id)
    end
end
function hide(owner)
    if not Session.IsHost then return MGPlayerRange.hide(owner) end
    if active and active.owner==owner then cancel() end
end
function show(node,owner)
    if not Session.IsHost then return MGPlayerRange.show(node,owner) end
    cancel()
    if not MGNative.ready or not MGOverlay.enabled() or not enabled(node) then return end
    local char=DB.getChild(node,"...")
    local ct=char and ActorManager.getCTNode(char)
    local a=ct and PF1MapGeometry.getActor(DB.getPath(ct))
    if not a or a.faction~="friend" then return end
    local points=nearest(a,target(a),node)
    if not points then return end
    active={map=a.map,actor=a.id,owner=owner,points=points,epoch=MGRegistry.maps[a.map].epoch}
    MGOverlay.changed(a.map)
end
function current(m)
    if not active or active.map~=m.id then return end
    local a=m.actors[active.actor]
    if not a or active.epoch~=m.epoch or m.problem then active=nil; return end
    return a,active.points
end
