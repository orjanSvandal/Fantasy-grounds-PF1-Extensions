local announced
function onTabletopInit()
    if announced then return end
    announced = true
    Comm.addChatMessage({font="systemfont", text="PF1 Map & Geometry Manager v0.10.2 loaded."})
end
