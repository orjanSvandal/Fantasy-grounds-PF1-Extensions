function onChar(keycode)
    return PF1SpellTargeting.keyPressed(window.pf1at_map_capture, keycode)
end

function onValueChanged()
    if getValue() ~= "" then setValue("") end
end
