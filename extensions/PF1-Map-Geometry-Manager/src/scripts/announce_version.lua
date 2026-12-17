local announced
function onTabletopInit()
    if announced then return end
    announced = true
    Comm.addChatMessage({font="systemfont", text="Map & Geometry Manager v0.1.0 loaded."})
end
