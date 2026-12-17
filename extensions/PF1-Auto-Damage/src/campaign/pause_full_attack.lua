local sDecisionId
local tStatus = { dying = " is dying.", dead = " died.", gone = " left the Combat Tracker." }
local sTargetHelp = "Drag and drop to a new target on the map or in the Combat Tracker."

function loadPause(id, name, count, outcome)
    sDecisionId = id
    local remaining = count == 1 and "1 attack remains." or count .. " attacks remain."
    target_status.setValue((name or "The target") .. tStatus[outcome])
    hint.setValue(remaining .. "\n" .. sTargetHelp)
    continue_attack.setVisible(outcome ~= "gone")
end

function setHint(text)
    hint.setValue(text)
end

function chooseNewTarget()
    setHint(sTargetHelp)
end

function dragNewTarget(drag)
    return PF1AutoDamage.dragSequenceTarget(sDecisionId, drag)
end

function answer(action)
    PF1AutoDamage.answerSequence(sDecisionId, action)
end

function onClose()
    PF1AutoDamage.answerSequence(sDecisionId, "cancel", nil, true)
end
