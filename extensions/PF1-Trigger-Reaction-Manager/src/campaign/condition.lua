function refresh()
    local key=DB.getValue(getDatabaseNode(),"kind","")
    local def=PF1TR.conditions[key]
    kindlabel.setValue(def and def.label or key)
    local expression=key=="powerwords"
    who.setVisible(not expression)
    roles.setVisible(expression)
    if expression then
        roles.setValue(TRConditions.hasPowerWords() and "Expression" or "Needs API v1")
        value.setTooltipText("Power Words API v1 uses OWNER, SOURCE and TARGET. Example: [SOURCE.HD] > [OWNER.HD] - 5")
    elseif key=="native" then
        value.setTooltipText("IF tests the selected actor. IFT tests the opposing actor. Example: IF: prone; IFT: TYPE(undead)")
        who.setTooltipText("Owner faces Source (or Target if Source is Owner or absent). Source and Target face each other.")
    end
end
function onInit()
    DB.addHandler(DB.getPath(getDatabaseNode(),"kind"),"onUpdate",refresh)
    refresh()
end
function onClose()
    DB.removeHandler(DB.getPath(getDatabaseNode(),"kind"),"onUpdate",refresh)
end
