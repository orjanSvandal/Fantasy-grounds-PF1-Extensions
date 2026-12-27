-- These two rulesets share the 3.5E attack, sheet and CT contracts.
-- Read Session only inside startup callbacks. A similarly named handler
-- or window class in a different ruleset does not establish compatibility.
function usesD20Bindings()
    local name=Session and Session.RulesetName
    return name=="PFRPG" or name=="3.5E"
end
