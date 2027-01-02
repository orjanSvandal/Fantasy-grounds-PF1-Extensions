local announced
function onTabletopInit()
    if announced then return end
    announced = true
    Comm.addChatMessage({ font = "systemfont", text = "PF1 and 3.5E Auto Damage v1.15.2 loaded." })
end
