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
-- Exercise both immediate consumption and deferred consumption on unlock.
load("ModifierManager",root.."/CoreRPG/scripts/manager_modifier")
ModifierStack={reset=function() end}
local mm=ModifierManager
local rollDie=DiceManager.evalDieRandom
DiceManager.evalDieRandom=forbidden
for key,chance in pairs({DEF_CONC=.2,DEF_TCONC=.5}) do
    for _,locked in ipairs({false,true}) do
        mm.setKey(key,true)
        if locked then mm.lock() end
        for i=1,3 do
            local facts=snapshot()
            local input={ruleset="PFRPG",facts=facts,attack={mode="melee",powerAttackMultiplier=1},
                actor={bab=11},routine={full=true},sneakAttack={available=true,requested=true,dice={count=2,sides=6}},
                damage={clauses={{dmgtype="slashing"}},abilityBonus=4}}
            assert(facts.conceal==chance)
            assert(api.evaluate(input).mechanics.sneakAttack.reason=="concealment")
            assert(#api.evaluateRoutine(input).grants==1)
            assert(api.abilityAdjustment(4,1,1.5)==2)
            assert(mm.getRawKey(key),key.." consumed during prediction")
        end
        if locked then mm.unlock(true) end
        assert(mm.getRawKey(key),key.." marked used during prediction")
        -- The native attack can still consume the original one-shot key.
        assert(mm.getKey(key) and not mm.getRawKey(key))
    end
end
ModifierManager={getKey=forbidden}
assert(snapshot().conceal==0)
dst.list={effect("Blur")}
assert(snapshot().conceal==.2)
ModifierManager=nil
ModifierStack=nil
DiceManager.evalDieRandom=rollDie
print("Repeated predictions preserve native one-shot keys before and after unlock")
src.list={effect("Power Attack; ATK: -3 melee; DMG: 3 melee"),effect("DMG: 2d6 precision")}
f=snapshot()
assert(f.precision and f.represented.powerAttack.damage==3)
dst.list={effect("IMMUNE: precision"),effect("CONC")}
f=snapshot()
assert(f.noPrecision and f.conceal>0 and probes>0)
print("Native semantic markers, no expiry, labelled modifiers and precision guards passed")
load("PF1AutoDamageOffense","extensions/PF1-Auto-Damage/src/scripts/offense")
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
local named={clauses={{modifier=3,stat="strength",statmult=.5,dmgtype="slashing"}}}
player.adjustDamage(ticket,named)
assert(named.nPF1ADReported==3 and table.concat(named.tAddText):find("[PA: +9]",1,true))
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

load("PF1AutoDamageOffense","extensions/PF1-Auto-Damage/src/scripts/offense")
local off=PF1AutoDamageOffense
assert(off.formula(off.defaults.attack,11)==-3 and off.formula(off.defaults.damage,11)==6)
assert(off.formula("BAB//2+1",11)==6 and not off.formula("1d20",11))
assert(off.precision("10").count==0 and off.precision("4d6+4").modifier==4)
assert(not off.precision("2d6+"))
local rage={id="rage",label="IF: CUSTOM(Rage); ATK: -1; DMG: 2",scale=1}
local focus={id="focus",label="IF: AD(own) AND AD(twohanded); ATK: {1+BAB//4}",apply="onceperturn"}
local effects={rage}
local counters={}
local onAdd
GameManager.addEventFunction=function(k,fn) if k=="onEffectAdd" then onAdd=fn end end
DB.getChildList=function(n,k) if k=="pf1ad_combat.paeffects" then return effects end return counters end
DB.getName=DB.getPath
DB.setValue=function(n,k,_,v) n[k]=v end
local originalFind=DB.findNode
DB.findNode=function(path) return counters[path] or originalFind(path) end
local expired=0
EffectManager.processEffectDecrementDuration=function() expired=expired+1 end
EffectManager.addEffectByTable=function(actor,e)
    local v={id=#counters+1,label=e.sName,isactive=1,apply=e.sApply}
    counters[v.id]=v
    onAdd(actor,v,e)
end
q.setConditionalCheck("CUSTOM",q.onCustomCheck)
off.onTabletopInit()
local owned={duration=1,label="POWERATTACK"}
onAdd(src,owned,{sName=owned.label,bPF1ADKeep=true})
EffectManager.processEffectDecrementDuration({nodeEffect=owned})
assert(expired==0)
PF1CombatRewind={isRestoring=function() return true end}
EffectManager.processEffectDecrementDuration({nodeEffect=owned})
assert(expired==1)
PF1CombatRewind=nil
src.list={effect("POWERATTACK"),effect("Rage")}
weapon.pf1ad_offense=nil
sheet["pf1ad_combat.modern"]=1
sheet["pf1ad_combat.dice"]="4d6+4"
local function swing(scale,mode)
    local r={sType="attack",sRange=mode or "M",nMod=10,sDesc="Test"}
    ticket.step={settings={offmult=scale}}
    ticket.openingRoll=r
    player.modify(src,dst,r,weapon.id,ticket.step)
    hit()
    return r,damage()
end
local r,d=swing("1.5")
assert(r.nMod==6 and d[1].modifier==15,r.sDesc.." "..d[1].modifier)
assert(r.sDesc:find("[PA: -4]",1,true) and d[2].modifier==4 and d[2].mult==1)
-- Legacy custom PA is active before opening the UI. The lock switches
-- only the base formulas, leaving the conditional Rage contribution intact.
sheet["pf1ad_combat.paattack"]="-5"
sheet["pf1ad_combat.padamage"]="10"
r,d=swing("1.5")
assert(r.nMod==4 and d[1].modifier==21 and sheet["pf1ad_combat.pacustom"]==nil)
sheet["pf1ad_combat.pacustom"]=0
r,d=swing("1.5")
assert(r.nMod==6 and d[1].modifier==15)
sheet["pf1ad_combat.pacustom"]=1
r,d=swing("1.5")
assert(r.nMod==4 and d[1].modifier==21)
sheet["pf1ad_combat.pacustom"]=0
effects={focus}
dst.active=1
weapon.properties="two-handed"
r,d=swing("1")
assert(r.nMod==10 and r.sDesc:find("[PA: +0]",1,true),r.sDesc)
assert(counters[1].isactive==2)
assert(swing("1").nMod==7)
counters[1].isactive=1
assert(swing("0").nMod==10 and counters[1].isactive==1)
weapon.properties=""
assert(swing("1").nMod==7 and counters[1].isactive==1)
src.list={effect("DEADLYAIM")}
dst.list={effect("Flat-Footed")}
sheet["pf1ad_combat.distance"]="0"
sheet["pf1ad_combat.dice"]="10"
sheet["pf1ad_combat.dadamage"]="BAB+1"
r,d=swing("0.5","R")
assert(r.sDesc:find("[DA: -3]",1,true) and d[1].modifier==9 and d[2].modifier==10)
sheet["pf1ad_combat.dacustom"]=0
r,d=swing("0.5","R")
assert(d[1].modifier==6 and sheet["pf1ad_combat.dadamage"]=="BAB+1")
sheet["pf1ad_combat.dacustom"]=1
r,d=swing("0.5","R")
assert(d[1].modifier==9 and sheet["pf1ad_combat.pacustom"]==0)
sheet["pf1ad_combat.category"]="melee"
r,d=swing("1","R")
assert(#d==1)
print("Character defaults, formulas, conditional modifiers, native uses and renewal passed")
-- First swing is spent on dispatch, including a miss with a nonqualifying
-- weapon. A nested roll, confirmation and direct damage must not reset it.
src.list={effect("POWERATTACK")}
sheet.pf1ad_combat={}
focus.label="IF: AD(first) AND AD(own) AND !AD(aoo) AND AD(twohanded); ATK: {1+BAB//4}"
local function opening(kind,aoo)
    local roll={sType=kind or "attack",sRange="M",nMod=10,sDesc="Test",bOpportunity=aoo,clauses={{modifier=0}}}
    if roll.sType=="attack" then off.opening(src,roll) end
    if roll.sType~="critconfirm" then player.modify(src,dst,roll,weapon.id) end
    return roll
end
assert(opening().nMod==7)
weapon.properties="two-handed"
assert(opening().nMod==7 and #counters==2)
for _,e in ipairs(counters) do e.isactive=1 end
assert(opening("damage").nMod==16 and counters[1].isactive==1)
assert(opening("critconfirm").nMod==10 and counters[2].isactive==1)
assert(opening().nMod==10)
assert(opening("attack",true).nMod==7)
for _,e in ipairs(counters) do e.isactive=1 end
dst.active=0
assert(opening("attack",true).nMod==7 and counters[1].isactive==1)
effects={rage}
src.list[2]=effect("Rage")
assert(opening("grapple").nMod==6)
print("First attack, nested dispatch, direct damage, AoO and CMB checks passed")

-- A multi-target hit with ordered links, delivered out of order. Use real
-- CoreRPG effect queries and Auto Damage's normal route and precision code.
load("PF1AutoDamageRecords","extensions/PF1-Auto-Damage/src/scripts/manager_auto_damage_records")
load("PF1AutoDamageLinks","extensions/PF1-Auto-Damage/src/scripts/links")
local mode="pf1ad_combat.sneakmode"
src.list,dst.list,effects,flank={},{},{},false
sheet["pf1ad_combat.dice"]="2d6"
local other={id="other",list={}}
local route={kind="links",stage="hit",origin=weapon.id,active=true,
    links={{value="off"},{value="",disabled=true},{value=""},{value=""}}}
local native={{dmgtype="slashing"}}
CharManager={getWeaponDamageRollStructures=function(n) assert(n==weapon); return src,{clauses=native} end}
local function confirm(target,action)
    local t={source=src,target=target,openingRoll=roll,producer=weapon.id,route=action or route}
    t.offense=assert(player.entitlement(t))
    return t
end
local function apply(t)
    local d={clauses={{dmgtype="slashing",modifier=0}}}
    player.adjustDamage(t,d)
    return d.clauses[2]
end
sheet[mode]="on"
assert(apply(confirm(dst)) and sheet[mode]=="on")
sheet[mode]="off"
dst.list={effect("Flat-Footed")}
assert(not apply(confirm(dst)))
sheet[mode]="next"
dst.list={effect("IMMUNE: precision")}
assert(not apply(confirm(dst)) and sheet[mode]=="next")
dst.list={}
native[2]={dmgtype="precision"}
assert(not confirm(dst).sneakClaimed and sheet[mode]=="next")
native[2]=nil
local first=confirm(dst)
assert(sheet[mode]=="auto" and player.entitlement(first)==first.offense)
local second=confirm(other)
assert(not apply(second))
local extra=assert(apply(first))
assert(extra.mult==1 and #extra.dice==2 and not apply(first))
sheet[mode]="next"
local conditional=confirm(dst,{kind="roll"})
assert(sheet[mode]=="next" and apply(conditional) and sheet[mode]=="auto" and not apply(conditional))
sheet[mode]="next"
local late=confirm(dst)
src.list={effect("DMG: 1d6 precision")}
assert(not apply(late))
print("Native precision, modes, delayed links, two targets and one claim passed")
