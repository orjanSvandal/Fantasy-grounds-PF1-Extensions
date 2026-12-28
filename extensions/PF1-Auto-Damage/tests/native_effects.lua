-- Real CoreRPG parser, targeting, IF/IFT, stacking and expiration guards.
-- Keep native files in the private FG_NATIVE tree.
local root=os.getenv("FG_NATIVE")
if not root then print("Set FG_NATIVE for native effect integration tests"); return end
local function load(name,path)
    local scope=setmetatable({},{__index=_G})
    _G[name]=scope
    setfenv(assert(loadfile(path..".lua")),scope)()
end
for name,path in pairs({StringManager="string",SetManager="set",UtilityManager="utility",DiceManager="dice",
    ActionCore="action_core",EffectQueryManager="effect_query",EffectManager="effect"}) do
    load(name,root.."/CoreRPG/scripts/manager_"..path)
end
local function forbidden() error("unsafe operation during prediction") end
DB={getPath=function(n) return n.id end,setValue=forbidden,deleteNode=forbidden,createChild=forbidden}
Comm={addChatMessage=forbidden}
EffectManager.applyEffectExpiration=forbidden
EffectManager.addEffectByTable=forbidden
ActionManager={performAction=forbidden}
ActorManager={resolveActor=function(a) return a end}
local probes=0
GameManager={isOption=function() return true end,callFunction=function(key,data,b)
    if key=="onEffectCheckApply" then
        assert(data.bIgnoreExpire)
        probes=probes+1
        return EffectQueryManager.checkEffectApplyDefault(data)
    elseif key=="onEffectCheckCompFilter" then return EffectQueryManager.checkDataCompFilterDefault(data,b) end
end}
local q=EffectQueryManager
q.addDescriptorGroup({sKey="bonus",bBonus=true,bNoStack=true,tTags={"morale","armor","dodge"}})
q.addDescriptorGroup({sKey="range",bFilter=true,tTags={"melee","ranged"}})
q.addDescriptorGroup({sKey="damage",bBonus=true,tTags={"fire","precision"}})
q.setConditionalCheck("TEST",function(actor,flag) return actor.flag==flag end)
EffectManager.isTargetedEffect=function(node) return node.target~=nil end
EffectManager.isEffectTarget=function(node,r) return node.target==r.id end
ActorEffectManager={getEffectsData=function(actor) return actor.list end}
local function effect(text,target)
    return {nActive=1,node={id=text,target=target},sLabel=text}
end
local src={id="s",flag="ready",list={}}
local dst={id="d",flag="marked",list={}}
load("PF1AutoDamageMechanics","extensions/PF1-Auto-Damage/src/scripts/mechanics")
local api=PF1AutoDamageMechanics
src.list={effect("POWERATTACK"),effect("Haste; ATK: 1; AC: 1 dodge")}
dst.list={effect("Flat-Footed")}
local function snapshot() return api.snapshot(src,dst,{mode="melee",precision=true}) end
local f=snapshot()
assert(f.powerAttack and f.haste and f.denied and f.represented.haste.attack==1)
src.list={effect("Power Attack; ATK: -3 melee; DMG: 3 melee"),effect("DMG: 2d6 precision")}
f=snapshot()
assert(f.precision and f.represented.powerAttack.damage==3)
dst.list={effect("IMMUNE: precision"),effect("CONC")}
f=snapshot()
assert(f.noPrecision and f.conceal>0 and probes>0)
print("Native semantic markers, no expiry, labelled modifiers and precision guards passed")
load("PF1AutoDamagePlayer","extensions/PF1-Auto-Damage/src/scripts/player")
local player=PF1AutoDamagePlayer
Session={IsHost=true}
DataCommon={isPFRPG=function() return true end}
local sheet={id="charsheet.pc",["attackbonus.base"]=11}
local weapon={id=sheet.id..".weaponlist.sword",pf1ad_offense={pamult="1.5",sneak="on",dice="2d6"}}
DB.getChild=function(n,k) return n[k] end
DB.getValue=function(n,k,v) return n[k] or v end
DB.findNode=function(p) if p==weapon.id then return weapon end end
ActorManager.isPC=function() return true end
ActorManager.getCreatureNode=function() return sheet end
ActorManager.getCTNode=function() return dst end
ActorManager35E={getAbilityBonus=function() return 6 end}
PF1AutoDamageData={actorId=DB.getPath}
src.list={effect("POWERATTACK")}
dst.list={}
local roll={sRange="M",sType="attack",nMod=10}
player.modify(src,dst,roll,weapon.id)
assert(roll.nMod==7)
local ticket={producer=weapon.id,openingRoll=roll,source=src,target=dst}
local function hit()
    ticket.offense=player.entitlement(ticket)
end
local function damage()
    local d={clauses={{modifier=3,stat="strength",statmult=.5,dmgtype="slashing"}}}
    player.adjustDamage(ticket,d)
    return d.clauses
end
hit()
assert(#damage()==1)
local flank=true
PF1MapGeometry={version=1,attackEligibility=function() return {effective={flanking=flank}} end}
hit()
flank=false
local clauses=damage()
assert(clauses[2].mult==1 and clauses[1].modifier==12)
hit()
assert(#damage()==1)
ticket.step={settings={ability="1",pamult="0.5",role="offhand"}}
hit()
assert(damage()[1].modifier==9)
print("PC native adapter, changing Geo, hit-time entitlement and Double Slice passed")
-- Native defenses and contributions can change between the confirmed hit
-- and its damage. Never add a second precision source or persist a modifier.
ticket.step=nil
src.list={effect("POWERATTACK")}
flank=true
hit()
src.list[2]=effect("DMG: 1d6 precision")
assert(#damage()==1)
src.list[2]=nil
dst.specialqualities="Improved Uncanny Dodge"
hit()
assert(#damage()==1)
dst.specialqualities="Fortification"
hit()
assert(#damage()==2)
dst.specialqualities=nil
src.list={effect("Power Attack; ATK: -3 melee; DMG: 3 melee")}
hit()
assert(damage()[1].modifier==9) -- native +3 still to come
ticket.step={settings={pa="off"}}
hit()
assert(damage()[1].modifier==0) -- cancel only identified +3
assert(api.snapshot(src,dst,{mode="melee"}).powerAttack)
src.list={effect("POWERATTACK")}
ticket.step=nil
weapon.pf1ad_offense.penalty,weapon.pf1ad_offense.included="yes","yes"
roll.nMod=7
player.modify(src,dst,roll,weapon.id)
hit()
assert(roll.nMod==7 and damage()[1].modifier==3)
local added,removed
EffectManager.notifyAddEffect=function(_,e) added=e end
EffectManager.notifyRemoveEffect=function(_,e) removed=e end
src.list={}
DB.getChildList=function() return {} end
player.toggle(src,"POWERATTACK")
assert(added.sName=="POWERATTACK" and added.nDuration==1 and added.sSource==dst.id)
local marker={label="POWERATTACK"}
DB.getChildList=function() return {marker} end
player.toggle(src,"POWERATTACK")
assert(removed==marker)
print("Native effect recheck, scoped opt-out, sheet adjustments and one-round marker controls passed")
load("ActionDamageD20",root.."/CoreRPG/scripts/manager_action_damage_d20")
local extra=0
DiceRollManager={addDamageDice=function(_,dice) extra=extra+#dice end}
local crit={bCritical=true,clauses=clauses,nMod=clauses[1].modifier,aDice={}}
crit.clauses[1].dice={"d8"}
crit.clauses[1].mult=3
ActionDamageD20.applyModCritical35E(src,dst,crit)
assert(crit.nMod==36 and #crit.clauses==3 and extra==2)
assert(crit.clauses[3].dmgtype=="slashing,precision" and #crit.clauses[3].dice==2)
print("CoreRPG critical expansion triples adjusted weapon damage and leaves precision alone")
