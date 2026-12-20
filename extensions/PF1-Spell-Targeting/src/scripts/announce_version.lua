local announced
function onTabletopInit()
    if announced then return end
    announced = true
    Comm.addChatMessage({ font = "systemfont", text = "PF1 Spell Targeting v1.29.0 loaded." })
end
