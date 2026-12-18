-- A native door toggle can be silent even on the host. Observe clicks when
-- forwarded, then verify the actual export. Never infer an open/closed state.
local views={}
enabled=true

local function near(m,x,y,radius)
    for _,s in ipairs(m.doors or {}) do
        local dx,dy=s.bx-s.ax,s.by-s.ay
        local f=math.max(0,math.min(1,((x-s.ax)*dx+(y-s.ay)*dy)/(dx*dx+dy*dy)))
        if (x-s.ax-f*dx)^2+(y-s.ay-f*dy)^2<=radius*radius then return true end
    end
    return false
end

function captured(m)
    m.doors={}
    for _,s in pairs(m.walls) do
        if s.door then m.doors[#m.doors+1]=s end
    end
    local v=views[m.id]
    if v then v.pending,v.entered,v.hasDoors=nil,nil,#m.doors>0 end
end

local function check(v)
    if v.reading or v.probe or not enabled or not Session.IsHost then return end
    v.pending,v.entered=nil,nil
    v.reading=true
    MGNative.readDoors(v.id)
    v.reading=false
end

-- Sparse fallback for hosts which consume native clicks before Lua.
-- No polling, exports on movement, or full-map export loops.
function review(a,range,force)
    if not enabled or not a or not Session.IsHost then return end
    local v,m=views[a.map],MGRegistry.maps[a.map]
    if not v or v.probe or not m or not m.doors or #m.doors==0 then return end
    if v.pending or v.entered then
        -- A token or sheet may take the pointer before the image gets
        -- another update outside the door.
        return check(v)
    end
    if not force and os.time()-m.checked<2 then return end
    if range and not near(m,a.x+a.size/2,a.y+a.size/2,(a.size+2*range/m.units)*.71+1) then return end
    check(v)
end

local function hit(v,x,y)
    local m=MGRegistry.maps[v.id]
    if not m or not m.doors or #m.doors==0 or type(x)~="number" or type(y)~="number" then return false end
    -- Some controls report image pixels, others viewport-local coordinates.
    if near(m,(x-m.ox)/m.grid,(y-m.oy)/m.grid,.65) then return true end
    local cx,cy,z=v.image.getViewpoint()
    local w,h=v.image.getSize()
    if not z or z<=0 then return false end
    return near(m,(cx+(x-w/2)/z-m.ox)/m.grid,(cy+(y-h/2)/z-m.oy)/m.grid,
        math.max(.65,10/(z*m.grid)))
end

local function pointer(v,event,button,x,y)
    if views[v.id]~=v or v.reading or not Session.IsHost then return end
    if event=="onHoverUpdate" then
        -- Window control hover callbacks supply x,y without a button.
        -- Some native handles consume both phases of the mouse click.
        if not enabled and not v.probe then return end
        if hit(v,button,x) then
            if v.probe then v.probe.pointer=true
            else v.entered=true end
        elseif v.pending or v.entered then
            -- Cave02 forwards pointer updates but consumes both click
            -- callbacks. Even a fast toggle can start and end in one second.
            check(v)
        end
        return
    end
    if y==nil then button,x,y=1,button,x end
    if button~=1 then return end
    if v.probe then
        v.probe.clicks=v.probe.clicks+1
        if hit(v,x,y) then v.probe.hits=v.probe.hits+1 end
        return
    end
    if not enabled then return end
    if event=="onClickDown" then
        v.pending=hit(v,x,y)
    elseif v.pending or hit(v,x,y) then
        check(v)
    end
end

local function observe(v,event)
    local original=v.image[event]
    if original~=nil and type(original)~="function" then return end
    local function wrapper(...)
        -- Never claim the native gesture. Preserve any previous script's
        -- arguments and return values. Input hooks are optional in FGU.
        if event~="onHoverUpdate" or v.pending or v.entered or v.probe or v.hasDoors then
            pcall(pointer,v,event,...)
        end
        if original then return original(...) end
    end
    v.image[event]=wrapper
    if v.image[event]==wrapper then v.hooks[event]={original=original,wrapper=wrapper} end
end

function detach(id)
    local v=views[id]
    if not v then return end
    views[id]=nil
    for key,hook in pairs(v.hooks) do
        pcall(function()
            if v.image[key]==hook.wrapper then v.image[key]=hook.original end
        end)
    end
end

function attach(id,image)
    detach(id)
    local m=MGRegistry.maps[id]
    local v={image=image,id=id,hooks={},hasDoors=m and m.doors and #m.doors>0}
    views[id]=v
    for _,event in ipairs({"onClickDown","onClickRelease","onHoverUpdate"}) do
        pcall(observe,v,event)
    end
end

function probe(id,p)
    local v=views[id]
    if not v then return end
    v.pending,v.entered,v.probe=nil,nil,p
    if p then
        p.clicks,p.hits=0,0
        p.input=v.hooks.onClickDown or v.hooks.onClickRelease
    end
end
function enable(value)
    enabled=value
    for _,v in pairs(views) do v.pending,v.entered=nil,nil end
end

function onClose()
    for id in pairs(views) do detach(id) end
end
