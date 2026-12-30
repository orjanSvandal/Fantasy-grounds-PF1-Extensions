-- Run from repo root. FG_NATIVE optionally supplies the private d20 resolver.
local function loadScript(file,env)
    env=setmetatable(env or {},{__index=_G})
    setfenv(assert(loadfile(file)),env)()
    return env
end
local root="extensions/PF1-Auto-Damage/src/scripts/"
PF1AutoDamageRecords=loadScript(root.."manager_auto_damage_records.lua")
local api=loadScript(root.."mechanics.lua")
assert(api.extraDamageVersion==1)
local step={damage={label="Bow",range="R",clauses={
    {dice={"d8"},modifier=8,dmgtype="piercing",mult=3},
    {dice={"d6"},modifier=5,dmgtype="fire",mult=1},
    {dice={"d6"},modifier=2,dmgtype="piercing,precision",mult=1}}},
    extraDamage={{application="separate"}}}
local separate=assert(api.damageApplications(step))
assert(#separate==2 and separate[1].critical and not separate[2].critical and #separate[2].damage.clauses==2)
assert(separate[2].damage.clauses[2].dice[1]=="d6")
step.extraDamage[1].application="combined"
local combined=assert(api.damageApplications(step))
assert(#combined==1 and #combined[1].damage.clauses==5 and combined[1].weaponBases[2]==4)
assert(combined[1].damage.clauses[4].mult==1 and step.damage.clauses[1].mult==3)
step.extraDamage[1].critical=true
step.offense={deadlyAim={active=true,representedDamage=6,damage=6}}
local linked=api.damageApplications(step)[1]
assert(linked.damage.clauses[4].modifier==14 and linked.damage.clauses[4].mult==3 and linked.damage.clauses[5].mult==1)
step.extraDamage[1].application="separate"
linked=api.damageApplications(step)[2]
assert(linked.critical and linked.damage.clauses[1].modifier==8)
step.extraDamage[1].application="bad"
assert(not api.damageApplications(step))
print("Detached repeated weapon clauses, represented DA, precision and critical policy passed")
local input={ruleset="PFRPG",actor={bab=11,requested={deadlyAim=true}},attack={mode="ranged"},
    damage={clauses={{modifier=4,mult=3,dmgtype="piercing"}}},extraDamage={{}},
    facts={conceal=0,noPrecision=false,denied=true},geometry={distance=15},
    sneakAttack={available=true,requested=true,dice={count=1,sides=6}}}
local prediction=assert(api.evaluate(input)).damage.applications
assert(#prediction==2 and #prediction[1].damage.clauses==2 and #prediction[2].damage.clauses==1)
assert(prediction[1].damage.clauses[1].modifier==10 and prediction[2].damage.clauses[1].modifier==10)
assert(input.damage.clauses[1].modifier==4 and not input.damage.clauses[2])
local native=os.getenv("FG_NATIVE")
if not native then return end
local health=loadScript(native.."/CoreRPG/scripts/manager_action_health_d20.lua",{
    GameManager={hasOption=function(k) return k=="dmgdr" end},
    ActionDamageCore={getDamageTypeArray=function(k) return {k:match("^%a+")} end},
    ActionCore={isBasicDamageType=function() return true end,isEnergyDamageType=function(k) return k=="fire" end},
    SetManager={new=function() return {} end,count=function() return 0 end,overlaps=function() return false end},
    StringManager={contains=function(list,k) for _,v in ipairs(list) do if k==v then return true end end end}})
health.ActionHealthD20=health
local function resolved(apps)
    local total=0
    for _,app in ipairs(apps) do
        local data={tNotifications={},tCompsData={DR={{sRemainder="-",mod=3}}},
            tResolver={RESIST={fire={tNumeric={{nMod=4}}}}},nAdjustedDamage=0}
        local roll={tResults={}}
        for _,c in ipairs(app.damage.clauses) do
            local r=roll.tResults[c.dmgtype] or {nTotal=0}
            r.nTotal=r.nTotal+c.modifier
            r.nBase=r.nTotal
            roll.tResults[c.dmgtype]=r
            data.nAdjustedDamage=data.nAdjustedDamage+c.modifier
        end
        health.applyDamageAdjustMain(nil,nil,roll,data)
        total=total+data.nAdjustedDamage
    end
    return total
end
assert(resolved(combined)==28-7 and resolved(separate)==28-14)
print("Native DR 3 and fire resistance 4 once per application passed")
