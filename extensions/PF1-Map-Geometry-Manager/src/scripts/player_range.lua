-- Player requests identify an owned weapon and already visible tokens.
-- The host never accepts arbitrary grid endpoints, a recipient or a range
-- from a client. Replies contain only grades indexed into the request.
local request,reply="pf1mg.range.request","pf1mg.range.result"
local active,installed,serial=nil,false,0
local grade={n="none",p="partial",c="cover"}

function hide(owner)
    if not active or (owner and active.owner~=owner) then return end
    for _,w in ipairs(active.widgets) do pcall(w.destroy) end
    active=nil
end

local function visible(t)
    return t and t.isVisible and t.isVisible()==true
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
    if not char or not DB.isOwner(char) or not MGRanged.limit(node) then return end
    local ct=ActorManager.getCTNode(char)
    if not ct or DB.getValue(ct,"friendfoe","")~="friend" then return end
    local source=CombatManager.getTokenFromCT(ct)
    if not visible(source) then return end
    local container=source.getContainerNode()
    if not container then return end
    for _,image in pairs(ImageManager.getActiveImages()) do
        if DB.getPath(image.getDatabaseNode())==DB.getPath(container) then
            local list,tokens={},{}
            for _,t in pairs(image.getTokens()) do
                if t~=source and visible(t) and CombatManager.getCTFromToken(t) then
                    list[#list+1]=describe(t)
                    tokens[#tokens+1]=t
                end
            end
            if #list==0 or #list>256 then return end
            serial=serial+1
            local q={serial=serial,actor=DB.getPath(ct),weapon=DB.getName(node),source=describe(source),list=list}
            active={owner=owner,char=char,q=q,image=image,source=source,tokens=tokens,widgets={}}
            Comm.deliverOOBMessage({type=request,data=Utility.encodeJSON(q)},"")
            return
        end
    end
end

-- The first visibility return is the local rendered state. Recheck all
-- participants after network latency, including possible soft cover.
local function receive(r)
    local v=active
    if Session.IsHost or not v or r.serial~=v.q.serial or v.answered
        or r.actor~=v.q.actor or r.weapon~=v.q.weapon then return end
    if not DB.isOwner(v.char) or not matches(v.source,v.q.source) then return hide() end
    for i,t in ipairs(v.tokens) do
        if not matches(t,v.q.list[i]) then return hide() end
    end
    v.answered=true
    for _,row in ipairs(r.grades) do
        local t=v.tokens[row.i]
        if t and t.addBitmapWidget and type(row.codes)=="string" and type(row.size)=="number"
            and row.size>=1 and row.size<=32 and #row.codes==row.size*row.size then
            for k=1,#row.codes do
                local kind=grade[row.codes:sub(k,k)]
                if kind then
                    local w=t.addBitmapWidget({icon="pf1mg_cell",displaymode="2D",displaytype="underlay"})
                    v.widgets[#v.widgets+1]=w
                    w.setBitmap("pf1mg_cell")
                    if w.setEnabled then w.setEnabled(false) end
                    if w.sendToBack then w.sendToBack() end
                    local center=(row.size-1)/2
                    w.setPosition("center",100*((k-1)%row.size-center),100*(math.floor((k-1)/row.size)-center))
                    w.setSize(88,88)
                    w.setColor(MGRanged.color(kind))
                    w.setVisible(true)
                end
            end
        end
    end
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

local code={none="n",partial="p",cover="c"}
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
    local limit=MGRanged.limit(node)
    if not limit then return end
    local targets,seen={},{}
    local view={occupied={}}
    for i,p in ipairs(q.list) do
        local b=known(m,p)
        if b and b~=a and not seen[b.id] then
            seen[b.id]=true
            MGGrid.index(view.occupied,b.cells,b.id,b)
            -- Check the closest occupied square before exporting doors or
            -- tracing rays. A large target can straddle the preview limit.
            if MGGrid.distance(m,a,b)<=limit then targets[i]=b end
        end
    end
    if not next(targets) then return end
    MGDoors.review(a,limit)
    if m.problem or MGRegistry.maps[a.map]~=m then return end
    -- Share hard geometry on the host only. Never include a hidden actor
    -- in the occupancy table used to determine the player's soft cover.
    view.units,view.diagonal,view.index=m.units,m.diagonal,m.index
    view.lines,view.lineCount={},0
    local grades,opt={}, {ranged=true,limit=limit,shadeOnly=true}
    for i,b in pairs(targets) do
        local codes={}
        for _,cell in ipairs(b.cells) do
            local p=MGGrid.point(cell.x,cell.y)
            p.id=b.id
            local result=MGGrid.distance(view,a,p)<=limit and MGCover.test(view,a,p,opt)
            codes[#codes+1]=result and code[result.kind] or "-"
        end
        grades[#grades+1]={i=i,size=b.size,codes=table.concat(codes)}
    end
    Comm.deliverOOBMessage({type=reply,data=Utility.encodeJSON({
        serial=q.serial,actor=q.actor,weapon=q.weapon,grades=grades})},user)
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
        Token.addEventHandler("onMove",invalidate)
        Token.addEventHandler("onDelete",invalidate)
        GameManager.addEventFunction("onImageClose",function(image)
            if active and active.image==image then hide() end
        end)
    end
    installed=true
end
function onClose() hide() end
