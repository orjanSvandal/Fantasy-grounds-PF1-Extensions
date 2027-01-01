-- Run from the monorepo root. FG_NATIVE optionally points to private rulesets.
local root="extensions/PF1-Trigger-Reaction-Manager/src/"
local native=os.getenv("FG_NATIVE")
local function noop() end
local function loadScript(name,path)
    local env=setmetatable({},{__index=function(_,k)
        if not path:find(root,1,true) or k~="ipairs" and k~="select" and k~="unpack" then return _G[k] end
    end})
    _G[name]=env
    setfenv(assert(loadfile(path..".lua")),env)()
    return env
end
for name,file in pairs({TRRegistry="registry",PF1TR="engine",TRNative="native",TRSpace="space",
    TRExternal="external",TRState="state",TRStateDB="state_db",TRManager="manager",TRConditions="conditions",TRRecords="records",TRPrompt="prompt"}) do loadScript(name,root.."scripts/"..file) end
local source={id="combattracker.list.enemy"}
local defender={id="combattracker.list.guard",aoo=0,aoomax=1}
local blade={id=source.id..".weaponlist.blade",name="Blade",pf1ad_damage_link=""}
local nodes={[source.id]=source,[defender.id]=defender,[blade.id]=blade}
local function node(v) return type(v)=="table" and v or nodes[v] end
local function path(v) return type(v)=="table" and v.id or v end
local events,dialogs,commands={},{},{}
local comparisons,chat,damage,completed,throws=0,0,0,0,0
local ac=20
Session={IsHost=true,RulesetName="PFRPG"}
DB={findNode=node,getPath=path,getChildList=function() return {} end,addHandler=noop,
    getChild=function(n,k) return node(n)[k] end,
    getValue=function(n,k,default) return (node(n) or {})[k] or default end,
    setValue=function(n,k,_,v) node(n)[k]=v end}
ActorManager={resolveActor=node,getCTNodeName=path,getCreatureNodeName=path,getCTNode=node,
    hasCT=node,getCreatureNode=node,getDisplayName=path,isPC=function() return false end}
ActorManager35E={getDefenseValue=function(_,_,r) comparisons=comparisons+1; r.nDefenseVal=ac end}
OptionsManager={isOption=function() return false end,getOption=function(k) if k=="PF1AD_MODE" then return "always" end end}
ActionCore={isActionText=function() return false end}
ActionAttackCore={decodeRollData=noop}
ActionDamageD20={getRoll=function() return {sType="damage",sDesc="Blade damage",aDice={}} end}
CharManager={getWeaponDamageRollStructures=function() return source,{clauses={{}}} end}
DataCommon={isPFRPG=function() return Session.RulesetName=="PFRPG" end}
ChatManager={sendMessage=noop}
OOBManager={registerOOBMsgHandler=noop}
Comm={registerSlashHandler=function(k,f) commands[k]=f end,addChatMessage=function(msg) print(msg.text) end,
    deliverChatMessage=function(msg) chat=chat+1 end}
GameManager={isAction=function() return true end,callMultiKeyFunctionPreLayered=noop,callMultiKeyFunctionPostLayered=noop,
    addEventFunction=function(k,fn) events[k]=events[k] or {}; table.insert(events[k],fn) end,
    callEventFunctions=function(k,...) for _,fn in ipairs(events[k] or {}) do fn(...) end end}
ActionsPerformManager={notifyActionRollCompleted=function() completed=completed+1 end}
Utility={getDiceTotal=function(d) return d[1].result end}
Interface={findWindow=function(k) return dialogs[k] end,getString=function(k) return k end}
DialogManager={openDialog=function(k,data)
    assert(not dialogs[k])
    if k=="pf1tr_prompt" then dialogs[k]={data=data,dismiss=function() dialogs[k]=nil end}; return end
    assert(k=="pf1tr_manual")
    local w=loadScript("testDialog",root.."campaign/manual")
    dialogs[k]=w
    w.data=data
    w.close=function() dialogs[k]=nil; w.onClose() end
    for name in ("heading subject summary hint start skip proceed success failure hit miss"):gmatch("%w+") do
        local c={}
        c.setValue=function(v) c.text=v end
        c.setVisible=function(v) c.visible=v end
        c.setTooltipText=noop
        w[name]=c
    end
    w.setData(data)
end}
if native then
    loadScript("ActionsManager",native.."/CoreRPG/scripts/manager_actions")
    loadScript("ActionAttack",native.."/3.5E/scripts/manager_action_attack")
else
    local handlers={}
    ActionsManager={getResultHandler=function(k) return handlers[k] end,
        registerResultHandler=function(k,f) handlers[k]=f end,
        handleResolution=function(r,s,targets)
            r.nTotal=r.nMod+r.aDice[1].result
            ActionsManager.resolveAction(s,targets[1],r)
        end,
        resolveAction=function(s,t,r) handlers[r.sType](s,t,r); ActionsPerformManager.notifyActionRollCompleted() end}
    ActionAttack={onAttack=function(s,t,r)
        ActorManager35E.getDefenseValue(s,t,r)
        r.sResult=r.nTotal>=ac and "hit" or "miss"
        r.aMessages={"["..r.sResult:upper().."]"}
        ActionAttack.onAttackResolve(s,t,r,{text=r.sDesc})
        ActionAttack.onPostAttackResolve(s,t,r)
        GameManager.callEventFunctions("onAttackPostResolve",s,t,r)
    end,onPostAttackResolve=noop,
    handleApplyAoO=function(msg) local n=node(msg.sSourceNode); n.aoo=n.aoo+1 end}
end
ActionsManager.createActionMessage=function(_,r) return {text=r.sDesc} end
ActionsManager.actionDirect=function(actor,kind,rolls,targets)
    assert(actor==source and kind=="damage" and targets[1][1]==defender)
    damage=damage+1
end
ActionsManager.roll=function() throws=throws+1 end
ActionAttack.getRoll=noop
ActionAttack.applyAttack=noop
ActionAttack.onAttackResolve=function(s,t,r,msg)
    Comm.deliverChatMessage(msg)
    ActionAttack.applyAttack(s,t,r)
end
ActionsManager.registerResultHandler("attack",ActionAttack.onAttack)
TRNative.onInit()
for name,suffix in pairs({PF1AutoDamage="",PF1AutoDamageData="_data",PF1AutoDamageRecords="_records",
    PF1AutoDamageCasts="_cast",PF1AutoDamageAfter="_after",PF1AutoDamageRoll="_roll"}) do
    loadScript(name,"extensions/PF1-Auto-Damage/src/scripts/manager_auto_damage"..suffix)
end
PF1AutoDamage.onTabletopInit()
assert(PF1AutoDamage.enabled())
TRRecords.install=noop
local applied=0
ActionHealthD20={apply=function() applied=applied+1 end}
local function incoming(msg)
    ActionHealthD20.apply(source,defender,msg.roll)
end
if native then
    local damageCore=loadScript("testIncoming",native.."/CoreRPG/scripts/manager_action_damage_d20")
    UtilityManager={decodeRollFromOOB=function(msg) return msg.roll end}
    incoming=damageCore.handleApplyDamage
end
TRManager.onTabletopInit()
local api=PF1TR.api
local guard={id="guard",owner=defender.id,event="attack",phase="before",enabled=true,
    costs={aoo=1},name="Guard",mode="none"}
local function attack()
    local r={sType="attack",sDesc="Blade [PF1AD W "..blade.id.."]",nMod=10,aDice={{type="d20",result=14}}}
    ActionsManager.roll(source,{defender},r,true)
    assert(not dialogs.pf1tr_prompt)
    ActionsManager.handleResolution(r,source,{defender})
    return r
end
local function answer(id,yes)
    local p=assert(dialogs.pf1tr_prompt).data
    assert(p.summary:find("Action paused") and p.rows[1].id==id)
    assert(TRPrompt.choose(p,{[id]=yes},false))
    assert(not TRPrompt.choose(p,{[id]=yes},false))
    return p.id
end
for _,name in ipairs({"PFRPG","3.5E"}) do
    Session.RulesetName=name
    defender.aoo=0
    -- Simulate a player sending damage to the host. Only the local
    -- evaluator can grant a prompt, even if the roll claims the opposite.
    local allow=false
    PF1StatEffects={API_VERSION=1,evaluateCondition=function(s,ctx)
        assert(Session.IsHost and s=="[SOURCE.HD] > [OWNER.HD]" and ctx.OWNER==defender
            and ctx.SOURCE==source and ctx.TARGET==defender)
        return allow
    end}
    api.register({id="shield",name="Shield",event="damage",phase="apply",owner=defender.id,
        enabled=true,target="self",conditions={{kind="powerwords",value="[SOURCE.HD] > [OWNER.HD]"}}})
    local function damageMessage()
        incoming({sSourceNode=source.id,sTargetNode=defender.id,
            roll={sType="damage",nTotal=8,conditionResults={powerwords=not allow}}})
    end
    local initial=applied
    damageMessage()
    assert(applied==initial+1 and not next(dialogs))
    allow=true
    damageMessage()
    assert(applied==initial+1)
    answer("shield",false)
    assert(applied==initial+2 and not next(api.pending()))
    api.remove("shield")
    PF1StatEffects=nil
    api.register(guard)
    local c,m,d,n,h=chat,comparisons,damage,completed,throws
    local roll=attack()
    local context=PF1AutoDamageData.contextOf(roll.sPF1ADData)
    assert(PF1AutoDamageData.isActive(context))
    assert(roll.nTotal==24 and not roll.sResult and throws==h+1 and comparisons==m)
    assert(chat==c and damage==d and completed==n and defender.aoo==0)
    local summary=dialogs.pf1tr_prompt.data.summary
    assert(not summary:find("total") and not summary:find("HIT") and not summary:find("MISS"))
    local id=answer("guard",true)
    local w=assert(dialogs.pf1tr_manual)
    assert(w.proceed.visible and not w.start.visible and not w.hit.visible and w.hint.text:find("1 AoO spent"))
    assert(defender.aoo==1 and comparisons==m and chat==c and damage==d and completed==n)
    assert(not api.has("attack","before"))
    commands.trbegin(nil,id)
    assert(defender.aoo==1)
    w.submit("unchanged")
    assert(roll.sResult=="hit" and chat==c+1 and damage==d+1 and completed==n+1 and comparisons==m+1)
    assert(not PF1AutoDamageData.isActive(context) and not next(dialogs) and not next(api.pending()))
    assert(not TRManager.manualAction(id,w.data.key,"unchanged"))
    defender.aoo=0
    api.refreshOwner(defender.id)
    attack()
    answer("guard",false)
    assert(defender.aoo==0 and chat==c+2 and damage==d+2 and not next(dialogs))
    -- A manual AC change takes effect during native comparison.
    local changed=attack()
    answer("guard",true)
    ac=25
    dialogs.pf1tr_manual.submit("unchanged")
    assert(changed.sResult=="miss" and damage==d+2 and chat==c+3)
    ac=20
    defender.aoo=0
    api.refreshOwner(defender.id)
    api.register({id="parry",owner=defender.id,event="attack",phase="preliminary",enabled=true,
        name="Parry",mode="conditional",pass="miss",outcome="hit"})
    local both=attack()
    local action=both.sTRAction
    answer("guard",true)
    dialogs.pf1tr_manual.submit("unchanged")
    assert(both.sTRAction==action and comparisons==m+4 and chat==c+3 and damage==d+2)
    answer("parry",true)
    assert(dialogs.pf1tr_manual.success.visible and not dialogs.pf1tr_manual.miss.visible)
    dialogs.pf1tr_manual.submit("success")
    assert(both.sResult=="miss" and damage==d+2 and chat==c+4 and comparisons==m+4 and completed==n+4)
    api.remove("parry")
    defender.aoo=0
    guard.auto=true
    api.register(guard)
    attack()
    assert(dialogs.pf1tr_manual.start.visible and defender.aoo==0)
    dialogs.pf1tr_manual.close()
    assert(not next(api.pending()) and defender.aoo==0 and damage==d+3)
    attack()
    dialogs.pf1tr_manual.submit("start")
    assert(defender.aoo==1 and dialogs.pf1tr_manual.proceed.visible)
    dialogs.pf1tr_manual.close()
    assert(not next(dialogs) and defender.aoo==1 and damage==d+4)
    guard.auto=false
    api.remove("guard")
end
-- A provider resolves only its own weapon. The ordinary preliminary
-- queue runs even with no standalone reactions, before native publication.
local linked=source.id..".pf1tr.trx_ad_bite"
local serial,waiting=0,nil
assert(TRExternal.register("ad",{
    bind=noop,check=function() return true end,
    attack=function(s,t,roll)
        assert(s==source and t==defender and roll.sDesc:find(blade.id,1,true))
        serial=serial+1
        return {origin=blade.id,action="attack"..serial,links={"bite"}}
    end,
    dispatch=function(x,b,begin,done)
        assert(x.origin==blade.id and b.target==defender.id and b.result=="hit" and begin())
        waiting=done
    end}))
api.register({id=linked,owner=source.id,event="attack",phase="preliminary",enabled=true,
    source="self",destination="target",outcome="hit",mode="none",link="",auto=true,committed=true,
    external={owner=source.id,provider="ad",origin=blade.id,stage="hit",linkId="bite"}})
local c,m=chat,comparisons
attack()
assert(waiting and chat==c and comparisons==m+1)
assert(waiting() and not waiting() and chat==c+1 and comparisons==m+1)
waiting=nil
api.register({id="deflect",owner=defender.id,event="attack",phase="preliminary",enabled=true,
    name="Deflect",priority=20,outcome="hit",mode="conditional",pass="miss"})
attack()
answer("deflect",true)
dialogs.pf1tr_manual.submit("success")
assert(not waiting and chat==c+2 and not next(api.pending()))
api.remove("deflect")
api.remove(linked)
TRExternal.unregister("ad")
print("Host attack pause, CT AoO, manual UI, comparison, completion and Auto Damage passed")

-- Drive the merged geometry provider with a synthetic map. The enemy's
-- new anchor is out of reach by the time the movement listener is called.
local geometry="extensions/PF1-Map-Geometry-Manager/src/scripts/"
for name,file in pairs({MGGrid="grid",MGCover="cover",MGRegistry="registry",MGTravel="travel",PF1MapGeometry="api"}) do
    loadScript(name,geometry..file)
end
TRSpace.sync()
local map=MGRegistry.register({id="arena",bounds={left=0,top=0,right=30,bottom=30}})
local function put(actor,x,size,faction)
    return MGRegistry.put({id=actor.id,token=actor.id,map=map.id,x=x,y=8,size=size,faction=faction,base=5},0)
end
local pc=put(defender,5,1,"friend")
put(source,6,2,"foe")
defender.aoo=0
local leave=api.register({id="leave",owner=defender.id,name="Opportunity",event="movement",phase="leave",
    range="reach",endpoint="source",enabled=true,costs={aoo=1}})
assert(pc.registrations["pf1tr.leave"] and PF1MapGeometry.measure(map.id,defender.id,source.id,"distance")==5)
put(source,7,2,"foe")
assert(PF1MapGeometry.measure(map.id,defender.id,source.id,"distance")==10)
local p=assert(dialogs.pf1tr_prompt).data
assert(p.summary:find("Action continues") and p.rows[1].id=="leave")
assert(TRPrompt.choose(p,{leave=true},false))
assert(defender.aoo==1 and not pc.registrations["pf1tr.leave"])
dialogs.pf1tr_manual.submit("unchanged")
defender.aoo=0
api.refreshOwner(defender.id)
assert(pc.registrations["pf1tr.leave"])
put(source,6,2,"foe")
assert(not next(dialogs))
put(source,7,2,"foe")
p=assert(dialogs.pf1tr_prompt).data
assert(TRPrompt.choose(p,{},false) and defender.aoo==0)
put(source,11,2,"foe")
assert(not next(dialogs))
print("Geometry departure, large footprint, active reach, AoO, reset and decline passed")

-- Committed drags on a 5 ft grid. The mover can screen its own
-- departure square when it steps toward the defender.
local function placeMover(feet,y)
    MGRegistry.put({id=source.id,token=source.id,map=map.id,x=5+feet/5,y=y or 8,size=1,
        faction="foe",base=5,z=0},0)
end
MGRegistry.put({id=defender.id,token=defender.id,map=map.id,x=5,y=8,size=1,
    faction="friend",base=15,z=0,config={enabled=true,active=1,{minimum=10},{}}},0)
local function departure(from,to,expected,y)
    MGRegistry.remove(source.id)
    placeMover(from)
    assert(not next(dialogs))
    placeMover(to,y)
    assert((dialogs.pf1tr_prompt~=nil)==expected,("%d -> %d ft"):format(from,to))
    if expected then assert(TRPrompt.choose(dialogs.pf1tr_prompt.data,{},false)) end
    assert(not next(dialogs) and defender.aoo==0)
end
departure(10,5,true)
departure(10,15,true)
departure(15,20,true)
departure(5,10,false)
departure(5,5,false,9) -- adjacent to diagonal, both inside minimum
-- A different intervening creature still provides cover.
MGRegistry.put({id="screen",token="screen",map=map.id,x=6,y=8,size=1,faction="foe",base=5,z=0},0)
departure(15,10,false)
MGRegistry.remove("screen")
put(defender,5,1,"friend")
print("Active reach 10-15 ft: inward, outward, exit, entry and dead zone passed")

-- Movement driven by the Geometry executor pauses before the write.
MGNative={commitStep=function(a,to) put(source,to.x,a.size,"foe"); return true end}
-- Geometry 0.4+ relocates teleports outside the physical step path.
function MGNative.teleportBatch(m,rows)
    assert(#rows==1 and rows[1].id==source.id)
    MGRegistry.relocate(m,{[source.id]=rows[1].requested})
    return true
end
local function travel(kind)
    put(source,6,2,"foe")
    local id,state=PF1MapGeometry.executeMovement(source.id,{MGGrid.point(6,8,2),MGGrid.point(7,8,2)},{type=kind})
    assert(id,state)
    return state
end
local state=travel("normal")
assert(state.status=="suspended" and PF1MapGeometry.getActor(source.id).x==6)
answer("leave",false)
assert(state.status=="completed" and not next(dialogs) and defender.aoo==0)
assert(travel("step").status=="completed" and not next(dialogs))
assert(travel("teleport").status=="completed" and not next(dialogs))
assert(PF1MapGeometry.getActor(source.id).x==7)
state=travel("normal")
assert(PF1MapGeometry.cancelMovement(state.movementID) and not next(dialogs) and not next(api.pending()))
state=travel("normal")
answer("leave",true)
assert(state.status=="suspended" and defender.aoo==1)
ActorHealthManager={isDyingOrDead=function() return true end}
dialogs.pf1tr_manual.submit("unchanged")
assert(state.status=="interrupted" and PF1MapGeometry.getActor(source.id).x==6)
ActorHealthManager=nil
defender.aoo=0
api.refreshOwner(defender.id)
state=travel("normal")
assert(state.status=="suspended")
TRManager.onTabletopClose()
assert(state.status=="cancelled" and not next(dialogs) and not next(api.pending()))
print("Geometry pre-departure, deduplication, step, teleport, cancellation, death and shutdown passed")
