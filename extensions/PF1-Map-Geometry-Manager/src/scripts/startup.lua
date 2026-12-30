-- These two rulesets share the 3.5E attack, sheet and CT contracts.
-- Read Session only inside startup callbacks. A similarly named handler
-- or window class in a different ruleset does not establish compatibility.
function usesD20Bindings()
    local name=Session and Session.RulesetName
    return name=="PFRPG" or name=="3.5E"
end

function portable()
    local name=Session and Session.RulesetName
    return name=="CoreRPG" or name=="5E"
end

-- Public discovery is independent of the versioned 62-function facade.
-- A fresh table keeps callers from modifying the session policy.
function capabilities()
    local name=Session and Session.RulesetName
    local legacy=usesD20Bindings()
    local five=name=="5E"
    local supported=legacy or portable()
    return {version=1,ruleset=name,square=supported,pathfinding=supported,teleport=supported,
        movement=supported,obstruction=supported,spatialDistance=supported,manualReach=portable(),
        clientTeleport=legacy,mounted=legacy,tacticalSearch=legacy,stateV1=legacy,
        attackEligibility=legacy or five,weaponRange=legacy or five,flanking=legacy or five,
        pointBlankShot=name=="PFRPG",nativeAdvantage=five,automaticOpportunityAttacks=false,
        cover=legacy and "d20" or five and "5E" or supported and "obstruction" or nil,
        exposure=legacy and "departure" or supported and "exit" or nil}
end
