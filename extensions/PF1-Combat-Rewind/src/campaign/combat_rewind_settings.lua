local actionPath, resources, lastCost
local sFree = "No automatic cost"
local tModes = { { "current", "Retry active turn" }, { "previous", "Active creature’s previous turn" },
    { "choose", "Choose turn or round start" } }

function loadAction(path, preset, costs)
    actionPath = path
    local labels, selected = {}, tModes[1][2]
    for i, mode in PF1RewindState.ordered(tModes) do
        labels[i] = mode[2]
        if preset and preset.mode == mode[1] then selected = mode[2] end
    end
    scope.addItems(labels)
    scope.setValue(selected)
    resources = {}
    local choices, selection = { sFree }, sFree
    for _, cost in PF1RewindState.ordered(costs) do
        local label, n = cost.label, 2
        while resources[label] do label, n = cost.label .. " (" .. n .. ")", n + 1 end
        resources[label] = cost
        choices[#choices + 1] = label
        if preset and cost.key == preset.resource then selection = label end
    end
    if preset and preset.resource ~= "" and selection == sFree then
        status.setValue("The saved resource is unavailable. Choose a cost to replace it.")
    end
    payment.addItems(choices)
    payment.setValue(selection)
    updateCost()
    if preset and selection ~= sFree then amount.setValue(tostring(preset.amount)) end
end

function updateCost()
    if not resources then return end
    local cost = resources[payment.getValue()]
    amount.setVisible(cost ~= nil)
    amount_label.setVisible(cost ~= nil)
    if cost and lastCost ~= cost then amount.setValue(tostring(cost.count)) end
    lastCost = cost
end

function save()
    if not actionPath then return end
    local mode, label = nil, scope.getValue()
    for _, choice in PF1RewindState.ordered(tModes) do if label == choice[2] then mode = choice[1]; break end end
    local cost = resources[payment.getValue()]
    local ok, reason = PF1RewindCast.savePreset(actionPath, mode, cost and cost.key or "", tonumber(amount.getValue()))
    if ok then close() else status.setValue(reason) end
end
