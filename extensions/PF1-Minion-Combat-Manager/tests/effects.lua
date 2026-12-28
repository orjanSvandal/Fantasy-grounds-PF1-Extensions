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
