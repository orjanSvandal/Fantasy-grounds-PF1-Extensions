local rView
local tTurns, tCosts
local sCurrent = "Retry active turn"
local sPrevious = "Active creature’s previous turn"
local sChoose = "Choose turn or round start"

function loadMenu(view)
    rView = nil
    local button = Session.IsHost and "Review rewind" or (view.approvals and "Send to GM" or "Confirm rewind")
    confirm_button.setText(button, button, button)
    if view.fixedDestination then
        local cost = view.lockedCost and view.costs[view.lockedCost]
        status.setValue("Restore to " .. view.fixedLabel .. "\n" .. (cost and cost.label or "No automatic resource cost"))
        rView = view
        return
    end
    if not Session.IsHost then hint.setValue("Are you sure you want to rewind? Resolve outstanding rolls first.") end
    local locked = view.mode == "choose"
    tTurns, tCosts = {}, { ["No automatic cost"] = 0 }
    local turns, costs = {}, { "No automatic cost" }
    local focusedTurn
    for _, choice in PF1RewindState.ordered(view.order) do
        local label = choice.name
        if type(label) == "string" and type(choice.id) == "string" then
            local suffix, n = label, 2
            while tTurns[suffix] do suffix, n = label .. " (" .. n .. ")", n + 1 end
            tTurns[suffix] = choice.id
            turns[#turns + 1] = suffix
            if choice.id == view.focus and (locked or choice.id ~= view.current) then focusedTurn = suffix end
        end
    end
    for index, cost in PF1RewindState.ordered(view.costs) do
        if type(cost.label) == "string" then
            local label, n = cost.label, 2
            while tCosts[label] do label, n = cost.label .. " (" .. n .. ")", n + 1 end
            tCosts[label] = index
            costs[#costs + 1] = label
        end
    end
    scope.addItems({ sCurrent, sPrevious, sChoose })
    scope.setValue((locked or focusedTurn) and sChoose or sCurrent)
    scope.setVisible(not locked)
    scope_label.setVisible(not locked)
    checkpoint.addItems(turns)
    checkpoint.setValue(focusedTurn or turns[1] or "")
    payment.addItems(costs)
    payment.setValue(costs[1])
    local hasCosts = not locked and #costs > 1
    payment.setVisible(hasCosts)
    payment_label.setVisible(hasCosts)
    rView = view
    updateSelection()
end

local function selected()
    if rView.fixedDestination then return rView.fixedDestination, rView.fixedLabel end
    local mode = scope.getValue()
    if mode == sCurrent then return rView.current, rView.currentLabel end
    if mode == sPrevious then return rView.previous, rView.previousLabel end
    local turn = checkpoint.getValue()
    return tTurns[turn], turn
end

function updateSelection()
    if not rView or rView.fixedDestination then return end
    local custom = scope.getValue() == sChoose
    checkpoint.setVisible(custom)
    checkpoint_label.setVisible(custom)
    local id, label = selected()
    if id and id ~= "" then
        local cost = rView.lockedCost and rView.costs[rView.lockedCost]
        status.setValue("Restore to " .. label .. (cost and ("\n" .. cost.label) or ""))
    elseif scope.getValue() == sPrevious then
        status.setValue("The active creature has no recorded turn in the previous round.")
    else
        status.setValue("Choose a recorded turn.")
    end
end

function confirmRewind()
    if not rView then return end
    local id = selected()
    if not id or id == "" then return updateSelection() end
    local done, reason = PF1CombatRewind.confirm(rView, id, rView.lockedCost or tCosts[payment.getValue()])
    if done then
        local window = Interface.findWindow(rView.fixedDestination and "pf1rw_confirm" or "pf1rw_window", "")
        if window then window.close() end
    else
        status.setValue(reason)
    end
end

function onClose()
    if rView then PF1CombatRewind.menuClosed(rView.id) end
end
