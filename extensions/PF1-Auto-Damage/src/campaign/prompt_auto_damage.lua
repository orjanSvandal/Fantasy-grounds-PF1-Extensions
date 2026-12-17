-- The manager owns the pending hit; the dialog transports only its identity.
local sTicketId

function loadHit(id, source, target, label, critical, kind, destination)
    sTicketId = id
    local button = kind == "cast" and "Cast Spell" or (kind == "attack" and "Roll Attack" or "Roll Damage")
    if kind == "roll" then button = "Roll & Link" end
    title.setValue(button .. "?")
    roll_damage.setText(button, button, button)
    hit.setValue((destination or label) .. (critical and " · Critical hit" or ""))
    actors.setValue(source .. " → " .. target)
end

function answerHit(accepted)
    PF1AutoDamage.answer(sTicketId, accepted)
end

function onClose()
    -- Closing with the window frame or the tabletop menu is equivalent to Skip.
    PF1AutoDamage.answer(sTicketId, false, true)
end
