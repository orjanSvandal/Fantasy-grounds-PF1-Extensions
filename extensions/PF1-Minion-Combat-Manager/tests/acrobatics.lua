-- Run the real public Skill Checks adapter and comparison. Only engine
-- services, the die and native CMD are simulated.
local function load(path)
    local env=setmetatable({},{__index=_G})
    setfenv(assert(loadfile(path)),env)()
    return env
end
local function provider(key)
    return load("extensions/PF1-Skill-Checks/src/scripts/manager_pf1_"..key..".lua")
end
local function identity(v) return v end
local function noop() end
local source={path="combattracker.list.a",skills="Acrobatics +12"}
local target={path="combattracker.list.b"}
local function path(n) return n.path end
Session={IsHost=true,RulesetName="PFRPG"}
DB={getPath=path,findNode=identity,getValue=function(n,k,d) return n[k] or d end}
ActorManager={getCTNode=identity,getCreatureNode=identity,getCTNodeName=path,
    getDisplayName=path,resolveActor=identity,isPC=function() return false end}
ActorManager35E={getDefenseValue=function(_,_,roll) assert(roll.sType=="grapple"); return 15,0,0 end}
ActionAttack={getRoll=function() return {sType="grapple",sDesc="CMD"} end}
ActionSkill={getRoll=function(_,name,mod) return {sType="skill",sDesc=name,nMod=mod,aDice={"d20"}} end}
ActionCore={decodeLabelText=identity}
DataCommon={skilldata={}}
GameManager={}
CombatManager={setCustomDeleteCombatantHandler=noop}
OOBManager={registerOOBMsgHandler=noop}
Comm={registerSlashHandler=noop,addChatMessage=noop,deliverChatMessage=noop}
local handlers={skill=noop,ability=noop}
ActionsManager={outputResult=noop,createActionMessage=function() return {} end,
    registerResultHandler=function(k,fn) handlers[k]=fn end,getResultHandler=function(k) return handlers[k] end,
    actionDirect=function(n,k,batch,dest)
        local roll=batch[1]
        assert(roll.sPF1SkillScope)
        ActionsManager.applyModifiers(n,target,roll)
        assert(roll.nMod==12 and dest[1][1]==target)
        roll.nTotal=roll.nMod+5
        handlers[k](n,target,roll)
    end}
PF1FG,PF1SkillRolls,PF1CheckFormula=provider("fg"),provider("skill_rolls"),provider("check_formula")
PF1SkillChecks,PF1AttackChecks=provider("skill_checks"),provider("attack_checks")
PF1CheckEffects={read=function() return {} end,hasFeint=function() return false end}
PF1SkillChecks.onTabletopInit()
PF1AttackChecks.onTabletopInit()
PF1MapGeometry={version=1,validatePath=noop,occupants=function() return {} end,suppressThreat=noop,releaseSuppression=noop}
PF1TR={version=1,api={query=noop}}
MCMTurn={traceAcro=function() return false end}
MCMActor={opponent=function() return true end}
MCMEffects=load("extensions/PF1-Minion-Combat-Manager/src/scripts/effects.lua")
MCMStats=load("extensions/PF1-Minion-Combat-Manager/src/scripts/stats.lua")
MCMModifiers=load("extensions/PF1-Minion-Combat-Manager/src/scripts/modifiers.lua")
local closeSkill
PF1AutoDamageData={actorId=path,getRollContext=function() return "skill" end,
    onContextClosed=function(_,cb) closeSkill=cb end}
ModifierManager={getKey=function() return true end,getRawKey=function() return true end}
ActionsManager.applyModifiers=function(_,_,r,skip)
    if r.sPF1SkillScope then
        assert(skip and not ModifierManager.getKey("DEF_CONC"))
    else
        assert(not skip and ModifierManager.getKey("DEF_CONC"))
    end
end
MCMModifiers.onTabletopInit()
local acro=load("extensions/PF1-Minion-Combat-Manager/src/scripts/acrobatics.lua")
local plan={slow=true,npc={native=source,acrobatics=12},byID={[target]={cmd=15}}}
local route={transitions={{index=1,terrain=1,cost=5,mcmThreats={{key="guard",id=target,target=target}}}}}
for _,budget in ipairs({10,5}) do
    local checks,fast,cost=acro.requirements(plan,{cost=5,options={budget=budget}},route)
    assert(cost==budget and fast==(budget==5))
    local verdict,fire
    if fast then Timer={start=function(_,fn) fire=fn; return true end} end
    acro.dispatch(plan.npc,checks[1],function(r) assert(not verdict); verdict=r end)
    if fast then
        assert(fire and not verdict)
        ActionsManager.applyModifiers(source,target,{sType="skill"})
        fire()
        Timer=nil
    end
    assert(not verdict)
    closeSkill(); closeSkill()
    assert(ModifierManager.getKey("DEF_CONC"))
    assert(verdict.status=="resolved",verdict.message)
    assert(verdict.total==17 and verdict.dc==checks[1].dc and verdict.dc==(fast and 25 or 15))
    assert(verdict.success==not fast)
end
print("Minion route costs through Skill Checks to resolved CMD 15/25 passed")
