-- Owner-only hover previews. The client supplies identities and observations,
-- never destinations, costs, reach, a movement command or a reply address.
local request,reply="pf1mg.range.request","pf1mg.range.result"
local active,installed,serial=nil,false,0
local recipients={}

function hide(owner)
    if not active or (owner and active.owner~=owner) then return end
    if active.observed then DB.removeHandler(active.char,"onObserverUpdate",active.observed) end
    for _,w in ipairs(active.widgets) do pcall(w.destroy) end
    active=nil
end

local function visible(t)
    if not t or not t.isVisible then return false end
    local rendered,setting=t.isVisible()
    return rendered==true and setting~=false
end
local function describe(t)
    local x,y=t.getPosition()
    return {token=tostring(t.getId()),x=x,y=y}
end
local function matches(t,p)
    if not visible(t) then return false end
    local x,y=t.getPosition()
    return x==p.x and y==p.y and tostring(t.getId())==p.token
end

local function begin(char,ct,source,owner,node)
    if not char or not ct or not DB.isOwner(char) or not visible(source) then return end
    if active and active.source==source and active.owner==owner and active.node==node then return end
    local container=source.getContainerNode()
    if not container then return end
    local map=DB.getPath(container)
    for _,image in pairs(ImageManager.getActiveImages()) do
        if DB.getPath(image.getDatabaseNode())==map then
            local target
            if node then
                local refs=source.getTargets and source.getTargets() or {}
                if #refs~=1 then return end
                for _,t in pairs(image.getTokens()) do
                    if tostring(t.getId())==tostring(refs[1]) and t~=source and visible(t)
                        and CombatManager.getCTFromToken(t) then target=t; break end
                end
                if not target then return end
            end
            hide()
            serial=serial+1
            local q={serial=serial,actor=DB.getPath(ct),map=map,source=describe(source),
                weapon=node and DB.getName(node),target=target and describe(target)}
            active={owner=owner,char=char,target=target,node=node,q=q,image=image,source=source,widgets={}}
            if DB.addHandler and DB.removeHandler then
                active.observed=function()
                    if active and active.char==char and not DB.isOwner(char) then hide() end
                end
                DB.addHandler(char,"onObserverUpdate",active.observed)
            end
            Comm.deliverOOBMessage({type=request,data=Utility.encodeJSON(q)},"")
            return
        end
    end
end

function show(node,owner)
    if not installed or Session.IsHost or not MGRanged.enabled(node) then return end
    local char=DB.getChild(node,"...")
    local ct=char and ActorManager.getCTNode(char)
    if ct and DB.getValue(ct,"friendfoe","")=="friend" then
        begin(char,ct,CombatManager.getTokenFromCT(ct),owner,node)
    end
end

local function hover(t,over)
    if not over then return hide(t) end
    local ct=CombatManager.getCTFromToken(t)
    local actor=ct and ActorManager.resolveActor(ct)
    if actor and ActorManager.getRecordType(actor)=="charsheet" then
        begin(ActorManager.getCreatureNode(actor),ct,t,t)
    end
end

local function receive(r)
    local v=active
    if Session.IsHost or not v or r.serial~=v.q.serial
        or r.actor~=v.q.actor or r.weapon~=v.q.weapon then return end
    if r.cancel then return hide() end
    if v.answered then return end
    if not DB.isOwner(v.char) or not matches(v.source,v.q.source) then return hide() end
    if v.target then
        local refs=v.source.getTargets() or {}
        if #refs~=1 or tostring(refs[1])~=v.q.target.token or not matches(v.target,v.q.target)
            or not MGRanged.enabled(v.node) then return hide() end
    end
    v.answered=true
    for kind,points in pairs(r.cells) do
        local color=MGOverlay.cellColor(kind)
        if not color then return hide() end
        for i=1,#points,2 do
            local w=v.source.addBitmapWidget({icon="pf1mg_cell",displaymode="2D",displaytype="underlay"})
            v.widgets[#v.widgets+1]=w
            w.setBitmap("pf1mg_cell")
            if w.setEnabled then w.setEnabled(false) end
            if w.sendToBack then w.sendToBack() end
            w.setPosition("center",points[i],points[i+1])
            w.setSize(88,88)
            w.setColor(color)
            w.setVisible(true)
        end
    end
end

local function known(a,p)
    if not a or type(p)~="table" or not a.instance or not a.instance.isVisible
        or not ActorManager.isVisible(a.id) or a.px~=p.x or a.py~=p.y then return false end
    local _,setting=a.instance.isVisible()
    local x,y=a.instance.getPosition()
    return setting~=false and x==p.x and y==p.y and tostring(a.instance.getId())==p.token
end

local function answer(q)
    if not Session.IsHost or not MGNative.ready or type(q.actor)~="string" or type(q.serial)~="number" then return end
    local a=PF1MapGeometry.getActor(q.actor)
    if not a or not a.pc or a.map~=q.map or not a.record or not DB.getPath(a.record):match("^charsheet%.") then return end
    local user=DB.getOwner(a.record)
    if not user or user=="" or not known(a,q.source) then return end
    local m=MGRegistry.maps[a.map]
    if not m then return end
    local cells,seen={},{}
    -- Token widgets use 100 units per cell. Preserve unsnapped pixel offsets.
    local function add(p,kind)
        local key=MGGrid.key(p.x,p.y)
        if seen[key] then return end
        seen[key]=true
        local row=cells[kind] or {}
        cells[kind]=row
        row[#row+1]=100*((m.ox-a.px)/m.grid+p.x+.5)
        row[#row+1]=100*((m.oy-a.py)/m.grid+p.y+.5)
    end
    if q.weapon then
        if m.portable or a.faction~="friend" or type(q.weapon)~="string" or not q.weapon:match("^id%-%d+$") then return end
        local node=DB.getChild(a.record,"weaponlist."..q.weapon)
        local target=MGRanged.target(a)
        if not known(target,q.target) or not MGRanged.enabled(node) or m.problem then return end
        local points,results=MGRanged.nearest(a,target,node)
        if not points then return end
        -- Reserve every tied destination before drawing overlapping paths.
        for _,position in ipairs(points) do
            for _,p in ipairs(MGGrid.cells(position)) do add(p,"nearest") end
        end
        for _,result in ipairs(results) do
            for i=2,#result.path-1 do
                for _,p in ipairs(MGGrid.cells(result.path[i])) do add(p,"path") end
            end
        end
    else
        if not a.config.enabled or a.status=="unsupported" then return end
        MGOverlay.reachCells(m,a,"hover",MGNative.savedMap(m),{},add)
    end
    if not next(cells) then return end
    local r={serial=q.serial,actor=q.actor,weapon=q.weapon,cells=cells}
    local data=Utility.encodeJSON(r)
    if #data>65536 then return end
    recipients[user]={map=m.id,response={serial=r.serial,actor=r.actor,weapon=r.weapon}}
    Comm.deliverOOBMessage({type=reply,data=data},user)
end
function invalidate(id)
    for user,v in pairs(recipients) do
        if not id or v.map==id then
            recipients[user]=nil
            local r=v.response
            Comm.deliverOOBMessage({type=reply,data=Utility.encodeJSON({
                cancel=true,serial=r.serial,actor=r.actor,weapon=r.weapon})},user)
        end
    end
end

function install()
    if installed or not (OOBManager and OOBManager.registerOOBMsgHandler and Utility
        and Utility.encodeJSON and Utility.decodeJSON and Comm and Comm.deliverOOBMessage) then return end
    local host=Session.IsHost
    OOBManager.registerOOBMsgHandler(host and request or reply,function(msg)
        if type(msg.data)~="string" or #msg.data>65536 then return end
        local ok,data=pcall(Utility.decodeJSON,msg.data)
        if ok and type(data)=="table" then
            local success=pcall(host and answer or receive,data)
            if not success and not host then hide() end
        end
    end)
    if not host then
        local function invalidate(t)
            if not active then return end
            if active.source==t then return hide() end
            if active.target==t then hide() end
        end
        Token.addEventHandler("onHover",hover)
        Token.addEventHandler("onTargetUpdate",function(t) if active and active.target then invalidate(t) end end)
        Token.addEventHandler("onContainerChanged",invalidate)
        Token.addEventHandler("onMove",invalidate)
        Token.addEventHandler("onDelete",invalidate)
        GameManager.addEventFunction("onImageClose",function(image)
            if active and active.image==image then hide() end
        end)
    end
    installed=true
end
function onClose() hide() end
