-- Player requests identify an owned weapon and already visible tokens.
-- The host never accepts arbitrary grid endpoints, a recipient or a range
-- from a client. Only the current occupied footprint is known to be visible.
local request,reply="pf1mg.range.request","pf1mg.range.result"
local active,installed,serial=nil,false,0
local recipients={}

function hide(owner)
    if not active or (owner and active.owner~=owner) then return end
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

function show(node,owner)
    hide()
    if not installed or Session.IsHost or not node then return end
    local char=DB.getChild(node,"...")
    if not char or not DB.isOwner(char) or not MGRanged.enabled(node) then return end
    local ct=ActorManager.getCTNode(char)
    if not ct or DB.getValue(ct,"friendfoe","")~="friend" then return end
    local source=CombatManager.getTokenFromCT(ct)
    if not visible(source) or not source.getTargets then return end
    local refs=source.getTargets() or {}
    if #refs~=1 then return end
    local container=source.getContainerNode()
    if not container then return end
    for _,image in pairs(ImageManager.getActiveImages()) do
        if DB.getPath(image.getDatabaseNode())==DB.getPath(container) then
            local list,tokens,target={},{}
            for _,t in pairs(image.getTokens()) do
                if t~=source and visible(t) and CombatManager.getCTFromToken(t) then
                    list[#list+1]=describe(t)
                    tokens[#tokens+1]=t
                    if tostring(t.getId())==tostring(refs[1]) then target=t end
                end
            end
            if not target or #list>256 then return end
            serial=serial+1
            local q={serial=serial,actor=DB.getPath(ct),weapon=DB.getName(node),source=describe(source),list=list}
            active={owner=owner,char=char,target=target,q=q,image=image,source=source,tokens=tokens,widgets={}}
            Comm.deliverOOBMessage({type=request,data=Utility.encodeJSON(q)},"")
            return
        end
    end
end

-- The first visibility return is the local rendered state. Recheck all
-- participants after network latency, including possible soft cover.
local function receive(r)
    local v=active
    if Session.IsHost or not v or r.serial~=v.q.serial
        or r.actor~=v.q.actor or r.weapon~=v.q.weapon then return end
    if r.cancel then return hide() end
    if v.answered then return end
    local refs=v.source.getTargets() or {}
    if #refs~=1 or tostring(refs[1])~=tostring(v.target.getId()) then return hide() end
    if not DB.isOwner(v.char) or not matches(v.source,v.q.source) then return hide() end
    for i,t in ipairs(v.tokens) do
        if not matches(t,v.q.list[i]) then return hide() end
    end
    v.answered=true
    if type(r.size)~="number" or r.size<1 or r.size>32 then return end
    for y=1,r.size do for x=1,r.size do
        local w=v.source.addBitmapWidget({icon="pf1mg_cell",displaymode="2D",displaytype="underlay"})
        v.widgets[#v.widgets+1]=w
        w.setBitmap("pf1mg_cell")
        if w.setEnabled then w.setEnabled(false) end
        if w.sendToBack then w.sendToBack() end
        local center=(r.size+1)/2
        w.setPosition("center",100*(x-center),100*(y-center))
        w.setSize(88,88)
        w.setColor(MGRanged.color())
        w.setVisible(true)
    end end
end

local function known(m,p)
    if type(p)~="table" or type(p.token)~="string" then return end
    local key=m.id.."#"..p.token
    local a=MGNative.actorForToken(key)
    if not a or a.map~=m.id or a.px~=p.x or a.py~=p.y or not ActorManager.isVisible(a.id) then return end
    if not a.instance or not a.instance.isVisible then return end
    local _,setting=a.instance.isVisible()
    local x,y=a.instance.getPosition()
    if setting==false or x~=p.x or y~=p.y then return end
    return a
end


local function answer(q)
    if not Session.IsHost or not MGNative.ready or type(q.actor)~="string"
        or type(q.weapon)~="string" or not q.weapon:match("^id%-%d+$")
        or type(q.list)~="table" or #q.list>256 or type(q.serial)~="number" then return end
    local a=PF1MapGeometry.getActor(q.actor)
    if not a or a.faction~="friend" or not a.record or not DB.getPath(a.record):match("^charsheet%.") then return end
    local user=DB.getOwner(a.record)
    if not user or user=="" then return end
    local m=MGRegistry.maps[a.map]
    if not m or known(m,q.source)~=a then return end
    local node=DB.getChild(a.record,"weaponlist."..q.weapon)
    local target=MGRanged.target(a)
    if not target or not MGRanged.enabled(node) or m.problem then return end
    local view={occupied={},reverse={},actors={[a.id]=a},allies={}}
    for k,v in pairs(m) do if view[k]==nil then view[k]=v end end
    for _,p in ipairs(q.list) do
        local b=known(m,p)
        if b and b~=a then
            view.actors[b.id]=b
            if not b.mountID then MGGrid.index(view.occupied,b.cells,b.id,b) end
        end
    end
    if not view.actors[target.id] then return end
    if a.mountID and not view.actors[a.mountID] then return end
    if target.mountID and not view.actors[target.mountID] then return end
    -- Never return empty squares or a path. Do not spend host time
    -- exploring movement that cannot be displayed privately.
    local points=MGRanged.nearest(a,target,node,view)
    if not points then return end
    local response={serial=q.serial,actor=q.actor,weapon=q.weapon,size=(a.nativeBody or a).size}
    recipients[user]={map=m.id,response=response}
    Comm.deliverOOBMessage({type=reply,data=Utility.encodeJSON(response)},user)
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
            for _,target in pairs(active.tokens) do if target==t then return hide() end end
        end
        Token.addEventHandler("onTargetUpdate",invalidate)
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
