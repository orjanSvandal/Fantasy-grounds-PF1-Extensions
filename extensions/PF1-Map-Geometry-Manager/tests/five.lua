-- Local authorized rulesets only. No native script contents in the package.
Session={RulesetName="5E"}
local add,ct,events,m=dofile("extensions/PF1-Map-Geometry-Manager/tests/token_fixture.lua")
local A,G,R=PF1MapGeometry,MGGrid,MGRegistry
local function native(system,file)
    local env=setmetatable({},{__index=_G})
    local root=arg[1] or "/tmp/fg-native-rulesets/current"
    setfenv(assert(loadfile(root.."/"..system.."/scripts/manager_"..file..".lua")),env)()
    return env
end
local function noop() end
local function no() return false end
local function zero() return 0 end
local opts,chat={},{}
local effect,feat,edition,close
UtilityManager={performAllKeyCallbacks=noop,copyDeep=function(d) return {type=d.type} end}
ModifierStack={reset=noop}
ModifierManager=native("CoreRPG","modifier")
ActionD20=native("CoreRPG","action_d20")
ActionsManager2=native("5E","actions2")
ActionAttack=native("5E","action_attack")
ActionAttackCore={clearCritState=noop,decodeRollData=noop}
ActionCore={buildEffectFilter=noop,applyModRollEffect=noop,applyModRollEffectBonusDiceMod=noop}
Input={isShiftPressed=no}
CharEncumbranceManager5E={isHeavilyEncumbered=no}
VisionManager={isInvisible=no,isBlinded=no}
ActorManagerD20={getAbilityEffectsBonus=zero}
CharManager={FEAT_SHARPSHOOTER="sharp",FEAT_SPELL_SNIPER="sniper",FEAT_ELVEN_ACCURACY="elven",FEAT_CROSSBOW_EXPORT="xbow"}
local function has(_,k) return feat and k==feat end
local function revised(a,k) return edition==2024 and has(a,k) end
local function legacy(a,k) return edition==2014 and has(a,k) end
ActorManager5E={getDefenseAdvantage=no,getExhaustionLevel=zero,hasRollFeat=has,hasRollFeat2014=legacy,
    hasRollFeat2024=revised,hasFeat=has,hasFeat2014=legacy,hasFeat2024=revised}
ActorManager.getCTNodeName=function(a) return a.id end
ActorManager.getDistanceBetween=function(a,b) return G.rangedDistance(m,a,b) end
EffectManager={hasTextOrTag=function(_,k) return k==effect end,hasText=no,hasCondition=no,
    getCompsDataByTag=function() return {} end}
EffectQueryManager={onRangeCheck=function() return close end}
OptionsManager.registerOptionData=function(o) opts[o.sKey]=o.tCustom.default end
OptionsManager.getOption=function(k) return opts[k] end
OptionsManager.isOption=function(k,v) return opts[k]==v end
Comm.addChatMessage=function(msg) chat[#chat+1]=msg.text end
local mod=ActionAttack.modAttack
ActionsManager={getModHandler=function() return mod end,registerModHandler=function(k,f) assert(k=="attack"); mod=f end}
MGAttack.onInit()
MGAttack.onTabletopInit()
assert(opts.MG5_COVER=="none" and opts.MG5_FLANK=="none" and not opts.PF1MG_RANGE)
local a=add("a",2,2,1)
local b=add("b",6,3,1)
ct.b.friendfoe="foe"
events.onAdd(ct.b.token)
b=A.getActor("b")
local function wall(y)
    R.geometry(m,y and {{ax=4,ay=0,bx=4,by=y}} or {})
    return A.cover(m.id,a,b,{ranged=true}).kind
end
local function roll(kind,target,normal,long,spell)
    local r={sType="attack",sDesc="[ATTACK]",sLabel="test",sRange=kind,nMod=10,bWeapon=not spell,
        bSpell=spell,nRange=normal,nRangeLong=long,aDice={{type="d20"}}}
    ModifierManager.lock()
    mod(a,target or b,r)
    ModifierManager.unlock(true)
    return r
end
assert(wall(3)=="half" and roll("R").nMod==10)
opts.MG5_COVER="all"
assert(roll("R").nMod==8 and not ModifierManager.getRawKey("DEF_COVER"))
ModifierManager.setKey("DEF_COVER",true)
assert(roll("R").nMod==8)
assert(wall(3.4)=="threeQuarters" and roll("R").nMod==5)
effect="COVER"
assert(roll("R").nMod==5)
effect=nil
feat="sharp"
assert(roll("R").nMod==10)
feat=nil
assert(wall(3.5)=="total" and roll("R").nMod==10 and #chat==1)
assert(wall()=="none")
effect="SCOVER"
assert(roll("R").nMod==5)
effect=nil
local w={sRange="R",bWeapon=true,nRange=15,nRangeLong=30}
assert(A.rangedAttack(a,b,w).disadvantage and #roll("R",b,15,30).aDice==2)
assert(not A.rangedAttack(a,b,w,{position={x=3,y=2}}).longRange and #roll("R",b,20,30).aDice==1)
assert(roll("R",b,5,15).bOutOfRange)
assert(not A.rangedAttack(a,b,w,{targetPosition={x=6,y=3,elevation=45}}).inRange)
feat="sharp"
assert(not A.rangedAttack(a,b,w).disadvantage and not roll("R",b,15,30).bDIS)
feat,edition="sniper",2014
local spell={sRange="R",nRange=10,bSpell=true}
assert(A.rangedAttack(a,b,spell).maxRange==20 and roll("R",b,10,nil,true).nRange==20)
edition=2024
assert(A.rangedAttack(a,b,spell).maxRange==70 and roll("R",b,10,nil,true).nRange==70)
feat=nil
opts.HRFFM,close="on",true
assert(roll("R").bDIS)
close=false
local c=add("c",3,2,1)
ct.c.friendfoe="foe"
events.onAdd(ct.c.token)
c=A.getActor("c")
local partner=add("partner",4,2,1)
assert(A.flanking(a,c).flanking and not roll("M",c).bADV)
opts.MG5_FLANK="all"
assert(#roll("M",c).aDice==2 and not roll("R",c).bADV)
effect="DISATK"
assert(#roll("M",c).aDice==1)
effect=nil
R.raise(m,partner,160)
assert(not roll("M",c).bADV)
assert(not A.attackEligibility(a,c,{type="melee",position={x=2,y=2,elevation=20}}).geometry.inReach)
assert(A.rangedWeapon({range="M",properties="reach 15 ft."},a).reach==15)
assert(A.rangedWeapon({range="R",properties="range 80/320 ft."},a).long==320)
assert(not A.rangedWeapon({range="R"},a))
a.pc=true
a.record.weaponlist={{name="Pike",type=0,properties="Heavy, reach"},{name="Bow",type=1,properties="range 80/320"}}
DB.getChildren=function(n,k) return n[k] end
assert(A.rangedWeapon("Pike",a).reach==10 and A.rangedWeapon("bow",a).normal==80)
assert(A.attackEligibility(a,b,{type="melee",weapon="Pike",position={x=4,y=3}}).geometry.inReach)
assert(not A.attackEligibility(a,b,{type="melee",weapon="Bow"}))
local bow=A.rangedWeapon("bow",a)
local projected={x=20,y=3,elevation=15}
local q=A.attackEligibility(a,b,{type="ranged",weapon=bow,targetPosition=projected})
assert(q.range.disadvantage and q.range.distance==A.rangedAttack(a,b,bow,{targetPosition=projected}).distance)
assert(A.registerAttackEligibility("test",function() return {cover="half"} end))
assert(roll("M",c).nMod==8 and A.unregisterAttackEligibility("test"))
G.reset()
for i=1,5 do
    local start=G.clock()
    for j=1,200 do roll("R",b,15,30) end
    print("5E native 200",i,string.format("%.2f",G.clock()-start))
end
local t=G.measurements()
assert(t.coverEvaluations==1000 and not t.searches)
print("Native 5E calls, cache hits",t.coverEvaluations,t.areaHits)
MGAttack.onClose()
assert(mod==ActionAttack.modAttack)
print("Native 5E roll modifier, range, effects, feats, cover and optional flanking passed")

-- Actual client adapter and host responder with simulated ownership,
-- deep copying, OOB and tokens. No map or blocker data in the reply.
local function clone(v)
    if type(v)~="table" then return v end
    local out={}
    for k,x in pairs(v) do out[k]=clone(x) end
    return out
end
local handlers,packets,box={},{},nil
UtilityManager.copyDeep=clone
Utility={encodeJSON=function(v) packets[#packets+1]=clone(v); return tostring(#packets) end,
    decodeJSON=function(k) return packets[tonumber(k)] end}
OOBManager={registerOOBMsgHandler=function(k,v) handlers[k]=v end}
Comm.deliverOOBMessage=function(msg,user)
    assert(user==(Session.IsHost and "Alice" or ""))
    box=msg
end
local sheet={path="charsheet.id-00001"}
ct[sheet.path],a.record=sheet,sheet
DB.getOwner=function() return "Alice" end
DB.isOwner=function() return true end
ActorManager.getCreatureNode=function() return sheet end
ActorManager.isVisible=function() return true end
for _,actor in ipairs({a,b,c}) do actor.instance.isVisible=function() return true,true end end
local result={}
ActionsManager.actionRoll=function(s,groups,rolls)
    for _,group in ipairs(groups) do
        local r=clone(rolls[1])
        ModifierManager.lock()
        mod(s,group[1],r)
        ModifierManager.unlock(true)
        result[#result+1]=r
    end
end
-- Simulate a fresh session with the OOB service available.
local function script(name)
    local env=setmetatable({},{__index=_G})
    setfenv(assert(loadfile("extensions/PF1-Map-Geometry-Manager/src/scripts/"..name..".lua")),env)()
    return env
end
MGAttack,MGAttackClient=script("attack"),script("attack_client")
MGAttack.onTabletopInit()
opts.MG5_COVER,opts.MG5_FLANK="all","all"
R.remove("partner")
assert(wall(3.4)=="threeQuarters")
Session.IsHost=false
MGAttackClient=script("attack_client")
MGAttackClient.install()
ActionsManager.actionRoll(a,{{b},{c}},{sDragType="attack",{sType="attack",sDesc="[ATTACK]",sRange="R",nMod=10,aDice={{type="d20"}}}})
assert(box and #result==0)
Session.IsHost=true
handlers[box.type](box)
local decision=Utility.decodeJSON(box.data).results.b[1]
assert(decision.key=="DEF_SCOVER" and not decision.geometry and not decision.partners)
Session.IsHost=false
handlers[box.type](box)
handlers[box.type](box)
assert(#result==2 and result[1].nMod==5 and result[2].nMod==10)
MGAttackClient.onClose()
MGAttack.onClose()
print("5E owner multi-target advice and duplicate response checks passed")
