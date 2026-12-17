-- Private host widgets, never shared paint layers or token underlays.
local mode,views,preview,scheduled="off",{},nil,false
local colors={raw="86FFBB39",geometric="7549F1BC",active="8BD39BFF",
    overlap="808CC6FF",path="9073BCFF",goal="BEFFDE63",range="775AA7FF",estimate="85FFA642",saved="9324D8FF"}
function clear(id)
    local v=views[id]
    if v then
        for _,w in ipairs(v.pool) do pcall(w.destroy) end
        views[id]=nil
    end
    if preview and preview.map==id then preview=nil end
end
local function paint(id,m,image)
    local v=views[id] or {pool={}}
    views[id]=v
    local cx,cy,z=image.getViewpoint()
    local width,height=image.getSize()
    if not z or z<=0 then return end
    local selected,keys={},{}
    if mode=="selected" then
        for _,t in ipairs(image.getSelectedTokens()) do
            keys[#keys+1]=t.getId()
            selected[id.."#"..tostring(t.getId())]=true
        end
    end
    local sig=table.concat({cx,cy,z,width,height,mode,table.concat(keys,"/")},":")
    if v.signature==sig then return end
    v.signature=sig
    local layer={}
    local function add(p,color,replace)
        local k=MGGrid.key(p.x,p.y)
        if layer[k] and not replace then color="overlap" end
        layer[k]={x=p.x,y=p.y,color=color}
    end
    if mode~="off" then
        local saved=MGNative.savedMap(m)
        for _,a in pairs(m.allies or {}) do
            if mode~="selected" or selected[a.token] then
                local kind=mode
                if mode=="all" or mode=="selected" then
                    kind=(a.status=="pending" or a.status=="unavailable") and "raw" or "geometric"
                end
                local cells=kind=="raw" and a.raw or a.geometric
                if saved and mode~="raw" and mode~="active" then
                    cells,kind=MGRegistry.filterReach(saved,a),"saved"
                end
                if kind=="active" and not next(a.registrations) then cells=nil end
                for _,p in ipairs(cells or {}) do add(p,kind) end
            end
        end
    end
    if preview and preview.map==id then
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
        if x>=0 and x<=width and y>=0 and y<=height then
            index=index+1
            local w=v.pool[index]
            if not w then
                w=image.addBitmapWidget({displaymode="2D"})
                w.setBitmap("pf1mg_cell")
                if w.setEnabled then w.setEnabled(false) end
                v.pool[index]=w
            end
            w.setPosition("topleft",x,y)
            w.setSize(span,span)
            w.setColor(colors[p.color])
            w.setVisible(true)
        end
    end
    for i=index+1,#v.pool do v.pool[i].setVisible(false) end
end
function draw()
    if not Session.IsHost then return end
    for id,image in pairs(MGNative.controls()) do
        local m=MGRegistry.maps[id]
        if m and (mode~="off" or preview or views[id]) then
            local ok,err=pcall(paint,id,m,image)
            if not ok then
                clear(id)
                MGNative.problems()[id]="overlay "..tostring(err)
            end
        end
    end
end
local function tick()
    scheduled=false
    if not MGNative.ready or (mode=="off" and not preview) then return end
    draw()
    scheduled=MGNative.later(.15,tick)
end
function changed(id)
    if views[id] then views[id].signature=nil end
    if not scheduled and (mode~="off" or preview) then tick() end
end
function invalidate(id)
    if preview and preview.map==id then preview=nil end
    if views[id] and mode=="off" and not preview then clear(id); return end
    changed(id)
end
function show(value,map,points,path,estimate)
    if value then mode=value end
    preview=points and {map=map,points=points,path=path,estimate=estimate}
    for id,v in pairs(views) do
        v.signature=nil
        if mode=="off" and not preview then clear(id) end
    end
    draw()
    if not scheduled then tick() end
end
function reactions(id)
    if mode=="active" then changed(id) end
end
