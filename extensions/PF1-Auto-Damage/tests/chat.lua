-- Actual 3.5E attack formatter and CoreRPG damage effect expansion/finalization.
local root=os.getenv("FG_NATIVE")
if not root then print("Set FG_NATIVE to test native chat"); return end
local function script(name,file)
    local env=setmetatable({},{__index=_G})
    _G[name]=env
    setfenv(assert(loadfile(file)),env)()
end
local function noop() end
local function zero() return 0,0 end
for name,file in pairs({ActionCore="action_core",StringManager="string",DiceManager="dice",
    ActionDamageD20="action_damage_d20",EffectManager="effect"}) do
    script(name,root.."/CoreRPG/scripts/manager_"..file..".lua")
end
script("ActionAttack",root.."/3.5E/scripts/manager_action_attack.lua")
local base="extensions/PF1-Auto-Damage/src/scripts/"
script("PF1AutoDamageRecords",base.."manager_auto_damage_records.lua")
script("PF1AutoDamagePlayer",base.."player.lua")
script("PF1AutoDamage",base.."manager_auto_damage.lua")
Session={IsHost=true,RulesetName="PFRPG"}
GameManager={addEventFunction=noop,hasOption=function(k) return k=="critmult" end,isOption=function() return false end}
DataCommon={isPFRPG=function() return true end}
ActorManager={isPC=noop}
ActorManager35E={hasRollSpecialAbility=noop}
ActorManagerD20={getAbilityEffectsBonus=zero}
ActorCommonManager={getSize=zero}
VisionManager={isConcealedFrom=noop}
ActionAttackCore={clearCritState=noop,decodeRollData=noop}
ModifierManager={getKey=noop}
Input={isShiftPressed=noop}
Comm={registerSlashHandler=noop}
OptionsManager={getOption=function() return "always" end}
Interface={getString=function(k) assert(k=="effects_tag"); return "EFFECTS" end}
UtilityManager={encodeTableToString=noop}
PF1AutoDamageData={install=noop}
ActionCore.buildEffectFilter=noop
EffectManager.hasCondition=noop
EffectManager.getBonusMod=zero
EffectManager.getMinMod=noop
DiceRollManager={addDamageDice=noop,addRollEffectDiceMod=function(_,r,_,v) r.nMod=r.nMod+v end}
local atk
EffectManager.getBonusDiceMod=function(_,key)
    if key=="ATK" then return {},atk,1 end
    return {},0,0
end
ActionsManager={actionDirect=noop,applyModifiers=function(s,t,r)
    if r.sType=="damage" then
        r.tNotifications,r.tEffectDice,r.nEffectMod={}, {},0
        ActionDamageD20.applyModDmgEffectsBonus(r,{[""]={mod=r.native,dice={}}})
        r.tEffectDice=r.extraDice or {}
        ActionCore.finalizeModRoll(s,t,r)
    else
        ActionAttack.modAttack(s,t,r)
    end
    return true
end}
local ad=PF1AutoDamage
ad.onTabletopInit()
local function check(key,crit,other,dice,represented,expected)
    local offense={[key]={active=true,damage=2,attack=-1,representedAttack=-1,representedDamage=represented}}
    local tag=key=="powerAttack" and "PA" or "DA"
    local mult=crit and 3 or 1
    local r={sType="damage",sDesc="Longbow",clauses={{mult=3,modifier=1}},aDice={},nMod=(4-represented)*mult,
        bCritical=crit,native=represented+other,extraDice=dice}
    ad.annotateNPC(r,offense)
    r.sDesc=r.sDesc.." [Point-Blank Shot +1]"
    local before=r.sDesc
    assert(ActionsManager.applyModifiers({},nil,r))
    assert(r.nMod==(4+other)*mult and r.sDesc==before..expected,r.sDesc)
    assert(before:find("["..tag..": +2] [Point-Blank Shot +1]",1,true))
    local a={sType="attack",sDesc="[FULL]",sRange="R",nMod=10}
    ad.annotateNPC(a,offense)
    atk=-1+other
    ActionsManager.applyModifiers({},nil,a)
    assert(a.nMod==10+atk and a.sDesc:find("["..tag..": -1]",1,true))
    assert(other==0 and not a.sDesc:find("EFFECTS") or a.sDesc:find("[EFFECTS +"..other.."]",1,true),a.sDesc)
end
check("deadlyAim",false,0,nil,2,"")
check("deadlyAim",true,1,nil,2,"\r[EFFECTS +3]")
check("powerAttack",true,0,nil,2,"")
check("powerAttack",false,1,{"d6"},2,"\r[EFFECTS 1d6+1]")
check("deadlyAim",false,2,nil,0,"\r[EFFECTS +2]")
assert(EffectManager.buildEffectDiceModOutput({},2)=="[EFFECTS +2]")
print("Native attack and damage chat, represented effects, unrelated modifiers, dice and critical expansion passed")
