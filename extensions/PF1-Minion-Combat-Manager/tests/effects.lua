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
local dir="extensions/PF1-Minion-Combat-Manager/src/scripts/"
load("MCMFeats",dir.."feats")
load("PF1AutoDamageMechanics","extensions/PF1-Auto-Damage/src/scripts/mechanics")
load("MCMStats",dir.."stats")
load("MCMEffects",dir.."effects")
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
local n={native=src,sneak={count=2,sides=6}}
local t={native=dst,id="d",hp=25,ac=20,flat=15,touch=10}
local ref={key="dagger",line="dagger",profiles={{type="melee"}},steps={{
    attack={modifier=4},damage={clauses={{dice={"d6"},modifier=2,mult=2}}}}}}
local function estimate(s,ctx) return MCMStats.compare(ctx or {},n,ref,t,s or {}) end
local base=estimate()
do
    local ctx={}
    local function target(id,hp,dr)
        return MCMStats.compare(ctx,n,ref,{id=id,native=dst,ac=t.ac,hp=hp,dr=dr},{})
    end
    local first,second=target("one",1),target("two",100)
    assert(first.components[1]==second.components[1] and first.kill>second.kill)
    assert(first.expected==second.expected and first.effective<second.effective)
    assert(target("mitigated",100,50).expected==0 and first.expected>0)
end
do
    local saved=ModifierManager
    ModifierManager={getKey=forbidden,getRawKey=function(k) return k=="DEF_CONC" or k=="DEF_TCONC" end}
    assert(PF1AutoDamageMechanics.snapshot(src,dst,{mode="melee",precision=true}).conceal==.5)
    assert(estimate({flank=true}).sneak and estimate().expected==base.expected)
    ModifierManager=saved
    n.bab=8
    for _,v in ipairs({{"melee","Power Attack",1,3},{"ranged","Deadly Aim",2,6}}) do
        local mode,name,scale,damage=unpack(v)
        ref.profiles[1].type=mode
        ref.steps[1].attack.offhand=scale==1
        local choice={[mode]=scale,key=name}
        local expected=MCMStats.compare({},n,ref,t,{distance=20},choice)
        src.list={effect(name.."; ATK: -3 "..mode.."; DMG: "..damage.." "..mode)}
        local active=MCMStats.compare({},n,ref,t,{distance=20})
        assert(math.abs(expected.expected-active.expected)<.0001,name.." duplicated or missing")
        local fx=MCMEffects.snapshot({},n,t,ref.profiles[1])
        local result=MCMFeats.evaluate(n,ref,1,t,{},fx,choice)
        assert(result.attack.modifier==0 and result.damage.modifier==0,name.." incremental adjustment")
        src.list={}
    end
    ref.profiles[1].type="melee"
    ref.steps[1].attack.offhand=nil
    src.list={effect("Haste; ATK: 1")}
    local h=estimate()
    src.list={effect("Haste")}
    assert(h.components[1].hit==estimate().components[1].hit and h.components[1].hit>base.components[1].hit)
    src.list={}
    print("Manual keys ignored, active PA, DA and Haste incremental parity passed")
end
assert(estimate({cover=4}).components[1].hit<base.components[1].hit)
assert(estimate({flank=true}).sneak and not base.sneak)
src.list={effect("DMG: 100")}
assert(estimate({flank=true}).sneak)
src.list={effect("DMG: 2d6 precision")}
assert(not estimate({flank=true}).sneak)
src.list={effect("IF: TEST(ready); ATK: 100"),effect("IFT: TEST(marked); DMG: 100","d")}
local cache={}
local boosted=estimate({},cache)
assert(boosted.expected>90 and boosted.kill>.94)
local old=probes
assert(estimate({flank=true},cache).sneak and probes==old)
dst.flag="other"
assert(estimate().expected<10)
dst.flag="marked"
src.list[2].node.target="other"
assert(estimate().expected<10)
src.flag="inactive"
assert(estimate().expected==base.expected)
src.list={effect("ATK: 3 morale"),effect("ATK: 4 morale")}
assert(MCMEffects.snapshot({},n,t,ref.profiles[1]).atk==4)
src.list={}
dst.list={effect("AC: -50")}
assert(estimate().components[1].hit==.95)
dst.list={effect("AC: 5 armor")}
assert(estimate({touch=true}).components[1].hit==.75)
dst.list={effect("CONC")}
assert(not estimate({flank=true}).sneak)
dst.list={effect("IMMUNE: precision")}
assert(not estimate({flank=true}).sneak)
dst.list={effect("DR: 100")}
assert(estimate().expected==0)
src.list={effect("DMG: 2d6 fire")}
assert(estimate().expected>0)
dst.list={effect("DR: 100"),effect("RESIST: 20 fire")}
assert(estimate().expected==0)
src.list={effect("KEEN; CC: 10")}
dst.list={}
assert(estimate().components[1].critical>base.components[1].critical)
print("Native IF, IFT, targeted modifiers, stacking, defenses, critical and read-only cache tests passed")

load("MCMCMB",dir.."cmb")
n.state,t.state={conditions={}},{conditions={}}
src.list={effect("ATK: 1; CMB: 3")}
dst.list={effect("@CMB: 2; CMD: 4; AC: 3 armor; AC: 1 dodge")}
local mods=MCMCMB.modifiers({npc=n,cache={}},t,"strength")
assert(mods.attack==6 and mods.defense==5,mods.attack.."/"..mods.defense)
print("Native ATK, CMB, @CMB, CMD and typed defense stacking passed")

load("MCMEconomy",dir.."economy")
EffectManager.isEffectTarget=function(node,r) return r and node.target==r.id or false end
src.flag="ready"
dst.list={effect("Combo; IF: TEST(marked); IFT: TEST(ready); Prone; Blinded","s")}
assert(not MCMEconomy.condition(t,"Prone"))
local relative=MCMEconomy.maneuverConditions(t,n)
assert(relative.Prone and relative.Blinded and not relative.Grappled)
src.flag="other"
assert(not MCMEconomy.maneuverConditions(t,n).Prone)
src.flag="ready"
dst.list[1].node.target="other"
assert(not MCMEconomy.maneuverConditions(t,n).Blinded)
dst.list={effect("IFT: Prone; ATK: 2"),effect("Prone")}
dst.list[2].nActive=0
assert(not MCMEconomy.maneuverConditions(t,n).Prone)
print("Native conditional, targeted, composite and disabled maneuver conditions passed")
-- Compare a read-only estimate to actual PFRPG modAttack on a native
-- getGrappleRoll. Stub only engine services, CT actor reads and dice handling.
do
    load("ActionAttack",root.."/3.5E/scripts/manager_action_attack")
    load("ActorManagerD20",root.."/CoreRPG/scripts/manager_actor_d20")
    local old=GameManager.callFunction
    local executing=false
    GameManager.isOption=function(k,value) return k=="atktype" or value=="PF" end
    GameManager.callFunction=function(k,a,b)
        if k=="onActorGetAbilityScore" then return a[b] end
        if k=="onEffectCheckApply" and executing then return q.checkEffectApplyDefault(a) end
        return old(k,a,b)
    end
    ActorManager35E={hasRollSpecialAbility=function() return false end}
    ActionAttackCore={clearCritState=function() end,decodeRollData=function() end}
    VisionManager={isConcealedFrom=function() return false end}
    ModifierManager={getKey=function() return false end}
    Interface={getString=function() return "CMB" end}
    Input={isShiftPressed=function() return false end}
    DataCommon={isPFRPG=function() return true end,ability_ltos={strength="STR",dexterity="DEX"},
        ability_stol={STR="strength",DEX="dexterity"},sizeCombatMod={[-2]=2,[-1]=1,[0]=0,[1]=-1,[2]=-2}}
    DiceRollManager={getActorDice=function(d) return d end,
        addRollEffectDiceMod=function(_,roll,_,mod) roll.nMod=roll.nMod+mod end}
    EffectManager.buildEffectDiceModOutput=function() return "effects" end
    local original=EffectManager.applyEffectExpiration
    EffectManager.applyEffectExpiration=function() assert(executing) end
    ActorCommonManager={getSize=function(a) return a.size,a.base end}
    local function test(base,size,feats,label,expected,stat)
        src.base,src.size,src.strength,src.dexterity=base,size,14,20
        src.list={effect(label)}
        dst.list={}
        local actor={native=src,cmb=9,bab=6,str=2,dex=5,strength=14,dexterity=20,feats=feats,
            sizeCategory=size,baseSize=base,state={conditions={}}}
        MCMCMB.inspect(actor,9)
        local ref={profiles={{name="greatclub"},{name="greatclub"}},steps={
            {attack={modifier=37,label="+5 greatclub"}},{attack={modifier=32,label="+5 greatclub"}}}}
        local value,ability=MCMCMB.base(actor,ref,{kind="Blind",slot=2,cost="replace"},{replace=true})
        local bonus=MCMCMB.modifiers({npc=actor,cache={}},t,ability).attack
        assert(ability==stat and value+bonus==expected,value.."/"..ability.."/"..bonus)
        executing=true
        local roll=ActionAttack.getGrappleRoll(src,{modifier=value,stat=ability,range="M",label="Blind"})
        roll.tNotifications={}
        ActionAttack.modAttack(src,dst,roll)
        executing=false
        assert(roll.nMod==expected,roll.sDesc.." = "..roll.nMod)
    end
    -- 6 BAB + 5 Dex + 1 Large + 2 feat - 5 iterative + 2 Dex + 1 size + 3 - 2
    test(1,2,"weapon finesse, improved dirty trick","DEX: 4; ATK: 3; CMB: -2",13,"dexterity")
    -- BAB 6 + DEX 5 - 5 iterative + 2 DEX effect. STR 2 and STR effect must contribute nothing.
    test(0,0,"weapon finesse","STR: 2; DEX: 4; ATK: -1; CMB: 1",8,"dexterity")
    test(0,-1,"","STR: 4; ATK: -3; CMB: 2",4,"strength")
    test(-2,-2,"weapon finesse","DEX: -2; ATK: -1; CMB: -1",1,"dexterity")
    test(0,0,"","ATK: -1",3,"strength")
    test(0,0,"","CMB: -1",3,"strength")
    test(0,0,"","ATK: -1; CMB: -1",2,"strength")
    test(0,0,"","Power Attack; ATK: -2 melee; DMG: 4 melee; CMB: -1",1,"strength")
    test(0,0,"weapon finesse","STR: 6; ATK: 2; CMB: 2",11,"strength")
    src.list={effect("ATK: 100; CMB: 100; SKILL: 3 bluff")}
    local mod=MCMEffects.skill(n,"bluff","charisma")
    assert(mod==3)
    EffectManager.applyEffectExpiration=original
    print("Native grapple rolls match house prediction, stat choice, signs, size changes and iterative costs")
end

-- CoreRPG itself returns nil for delayed writes even when they will succeed.
load("EffectManager",root.."/CoreRPG/scripts/manager_effect")
local count=0
local node={id="added"}
Session={IsHost=true}
EffectVarManager={onEffectAddSetup=function() end}
GameManager.getFunction=function() end
GameManager.callEventFunctions=function() end
EffectManager.onEffectEval=function() end
EffectManager.onEffectAddMain=function()
    count=count+1
    return node
end
local power={sName="Power Attack; ATK: -2 melee; DMG: 4 melee"}
assert(EffectManager.addEffectByTable(src,power)==node and count==1)
EffectManager.startDelayedUpdates()
assert(EffectManager.addEffectByTable(src,power)==nil and count==1)
EffectManager.endDelayedUpdates()
assert(count==2)
GameManager.getFunction=function() return function() return false end end
assert(EffectManager.addEffectByTable(src,power)==nil and count==2)
print("Native host effect return, deferred write, flush and rejected write passed")
