-- Synthetic failure signatures only. Do not treat these parent IDs or image
-- names as evidence of native export conventions. Run at the repository root.
local dir="extensions/PF1-Map-Geometry-Manager/tests/"
local _,_,_,_,_,node=dofile(dir.."token_fixture.lua")
local f=assert(io.open(dir.."Geo-Bounds-Probe/extension.xml"))
local script=f:read("*a"):match('<script name="GeoBoundsProbe">(.-)</script>')
f:close()
local env=setmetatable({},{__index=_G})
script=script:gsub("&lt;","<"):gsub("&gt;",">"):gsub("&amp;","&")
setfenv(assert(loadstring(script)),env)()
local callback,chat,export,temporary,files=nil,nil,0,nil,{}
Comm.registerSlashHandler=function(name,fn) assert(name=="mgboundsprobe"); callback=fn end
Comm.addChatMessage=function(msg) chat=msg.text end
Session.IsHost=false
env.onTabletopInit()
assert(not callback)
Session.IsHost=true
env.onTabletopInit()
local first="image.id-00001.image"
local second="image.id-00015.image@FG Battle Maps"
local offset=0
Image={getLayerByName=function(path,name) if path==first and name=="Translated" then return 31 end end,getSize=function(n) return n.path==first and 1200 or 1350,1200 end}
Interface={getAssetSize=function(asset)
    if asset=="secret-floor" then return 1200,1200 end
    error("not available")
end}
local function open(id)
    local n={path=id,parent={path=id:gsub("%.image","")}}
    MGNative.controls()[id]={getGridOffset=function() return offset,offset end,getGridSize=function() return 50 end}
    MGRegistry.register({id=id,node=n,grid=50,ox=0,oy=0})
end
File={getCampaignFolder=function() return "private" end,
    openTextFile=function(path) return files[path] end,
    saveTextFile=function(path,s) files[path]=s end}
DB.getParent=function(n) return n.parent end
DB.findNode=function(key) assert(key=="pf1mg_private_export"); return temporary end
DB.createNode=function(key) assert(not temporary); temporary={path=key}; return temporary end
DB.setPublic=function(n,v) assert(n==temporary and not v); n.private=true end
DB.copyNode=function(n,t) assert(t.private and n.path=="image.id-00015@FG Battle Maps"); return true end
DB.deleteNode=function(n) assert(n==temporary); temporary=nil end
local source
DB.export=function(path,key,tag)
    assert(Session.IsHost and (key=="image.id-00001" or key=="pf1mg_private_export"))
    export=export+1
    files[path]='<root version="4.6"><'..tag..'><image type="image"><layers>'..source..
        '</layers><tokens><token>secret-actor</token></tokens></image></'..tag..'></root>'
end
local function image(id,parent,name)
    return '<layer><id>'..id..'</id>'..parent..'<name>'..name..'</name><type>image</type>'..
        '<asset>secret-floor</asset><matrix>1,0,0,0,0,1,0,0,0,0,1,0,600,-600,0,1</matrix>'..
        '<occluders><occluder><points>234,567,890,123</points></occluder></occluders></layer>'
end
local parse=MGWalls.parse
open(first)
assert(export==0)
source=image(31,"<parentid>999</parentid>","Translated")
callback("","")
local a=assert(files["private/Geo-bounds-campaign-1.txt"],chat)
assert(a:find("parentid=999") and a:find("missing parent layer") and a:find("unresolved reference"))
assert(a:find("Image.getLayerByName ID 31",1,true))
assert(a:find("1200 x 1200") and a:find("Translated") and a:find("matrix="))
assert(a:find("24%) x") and not a:find("secret") and not a:find("234,567"))
assert(export==1 and MGWalls.parse==parse)
open(second)
callback("","")
assert(export==1 and chat:find("one map"))
source=image(41,"","Map")..image(52,"","Decor")
callback("",second)
local b=assert(files["private/Geo-bounds-module-1.txt"],chat)
assert(b:find("module copy") and b:find("ambiguous image layers") and b:find("27%) x"))
assert(b:find("id=41") and b:find("id=52") and not b:find("secret") and not b:find("234,567"))
assert(not temporary and export==2 and MGWalls.parse==parse)
source=image(31,"<parentid>1</parentid>","Translated")..
    "<layer><id>1</id><type>folder</type><matrix>1,0,0,0,0,1,0,0,0,0,1,0,-800,300,0,1</matrix></layer>"
callback("",first)
local c=assert(files["private/Geo-bounds-campaign-2.txt"],chat)
assert(c:find("Pixel corner 1 %-800,%-300") and c:find("Grid %[%-%d+,8%)"))
assert(files["private/Geo-bounds-campaign-1.txt"]==a and export==3)
Session.IsHost=false
callback("",first)
assert(export==3)
Session.IsHost=true
local capture=MGWalls.capture
MGWalls.capture=function() error("refused") end
callback("",first)
assert(MGWalls.parse==parse and chat:find("No XML"))
MGWalls.capture=capture
print("Passed simulated Geo 0.12.4 campaign and module fallbacks, resolved parent, privacy, cleanup and host-only capture")

-- A missing parent has its own coordinate space. Never assign it world
-- coordinates, even if that would appear to explain a translation.
assert(a:find("Local envelope for unresolved parent 999",1,true))
assert(a:find("Combined comparison only: 0/1",1,true))
assert(b:find("Combined comparison only: 2/2",1,true))
local function transformed(id,parent,kind,matrix)
    return '<layer><id>'..id..'</id><type>'..kind..'</type>'..
        (parent and '<parentid>'..parent..'</parentid>' or '')..
        '<matrix>'..matrix..'</matrix><bitmap>secret-floor</bitmap></layer>'
end
offset=7
local undocumented=0
Image.getCanvasBounds=function() undocumented=undocumented+1 end
Image.getGridOffset=function() return offset,offset end
Image.getSize=function() return 1800,1200,-900,250 end
-- Rotation, scaled child and translation in nested folders. A separate
-- tile and an outlying decoration illustrate the ambiguity of a union.
local scene=transformed(1,nil,"folder","1,0,0,0,0,1,0,0,0,0,1,0,-100,100,0,1")..
    transformed(2,1,"folder","0,1,0,0,-1,0,0,0,0,0,1,0,0,0,0,1")..
    transformed(3,2,"image","0.5,0,0,0,0,1,0,0,0,0,1,0,0,100,0,1")..
    transformed(4,nil,"tile","1,0,0,0,0,1,0,0,0,0,1,0,600,0,0,1")
source=scene
local revision=MGRegistry.maps[first].revision
callback("",first)
local d=assert(files["private/Geo-bounds-campaign-3.txt"],chat)
assert(d:find("Image.getSize extra numeric returns -900,250",1,true))
assert(d:find("getCanvasBounds",1,true) and undocumented==0)
assert(d:find("Combined comparison only: 2/2",1,true))
assert(d:find("Envelope pixels -800,-400 to 400,200",1,true))
assert(d:find("Envelope pixels -800,-600 to 1200,600",1,true))
assert(d:find("Enclosing grid [-16,23) x [-12,11)",1,true))
assert(d:find("Grid zero anchor in pixels 7,7",1,true))
source=scene..transformed(7,nil,"image","1,0,0,0,0,1,0,0,0,0,1,0,6000,0,0,1")
callback("",first)
local e=assert(files["private/Geo-bounds-campaign-4.txt"],chat)
assert(e:find("Envelope pixels -800,-600 to 6600,600",1,true))
assert(e:find("Grid zero anchor in pixels 7,7",1,true))
source='<layer><id>8</id><name>Base</name><type>paint</type><strokes><stroke>'..
    '<fill><asset>secret-floor</asset><w>5</w><h>10</h></fill><path>0,0,40,0,40,25,0,25</path></stroke>'..
    '</strokes><stamps><stamp><asset>secret-floor</asset><x>99</x></stamp></stamps></layer>'
callback("",first)
local paint=assert(files["private/Geo-bounds-campaign-5.txt"],chat)
assert(paint:find("Content fill") and paint:find("Content stamp") and not paint:find("secret"))
assert(paint:find("Local XY-pair hypothesis 0,0 to 40,25",1,true) and not paint:find("0,0,40,0",1,true))
assert(paint:find("Combined comparison only: 0/0",1,true) and paint:find("Decision no image layer"))
assert(revision==MGRegistry.maps[first].revision and MGWalls.parse==parse)
print("Passed synthetic tile comparison, nested transforms, decoration, paint-only metadata and origin isolation")
