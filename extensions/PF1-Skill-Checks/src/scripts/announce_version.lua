local announced
function onTabletopInit()
    if announced then return end
    announced = true
    Comm.addChatMessage({ font = "systemfont", text = "PF1 Skill Checks v1.4.12 loaded." })
end
