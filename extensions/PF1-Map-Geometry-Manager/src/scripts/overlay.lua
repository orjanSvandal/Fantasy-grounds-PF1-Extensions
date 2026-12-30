-- Private host widgets in token space, with a screen-space preview fallback.
local mode,views,preview="hover",{},nil
local hovered={}
local route
function hover(id,key,over)
    if not id then return end
    if over then hovered[id]=key elseif hovered[id]==key then hovered[id]=nil end
    if mode=="hover" then changed(id) end
end
function enabled() return mode~="off" end
local colors={partial="8563D8FF",covered="8297ACFF",raw="86FFBB39",geometric="7549F1BC",active="8BD39BFF",
    overlap="808CC6FF",path="9073BCFF",goal="BEFFDE63",range="775AA7FF",estimate="85FFA642",saved="9324D8FF"}
function clear(id)
    hovered[id]=nil
    MGRays.clear(id)
    MGPlayerRange.invalidate(id)
    if route and route.map==id then route=nil end
    MGRanged.clear(id)
    local v=views[id]
    if v then
        for _,w in ipairs(v.pool) do pcall(w.destroy) end
        views[id]=nil
    end
    if preview and preview.map==id then preview=nil; MGTrial.clearPreview() end
end
-- Keep only map-local scalar keys. Never retain selected token instances.
local function readSelection(id,image)
    local selected,keys={},{}
    for _,t in pairs(Token.getSelectedTokens(image.getDatabaseNode()) or {}) do
        local key=id.."#"..tostring(t.getId())
        if not selected[key] then
            selected[key]=true
            keys[#keys+1]=key
        end
    end
    table.sort(keys)
    return selected,table.concat(keys,"/")
end

function forgetToken(id,key,instance)
    if hovered[id]==key then hovered[id]=nil end
    local v=views[id]
    if not v then return end
    if v.selected and v.selected[key] then
        v.selected[key]=nil
        local remaining={}
        for k in pairs(v.selected) do remaining[#remaining+1]=k end
        table.sort(remaining)
        v.selection=table.concat(remaining,"/")
    end
    for i=#v.pool,1,-1 do
        if v.pool[i].parent==instance then
            pcall(v.pool[i].destroy)
            table.remove(v.pool,i)
        end
    end
end

local function paint(id,m,image)
    local v=views[id] or {pool={}}
    views[id]=v
    local cx,cy,z=image.getViewpoint()
    local width,height=image.getSize()
    if not z or z<=0 then return end
    if mode=="selected" and not v.selected then
        v.selected,v.selection=readSelection(id,image)
    end
    local selected=v.selected
    local key=mode=="selected" and v.selection or mode=="hover" and hovered[id] or ""
    if route and route.map==id and (route.epoch~=m.epoch or m.problem) then
        route=nil
        v.signature=nil
    end
    local sig=table.concat({cx,cy,z,width,height,mode,key},":")
    if v.signature==sig then return end
    v.signature=sig
    local layer={}
    if v.epoch~=m.epoch or not v.shades then v.epoch,v.shades=m.epoch,{} end
    local function add(p,color,replace,actor)
        local k=MGGrid.key(p.x,p.y)
        if layer[k] and not replace then
            if color=="covered" or (color=="partial" and layer[k].color~="covered") then return end
            if layer[k].color~="covered" and layer[k].color~="partial" then color="overlap" end
        end
        layer[k]={x=p.x,y=p.y,color=color,actor=actor}
    end
    local shooter,positions=MGRanged.current(m)
    local showing=route and route.map==id
    if showing then
        shooter=nil
        for i=2,#route.points do
            local color=i==#route.points and "goal" or "path"
            for _,p in ipairs(MGGrid.cells(route.points[i])) do add(p,color,true,route.actor) end
        end
    elseif shooter then
        for _,position in ipairs(positions) do
            for _,cell in ipairs(MGGrid.cells(position)) do add(cell,"nearest",false,shooter) end
        end
    elseif mode~="off" then
        local saved=MGNative.savedMap(m)
        local list=mode=="hover" and m.actors or m.allies
        for _,a in pairs(list or {}) do
            if (mode~="hover" or hovered[id]==a.token) and (mode~="selected" or selected[a.token])
                and a.config.enabled then
                local kind=mode
                local reach=a
                if mode=="hover" and a.status=="untracked" then
                    reach=MGRegistry.reachAt(saved or m,a) or {}
                end
                if mode=="all" or mode=="selected" or mode=="hover" or mode=="geometric" then
                    kind=(a.status=="pending" or m.problem) and "raw" or "geometric"
                end
                local cells=kind=="raw" and reach.raw or reach.geometric
                local covered=reach.covered
                if saved and mode~="raw" and mode~="active" then
                    if reach==a then
                        local clear,_,screened=MGRegistry.filterReach(saved,a)
                        cells,covered=clear,screened
                    else cells=reach.geometric end
                    kind="saved"
                end
                if kind=="active" and not MGRegistry.active(m,a) then cells=nil end
                if kind=="geometric" or kind=="saved" then
                    -- Grade only displayed covered cells. Reuse shades during zoom and pan.
                    local map=saved or m
                    local cache=v.shades[a.id]
                    if not cache or cache.cells~=covered or cache.map~=map then
                        cache={cells=covered,map=map}
                        v.shades[a.id]=cache
                        for i,p in ipairs(covered or {}) do
                            local result=MGCover.test(map,a,p,{limit=a.effective,shadeOnly=true})
                            cache[i]=result and result.kind=="partial" and "partial" or "covered"
                        end
                    end
                    for i,p in ipairs(covered or {}) do add(p,cache[i],false,a) end
                end
                for _,p in ipairs(cells or {}) do add(p,kind,false,a) end
            end
        end
    end
    if not showing and not shooter and preview and preview.map==id then
        local color=preview.estimate and "estimate" or (preview.path and "path" or "range")
        for _,p in ipairs(preview.points) do add(p,color,true) end
        if preview.path and #preview.points>0 then
            for _,p in ipairs(MGGrid.cells(preview.points[#preview.points])) do add(p,"goal",true) end
        end
    end
    local index,span=0,math.max(1,math.floor(m.grid*z*.88))
    for _,p in pairs(layer) do
        local x=(m.ox+(p.x+.5)*m.grid-cx)*z+width/2
        local y=(m.oy+(p.y+.5)*m.grid-cy)*z+height/2
        -- CoreRPG's 2D token widget space uses 100 units per square.
        -- Let the map transform the widget during zoom and pan even on
        -- hosts with no Lua timer or viewpoint callback.
        local a=shooter or p.actor
        local token=a and a.instance and a.instance.addBitmapWidget and a.instance
        if token or shooter or (x>=0 and x<=width and y>=0 and y<=height) then
            index=index+1
            local entry=v.pool[index]
            local parent=token or image
            if entry and entry.parent~=parent then
                pcall(entry.destroy)
                entry=nil
            end
            if not entry then
                local w=parent.addBitmapWidget({icon="pf1mg_cell",displaymode="2D",displaytype="underlay"})
                w.setBitmap("pf1mg_cell")
                if w.setEnabled then w.setEnabled(false) end
                if w.sendToBack then w.sendToBack() end
                entry={parent=parent,widget=w,destroy=w.destroy}
                v.pool[index]=entry
            end
            local w=entry.widget
            if token then
                local px,py=token.getPosition()
                w.setPosition("center",100*((m.ox-px)/m.grid+p.x+.5),100*((m.oy-py)/m.grid+p.y+.5))
                w.setSize(88,88)
            else
                w.setPosition("topleft",x,y)
                w.setSize(span,span)
            end
            w.setColor(p.color=="nearest" and MGRanged.color() or colors[p.color])
            w.setVisible(true)
        end
    end
    for i=index+1,#v.pool do pcall(v.pool[i].widget.setVisible,false) end
end
local function drawMap(id,image)
    local m=MGRegistry.maps[id]
    if image and m and (mode~="off" or preview or views[id]) then
        local ok,err=pcall(paint,id,m,image)
        if not ok then
            clear(id)
            MGNative.problems()[id]="overlay "..tostring(err)
        end
    end
end
function draw()
    if not Session.IsHost then return end
    for id,image in pairs(MGNative.controls()) do drawMap(id,image) end
end
function changed(id)
    if views[id] then views[id].signature=nil end
    if not Session.IsHost or not MGNative.ready then return end
    if mode~="off" or preview then drawMap(id,MGNative.controls()[id]) end
end
local function updateSelection(id,image)
    local v=views[id]
    if not v then return drawMap(id,image) end
    local selected,key=readSelection(id,image)
    if v.selection==key then return end
    v.selected,v.selection=selected,key
    -- The staged path and weapon preview own their widgets until released.
    if not (route and route.map==id) and not MGRanged.showing(id) then drawMap(id,image) end
end
function selectionChanged(node)
    if not Session.IsHost or not MGNative.ready or mode~="selected" then return end
    local images=MGNative.controls()
    -- Only a map identity can narrow the scope. A notification without
    -- one still repaints only views whose selected IDs have changed.
    if node then
        local ok,id=pcall(DB.getPath,node)
        if ok and id then
            if images[id] then updateSelection(id,images[id]) end
            return
        end
    end
    for id,image in pairs(images) do updateSelection(id,image) end
end
-- A release closure owns only its own hover. Preserve the GM's staged
-- command route and restore the previous overlay on mouse leave.
function previewPath(actor,path,epoch)
    local previous=route
    local entry={map=actor.map,actor=actor,points={},epoch=epoch}
    for i,p in ipairs(path) do entry.points[i]=MGGrid.point(p.x,p.y,actor.size) end
    route=entry
    if previous and previous.map~=entry.map then changed(previous.map) end
    changed(entry.map)
    if route~=entry then return nil,"overlay unavailable" end
    return function()
        if route~=entry then return false end
        route=nil
        changed(entry.map)
        return true
    end
end
function invalidate(id)
    MGRays.clear(id)
    MGPlayerRange.invalidate(id)
    MGRanged.clear(id)
    if route and route.map==id then route=nil end
    if preview and preview.map==id then preview=nil; MGTrial.clearPreview() end
    if views[id] and mode=="off" and not preview then clear(id); return end
    changed(id)
end
function show(value,map,points,path,estimate)
    route=nil
    MGTrial.clearPreview()
    if value=="off" then MGRanged.clear() end
    if value then mode=value end
    preview=points and {map=map,points=points,path=path,estimate=estimate}
    for id,v in pairs(views) do
        v.signature,v.selected,v.selection=nil,nil,nil
        if mode=="off" and not preview then clear(id) end
    end
    draw()
end
function reactions(id)
    if mode=="active" or (route and route.map==id) or MGRanged.showing(id) then changed(id) end
end
