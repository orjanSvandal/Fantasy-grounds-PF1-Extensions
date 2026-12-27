-- Called by tests/teleport.lua with its simulated FG window and real Geo projection.
-- Construct events from physical screen pixels independently of the preview API.
return function(image, input, values, open)
    local preview, manager = PF1SpellTargetPreview, PF1SpellTargeting
    local oldView, oldOffset, oldDraw = image.getViewpoint, image.getGridOffset, preview.draw
    local oldScale, oldInput, oldDebug = Interface.getUIScale, Input, Debug
    local oldRegister, oldChat = Comm.registerSlashHandler, Comm.addChatMessage
    local saved = {}
    for k, v in pairs(values) do saved[k] = v end
    local state, command, sample
    Input = {}
    Debug = { console = function(line) sample = line end }
    Comm.registerSlashHandler = function(name, fn) assert(name == "pf1atscale"); command = fn end
    Comm.addChatMessage = function() end
    preview.onInit()
    preview.draw = function(frame, ...)
        state = frame
        return oldDraw(frame, ...)
    end
    local cx, cy, zoom, percent
    image.getViewpoint = function() return cx, cy, zoom end
    image.setViewpoint = function(x, y, z) assert(z == zoom); cx, cy = x, y end
    image.getSize = input.getSize
    Interface.getUIScale = function() return percent end
    local function ui(x, y)
        local scale = percent/100
        return (400*scale + (x-cx)*zoom)/scale, (160*scale + (y-cy)*zoom)/scale
    end
    local function near(a,b) return math.abs(a-b) < 0.00001 end
    local function widget(icon, x, y, size)
        local u,v = ui(x,y)
        for i=1,state.widgetCount do
            local w = state.widgets[i]
            if w.icon == icon and near(w.x,u) and near(w.y,v) then
                if size then assert(w.w == math.floor(size*zoom*100/percent + 0.5) and w.h == w.w) end
                return
            end
        end
        error("Missing " .. icon .. " at " .. u .. ", " .. v)
    end
    local function start(shape, origin, mode)
        values["pf1at.maxSpacing"], values["pf1at.spacingMode"] = 0, "pairwise"
        manager.stop(input)
        values["pf1at.shape"], values["pf1at.origin"], values["pf1at.destination"] = shape, origin, mode
        values["pf1at.participants"], values["pf1at.sizeFixed"] = "targets", shape == "cubes" and 5 or 10
        open()
    end
    for _, scale in ipairs({75,100,125,150,200}) do
        percent = scale
        for _, z in ipairs({0.5,1,1.5}) do
            zoom = z
            for _, center in ipairs({{110,100},{156.25,116.5}}) do
                cx, cy = center[1], center[2]
                local camera = preview.view(image, image)
                assert(camera.nativeZoom == zoom)
                local u, v = ui(-45,215)
                local point = preview.toMap(camera,u,v)
                assert(near(point.x,-45) and near(point.y,215))
                local x,y = preview.toScreen(camera,{x=-45,y=215})
                assert(near(x,u) and near(y,v))
                start("targets","caster")
                manager.click(input,ui(175,125))
                assert(state.hits[1].path == "a" and not sample)
                widget("pf1at_target_ring",175,125,67.5)
                manager.keyPressed(input,string.byte("d"))
                assert(cx == center[1]+50 and near(state.cursor.x,225))
                widget("pf1at_target_ring",175,125,67.5)
                manager.keyPressed(input,string.byte("a"))
                for _,shape in ipairs({"cone","line"}) do
                    start(shape,"caster")
                    widget("pf1at_corner",50,100)
                    assert(manager.pressPlacement(input,ui(50,100)))
                    assert(state.cornerIndex == 3)
                    manager.motion(input,ui(140,145))
                    assert(state.area.shape == shape and state.area.origin.x == 50 and state.area.origin.y == 100)
                    widget("pf1at_grid_square",75,125,50)
                end
                image.getGridOffset = function() return -7,9 end
                for _,shape in ipairs({"circle","burst","cubes"}) do
                    start(shape,"point")
                    manager.click(input,ui(112,125))
                    assert(state.area and state.area.shape == shape)
                    if shape == "cubes" then
                        assert(state.area.blocks[1].x == 118 and state.area.blocks[1].y == 134)
                    else
                        widget("pf1at_grid_square",118,134,50)
                    end
                end
                image.getGridOffset = oldOffset
                for _,mode in ipairs({"map","individual","swap"}) do
                    start("teleport","caster",mode)
                    manager.click(input,ui(175,125))
                    if mode ~= "individual" then manager.confirm(input) end
                    if mode == "swap" then
                        manager.click(input,ui(25,75))
                        assert(state.ready and state.hits[1].path == "caster")
                    else
                        manager.motion(input,ui(75,75))
                        widget("pf1at_grid_square",mode == "map" and 225 or 75,mode == "map" and 125 or 75,50)
                        manager.click(input,ui(75,75))
                        assert(state.ready)
                    end
                end
            end
        end
    end
    -- The same selected token must move on the overlay when UI scale
    -- changes, even if native zoom, control size and viewpoint are unchanged.
    start("targets","caster")
    manager.click(input,ui(175,125))
    for _, scale in ipairs({75,100,125,150,200}) do
        percent = scale
        Interface.getUIScale = function() return percent/100 end
        manager.motion(input,ui(175,125))
        assert(state.pointed.path == "a")
        widget("pf1at_target_ring",175,125,67.5)
    end
    Interface.getUIScale = nil
    assert(preview.view(image, input).zoom == zoom)
    Interface.getUIScale = function() return percent end
    command(nil,"on")
    start("targets","caster")
    manager.click(input,ui(25,75))
    assert(sample and sample:find("scale=200") and sample:find("clickMap=(25.00,75.00)",1,true))
    command(nil,"off")
    sample = nil
    manager.click(input,ui(25,75))
    assert(not sample)
    manager.stop(input)
    for k in pairs(values) do values[k] = nil end
    for k,v in pairs(saved) do values[k] = v end
    Interface.getUIScale, Input, Debug = oldScale, oldInput, oldDebug
    Comm.registerSlashHandler, Comm.addChatMessage = oldRegister, oldChat
    image.getViewpoint, image.getGridOffset, preview.draw = oldView, oldOffset, oldDraw
    image.setViewpoint, image.getSize = nil, nil
    print("Passed UI scale matrix across five scales, three zoom levels and two viewport centres")
end
