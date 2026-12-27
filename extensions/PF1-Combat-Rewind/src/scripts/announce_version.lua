local announced
function onTabletopInit()
    if announced then return end
    announced = true
    Comm.addChatMessage({ font = "systemfont", text = "PF1 Combat Rewind v1.6.0 loaded." })
end
