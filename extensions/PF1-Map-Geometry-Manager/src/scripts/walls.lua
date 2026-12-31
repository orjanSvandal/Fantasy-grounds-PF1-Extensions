-- Adapted from PF1 Spell Targeting 1.28.0 target_wall_map.lua (same repository).
-- Fantasy Grounds documents DB.export and File, but does not expose the
-- engine's movement collision test to ruleset scripts. Keep interpretation
-- of the exported image record confined to this script.
local snapshotName = "pf1mg_wall_snapshot"
local snapshotFile = "PF1-Map-Geometry-Manager-snapshot.xml"
local function element(xml, name)
    local start = "<" .. name .. "%f[%s/>]"
    if xml:find(start .. "[^>]-/%s*>") then return "" end
    return xml:match(start .. "[^>]*>(.-)</" .. name .. "%s*>")
end

local function boolean(value)
    if value == nil then return nil end
    value = value:lower():match("^%s*(.-)%s*$")
    if value == "" or value == "on" or value == "true" or value == "1" then return true end
    if value == "off" or value == "false" or value == "0" then return false end
end

local function flag(xml, name)
    return boolean(element(xml, name))
end

local function numbers(text)
    local values = {}
    for item in text:gmatch("[^,%s]+") do
        local value = tonumber(item)
        if not value or value ~= value or math.abs(value) == math.huge then return end
        values[#values + 1] = value
    end
    return values
end

local defaults = { position = 0, offset = 0, scale = 1, rotation = 0, angle = 0,
    x = 0, y = 0, offsetx = 0, offsety = 0, scalex = 1, scaley = 1 }

-- A layer may contain effects, stamps and other objects with their own
-- IDs, positions, scales and matrices. Only read immediate fields here.
-- FG exports flat layer records linked by parentid.
local function directFields(xml)
    local fields,depth,start={},0
    for first,close,key,attrs,last in xml:gmatch("()<(/?)([%a_][%w_.-]*)([^>]*)>()") do
        if close=="/" then
            depth=depth-1
            if depth==0 then fields[key]=xml:sub(start,first-1) end
        elseif attrs:match("/%s*$") then
            if depth==0 then fields[key]="" end
        else
            if depth==0 then start=last end
            depth=depth+1
        end
    end
    return fields
end

-- Keep GM diagnostics bounded and numeric. Never echo names, asset paths
-- or arbitrary XML from a module into chat.
local function invalidField(key,value)
    local text=value:gsub("%s+"," ")
    if not text:match("^[%d%s,%.%+%-eE]+$") then text="non-numeric" end
    return false,key.."="..text:sub(1,140)
end

local function layerMatrix(fields)
    local transform=fields.transform and directFields(fields.transform) or {}
    local value=fields.matrix or transform.matrix
    if value then
        local m = numbers(value)
        if not m or #m ~= 16 or m[4] ~= 0 or m[8] ~= 0 or m[12] ~= 0 or m[16] ~= 1 then
            return invalidField("matrix",value)
        end
        -- The affine matrix stores the X and Y basis vectors followed by
        -- the translation. Only its XY projection is needed for map walls.
        return { a = m[1], b = m[5], c = m[2], d = m[6], x = m[13], y = m[14] }
    end
    for key, default in pairs(defaults) do
        local field = fields[key] or transform[key]
        if field then
            local values = numbers(field)
            if not values or #values == 0 then return invalidField(key,field) end
            for _, item in ipairs(values) do
                if item ~= default then return invalidField(key,field) end
            end
        end
    end
end

local function layerInfo(xml)
    local fields=directFields(xml)
    local matrix,problem=layerMatrix(fields)
    return { id = tonumber(fields.id), parent = tonumber(fields.parentid),
        image = fields.type=="image", name = fields.name, asset = fields.asset or fields.bitmap,
        badParent = fields.parentid and fields.parentid~="" and not tonumber(fields.parentid),
        wallsOff = boolean(fields.disablewalls) or boolean(fields.disable_walls) or boolean(fields.usewalls) == false,
        matrix = matrix, problem = problem, geometry = fields.occluders or element(xml,"occluders") }
end

local function appendSegment(map, ax, ay, bx, by, flags)
    if ax == bx and ay == by then return false end
    -- FG stores occluders in native, Y-up space. Apply the layer matrices
    -- in that space first, then convert to Lua's Y-down token coordinates.
    ay, by = -ay, -by
    map.segments[#map.segments + 1] = { ax = ax, ay = ay, bx = bx, by = by,
        kind = flags.kind, flags = flags.summary, open = flags.open, door = flags.door,
        move = flags.move, effect = flags.effect, sight = flags.sight }
    return true
end

-- FG also encodes doors/windows as toggleable polygons. "closed"
-- joins the first and last vertex, independently of the toggle state.
local function classify(xml,attrs)
    local values={}
    for key,value in attrs:gmatch([=[([%w_]+)%s*=%s*["']([^"']*)["']]=]) do
        values[key]=value
    end
    for key in xml:gmatch("<([%w_]+)%f[%s/>]") do
        if key~="points" and key~="id" then values[key]=element(xml,key) end
    end
    local fields,summary={},{}
    for key,value in pairs(values) do
        local name=key:lower():gsub("_","")
        local v=value:lower():match("^%s*(.-)%s*$")
        fields[name]=v
        -- Only simple flag names/values for GM diagnostics. No raw XML.
        if v=="" or v:match("^[%w_%-]+$") and #v<=20 then
            summary[#summary+1]=key..(v=="" and "" or "="..v)
        end
    end
    table.sort(summary)
    local function yes(name)
        local v=fields[name]
        return v=="" or v=="true" or v=="1" or v=="on"
    end
    local function no(name)
        local v=fields[name]
        return v=="false" or v=="0" or v=="off"
    end
    local kind=(fields.type or fields.kind or ""):gsub("[%s_%-]","")
    local state=fields.state or ""
    local pit=yes("pit") or kind=="pit"
    local illusion=yes("illusionary") or yes("illusion") or yes("illusory") or yes("illusionarywall")
        or yes("illusorywall") or kind=="illusionarywall" or kind=="illusorywall" or kind=="illusion"
        or kind=="illusionary" or kind=="illusory"
    local window=yes("window") or kind=="window"
    local door=yes("door") or kind=="door"
    local toggle=yes("toggleable") or yes("toggable") or yes("toggleablewall") or yes("toggablewall") or kind=="toggleablewall"
        or kind=="toggablewall" or kind=="toggleable" or kind=="toggable" or door or window
    local terrain=yes("terrain") or yes("shadowcaster")
    local through=yes("allowmove") or yes("allowmovement")
    local transparent=window or yes("allowvision")
    local inactive=yes("inactive") or yes("disabled") or yes("off") or no("active")
        or no("enabled") or state=="inactive" or state=="disabled"
    local opened=yes("open") or yes("isopen") or state=="open"
    local f={open=inactive,door=false,move=true,effect=true,sight=not transparent,
        kind="wall",summary=table.concat(summary,",")}
    if pit then
        local triggered=yes("triggered") or yes("istriggered") or yes("trapped") or yes("sprung")
            or state=="triggered" or state=="trapped" or state=="sprung"
        if no("triggered") or no("istriggered") or state=="untriggered" then triggered=false end
        f.kind,f.sight,f.open="pit",false,inactive or not triggered
    elseif illusion or (through and not toggle and not terrain and kind~="wall" and not yes("wall")) then
        f.kind,f.move,f.effect="illusion",false,false
        f.open=inactive or (toggle and opened)
    elseif terrain and not (door or window) then
        f.kind,f.move,f.effect="terrain",false,false
        f.open=inactive or (toggle and opened)
    elseif toggle then
        f.door,f.open=true,inactive or opened
        f.kind=transparent and "window" or (door and "door" or "toggle")
    end
    return f
end

local function transform(x,y,matrices)
    for _,m in ipairs(matrices) do x,y=m.a*x+m.b*y+m.x,m.c*x+m.d*y+m.y end
    return x,y
end

local function addOccluder(map, xml, matrices, attrs)
    local flags=classify(xml,attrs)
    if flags.door then
        map.toggles=map.toggles+1
        if flags.open then map.open=map.open+1 end
    end

    local points = element(xml, "points")
    local data = points and numbers(points)
    if not data or #data < 4 or #data % 2 ~= 0 then return false end
    if matrices then
        for i = 1, #data, 2 do
            data[i],data[i+1]=transform(data[i],data[i+1],matrices)
        end
    end
    local start = #map.segments
    for i = 3, #data, 2 do
        appendSegment(map, data[i - 2], data[i - 1], data[i], data[i + 1], flags)
    end
    if (flag(xml, "closed") or flag(xml, "closedpolygon")) and #data > 4 then
        appendSegment(map, data[#data - 1], data[#data], data[1], data[2], flags)
    end
    if #map.segments == start then return false end
    map.blockers = map.blockers + 1
    return true
end

local function readGeometry(map, geometry, matrices)
    local hasOccluders = false
    for attrs,row in geometry:gmatch("<occluder%f[%s>]([^>]*)>(.-)</occluder%s*>") do
        hasOccluders = true
        if not addOccluder(map, row, matrices, attrs) then return false end
    end
    -- An explicit empty occluder list is valid. An unknown nonempty shape
    -- format must not be interpreted as a map that has no barriers.
    return hasOccluders or not geometry:find("%S")
end

local function matricesFor(layer, byId, localCoordinates)
    local matrices, seen, problem = {}, {}, nil
    while layer do
        if layer.wallsOff then return false end
        if seen[layer] then return nil, "Unrecognized LoS layer hierarchy." end
        seen[layer] = true
        if localCoordinates then
            -- An ancestor with walls turned off suppresses the entire chain.
            if layer.problem then
                problem = "Unrecognized LoS layer transform (layer "..tostring(layer.id or "?")..", "..layer.problem..")."
            elseif layer.matrix then
                matrices[#matrices + 1] = layer.matrix
            end
        end
        layer = byId[layer.parent]
    end
    if problem then return nil, problem end
    return matrices
end

-- Bounds use the same child-to-parent, Y-up transforms as the wall export.
-- A negative reference absent from the layer table terminates the chain
-- (observed -1 through -9 and -23/-24). Never discard a real parent.
local function frameFor(base,byId)
    local layer,chain,seen=base,{},{}
    while layer do
        if seen[layer] or layer.problem or layer.badParent or layer.duplicate then
            return nil,"invalid image transform or hierarchy"
        end
        seen[layer]=true
        if layer.matrix then chain[#chain+1]=layer.matrix end
        local parent=layer.parent
        if not parent then break end
        layer=byId[parent]
        if not layer and not (parent<0 and parent%1==0) then return nil,"missing parent layer" end
    end
    if #chain==0 then return end
    return {asset=base.asset,chain=chain,name=base.name}
end

local function imageFrames(layers,byId)
    local frames,problem={},nil
    for _,layer in ipairs(layers) do
        if layer.image then
            local frame,why=frameFor(layer,byId)
            -- Unplaced auxiliary images (e.g. Lights) have no rectangle.
            -- They cannot be a base or make a real image ambiguous.
            if frame then frames[#frames+1]=frame
            elseif why then problem=why end
        end
    end
    return frames,problem
end

local function frameQuad(frame,width,height,sole)
    local w,h,source
    if frame.asset and Interface and Interface.getAssetSize then
        local asset=frame.asset:gsub("&amp;","&")
        local ok,x,y=pcall(Interface.getAssetSize,asset)
        if ok and type(x)=="number" and type(y)=="number" then
            if x==0 and y==0 then return nil,"empty image" end
            if x>0 and y>0 and x<math.huge and y<math.huge then w,h,source=x,y,"layer asset" end
        end
    end
    if not w then
        if not sole then return nil,"unknown layer asset size" end
        for _,v in ipairs(frame.chain) do
            if v.a~=1 or v.b~=0 or v.c~=0 or v.d~=1 then return nil,"unknown transformed asset size" end
        end
        w,h,source=width,height,"layer + image size"
    end
    local quad={{-w/2,h/2},{w/2,h/2},{w/2,-h/2},{-w/2,-h/2}}
    for _,p in ipairs(quad) do
        local x,y=transform(p[1],p[2],frame.chain)
        p[1],p[2]=x,-y
    end
    return quad,source
end

-- Image.getSize has no origin. Compare multi-image spans to its dimensions
-- within one pixel of export rounding. Never centre a layer on the canvas.
function imageQuad(data,width,height)
    local frames=data and data.frames
    if not frames then return nil,"no live layer data" end
    local problem=data.frameError
    if #frames==0 then return nil,problem or "no placed image layer" end
    if #frames==1 and not problem then return frameQuad(frames[1],width,height,true) end

    local base,explicit,bases,overrides=nil,nil,0,0
    for i,f in ipairs(frames) do
        if f.name=="Geo Base" then explicit,overrides=f,overrides+1
        elseif f.name=="Base" then base,bases=i,bases+1 end
    end
    if overrides==1 then
        local q,why=frameQuad(explicit,width,height,false)
        if q or why~="empty image" then return q,why end
    end
    -- Inspect a unique native Base first. It may itself be one tile.
    if bases~=1 then base=1 end
    local l,t,r,b=math.huge,math.huge,-math.huge,-math.huge
    local single,preferred,keys=nil,nil,{}
    for i=1,#frames do
        local index=i==1 and base or (i==base and 1 or i)
        local q,why=frameQuad(frames[index],width,height,false)
        if q then
            local a,u,v=q[1],q[2],q[4]
            local area=math.abs((u[1]-a[1])*(v[2]-a[2])-(v[1]-a[1])*(u[2]-a[2]))
            if not (area>0 and area<math.huge) then return nil,"invalid layer transform" end
            local corners={}
            for j,p in ipairs(q) do
                l,t=math.min(l,p[1]),math.min(t,p[2])
                r,b=math.max(r,p[1]),math.max(b,p[2])
                corners[j]=string.format("%.17g,%.17g",p[1],p[2])
            end
            keys[#keys+1]=table.concat(corners,"/")
            single=q
            if i==1 and bases==1 then
                preferred=q
                -- Preserve the 0.12.4 named ground image when adding
                -- decoration cannot improve agreement with the canvas.
                if r-l>width+1 or b-t>height+1 or
                    (math.abs(r-l-width)<=1 and math.abs(b-t-height)<=1) then
                    return q,"layer asset"
                end
            end
        elseif why~="empty image" then problem=why end
    end
    if not problem and #keys==1 then return single,"layer asset" end
    if not problem and #keys>1 and math.abs(r-l-width)<=1 and math.abs(b-t-height)<=1 then
        -- Native combined export rectangle, not a mask of opaque pixels.
        -- Inner tiles may move without changing the four outer edges.
        table.sort(keys)
        return {{l,t},{r,t},{r,b},{l,b}},"combined images",table.concat(keys,"|")
    end
    if preferred then return preferred,"layer asset" end
    return nil,problem or "image extents disagree with native dimensions"
end

local function readImage(image, xml)
    -- Current Fantasy Grounds stores occluders relative to their layers.
    -- A record saved before 4.6 already uses world coordinates.
    local major, minor = (xml:match("<root%f[%s>][^>]*>") or ""):match("%f[%w]version%s*=%s*['\"](%d+)%.(%d+)")
    local localCoordinates = not major or tonumber(major) > 4 or (tonumber(major) == 4 and tonumber(minor) >= 6)
    local map = { segments = {}, blockers = 0, toggles = 0, open = 0, transformed = 0 }
    local layerData = element(image, "layers") or ""
    local layers, byId = {}, {}
    for layer in layerData:gmatch("<layer%f[%s>][^>]*>(.-)</layer%s*>") do
        local info = layerInfo(layer)
        layers[#layers + 1] = info
        if info.id then
            if byId[info.id] then info.duplicate,byId[info.id].duplicate=true,true end
            byId[info.id]=info
        end
    end
    map.frames,map.frameError=imageFrames(layers,byId)
    if flag(image,"uselos")==false then map.disabled=true; return map end
    local hasGeometry = false
    local loose = element(image:gsub("<layers[^>]*>.-</layers%s*>", ""), "occluders")
    if loose then
        hasGeometry = true
        if not readGeometry(map, loose) then return nil, "Unrecognized LoS geometry." end
    end
    for _, layer in ipairs(layers) do
        if layer.geometry then
            hasGeometry = true
            if layer.geometry:find("%S") then
                local matrices, reason = matricesFor(layer, byId, localCoordinates)
                if matrices == nil then return nil, reason end
                if matrices then
                    if #matrices > 0 then map.transformed = map.transformed + 1 end
                    if not readGeometry(map, layer.geometry, matrices) then return nil, "Unrecognized LoS geometry." end
                end
            end
        end
    end
    if not hasGeometry then map.empty = true end
    return map
end

local function imageType(attributes)
    return attributes:find("%f[%w]type%s*=%s*['\"]image['\"]") ~= nil
end

function parse(xml, field)
    if type(xml) ~= "string" or xml == "" then return nil, "Image export was empty." end
    local tag = (type(field) == "string" and field or "image"):gsub("([^%w_])", "%%%1")
    local contents = element(xml, snapshotName) or xml
    for attributes, image in contents:gmatch("<" .. tag .. "(%s+[^>]-)>(.-)</" .. tag .. "%s*>") do
        if imageType(attributes) then return readImage(image, xml) end
    end
    return nil, "Image data missing from export."
end

local function findImage(xml, path)
    -- Match the exact database path, including the image list or reference
    -- branch. Different image lists can reuse the same id-00001 record name.
    local names, depth, matched, content = { "root" }, 0, 0, nil
    for name in path:gmatch("[^.]+") do names[#names + 1] = name end
    for first, close, name, attributes, last in xml:gmatch("()<(/?)([%a_][%w_.-]*)([^>]*)>()") do
        if close == "/" then
            if content and depth == #names and matched == depth then return xml:sub(content, first - 1) end
            depth = depth - 1
            matched = math.min(depth, matched)
        elseif not attributes:match("/%s*$") then
            depth = depth + 1
            if matched == depth - 1 and names[depth] == name then
                matched = depth
                if depth == #names and imageType(attributes) then content = last end
            end
        end
    end
end

-- Only for GM previews when no live export is available. Never
-- install a saved door state in the live map, ray cache or reaction index.
function saved(node)
    if not (Session.IsHost and File and File.getCampaignFolder and File.openTextFile) then return end
    local folder,id=File.getCampaignFolder(),DB.getPath(node)
    if not folder or folder=="" then return end
    local path,module=id:match("^([^@]+)@(.+)$")
    local file="db.xml"
    if module then
        if module:find('[/\\:*?"<>|]') then return end
        file="moduledb/"..module..".xml"
    end
    local ok,xml=pcall(File.openTextFile,folder.."/"..file)
    if not ok or type(xml)~="string" then return end
    local image=findImage(xml,path or id)
    if not image then return end
    local map=readImage(image,xml)
    if map and #map.segments>0 then return map end
end

local function empty(text)
    return not text or (type(text)=="string" and text:gsub("^\239\187\191",""):match("^%s*$")~=nil)
end

local function clear(path)
    -- Some hosts ignore an empty write. A nonempty, recognizable marker
    -- also removes the temporary image data and prevents stale reads.
    local marker="<"..snapshotName.." />"
    for _,value in ipairs({"",marker}) do
        local ok=pcall(File.saveTextFile,path,value)
        local read,after=pcall(File.openTextFile,path)
        if ok and read and (empty(after) or after==marker) then return true end
    end
    return false
end

local function attempt(path,source,field,tag)
    local ok,result
    if tag then ok,result=pcall(DB.export,path,source,snapshotName)
    else ok,result=pcall(DB.export,path,source) end
    local read,xml=pcall(File.openTextFile,path)
    if not clear(path) then return nil,"could not clear temporary image file",true end
    if not ok then return nil,"DB.export error: "..tostring(result):sub(1,160) end
    if result==false then return nil,"DB.export declined record" end
    if not read then return nil,"file read error: "..tostring(xml):sub(1,160) end
    if type(xml)~="string" or empty(xml) or xml=="<"..snapshotName.." />" then
        return nil,"empty export"
    end
    local map,reason=parse(xml,field)
    return map,reason
end

-- DB.export rejects module paths on FGU. Follow CoreRPG's temporary
-- record pattern outside the shared image list. Only delete our own node.
local function moduleCopy(path,record,field)
    local key="pf1mg_private_export"
    if DB.findNode(key) then return nil,"temporary node already in use" end
    local temp=DB.createNode(key)
    if not temp then return nil,"could not create temporary node" end
    local ok,data,reason=pcall(function()
        if DB.setPublic then DB.setPublic(temp,false) end
        if DB.copyNode(record,temp)==false then return nil,"DB.copyNode declined record" end
        local map,err=attempt(path,key,field,true)
        if map and not map.disabled and #map.segments==0 then
            return map,"copy has no wall segments"
        end
        return map,err
    end)
    local deleted=pcall(DB.deleteNode,temp)
    if not deleted or DB.findNode(key) then return nil,"temporary node cleanup failed" end
    if not ok then return nil,tostring(data):sub(1,160) end
    return data,reason
end

-- CoreRPG exports by database path. Older adapters also accept a node.
-- Always keep the module suffix, even when two modules reuse a record ID.
function capture(node)
    if not (Session.IsHost and File and File.getCampaignFolder and File.openTextFile
        and File.saveTextFile and DB.export) then return nil,"live export unavailable" end
    local folder,record=File.getCampaignFolder(),DB.getParent(node)
    if not record or not folder or folder=="" then return nil,"map record unavailable" end
    local path=folder.."/"..snapshotFile
    local read,old=pcall(File.openTextFile,path)
    if not read then return nil,"could not inspect temporary file" end
    if not empty(old) and (type(old)~="string" or not old:find("<"..snapshotName.."%f[%s/>]")) then
        return nil,"Snapshot filename already in use."
    end
    if not clear(path) then return nil,"could not prepare temporary file" end
    local id=DB.getPath(node)
    local field=(id:match("^[^@]+") or ""):match("([^.]+)$") or "image"
    local module=id:find("@",1,true)
    if module and DB.findNode and DB.createNode and DB.copyNode and DB.deleteNode then
        local ok,data,reason=pcall(moduleCopy,path,record,field)
        if not ok then reason,data=tostring(data):sub(1,160),nil end
        if data and reason then return nil,"Live walls unavailable","module copy: "..reason,data end
        if data then return data,nil,"module copy ok" end
        return nil,"Live walls unavailable","module copy: "..tostring(reason)
    end
    local parent=DB.getPath(record)
    local trace,layout={}
    for _,variant in ipairs({{"path",parent,true},{"node",record,true},{"plain",parent,false},{"plain node",record,false}}) do
        if variant[2] then
            local data,reason,stop=attempt(path,variant[2],field,variant[3])
            if data and data.empty and module then
                layout=layout or data
                data,reason=nil,"module export omitted occluders"
            end
            trace[#trace+1]=variant[1].." "..(reason or "ok")
            if data then return data,nil,table.concat(trace," | ") end
            if stop then return nil,reason,table.concat(trace," | ") end
            if module and reason and reason:find("Only non-module",1,true) then break end
        end
    end
    return nil,"Live walls unavailable",table.concat(trace," | "),layout
end
