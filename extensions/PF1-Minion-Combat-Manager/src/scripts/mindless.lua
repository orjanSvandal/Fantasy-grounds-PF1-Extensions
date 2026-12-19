-- Target order is footprint distance then CT path. Preserve native row order.
function selectAction(plan)
    local priorities=plan.npc.melee and {"full","single","advance","move"} or {"shot","advanceShot","move"}
    for _,target in ipairs(plan.targets) do
        for _,kind in ipairs(priorities) do
            for _,action in ipairs(plan.actions) do
                if action.target==target and action.kind==kind then return action end
            end
        end
    end
end
