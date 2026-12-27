local sRequest

function loadRequest(request)
    sRequest = request.id
    if request.user then
        local character = DB.getValue(request.offer.payer .. ".name", "")
        local source = character ~= "" and character .. " (" .. request.user .. ")" or request.user
        requester.setValue(source .. " requested a combat rewind.")
    else
        requester.setValue("Are you sure you want to rewind?")
    end
    local point = request.choice.point
    destination.setValue("Round " .. point.round .. (point.first and " start — " or " — ") .. point.actors[point.active].name)
    payment.setValue(request.cost and request.cost.label or "No automatic resource cost")
end

function answer(approved)
    if sRequest then PF1CombatRewind.decide(sRequest, approved) end
end

function onClose()
    -- Programmatic closes have already removed this request from the queue.
    if sRequest then PF1CombatRewind.decide(sRequest, false, true) end
end
