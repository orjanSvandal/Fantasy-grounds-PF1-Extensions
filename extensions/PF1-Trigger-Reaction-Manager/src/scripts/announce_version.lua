local announced
function onTabletopInit()
    if announced then return end
    announced = true
    Comm.addChatMessage({ font = "systemfont", text = "PF1 Trigger & Reaction Manager v0.1.12 loaded." })
end
