function refresh()
    local key=DB.getValue(getDatabaseNode(),"kind","")
    local def=PF1TR.conditions[key]
    kindlabel.setValue(def and def.label or key)
    local expression=key=="powerwords"
    local history=key=="powerwords_state"
    local fact=TRState.factLabels()[key]
    who.setVisible(not (expression or history or fact))
    roles.setVisible(expression or history or fact~=nil)
    if history then
        roles.setValue(TRState.hasHistory() and "History + live" or "Needs PW 2.2")
        value.setTooltipText("History: [BEFORE.T.HP], [PROPOSED.T.HP] or [AFTER.T.HP]. Applied: [ACTION.DAMAGEAPPLIED]. Live: [OWNER.HP]. Enter one comparison per row.")
    elseif fact then
        roles.setValue("Exact match")
        value.setTooltipText("Exact producer value. Record paths may be relative to Source.")
    elseif expression then
        roles.setValue(TRConditions.hasPowerWords() and "Expression" or "Needs API v1")
        value.setTooltipText("Power Words API v1 uses OWNER, SOURCE and TARGET. Geometry adds e.g. [OWNER_MOUNT.HD] and [SOURCE_RIDER.HP].")
    elseif key=="native" then
        value.setTooltipText("IF tests the selected actor. IFT tests the opposing actor. Example: IF: prone; IFT: TYPE(undead)")
        who.setTooltipText("Owner faces Source (or Target if Source is Owner or absent). Source and Target face each other. A mounted role faces its base actor.")
    end
end
function onInit()
    TRSpace.rolePicker(who,getDatabaseNode(),"who","Owner","Source|Target","source|target")
    DB.addHandler(DB.getPath(getDatabaseNode(),"kind"),"onUpdate",refresh)
    refresh()
end
function onClose()
    DB.removeHandler(DB.getPath(getDatabaseNode(),"kind"),"onUpdate",refresh)
end
