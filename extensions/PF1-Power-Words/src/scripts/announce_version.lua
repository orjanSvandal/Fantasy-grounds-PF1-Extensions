local announced
function onTabletopInit()
    if announced then return end
    announced = true
    Comm.addChatMessage({ font = "systemfont", text = "PF1 and 3.5E Power Words v2.0.5 loaded." })
end
