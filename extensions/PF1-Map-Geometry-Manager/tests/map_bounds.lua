-- Run from the repository root with Lua 5.1. Layer extents are fixture
-- ground truth, independent of camera, window, tokens and wall vertices.
local function exercise(label,left,top,x,y,expected)
    Session={RulesetName="PFRPG"}
    local add,ct,events,_,_,node=dofile("extensions/PF1-Map-Geometry-Manager/tests/token_fixture.lua")
    local A,G=PF1MapGeometry,MGGrid
    local id=node.path
    local grid,ox,oy=50,7,11
    local w,h=600,600
    local trueBounds={left=math.ceil((left-ox)/grid),top=math.ceil((top-oy)/grid),
        right=math.floor((left+w-ox)/grid),bottom=math.floor((top+h-oy)/grid)}
    Interface={getDistanceDiagMult=function() return 1.5 end}
    Image={getGridSize=function() return grid,grid end,getSize=function() return w,h end,
        getDistanceBaseUnits=function() return 5 end,getDistanceSuffix=function() return "ft" end}
    CombatManager.getCombatantNodes=function() return ct end
    DB.removeHandler=function() end
    local image={getDatabaseNode=function() return node end,getGridSize=function() return grid end,
        getGridOffset=function() return ox,oy end,getGridType=function() return "square" end,
        getViewpoint=function() return left+300,top+300,1.25 end,getSize=function() return 900,750 end}
    local wall,override,exports=false,nil,0
    MGWalls.capture=function()
        exports=exports+1
        if override then return MGWalls.parse(override) end
        -- One centered asset, Y-up translation in exported layer space.
        local matrix="1,0,0,0,0,1,0,0,0,0,1,0,"..(left+300)..","..(-top-300)..",0,1"
        local line=wall and "<occluder><points>100,300,100,-300</points></occluder>" or ""
        return MGWalls.parse('<root version="4.6"><image type="image"><layers><layer><id>1</id>'..
            '<type>image</type><matrix>'..matrix..'</matrix><occluders>'..line..
            '</occluders></layer></layers></image></root>')
    end
    events.onImageInit(image)
    local m=assert(A.getMap(id),MGNative.problems()[id])
    local a=add("archer",x,y,1)
    local b=add("target",x+3,y,1)
    assert(a.x==x and a.y==y and a.px==ox+(x+.5)*grid and a.py==oy+(y+.5)*grid)
    local widgets={}
    a.instance.addBitmapWidget=function()
        local function noop() end
        local w={setBitmap=noop,setSize=noop,setColor=noop,destroy=noop}
        w.setPosition=function(_,dx,dy) w.dx,w.dy=dx,dy end
        w.setVisible=function(value) w.visible=value end
        widgets[#widgets+1]=w
        return w
    end
    events.onHover(a.instance,true)
    local painted=0
    for _,widget in ipairs(widgets) do
        if widget.visible then
            assert(math.max(math.abs(widget.dx),math.abs(widget.dy))==100)
            painted=painted+1
        end
    end
    local raw=#A.reach(a,"raw").cells
    local geo=#A.reach(a).cells
    assert(painted==geo and geo==raw,label)
    local dest=G.point(x+1,y)
    local path=A.path(a,dest,5)
    local valid=A.validatePath(a,{G.point(x,y),dest}).valid
    local teleport=A.validateTeleport({anchor=a.id,tokens={a.id},position=dest,radius=0})
    local threats=A.threats(id,{dest},false)
    assert(A.measure(id,a,b,"distance")==15 and A.measure(id,a,b,"sight"))
    assert(A.cover(id,a,b,{ranged=true}).kind=="none")
    ct.archer["speed.final"]=30
    local weapon={type=1,rangeincrement=30,mg_nearest=1,mg_range_steps=1,mg_target_distance="10"}
    local shots=MGRanged.nearest(a,b,weapon)
    weapon.mg_target_distance=""
    local stationary=MGRanged.nearest(a,b,weapon)
    local legal=expected
    assert(raw==(legal and 8 or 0),label)
    assert(legal==(stationary~=nil),label.." stationary shot")
    assert(legal==(path~=nil) and legal==valid and legal==teleport.valid and legal==(threats[a.id]~=nil))
    assert(legal==(shots~=nil),label.." Clear shot")
    if label=="ordinary" then
        -- Offsets 7,11 leave partial cells at both sides of a 600px image.
        assert(m.bounds.left==0 and m.bounds.top==0 and m.bounds.right==11 and m.bounds.bottom==11)
        assert(not G.inside(m,-1,0,1) and not G.inside(m,11,10,1))
        assert(not G.inside(m,10,10,2) and G.inside(m,9,9,2))
    end
    for k,v in pairs(trueBounds) do assert(m.bounds[k]==v,label.." "..k) end
    assert(not m.boundsWarning and exports==1)
    assert(G.inside(m,trueBounds.left,trueBounds.top,1))
    assert(G.inside(m,trueBounds.right-2,trueBounds.bottom-2,2))
    assert(not G.inside(m,trueBounds.right-1,trueBounds.bottom-2,2))
    assert(not G.inside(m,trueBounds.left-1,trueBounds.top,1))
    if label=="negative coordinates" then
        local landing=assert(A.validateTeleport({anchor=a.id,tokens={a.id},
            position=G.point(trueBounds.left-1,y),radius=5}))
        local choice=landing.tokens[1]
        assert(not landing.valid and landing.canPlace and choice.alternativeDistance==5)
        assert(choice.alternative.x==trueBounds.left and G.inside(m,choice.alternative.x,choice.alternative.y,1))
        local _,status=A.executeMovement(a,path.path,{delayMs=0})
        a=A.getActor(a)
        assert(status.status=="completed" and a.x==dest.x and a.instance.px==ox+(dest.x+.5)*grid)
        DB.getParent=function(field) return field.parent end
        DB.getChildren=function(n,k) return n[k] or {} end
        DB.setValue=function(n,k,_,v)
            if n[k]==v then return end
            n[k]=v
            if events[k] then events[k]({parent=n}) end
        end
        local h=add("horse",a.x-1,a.y,2)
        ct.horse.speed="40 ft."
        assert(A.setMount(a,"on",h).mounted)
        local nextCell=G.point(h.x,h.y+1,2)
        local ride=assert(A.path(a,nextCell,10))
        local _,state=A.executeMovement(a,ride.path,{delayMs=0})
        a,h=A.getActor(a),A.getActor(h)
        assert(state.status=="completed" and h.y==nextCell.y and a.y==h.y and a.px==h.px)
        assert(not A.path(h,G.point(trueBounds.right-1,h.y,2),100))
    end
    if label=="shifted center" then
        -- Real host-side private reach reply with token-relative offsets.
        local handler,reply
        OOBManager={registerOOBMsgHandler=function(_,f) handler=f end}
        Utility={decodeJSON=function() return {actor=a.id,map=id,serial=1,
            source={token=a.id,x=a.px,y=a.py}} end,encodeJSON=function(r) reply=r; return "reply" end}
        Comm.deliverOOBMessage=function(_,user) assert(user=="Alice") end
        a.record,a.pc={path="charsheet.archer",["speed.final"]=30},true
        a.instance.isVisible=function() return true,true end
        DB.getOwner=function() return "Alice" end
        ActorManager.isVisible=function() return true end
        MGPlayerRange.install()
        handler({data="request"})
        assert(#reply.cells.geometric==16)
        for i=1,16,2 do
            assert(math.max(math.abs(reply.cells.geometric[i]),math.abs(reply.cells.geometric[i+1]))==100)
        end
        local result=assert(A.tacticalSearch(a,{speed=30,profiles={{id="bow",type="ranged",increment=30,increments=10}},
            objectives={{id="move",movement="normal",target=b.id,profile="bow",maxDistance=10}}}))
        assert(result.results[1].cost==5 and A.isCurrent(result))
        local revision=m.revision
        left=left+1200
        MGNative.refresh(id)
        assert(m.revision>revision and not A.isCurrent(result) and not A.continueTactical(result.context))
        assert(reply.cancel and #A.reach(a).cells==0 and #A.reach(a,"raw").cells==0)
        assert(not A.threats(id,{dest},false)[a.id] and not A.path(a,dest,5))
        left=left-1200
        MGNative.refresh(id)
        assert(#A.reach(a).cells==8 and A.threats(id,{dest},false)[a.id])
        OOBManager,Utility=nil,nil
    end
    wall=true
    MGNative.refresh(id)
    local wx=(left+400-ox)/grid
    local wy=math.floor((top+300-oy)/grid)
    local p,q=G.point(math.floor(wx)-2,wy),G.point(math.ceil(wx)+1,wy)
    assert(A.measure(id,p,q,"blocked") and not A.measure(id,p,q,"sight"))
    assert(not A.measure(id,p,q,"effect") and A.cover(id,p,q,{ranged=true}).kind=="total")
    assert(not A.measure(id,p,G.point(p.x+1,wy),"blocked"))
    print("Passed",label)
    return function(xml)
        override=xml
        MGNative.refresh(id)
        return m
    end
end
local refresh
for _,row in ipairs({
    {"ordinary",0,0,4,4,true},
    {"shifted center",407,-389,13,-3,true},
    {"lower left overlap",407,-389,9,1,true},
    {"outside below left",407,-389,2,8,false},
    {"negative coordinates",-593,-589,-8,-8,true},
    {"positive offset",807,811,20,20,true},
    {"fractional grid shift",-217,169,-2,7,true},
}) do
    refresh=exercise(unpack(row))
end

-- Use different canvas and asset sizes. All expected extents below are in
-- the same offset (7,11), 50px grid, independent of the old 600px canvas.
local G,A=MGGrid,PF1MapGeometry
local reads=0
Interface.getAssetSize=function(asset)
    reads=reads+1
    if asset=="floor" then return 400,200 end
    if asset=="diamond" then return 400,400 end
    if asset=="decoration" then return 5000,5000 end
    error("asset not installed")
end
local function matrix(a,b,c,d,x,y)
    return "<matrix>"..table.concat({a,c,0,0,b,d,0,0,0,0,1,0,x,y,0,1},",").."</matrix>"
end
local function layer(id,name,asset,body)
    return "<layer><type>image</type><id>"..id.."</id><name>"..name.."</name><bitmap>"..
        asset.."</bitmap>"..body.."</layer>"
end
local function load(layers,off)
    return refresh('<root version="4.6"><image type="image">'..(off and "<uselos>off</uselos>" or "")..
        "<layers>"..layers.."</layers></image></root>")
end
local function rect(m,l,t,r,b)
    local q=m.bounds
    assert(q.left==l and q.right==r and q.top==t and q.bottom==b)
    assert(not q.spans and not m.boundsWarning)
end
local sticker=layer(3,"border","decoration",matrix(1,0,0,1,0,0))
local scaled=layer(1,"Base","floor",matrix(2,0,0,0.5,7,-11))
local m=load(sticker..scaled,true)
rect(m,-8,-1,8,1)
assert(m.source=="LoS off" and reads==1)
local revision=m.revision
rect(load(scaled..sticker),-8,-1,8,1)
assert(m.revision==revision)
-- Identical bounds and no walls, different transform.
rect(load(layer(1,"Base","floor",matrix(-2,0,0,-0.5,7,-11))),-8,-1,8,1)
assert(m.revision==revision+1)
-- Child is scaled and translated first, then rotated by its folder.
local parent="<layer><id>2</id><type>folder</type>"..matrix(0,-1,1,0,7,-11).."</layer>"
local child=layer(1,"Geo Base","floor","<parentid>2</parentid>"..matrix(2,0,0,1,100,50)..
    "<occluders><occluder><points>0,-100,0,100</points></occluder></occluders>")
rect(load(child..parent..sticker),-3,-10,1,6)
assert(A.measure(m.id,G.point(0,-4),G.point(0,0),"blocked"))
rect(load(parent:gsub("<id>","<disablewalls>1</disablewalls><id>")..child),-3,-10,1,6)
assert(not A.measure(m.id,G.point(0,-4),G.point(0,0),"blocked"))
-- 45 degree rotation. Test every full footprint against the independent
-- diamond inequality, including empty corners inside the enclosing box.
local k=math.sqrt(.5)
m=load(layer(1,"floor","diamond",matrix(k,-k,k,k,7,-11)))
assert(m.bounds.spans and not m.boundsWarning)
local start=reads
for size=1,4 do
    for y=-8,8 do for x=-8,8 do
        local dx=math.max(math.abs(x),math.abs(x+size))
        local dy=math.max(math.abs(y),math.abs(y+size))
        assert(G.inside(m,x,y,size)==(dx+dy<=4*math.sqrt(2)))
    end end
end
assert(reads==start)
local bad=G.point(4,4)
local outside=assert(A.validateTeleport({anchor="archer",tokens={"archer"},position=bad,radius=20}))
assert(not outside.valid and outside.canPlace and not outside.canForce)
local p=outside.tokens[1].alternative
assert(G.inside(m,p.x,p.y,1))
-- Ambiguous, inaccessible or malformed exports stay bounded and explicit.
local warnings=0
Comm.addChatMessage=function(msg) assert(msg.text:find("Estimated map bounds")); warnings=warnings+1 end
for _,xml in ipairs({sticker..layer(2,"unknown","floor",matrix(1,0,0,1,100,0)),
    layer(1,"Base","missing",matrix(2,0,0,1,0,0)),layer(1,"Base","floor","<parentid>1</parentid>"),
    layer(1,"Base","floor","<parentid>8</parentid>"),layer(1,"Base","floor",matrix(0,0,0,0,0,0)),
    layer(1,"Base","floor","<matrix>1,2,3</matrix>"),""}) do
    m=load(xml)
    assert(m.boundsWarning and m.boundsSource=="zero-origin estimate" and m.bounds.left==0)
    assert(G.inside(m,0,0,1) and not G.inside(m,-1,0,1) and not G.inside(m,11,10,1))
end
assert(warnings>0)
local last=warnings
load("")
assert(last==warnings)
rect(load(scaled),-8,-1,8,1)
print("Passed transformed, parented, rotated and ambiguous maps, cache invalidation and recovery")
