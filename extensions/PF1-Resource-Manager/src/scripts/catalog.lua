-- Original examples written for this extension. No third-party rules text or data.
local entries={
    {key="rm:rustthorn",name="Rustthorn Oil",kind="poison",method="injury",baseDC=13,checks=4,
        cure={successes=1},effects={failure={{kind="abilityDamage",ability="CON",amount=1}}}},
    {key="rm:glassfang",name="Glassfang Venom",kind="poison",method="injury",baseDC=17,checks=6,
        cure={successes=2,consecutive=true},effects={failure={{kind="abilityDamage",ability="STR",amount="1d4"}}}},
    {key="rm:marsh",name="Marsh Chills",kind="disease",method="injury",baseDC=12,
        onset={amount="1d3",unit="day"},frequency={amount=1,unit="day"},cure={successes=2,consecutive=true},
        effects={failure={{kind="abilityDamage",ability="DEX",amount="1d3"},{kind="abilityDamage",ability="CON",amount="1d3"}}}},
    {key="rm:dusk",name="Dusk Pollen",kind="poison",method="inhaled",baseDC=14,checks=2,
        cure={successes=1},effects={initial={{kind="abilityDamage",ability="CON",amount=1}},
            secondary={{kind="condition",name="Unconscious",duration={amount="1d3",unit="hour"}}}}},
    {key="rm:ash",name="Ash Vow",kind="curse",save="will",baseDC=15,frequency={amount=1,unit="day"},
        effects={initial={{kind="abilityDrain",ability="STR",amount=1}},
            secondary={{kind="abilityPenalty",ability="STR",amount=2,duration={amount=1,unit="hour"}}}}}
}
function list()
    local result={}
    for _,entry in RMStore.ordered(entries) do
        result[entry.key]=RMStore.copy(entry)
        result[entry.key].save=entry.save or "fortitude"
    end
    return result
end
function get(key) return list()[key] end
