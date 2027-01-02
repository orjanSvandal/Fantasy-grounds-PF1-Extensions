-- Real host registry, State observer, native gates, link dispatch, queue and
-- Power Words. Simulate CT links, a dice engine and native mitigation.
local function script(name, file)
    -- FG hides other script packages until initialization. An absent
    -- field may compare equal to nil while type reports "undefined".
    local loading=true
    local env = setmetatable({}, { __index = function(_, key)
        if loading and (key:match("^PF1") or key:match("^TR")) then return end
        if key=="type" then return function(v) return v==nil and "undefined" or type(v) end end
        if key ~= "ipairs" and key ~= "select" and key ~= "unpack" and key ~= "os"
            and key ~= "require" and key ~= "setmetatable" then return _G[key] end
    end })
    _G[name] = env
    setfenv(assert(loadfile(file)), env)()
    loading=false
    return env
end
local function packageScripts(name)
    local root = "extensions/PF1-" .. name .. "/src/"
    local xml = assert(io.open(root .. "extension.xml"))
    for name, file in xml:read("*a"):gmatch('<script name="(.-)" file="(.-)"') do script(name, root .. file) end
    xml:close()
end
local function noop() end
local ct = "combattracker.list."
local a, b, c = {id=ct.."a",hp=40}, {id=ct.."b",hp=20}, {id=ct.."c",hp=30}
local nodes, handlers, events, commands, changes, messages = {}, {}, {}, {}, {}, {}
for _, actor in ipairs({a,b,c}) do
    nodes[actor.id] = actor
    local id = actor.id .. ".weaponlist.blade"
    nodes[id] = { id=id, name="Blade", properties="keen" }
end
local function path(v) return type(v)=="table" and v.id or v end
local function node(v) return nodes[path(v)] end
local function update(t,k,v)
    t[k] = v
    local onUpdate=changes[ct.."*."..k.."onUpdate"] or noop
    onUpdate({id=t.id.."."..k})
end
local scans, statusReads, effects = 0, 0, {}
DB = {getPath=path, findNode=node, getChild=function(n,k) return node(n)[k] end, getOwner=noop,
    addHandler=function(k,ev,fn) changes[k..ev]=fn end,
    getValue=function(n,k,default) return (node(n) or {})[k] or default end,
    getChildList=function(p) return effects[p] or {} end}
ActorManager = {resolveActor=node, getCTNode=node, getCreatureNode=node, getCTNodeName=path,
    getCreatureNodeName=path, getDisplayName=path, isPC=function() return false end, hasCT=node}
ActorHealthManager = {getHealthStatus=function(v)
    statusReads = statusReads+1
    return node(v).status or "Healthy"
end}
CombatManager = {getCombatantNodes=function() scans=scans+1; return {a,b,c} end, isCTHidden=noop}
EffectManager = {hasCondition=function(v,key) return key=="Prone" and effects[path(v)..".effects"]~=nil end}
TargetingManager = {getFullTargets=function() return {b} end}
Session = {IsHost=true, RulesetName="PFRPG"}
DataCommon = {isPFRPG=function() return Session.RulesetName=="PFRPG" end}
OptionsManager = {getOption=function() return "always" end}
Comm = {registerSlashHandler=function(k,f) commands[k]=f end, deliverChatMessage=noop,
    addChatMessage=function(msg) messages[#messages+1]=msg.text end}
local mail, sent = {}, {}
OOBManager = {registerOOBMsgHandler=function(key,fn) mail[key]=fn end}
Comm.deliverOOBMessage=function(msg,owner) sent[#sent+1]={msg=msg,owner=owner} end
local pause
Interface = {openWindow=function()
    return {loadPause=function(id,_,_,why) pause={id=id,why=why} end, close=function() pause=nil end}
end}
GameManager = {addEventFunction=function(k,fn)
        events[k]=events[k] or {}; table.insert(events[k],fn)
    end, callEventFunctions=function(k,...) for _,fn in ipairs(events[k] or {}) do fn(...) end end,
    hasOption=function(k) return k=="nonlethal" end,
    setRecordFieldValue=function(t,k,_,v) update(t,k,v) end}
local attacks, rolls, writes, packets = {}, 0, 0, {}
ActionsManager = {actionDrop=noop,applyModifiers=noop,getResultHandler=function(k) return handlers[k] end,
    registerResultHandler=function(k,f) handlers[k]=f end,
    actionDirect=function(s,_,rs,targets)
        GameManager.callEventFunctions("onActionPostTargeting",s,targets,rs)
        for _,r in ipairs(rs) do
            if r.sType=="attack" then r.nMod=r.nMod+(targets[1][1].effect or 0) end
            ActionsManager.applyModifiers(s,targets[1][1],r)
            ActionsManager.roll(s,targets[1],r)
        end
    end, roll=function(s,targets,r)
        if r.sType=="attack" then attacks[#attacks+1]={source=s,target=targets[1],roll=r}
        else rolls=rolls+1 end
        for _,target in ipairs(targets) do ActionsManager.resolveAction(s,target,r) end
    end, resolveAction=function(s,t,r) handlers[r.sType](s,t,r) end}
CharManager = {getWeaponAttackRollStructures=function(n) return a,{label=n.name,cm=n.type==2,range=n.type==1 and "R" or "M",stat=n.stat,crit=n.critatkrange} end,
    getWeaponDamageRollStructures=function(n) return a,{label=n.name,range=n.type==1 and "R" or "M",clauses={{}}} end}
ActionCore = {isActionText=noop}
ActionAttack = {getRoll=function(_,act)
    return {sType=act.cm and "grapple" or "attack",sDesc=act.label,sRange=act.range,nMod=act.modifier or 0,nCrit=act.crit,order=act.order,nTotal=25,aDice={{type="d20",result=17}}}
end}
ActionAttack.handleApplyAoO=function(msg) node(msg.sSourceNode).aoo=node(msg.sSourceNode).aoo+1 end
local removed=0
ActionAttack.onAttackResolve=function(s,t,r)
    if r.sResult=="miss" and not r.sDesc:find("[FULL]",1,true) then removed=removed+1 end
end
local maneuverRoll,nativeGrapple,testComparison
handlers.grapple=function(s,t,r)
    maneuverRoll=r
    if nativeGrapple then r.nTotal=r.nMod+12; return nativeGrapple(s,t,r) end
    r.nDefenseVal=t.cmd
    r.sResult=r.nTotal>=t.cmd and "hit" or "miss"
end
handlers.attack=function(s,t,r)
    if t.miss then
        r.sResult="miss"
        return ActionAttack.onAttackResolve(s,t,r)
    end
    r.sResult=r.sDesc:match("^Bite") and "crit" or "hit"
    if testComparison then ActionAttack.onAttackResolve(s,t,r,{text="Test"}) end
    if t.threat then
        r.bCritThreat=true
        ActionsManager.roll(s,{t},{sType="critconfirm",sDesc="Confirmation",nMod=r.nMod,nTotal=40,aDice={{result=17}}})
    end
end
handlers.critconfirm=function(_,t,r) r.sResult=t.failedConfirm and "miss" or "crit" end
CombatManager2={parseAttackLine=function(_,line)
    if line=="pair" then
        return {{label="Claw",range="M",modifier="+18/+13"},{label="Spit",range="R",modifier="+9/+4"}},
            {{label="Claw",range="M",clauses={{}}},{label="Spit",range="R",clauses={{}}}},{{1,2}}
    end
    return {{label="Claw",range="M",modifier="+18/+13"}},{{label="Claw damage",clauses={{}}}},{{1}}
end}
ActionDamageD20 = {getRoll=function(_,act)
    return {sType="damage",clauses=act.clauses,sDesc=act.label,bSpell=act.bSpell,sRange=act.range,nTotal=12,nMod=4,aDice={{type="d8",result=8}}}
end, notifyApplyDamage=function(s,t,r)
    packets[#packets+1]={source=s,target=t,roll=r}
end}
handlers.effect=noop
handlers.cast=noop
SpellManager={onSpellAction=function(_,node)
    assert(node.type=="cast")
    ActionsManager.actionDirect(a,"cast",{{sType="cast",sDesc="Spell",aDice={}},
        {sType="castsave",sDesc="[FORT DC 17]",aDice={}}},{{b}})
end}
ActionEffect={getRoll=function(_,data) return {sType="effect",sDesc=data.label,aDice={},nMod=0} end}
handlers.damage=function(s,t,r) ActionDamageD20.notifyApplyDamage(s,t,r) end
local function setter(t,r,data)
    local hp=data.tHealth.hp
    update(t,"wounds",hp.nWounds)
    update(t,"hptemp",hp.nTemp)
    update(t,"nonlethal",hp.nNonlethal)
end
local native=os.getenv("FG_NATIVE")
if native then setter=script("HealthReference",native.."/CoreRPG/scripts/manager_action_health_d20.lua").applySetHealthDefault end
ActionHealthD20 = {onPostApplyResolve=noop,applySetHealth=function(t,r,data)
    if r.status then t.status=r.status end
    setter(t,r,data)
end, apply=function(s,t,r)
    writes=writes+1
    local temp,wounds,nl=t.hptemp or 0,t.wounds or 0,t.nonlethal or 0
    local damage = r.nTotal
    if r.sType=="heal" then wounds=math.max(0,wounds-damage)
    else
        damage=math.max(0,damage-(t.dr or 0))
        local lethal=damage-(r.nl or 0)
        r.tResults={fire={nBase=r.nTotal-(r.nl or 0),nTotal=lethal,nResist=t.dr},
            nonlethal={nTotal=r.nl or 0}}
        damage=math.max(0,lethal-temp)
        temp,wounds,nl=math.max(0,temp-lethal),wounds+damage,nl+(r.nl or 0)
    end
    ActionHealthD20.applySetHealth(t,r,{sType=r.sType,nAdjustedDamage=damage,nNonlethalDamage=r.nl,
        tHealth={hp={nWounds=wounds,nTemp=temp,nNonlethal=nl}}})
    ActionHealthD20.onPostApplyResolve(s,t,r,{sType=r.sType,nAdjustedDamage=damage,tDamageTypes={piercing=damage}})
    if r.fail then error("post-set failure") end
    if r.effect then
        local list=t.id..".effects"
        local id=list..".prone"
        nodes[id]={id=id,label="Prone",isactive=1}
        effects[list]=r.effect=="add" and {nodes[id]} or nil
        changes[ct.."*.effectsonChildDeleted"]({id=list})
    end
    if r.sType=="damage" then GameManager.callEventFunctions("onDamagePostResolve",s,t,r) end
    if r.heal then ActionHealthD20.apply(nil,t,{sType="heal",nTotal=r.heal,sDesc="[HEAL]"}) end
end}
if native then
    ActionHealthD20.applyGetType=HealthReference.applyGetType
    ActionHealthD20.applyDecodeDamage=HealthReference.applyDecodeDamage
end
local function receive()
    local p=assert(table.remove(packets,1),table.concat(messages," / "))
    ActionHealthD20.apply(p.source,p.target,p.roll)
    return p
end
packageScripts("Auto-Damage")
packageScripts("Trigger-Reaction-Manager")
packageScripts("Power-Words")
ActionAttack.onAttack=handlers.attack
ActionAttack.onPostAttackResolve=noop
TRNative.onInit()
local ad,d,pw=PF1AutoDamage,PF1AutoDamageData,PF1StatEffects
PF1AutoDamageCasts.onTabletopInit()
ad.onTabletopInit()
local function step(label,range)
    return {label=label, attack={label=label,range=range},damage={label=label,clauses={{}}}}
end
local bite,bow=step("Bite","M"),step("Bow","R")
local function full() ad.runRoutine(a,{steps={bite,bow}}) end
local complete=0
local function single()
    return assert(ad.executeNPCStep(a,b,bite,false,function(_,problem) assert(not problem,problem); complete=complete+1 end))
end
local proof
assert(ad.executeNPCStep(a,b,bite,false,function(_,problem,v)
    assert(not problem and v.injury.status=="injury")
    proof=v.injury
    assert(ad.verifyInjury(proof).target==b.id)
    complete=complete+1
end))
receive()
assert(proof and not ad.verifyInjury(proof))
assert(ad.classifyInjury({sType="damage",nAdjustedDamage=0})=="blocked")
assert(ad.classifyInjury({sType="damage",nAdjustedDamage=4,tDamageTypes={fire=4}})=="unrelated")
assert(ad.classifyInjury({sType="damage",nAdjustedDamage=4,tDamageTypes={fire=4,piercing=0}})=="ambiguous")
assert(complete==1 and writes==1 and not next(packets))
TRRecords.install,TRPrompt.install,TRPrompt.close=noop,noop,noop
TRRecords.live=function() return true end
TRRecords.ct=path
TRRecords.relation=function(owner,id) return (owner==id or owner=="charsheet.alice" and id==a.id) and "self" or "enemy" end
TRRecords.count=function() return 0 end
local spent=0
TRRecords.spend=function() spent=spent+1 end
TRPrompt.user=function() return "Ada" end
local prompt
TRPrompt.offer=function(e,p) prompt={e=e,p=p} end
TRManager.onTabletopInit()
local api=PF1TR.api
local st=api.state
assert(api.conditions.powerwords_state and api.conditions.powerwords_state.available==nil)
local function add(id,phase,event,category,property)
    return api.register({id=id,owner=a.id,enabled=true,event=event or "state",phase=phase,
        category=category or "health",property=property,captureOwnerHealth=true})
end
local function current(kind,phase)
    assert(prompt and not prompt.e.finished and prompt.e.event==kind and prompt.e.phase==phase,table.concat(messages," / "))
    return prompt.e.id
end
local function decline()
    local old=prompt
    assert(api.declinePlayers()==1)
    assert(not api.answer(old.e.id,old.p.key,"Ada",{}))
end
local function check(id,expression)
    local passed,why=pw.evaluateCondition(expression,nil,id)
    assert(passed,why or expression)
end
local function reset()
    assert(not next(api.pending()) and #packets==0,table.concat(messages," / "))
    st.suppress(function()
        b.status,b.dr=nil,nil
        update(b,"wounds",15); update(b,"hptemp",2); update(b,"nonlethal",0)
    end)
end
local children=DB.getChildList
local function savedRows()
    DB.getName=function(n) return n.id:match("[^.]+$") end
    DB.setValue=function(n,k,_,v) node(n)[k]=v end
    DB.getChildList=function(n,k) return k and (node(path(n).."."..k) or {}).items or children(n) end
    DB.createChild=function(n,k)
        n.items=n.items or {}
        local id=n.id.."."..(k or "id-"..(#n.items+1))
        if not nodes[id] then
            nodes[id]={id=id}
            table.insert(n.items,nodes[id])
        end
        return nodes[id]
    end
end
local n=api.stats.published
single()
receive()
assert(complete==2 and scans==0 and statusReads==0 and api.stats.published==n)
print("Standalone and cold State path passed under restricted Lua")
do
    -- Use the real Minion component adapter and the public NPC execution path.
    local feats=script("MCMFeats","extensions/PF1-Minion-Combat-Manager/src/scripts/feats.lua")
    local npc={bab=16,effects=""}
    local function checkNote(roll,label,amount)
        local text=roll.sDesc
        assert(text:find("["..label..": "..amount.."]",1,true),text)
        local _,count=text:gsub("%["..label..":","")
        assert(count==1,text)
    end
    for i,row in ipairs({{1.5,15,20},{1,10,15},{.5,5,10},{1.5,15,20},{1,10,18,"ranged"}}) do
        reset()
        local mode=row[4] or "melee"
        local ranged=mode=="ranged"
        local key=ranged and "deadlyAim" or "powerAttack"
        local tag=ranged and "DA" or "PA"
        local part=step("Bite",ranged and "R" or "M")
        part.attack.modifier=row[3]
        part.damage.statmult=row[1]
        part.damage.clauses[1].modifier=4
        local ref={profiles={{type=mode}},steps={part}}
        -- One effect covers -5 and +5. Only the remainder goes in the clause.
        local facts={[key]=true,represented={[key]={attack=-5,damage=5}},haste=i==4}
        feats.apply(npc,{},ref,1,{}, {},{offense=facts})
        assert(part.attack.modifier==row[3]+(i==4 and 1 or 0))
        assert(part.damage.clauses[1].modifier+5==4+row[2])
        b.effect=-5
        assert(ad.executeNPCStep(a,b,part,i~=5,function(_,err,result) assert(not err,err); assert(result.hit and result.critical and result.damageApplied and ad.npcVerdictVersion()==1) end))
        b.effect=nil
        local attack=table.remove(attacks).roll
        local damage=receive().roll
        assert(attack.nMod==part.attack.modifier-5)
        assert(damage.bCritical and damage.clauses[1].modifier==4+row[2]-5)
        ad.annotateNPC(attack,part.offense)
        ad.annotateNPC(damage,part.offense)
        checkNote(attack,tag,"-5")
        checkNote(damage,tag,"+"..row[2])
    end
    local delta,offense=feats.maneuver(npc,{}, {offense={powerAttack=true,represented={powerAttack={attack=-5}}}})
    local cmb={sType="grapple",sDesc="Trip",nMod=17+delta}
    ad.annotateNPC(cmb,offense)
    assert(cmb.nMod==17)
    checkNote(cmb,"PA","-5")
    local combined=PF1AutoDamageMechanics.evaluate({ruleset="PFRPG",facts={powerAttack=true},
        attack={mode="melee",powerAttackMultiplier=1.5},actor={bab=16,bonuses={powerAttack={attackExtra=5,scaled=2,flat=1}}}})
    local roll={sType="attack",sDesc="Plain"}
    ad.annotateNPC(roll,{powerAttack={active=false,attack=-5}})
    assert(roll.sDesc=="Plain")
    ad.annotateNPC(roll,combined.mechanics)
    checkNote(roll,"PA","+0")
    roll={sType="damage",sDesc="Damage"}
    ad.annotateNPC(roll,combined.mechanics)
    checkNote(roll,"PA","+19")
    print("NPC PA, DA, CMB, iterative, Haste, critical and represented modifier annotations passed")
end
do
    -- Simulate the per-target attack stamps, then run Geo's real handoff and
    -- damage modifier on the rolling peer, including a repeated modifier pass.
    local prior,rules,modify,opt,open=attacks,Session.RulesetName,ActionsManager.applyModifiers,OptionsManager.getOption,Interface.openWindow
    attacks,Session.RulesetName={},"PFRPG"
    local root="extensions/PF1-Map-Geometry-Manager/src/scripts/"
    local geo=script("MGAttack",root.."attack.lua")
    geo.MGWeapons=script("GeoWeapons",root.."weapons.lua")
    geo.MGStartup={usesD20Bindings=function() return true end}
    geo.OptionsManager={registerOptionData=noop}
    geo.MGAttackClient={install=noop}
    local hooks={attack=noop,damage=function() end}
    geo.ActionsManager={getModHandler=function(k) return hooks[k] end,registerModHandler=function(k,v) hooks[k]=v end}
    geo.onTabletopInit()
    local crit,links,link=nil,{},geo.linkDamage
    if native then
        crit=setmetatable({UtilityManager={copyDeep=PF1AutoDamageRecords.copy},DiceRollManager={addDamageDice=noop}},{__index=_G})
        setfenv(assert(loadfile(native.."/CoreRPG/scripts/manager_action_damage_d20.lua")),crit)()
    end
    geo.linkDamage=function(s,t,r,dmg,bases)
        links[#links+1]={s,t,r,dmg}
        return link(s,t,r,dmg,bases)
    end
    ActionsManager.applyModifiers=function(s,t,r,...)
        if r.sType=="attack" then
            r.sMGPBSSource,r.sMGPBSTarget=s.id,t.id
            r.sMGPBSLink=t==b and r.nMod>=0 and "yes" or "no"
        elseif r.sType=="damage" then
            hooks.damage(s,t,r)
            hooks.damage(s,t,r)
            if crit then crit.applyModCritical35E(s,t,r) end
        end
        return modify(s,t,r,...)
    end
    local function arrow(mod)
        local part=step("Bow","R")
        part.attack.modifier=mod
        part.damage.range="R"
        part.damage.clauses={{modifier=4,dmgtype="piercing",mult=3,dice={}}}
        return part
    end
    local function checkArrow(i,t,bonus)
        assert(#links==i)
        local p=receive()
        local r,l=p.roll,links[i]
        assert(l[1]==a and l[2]==t and l[3]==attacks[i].roll and l[4].sMGPBSLink==r.sMGPBSLink)
        assert(p.target==t and r.clauses[1].modifier==4+bonus)
        assert(r.nMod==(4+bonus)*(crit and r.bCritical and 3 or 1))
        local _,count=r.sDesc:gsub("%[Point%-Blank Shot %+1%]","")
        assert(count==bonus)
        return r
    end
    local id
    OptionsManager.getOption=function() return "ask" end
    Interface.openWindow=function() return {loadHit=function(key) id=key end,close=noop} end
    b.threat=true
    assert(ad.executeNPCStep(a,b,arrow(0),false,noop))
    b.threat=nil
    assert(ad.executeNPCStep(a,c,arrow(0),false,noop))
    assert(id and not next(packets) and #attacks==2)
    ad.answer(id,true)
    assert(checkArrow(1,b,1).bCritical)
    ad.answer(id,true)
    checkArrow(2,c,0)
    OptionsManager.getOption,Interface.openWindow=opt,open
    reset()
    ad.runRoutine(a,{steps={arrow(0),arrow(-5)}})
    checkArrow(3,b,1)
    checkArrow(4,b,0)
    assert(ad.npcReady() and not next(packets))
    -- Manual sheet and tracker use the native parser/getRoll pairing. The
    -- drag decoder transports only the marker, never the Lua action table.
    local function manual()
        local lines,damage=CombatManager2.parseAttackLine(a,"pair")
        local shot=lines[2]
        shot.modifier=9
        damage[2].clauses=arrow(9).damage.clauses
        return ActionAttack.getRoll(a,shot)
    end
    local oldDecode=ActionsManager.decodeActionFromDrag
    for _,drag in ipairs({false,true}) do
        for size=1,2 do
            reset()
            local group={manual()}
            if size==2 then group[2]=manual() end
            local first=#links
            if drag then
                ActionsManager.decodeActionFromDrag=function() return c,group end
                assert(ActionsManager.actionDrop({getType=function() return "attack" end},b))
            else
                ActionsManager.actionDirect(a,"attack",group,{{b}})
            end
            for i=1,size do checkArrow(first+i,b,1) end
        end
    end
    ActionsManager.decodeActionFromDrag=oldDecode
    reset()
    local shot=arrow(9)
    shot.damage.clauses[1].modifier=10
    shot.damage.clauses[2]={modifier=2,dice={},mult=1,dmgtype="piercing,precision"}
    shot.offense={deadlyAim={active=true,damage=6,attack=-3,representedDamage=0}}
    shot.extraDamage={{application="separate",critical=false}}
    local apps=assert(PF1AutoDamageMechanics.damageApplications(shot))
    assert(#apps==2 and #apps[1].damage.clauses==2 and #apps[2].damage.clauses==1)
    apps[2].damage.clauses[1].modifier=99
    local done,verdict,start=0,nil,#attacks
    local function finish(_,why,v)
        assert(not why,why)
        done,verdict=done+1,v
    end
    b.threat,b.dr=true,3
    assert(ad.executeNPCStep(a,b,shot,true,finish))
    local primary=receive().roll
    assert(primary.bCritical and primary.clauses[1].modifier==11 and primary.sDesc:find("[DA: +6]",1,true))
    assert(primary.clauses[#primary.clauses].dmgtype:find("precision") and done==0)
    local follow=receive().roll
    assert(#follow.clauses==1 and follow.clauses[1].modifier==11 and not follow.bCritical)
    assert(follow.sDesc:find("[DA: +6]",1,true) and #attacks==start+1 and #packets==0)
    assert(done==1 and verdict.hit and verdict.critical and verdict.damageApplied and b.wounds==31)
    b.threat,b.miss=nil,true
    assert(ad.executeNPCStep(a,b,shot,true,finish))
    assert(done==2 and not verdict.hit and not next(packets))
    b.miss=nil
    reset()
    shot.extraDamage={{application="combined"},{application="combined",critical=true},
        {damage={label="Poison",range="R",clauses={{modifier=3,dmgtype="poison",mult=1}}}}}
    b.threat=true
    assert(ad.executeNPCStep(a,b,shot,true,finish))
    local multi=receive().roll
    assert(multi.sDesc:find("[Point-Blank Shot +3]",1,true) and multi.sDesc:find("[DA: +18]",1,true))
    assert(multi.clauses[1].modifier==11 and multi.clauses[#multi.clauses-1].modifier==11)
    assert(#multi.clauses==(crit and 6 or 4) and done==2)
    local rider=receive().roll
    assert(not rider.sMGPBSApplied and rider.clauses[1].modifier==3 and done==3)
    b.threat=nil
    print("Manual NPC native profile, drop, multi-attack, two arrows, independent DR, combined clauses and rider passed")
    attacks,Session.RulesetName,ActionsManager.applyModifiers=prior,rules,modify
    MGAttack,GeoWeapons,c.wounds,c.hptemp,c.nonlethal=nil,nil,nil,nil,nil
    print("Geo delayed target-specific Point-Blank Shot, confirmed critical and iterative attacks passed")
end
do
    local old,prior,missed=PF1ResourceManager,attacks,removed
    attacks={}
    local epoch,calls,completed,follow=1,{},0,0
    local last,problem,settle,mode
    local rm={API_VERSION=2,hasCapability=function() return true end,getDrainEpoch=function() return epoch end}
    PF1ResourceManager=rm
    rm.resolveImmediate=function(_,fn) follow=follow+1; fn({ok=true}); return {ok=true} end
    rm.newActionId=ad.nextId
    rm.applyNegativeLevels=function(q,cb)
        calls[#calls+1]=q
        local id="receipt:"..q.deliveryId
        local result={ok=true,status="applied",receiptId=id,deliveryId=q.deliveryId,attackId=q.attackId,contextId=q.contextId}
        settle=function() cb(result) end
        if mode=="rejected" then return {ok=false,reason="invalid"} end
        if mode=="duplicate" then return {ok=true,duplicate=true,receiptId=id,result=result} end
        if mode=="pending" then return {ok=true,duplicate=true,receiptId=id} end
        if mode=="inline" then result.status="immune"; settle(); settle() end
        return {ok=true,receiptId=id}
    end
    local touch=step("Touch","M")
    touch.damage=nil
    touch.energyDrain={levels=2,dc=21,criticalMultiplier=2}
    touch.riders={{value="energyDrain"},{value="instant",name="Next"},{value="energyDrain"}}
    local function run(part,target)
        reset()
        last,problem=nil,nil
        return assert(ad.executeNPCStep(a,target or b,part,false,function(_,why,v)
            completed=completed+1; last,problem=v,why
        end))
    end
    b.miss=true; run(touch); b.miss=nil
    assert(#calls==0 and completed==1 and not last.hit)
    add("drainGate","before","attack")
    local id=run(touch)
    assert(#calls==0 and current("attack","before"))
    decline(); api.remove("drainGate")
    local q=assert(calls[1])
    assert(q.contextId==id and q.source==a.id and q.target==b.id and q.epoch==epoch and q.verdict.hit)
    assert(q.profile.levels==2 and q.profile.dc==21 and q.profile.save=="fortitude" and q.profile.delay.amount==24)
    assert(not next(packets) and follow==0 and completed==1 and d.isActive(id))
    settle(); settle()
    assert(last.energyDrain.status=="applied" and follow==1 and completed==2)
    b.threat=true; mode="inline"; run(touch)
    assert(calls[2].verdict.critical and calls[2].profile.levels==4 and not calls[2].profile.criticalMultiplier)
    assert(last.energyDrain.status=="immune" and completed==3 and follow==2)
    touch.energyDrain.criticalMultiplier=1
    mode="duplicate"; run(touch); b.threat=nil
    assert(calls[3].profile.levels==2 and completed==4 and follow==3)
    mode="pending"; run(touch)
    assert(problem and follow==3)
    mode="rejected"; run(touch)
    assert(problem and follow==3)
    mode=nil; id=run(touch,c)
    assert(calls[#calls].target==c.id)
    epoch=epoch+1; settle()
    assert(not d.isActive(id) and follow==3)
    local slam=step("Slam","M")
    slam.energyDrain={levels=1,dc=18}
    local count=#calls
    run(slam); epoch=epoch+1; receive()
    assert(#calls==count and problem)
    reset(); ad.runRoutine(a,{steps={slam,slam}})
    b.dr=100; receive()
    assert(#calls==count+1 and #packets==0)
    settle(); receive()
    assert(#calls==count+2 and not ad.npcReady())
    assert(calls[count+1].deliveryId~=calls[count+2].deliveryId)
    settle(); assert(ad.npcReady())
    -- A failed confirmation is still one normal hit. A verified replay
    -- has a fresh target and ID, and cannot inherit the parent's protection.
    mode="inline"
    b.threat,b.failedConfirm=true,true
    slam.energyDrain.protected=true
    run(slam); receive()
    local first=calls[#calls]
    assert(not first.verdict.critical and first.profile.levels==1 and first.verdict.protected)
    b.threat,b.failedConfirm=nil,nil
    local parent,lease=d.acquire(nil,"held reaction")
    assert(d.rememberAttack(parent,a,"original",nil,slam))
    local resumed=0
    assert(ad.repeatAttack(a,c,parent,"original",{},function(_,_,why)
        assert(not why); resumed=resumed+1
    end))
    assert(receive().target==c)
    local replay=calls[#calls]
    assert(resumed==1 and replay.deliveryId~=first.deliveryId and replay.target==c.id and not replay.verdict.protected)
    d.release(lease)
    count=#calls
    rm.hasCapability=function(k) return k~="energyDrain" end
    rm.getDrainEpoch=function() error("old RM") end
    touch.noWeaponDamage=true; touch.damage=slam.damage
    run(touch)
    assert(last.energyDrain.status=="unavailable" and #packets==0 and #calls==count)
    PF1ResourceManager,attacks,removed=old,prior,missed
    print("Energy Drain hit, critical, ordered receipts, reaction, DR, epoch, duplicate and fallback passed")
end
do
    local oldUtility,oldSet,oldRead,oldPC,oldCreature,oldName=Utility,DB.setValue,DB.isReadOnly,ActorManager.isPC,ActorManager.getCreatureNode,ActorManager.getCreatureNodeName
    local oldAttacks,oldRemoved=attacks,removed
    attacks={}
    local data,events,queue,holds,paid,serial={}, {}, {}, {},0,0
    local copy=PF1AutoDamageRecords.copy
    Utility={encodeJSON=function(t) data[#data+1]=copy(t); return tostring(#data) end,
        decodeJSON=function(text) return copy(data[tonumber(text)]) end}
    DB.setValue=function(n,k,_,v) n[k]=v end
    DB.isReadOnly=function() return false end
    local links=PF1AutoDamageLinks
    local who
    local rm={API_VERSION=2,hasCapability=function() return true end,newActionId=function() serial=serial+1; return "tx"..serial end,
        listDefinitions=function() return {definitions={oil={method="injury"},curse={method="contact"}}} end,
        reserveTransaction=function(q)
            assert(q.actor==a.id and q.owner==who and q.operations[1].id=="dose")
            if paid>=5 then return {ok=false} end
            holds[q.actionId]=true
            return {reserved=true,transactionId=q.actionId}
        end,commitTransaction=function(id)
            assert(holds[id]); holds[id]=nil; paid=paid+1
            return {committed=true}
        end}
    rm.exposeInjury=function(handle,key,overrides,fn)
        local proof=assert(ad.verifyInjury(handle))
        assert(key=="oil" and overrides.baseDC==17 and proof.amount>0 and proof.target==b.id and proof.source==a.id)
        queue[#queue+1]=fn
        events[#events+1]=key
        return {ok=true}
    end
    rm.exposeAffliction=function(q,fn)
        assert(q.verified and q.key=="curse")
        events[#events+1]=q.key
        fn({ok=true,status="contracted"})
        return {ok=true}
    end
    PF1ResourceManager=rm
    who=a.id
    local poison={value="affliction",key="oil",delivery="injury",dc=17,consume="hit",resource="dose",cost=1}
    local curse={value="affliction",key="curse",delivery="hit"}
    local part=step("Fang","M")
    part.links={{value=""},poison,curse}
    local count=0
    local function run()
        reset()
        return assert(ad.executeNPCStep(a,b,part,false,function(_,why,v)
            if not why then count=count+1 end
        end))
    end
    b.miss=true; run(); b.miss=nil
    assert(paid==0 and #queue==0 and count==1)
    run(); b.dr=99; receive()
    assert(paid==1 and #queue==0 and count==2 and events[1]=="curse")
    b.threat=true
    local context=run()
    receive()
    assert(paid==2 and #queue==1 and count==2 and d.isActive(context))
    local cb=table.remove(queue,1)
    cb({ok=true,status="resisted"}); cb({})
    assert(count==3 and not d.isActive(context) and #events==3)
    b.threat=nil
    context=run(); receive()
    assert(#queue==1 and paid==3)
    assert(d.cancel(context))
    table.remove(queue,1)({})
    assert(count==3 and #events==4)
    -- GM-configured NPC After Damage follows only the selected component.
    part.links=nil
    assert(links.save(a,{after={{value="affliction",key="oil",dc=17,attack="Fang"}}}))
    run(); receive()
    assert(#queue==1 and count==3 and ad.linksBusy())
    table.remove(queue,1)({})
    assert(count==4)
    part.attack.label="Tail"
    run(); receive()
    assert(#queue==0 and count==5)
    links.clear(a,"after")
    part.noWeaponDamage=true
    part.riders={{value="instant",name="Ability loss",items={{kind="abilityDamage",amount="1d6",ability="STR"}}}}
    rm.resolveImmediate=function(q,fn)
        assert(q.verified and q.items[1].ability=="STR")
        queue[#queue+1]=fn
        return {ok=true}
    end
    run()
    assert(#queue==1 and #packets==0 and count==5)
    local finish=table.remove(queue,1)
    finish({ok=true}); finish({ok=true})
    assert(count==6)
    part.noWeaponDamage,part.riders=nil,nil
    -- The next swing must stay queued through the first save. A stale
    -- completion from that save cannot launch the next swing twice.
    local n=#attacks
    local venom={value="affliction",key="oil",delivery="injury",dc=17}
    part.links={{value=""},venom}
    reset()
    ad.runRoutine(a,{steps={part,bow}})
    receive()
    assert(#queue==1 and #attacks==n+1 and #packets==0)
    commands.autofullattack(nil,"next")
    assert(#attacks==n+1)
    cb=table.remove(queue,1); cb({}); cb({})
    assert(#attacks==n+2 and #packets==1)
    receive()
    assert(not ad.linksBusy())
    local sheet={id="charsheet.alice"}
    local weapon={id=sheet.id..".weaponlist.blade",name="Blade",type=0}
    local other={id=sheet.id..".weaponlist.other",name="Other",type=0}
    for _,v in ipairs({sheet,weapon,other}) do nodes[v.id]=v end
    ActorManager.isPC=function(v) return v==a end
    ActorManager.getCreatureNode=function(v) return v==a and sheet or v end
    ActorManager.getCreatureNodeName=function(v) return v==a and sheet.id or v.id end
    who=sheet.id
    local initial=links.get(weapon,"hit")
    assert(#initial==1 and initial[1].value=="")
    assert(not links.save(weapon,{hit={{value=""}},after={{value="attack:weaponlist.blade"}}}))
    assert(links.save(weapon,{hit={{value=""},curse,{value="weaponlist.other"}},after={poison}}))
    local function strike()
        reset()
        ActionsManager.actionDirect(a,"attack",{ActionAttack.getRoll(a,PF1AutoDamageRecords.weaponAttack(weapon,1))},{{b}})
    end
    strike(); receive()
    assert(paid==4 and #queue==1 and #packets==0 and events[#events]=="oil")
    cb=table.remove(queue,1); cb({ok=true,status="contracted"}); cb({})
    assert(#packets==1 and events[#events]=="curse")
    assert(receive().roll.sDesc:match("^Other"))
    strike(); b.dr=99; receive()
    assert(paid==5 and not next(queue) and receive().roll.sDesc:match("^Other"))
    strike(); receive(); receive()
    assert(not next(queue) and paid==5 and not next(holds))
    local innate={value="affliction",key="oil",dc=17,delivery="injury"}
    assert(links.save(weapon,{hit={{value=""},curse},after={innate,innate}}))
    strike(); receive()
    assert(#queue==1)
    cb=table.remove(queue,1); cb({}); cb({})
    assert(#queue==1 and events[#events]=="oil")
    table.remove(queue,1)({})
    assert(events[#events]=="curse" and paid==5)
    -- The first physical damage action is a rider. It cannot unlock
    -- injury delivery on the source weapon or a subsequent unrelated link.
    local before=#events
    assert(links.save(weapon,{hit={{value="weaponlist.other"},innate},after={}}))
    strike(); receive()
    assert(#queue==0 and #events==before)
    -- Standalone PC damage has a native wound receipt, but no hit.
    assert(links.save(weapon,{after={innate,curse}}))
    reset()
    local _,nativeDamage=CharManager.getWeaponDamageRollStructures(weapon)
    ActionsManager.actionDirect(a,"damage",{ActionDamageD20.getRoll(a,nativeDamage)},{{b}})
    receive()
    assert(#queue==1)
    table.remove(queue,1)({})
    assert(#events==before+1 and events[#events]=="oil")
    -- A blocking reaction on the first application must finish before
    -- exposure. A second link still waits for that exposure.
    assert(links.save(weapon,{hit={{value=""},curse},after={innate}}))
    add("linkGuard","after")
    strike(); receive()
    assert(current("state","after") and #queue==0)
    decline()
    assert(#queue==1 and events[#events]=="oil")
    table.remove(queue,1)({})
    assert(events[#events]=="curse")
    api.remove("linkGuard")
    before=#events
    local oldSpell=SpellManager
    local suffix="spellset.x.levels.level1.spells.foo.actions."
    local effect={id=sheet.id.."."..suffix.."speed",type="effect",label="Haste"}
    local fire={id=sheet.id.."."..suffix.."fire",type="damage",label="Fire",clauses={{modifier=1}}}
    nodes[effect.id],nodes[fire.id]=effect,fire
    SpellManager={getSpellAction=function(_,node) return node end,onSpellAction=oldSpell.onSpellAction}
    local delayed=true
    EffectManager.isDelayedUpdate=function() return delayed end
    assert(links.save(effect,{hit={{value="affliction",key="curse",delivery="action"}}}))
    assert(links.save(weapon,{hit={{value="effect:"..suffix.."speed"},{value=suffix.."fire"},{value="",disabled=true}},after={}}))
    strike()
    assert(#packets==0 and ad.linksBusy() and #events==before)
    delayed=false
    GameManager.callEventFunctions("onEffectDelayedUpdateComplete")
    GameManager.callEventFunctions("onEffectDelayedUpdateComplete")
    assert(#events==before+1 and #packets==1 and receive().roll.sDesc:match("^Fire"))
    assert(#packets==0)
    local cast={id=sheet.id.."."..suffix.."gate",type="cast"}
    nodes[cast.id]=cast
    local save
    handlers.castsave=function(_,_,roll) save=roll.sDesc end
    assert(links.save(cast,{hit={{value=suffix.."fire"},{value="weaponlist.other",onSaveSuccess=true}}}))
    assert(links.save(weapon,{hit={{value="cast:"..suffix.."gate"},{value=""}},after={}}))
    for _,outcome in ipairs({"success","failure"}) do
        save=nil
        strike()
        assert(save and #packets==0 and ad.linksBusy())
        local answer={sSaveDesc=save,sResult=outcome,nTotal=18}
        GameManager.callEventFunctions("onSavePostResolve",b,a,answer)
        GameManager.callEventFunctions("onSavePostResolve",b,a,answer)
        if outcome=="failure" then assert(receive().roll.sDesc:match("^Fire")) end
        assert(receive().roll.sDesc:match("^Other"))
        assert(receive().roll.sDesc:match("^Blade"))
        assert(#packets==0)
    end
    local finished=0
    local ctx=assert(PF1AutoDamageCasts.executeTracked(cast.id,{b.id},function()
        local rolls={{sType="cast",sDesc="Spell",aDice={}},{sType="castsave",sDesc="[FORT DC 17]",aDice={}}}
        PF1AutoDamageCasts.prepare(a,rolls,cast.id)
        ActionsManager.actionDirect(a,"cast",rolls,{{b}})
        return true
    end,function(_,problem) assert(not problem,problem);finished=finished+1 end))
    assert(d.isActive(ctx) and save and finished==0)
    GameManager.callEventFunctions("onSavePostResolve",b,a,{sSaveDesc=save,sResult="failure",nTotal=6})
    assert(receive().roll.sDesc:match("^Fire") and finished==0)
    assert(receive().roll.sDesc:match("^Other"))
    assert(finished==1 and not d.isActive(ctx))
    testComparison=true
    do
        local X,provider=TRExternal,PF1AutoDamageConditional
        local pc,get,getName=ActorManager.isPC,ActorManager.getCreatureNode,ActorManager.getCreatureNodeName
        local oldCreate,oldDelete,oldCopy,oldCT=DB.createChild,DB.deleteNode,DB.copyNode,TRRecords.ct
        local oldName,oldChild=DB.getName,DB.getChildList
        savedRows()
        DB.setValue=function(n,k,_,v) if not tostring(n):find("pf1trstatus") then node(n)[k]=v end end
        DB.copyNode=function(src,dst) for k,v in pairs(src) do if k~="id" then dst[k]=v end end end
        DB.deleteNode=function(n) nodes[n.id]=nil; api.remove(n.id) end
        TRRecords.ct=function(v) return v==sheet.id and a.id or path(v) end
        provider.onTabletopInit()
        local function bind(n,key,i,phase)
            local row=links.get(n,key)[i]
            local ref={owner=sheet.id,origin=n.id:sub(#sheet.id+2),stage=key=="after" and "damage" or n==cast and "cast" or "hit",
                provider="pf1ad",linkId=row.linkId}
            if n==a then ref.owner,ref.origin=a.id,"attack:M:"..row.attack end
            local id=assert(X.create(ref))
            local record=nodes[id]
            if phase then record.phase=phase end
            assert(X.status(ref).active,X.status(ref).problem)
            local reaction=TRRecords.readReaction(record)
            api.register(reaction)
            return ref,record,reaction
        end
        local extra={value="weaponlist.other"}
        assert(links.save(weapon,{hit={{value=""},extra},after={}}))
        local hit,trigger,rule=bind(weapon,"hit",2)
        local rows=links.get(weapon,"hit")
        assert(rows[2].conditional and rows[2].triggerId==trigger.id)
        assert(links.save(weapon,{hit={rows[2],rows[1]}}))
        assert(X.status(hit).active)
        local order=links.get(weapon,"hit")
        assert(not links.save(weapon,{hit={order[1],order[1]}}))
        assert(links.save(other,{hit={{value="",conditional=true,linkId=order[1].linkId,linkScope=order[1].linkScope,triggerId=trigger.id}}}))
        local copied=links.get(other,"hit")[1]
        assert(copied.linkId~=hit.linkId and copied.conditional and not copied.triggerId)
        assert(links.save(other,{hit={{value=""}}}))
        strike()
        assert(#packets==1 and packets[1].roll.sDesc:find("Other"),table.concat(messages," / "))
        receive()
        assert(#packets==1 and receive().roll.sDesc:find("Blade"))
        -- Re-enter through another conditional child. Its damage packet must
        -- drain before the originating swing can run the ordinary link.
        assert(links.save(other,{after={{value=suffix.."fire"}}}))
        local nested=bind(other,"after",1)
        local savedSpent=spent
        rule.costs={round=1}
        api.register(rule)
        strike(); receive()
        assert(spent==savedSpent+1 and #packets==1 and receive().roll.sDesc:find("Fire"))
        assert(#packets==1 and receive().roll.sDesc:find("Blade"))
        assert(links.save(other,{after={}}) and not X.status(nested))
        rule.auto=false; api.register(rule)
        strike(); assert(#packets==0 and current("attack","preliminary")); decline()
        assert(#packets==1 and receive().roll.sDesc:find("Blade"))
        assert(spent==savedSpent+1)
        spent=savedSpent
        assert(X.delete(hit))
        strike(); assert(#packets==1 and receive().roll.sDesc:find("Blade"))
        assert(provider.reset(weapon,"hit",order[1]))
        assert(not links.get(weapon,"hit")[1].conditional)
        assert(links.save(weapon,{hit={{value=""}},after={extra,extra,extra}}))
        local _,_,first=bind(weapon,"after",1,"before")
        local _,_,second=bind(weapon,"after",2,"apply")
        local _,_,last=bind(weapon,"after",3,"final")
        last.conditions={{kind="powerwords_state",value="[ACTION.DAMAGEAPPLIED] * 100 >= [BEFORE.T.HPMAX] * 30"}}
        api.register(last)
        strike()
        assert(#packets==1 and receive().roll.sDesc:find("Other"))
        assert(#packets==1 and receive().roll.sDesc:find("Blade"))
        assert(b.wounds==25 and #packets==1 and receive().roll.sDesc:find("Other"))
        assert(#packets==1 and receive().roll.sDesc:find("Other"))
        assert(#packets==0)
        strike(); b.dr=99; receive(); receive(); receive()
        assert(#packets==0 and not ad.linksBusy())
        -- Rewind invalidation cancels pending host tickets. An old child
        -- application and a stale callback cannot roll the parent again.
        strike()
        local stale=table.remove(packets,1)
        assert(stale and provider.busy())
        provider.invalidate()
        local settled=writes
        ActionHealthD20.apply(stale.source,stale.target,stale.roll)
        assert(writes==settled and not provider.busy() and #packets==0 and not next(api.pending()))
        assert(links.save(weapon,{after={}}))
        -- An authoritative injury is usable by this one isolated child.
        assert(links.save(weapon,{after={poison}}))
        local injury=bind(weapon,"after",1)
        paid=4
        strike()
        local packet=receive()
        assert(paid==5 and #queue==1 and ad.linksBusy())
        ActionHealthD20.apply(a,b,packet.roll)
        local callback=table.remove(queue,1)
        callback({}); callback({})
        assert(paid==5 and #queue==0 and not ad.linksBusy())
        assert(links.save(weapon,{after={}}) and not X.status(injury))
        local castref=bind(cast,"hit",2)
        local publication=X.publish
        local casts={}
        X.publish=function(batch,resume)
            assert(batch.stage=="cast" and batch.level==1 and #batch.targets==2)
            assert(batch.targets[1]==b.id and batch.targets[2]==c.id)
            casts[#casts+1]=batch
            return publication(batch,function() resume(); resume() end)
        end
        local function fireball()
            local rs={{sType="cast",sDesc="Spell",aDice={}},{sType="castsave",sDesc="[FORT DC 17]",aDice={}}}
            PF1AutoDamageCasts.prepare(a,rs,cast.id)
            ActionsManager.actionDirect(a,"cast",rs,{{b,c}})
        end
        reset(); fireball()
        GameManager.callEventFunctions("onSavePostResolve",b,a,{sSaveDesc=save,sResult="success"})
        GameManager.callEventFunctions("onSavePostResolve",c,a,{sSaveDesc=save,sResult="failure"})
        X.publish=publication
        assert(#casts==2 and casts[1].action==casts[2].action and casts[1].target~=casts[2].target)
        assert(#packets==2 and receive().target==b and receive().target==c)
        assert(#packets==1 and receive().roll.sDesc:find("Fire"))
        assert(not ad.linksBusy())
        -- Verified SR rejection suppresses both kinds of link.
        local rs={{sType="cast",sDesc="Spell",aDice={}},{sType="castclc",sDesc="Resistance",aDice={}}}
        PF1AutoDamageCasts.prepare(a,rs,cast.id)
        ActionsManager.actionDirect(a,"cast",{rs[1]},{{b}})
        local gate=PF1AutoDamageCasts.read(rs[1].sDesc)
        PF1AutoDamageCasts.report(gate,a,b,"r","failed")
        assert(not ad.linksBusy() and #packets==0)
        assert(links.save(cast,{hit={}}))
        assert(not X.status(castref))
        ActorManager.isPC,ActorManager.getCreatureNode,ActorManager.getCreatureNodeName=oldPC,oldCreature,oldName
        a.atk="pair"
        assert(links.save(a,{hit={{value="",attack="Claw"}}}))
        local claw=step("Claw","M")
        local ref=bind(a,"hit",1)
        reset(); ad.runRoutine(a,{steps={claw,claw}})
        assert(#packets==1)
        receive(); assert(#packets==1); receive()
        assert(#packets==0)
        assert(links.save(a,{hit={}})); a.pf1ad_links_hit=nil; a.atk=nil
        assert(not X.status(ref))
        DB.createChild,DB.deleteNode,DB.copyNode,TRRecords.ct=oldCreate,oldDelete,oldCopy,oldCT
        DB.getName,DB.getChildList=oldName,oldChild
        ActorManager.isPC,ActorManager.getCreatureNode,ActorManager.getCreatureNodeName=pc,get,getName
        print("Conditional PC/NPC hits, nested receipts, GM decline, damage timing, thresholds, area saves and identity passed")
    end
    testComparison=nil
    SpellManager,EffectManager.isDelayedUpdate=oldSpell,nil
    assert(links.save(weapon,{hit={{value=""},curse,{value="weaponlist.other"}},after={poison}}))
    PF1ResourceManager=nil
    strike(); receive(); receive()
    assert(not next(queue) and not next(packets))
    attacks,removed=oldAttacks,oldRemoved
    Utility,DB.setValue,DB.isReadOnly,ActorManager.isPC,ActorManager.getCreatureNode,ActorManager.getCreatureNodeName=oldUtility,oldSet,oldRead,oldPC,oldCreature,oldName
    print("PC/NPC ordered injury links, miss, DR, duplicate completion, exhaustion, cycles, cancellation and optional RM passed")
end
add("attack","before","attack")
add("before","before")
add("after","after")
reset()
full()
assert(#attacks==3 and current("attack","before") and #packets==0)
decline()
assert(#packets==1 and packets[1].roll.bCritical)
local oldRolls,oldWrites=rolls,writes
local packet=receive()
ActionHealthD20.apply(packet.source,packet.target,packet.roll)
local before=current("state","before")
local proposal=assert(st.history(before))
assert(proposal.proposed.hp==-5 and proposal.before.hp==5 and not proposal.after and writes==oldWrites)
check(before,"PROPOSED.T.HP = -5")
assert(not pw.evaluateNumber("ACTION.DAMAGEAPPLIED",nil,before))
st.suppress(function() update(b,"hptemp",3) end)
b.dr=3
decline()
local after=current("state","after")
local h=assert(st.history(after,"after"))
ActionHealthD20.apply(packet.source,packet.target,packet.roll)
commands.autofullattack(nil,"next")
assert(h.producer=="pf1ad" and h.source==a.id and h.target==b.id and h.key==proposal.key)
assert(h.attack=="melee" and h.context.attackLabel=="Bite" and h.context.critical and h.context.attackTotal==25)
assert(h.context.MELEE==true and not h.context.weaponKey)
assert(h.action==proposal.action and h.context.attackRoll~=h.context.damageRoll and h.context.swing==1)
assert(h.context.components.fire.resisted==3 and h.context.components.nonlethal.total==0)
assert(h.before.temp==3 and h.before.hp==5 and h.after.temp==0 and h.after.hp==-1 and not h.proposed)
assert(h.actors[a.id].before.hp==40 and h.roles.OWNER==a.id)
assert(rolls==oldRolls and writes==oldWrites+1 and #attacks==3)
assert(api.conditions.attackLabel.test({kind="attackLabel",value="Bite"},api.saved.after,prompt.e))
assert(not api.conditions.attackLabel.test({kind="attackLabel",value="Bow"},api.saved.after,prompt.e))
check(after,"ACTION.TOTAL = 12")
check(after,"[ACTION.VALUE:RESOLVED] = 9")
check(after,"[ACTION.VALUE:TEMPABSORBED] = 3")
check(after,"[ACTION.VALUE:HPREDUCTION] = 6")
check(after,"ACTION.DAMAGEAPPLIED * 100 >= ACTION.HPBEFORE * 50")
check(after,"BEFORE.T.HP >= 0")
check(after,"AFTER.T.HP < 0")
local parent=h.context.autoDamage
assert(d.getValue(parent,a,"DAMAGEAPPLIED",b)==9)
api.remove("before")
api.remove("attack")
ActionHealthD20.apply(nil,b,{sType="heal",nTotal=6,sDesc="[HEAL]"})
local heal=current("state","after")
assert(heal~=after and not st.history(heal).source and st.history(heal).after.hp==5)
check(heal,"[ACTION.VALUE:HEALING] = 6")
check(after,"AFTER.T.HP = -1")
assert(api.resume(heal) and #attacks==3)
assert(api.resume(after) and not api.resume(after) and #attacks==4 and not d.isActive(parent))
receive()
local second=st.history(current("state","after"))
assert(second.attack=="ranged" and second.context.swing==2 and second.parentAction==h.parentAction)
assert(second.context.MELEE==false and second.context.attackRoll and not second.context.weaponKey)
assert(second.key~=h.key and second.context.damageRoll~=h.context.damageRoll and not second.context.critical)
decline()
assert(ad.npcReady() and not st.history(after))
print("Full Attack, attack gate, actual setter, reaction revalidation and frozen Power Words history passed")

-- A reaction attack by the same actor, interrupted in turn by another
-- actor's attack. Use three real link contexts and a different target.
api.remove("after")
reset()
Session.RulesetName="3.5E"
local threshold={
    {kind="powerwords_state",value="BEFORE.T.HP >= 0"},
    {kind="powerwords_state",value="AFTER.T.HP < 0"},
    {kind="powerwords_state",value="[ACTION.VALUE:MELEE] = 1"},
}
api.register({id="crossing",owner=a.id,enabled=true,event="state",phase="after",category="health",
    property="hp",source="self",conditions=threshold,link="attack:weaponlist.blade",destination="target"})
local count=#attacks
full()
receive()
local outer=current("state","after")
local outerID=st.history(outer).context.autoDamage
local function accept(key)
    local p=prompt
    assert(api.answer(p.e.id,p.p.key,"Ada",{[key]=true}))
end
c.aoo,c.aoomax=0,1
api.register({id="counter",owner=c.id,costs={aoo=1},enabled=true,event="attack",phase="before",link="attack:weaponlist.blade",
    destination="source",source="enemy"})
accept("crossing")
local middle=current("attack","before")
assert(api.parent(middle).id==outer and #attacks==count+2)
local middleID=d.contextOf(d.rollKey(attacks[#attacks].roll))
assert(middleID~=outerID and d.getValue(middleID,a,"TOTAL")==12)
add("observe","after")
accept("counter")
assert(#attacks==count+3 and attacks[#attacks].source==c and attacks[#attacks].target==a,table.concat(messages," / "))
receive()
local inner=current("state","after")
local child=st.history(inner)
assert(child.parent==middle and child.parentReaction=="counter" and child.source==c.id)
assert(c.aoo==1 and child.context.opportunity)
assert(child.context.weaponPath==c.id..".weaponlist.blade" and child.context.properties=="keen")
assert(child.context.autoDamage~=outerID and child.context.autoDamage~=middleID)
assert(d.getValue(outerID,a,"DAMAGEAPPLIED",b)==12 and st.history(outer).after.hp==-5)
decline()
assert(#packets==1 and not api.context(middle) and d.isActive(outerID))
receive()
local linked=st.history(current("state","after"))
assert(linked.parent==outer and linked.context.autoDamage==middleID and linked.context.attackLabel=="Blade")
api.remove("counter")
decline()
assert(#attacks==count+4 and not d.isActive(outerID) and not d.isActive(middleID))
receive()
decline()
api.remove("crossing")
api.remove("observe")
do
    local targets=TargetingManager.getFullTargets
    local nearby={[c.id]=c}
    PF1MapGeometry={version=1,getActor=function() return {status="valid",map="map"} end,
        reach=function(id,level) assert(id==a.id and level=="raw"); return {status="valid",effective=10,cells={{},{}}} end,
        getMap=function() return {units=5} end,nearby=function(map) assert(map=="map"); return nearby end,
        registerReaction=noop,squares=function(_,id) assert(id==c.id); return {} end,
        threats=function() return {[a.id]=true},"valid" end,
        attackEligibility=function() return {geometry={inReach=true},effective={cover="none"}} end}
    ActorManager.isVisible=function() return true end
    local list=script("AddMenu","extensions/PF1-Trigger-Reaction-Manager/src/campaign/list.lua")
    list.getDatabaseNode=function() return a end
    ActorManager.isOwner=function() return true end
    local open=Interface.openWindow
    local saved
    Interface.openWindow=function(name,n)
        if name=="pf1tr_picker" then
            return {loadOptions=function(_,items,choose)
                for _,item in ipairs(items) do if item.label=="Cleaving Finish" then return choose(item) end end
                error("Missing preset")
            end}
        end
        assert(name=="pf1tr_edit")
        saved=n
    end
    savedRows()
    list.choosePreset()
    Interface.openWindow=open
    local cfg=TRRecords.readReaction(saved)
    assert(not cfg.enabled and not cfg.auto and #cfg.conditions==3 and cfg.costs.round==1)
    assert(cfg.destination=="otherReach" and cfg.link=="@attack" and cfg.captureOwnerHealth)
    cfg.enabled=true
    api.register(cfg)
    DB.createChild,DB.getChildList=nil,children
    reset()
    local start=#attacks
    full()
    receive()
    local hit=current("state","after")
    st.suppress(function() update(b,"wounds",0) end)
    assert(st.history(hit).after.hp==-5)
    TargetingManager.getFullTargets=function() return {b,c} end
    accept(cfg.id)
    assert(#attacks==start+2 and attacks[#attacks].target==c and attacks[#attacks].roll.sDesc:match("^Bite"),table.concat(messages," / "))
    assert(api.context(hit))
    TargetingManager.getFullTargets=targets
    receive()
    assert(#attacks==start+3 and not api.context(hit) and attacks[#attacks].roll.sDesc:match("^Bow"))
    receive()
    assert(spent==1)
    -- The weapon branch must resolve the original relative action, not a
    -- different actor's latest attack or the first record in the sheet.
    reset()
    local completed=0
    start=#attacks
    local original=assert(ad.executeLink(a,b,"attack:weaponlist.blade",{},function()
        completed=completed+1
    end))
    receive()
    local event=current("state","after")
    local proof=st.history(event).context
    assert(proof.weaponPath==a.id..".weaponlist.blade" and proof.repeatable)
    assert(not ad.repeatAttack(c,b,original,proof.attackRoll,{},noop))
    assert(not TRSpace.otherTarget(cfg,prompt.e,a))
    TargetingManager.getFullTargets=function() return {c} end
    accept(cfg.id)
    assert(#attacks==start+2 and attacks[#attacks].target==c and completed==0)
    receive()
    assert(completed==1 and not ad.repeatAttack(a,c,original,proof.attackRoll,{},noop))
    TargetingManager.getFullTargets=targets
    -- Reproduce the actual sheet contract: CharManager returns metadata,
    -- the weapon window supplies the bonus, and getRoll defaults to zero.
    local oldPC,oldCreature=ActorManager.isPC,ActorManager.getCreatureNode
    local pc={id="charsheet.spear",["attackbonus.base"]=13,["attackbonus.melee.size"]=-1,
        ["attackbonus.melee.misc"]=2,["attackbonus.melee.temporary"]=1,ability=6}
    local spear={id=pc.id..".weaponlist.longspear",name="Longspear",bonus=2,attack1modifier=1,
        attack2modifier=-1,stat="strength",critatkrange=19,properties="reach"}
    nodes[pc.id],nodes[spear.id]=pc,spear
    ActorManager.isPC=function(v) return path(v)==a.id end
    ActorManager.getCreatureNode=function(v) if path(v)==a.id then return pc end return oldCreature(v) end
    ActorManager35E={getAbilityBonus=function(actor,stat) assert(actor==a and stat=="strength"); return pc.ability end}
    local records=PF1AutoDamageRecords
    assert(records.weaponAttack(spear,1).modifier==24 and records.weaponAttack(spear,2).modifier==17)
    if native then
        local sheet=script("SheetReference",native.."/3.5E/campaign/scripts/char_weapon.lua")
        local builder=script("CharReference",native.."/3.5E/scripts/manager_char.lua")
        local attack=script("AttackReference",native.."/3.5E/scripts/manager_action_attack.lua")
        local oldChild=DB.getChild
        DB.getChild=function(n,k) if n==spear and k=="..." then return pc end return oldChild(n,k) end
        sheet.getDatabaseNode=function() return spear end
        sheet.CharManager=builder
        builder.ActorManager={resolveActor=function(n) assert(n==pc); return a end}
        builder.StringManager={splitByPattern=function() return {} end,contains=noop,split=function() return {"reach"} end}
        attack.ActionAttackCore={encodeActionText=function(row) return row.label end}
        attack.DiceRollManager={getActorDice=function() return {"d20"} end}
        local _,bare=builder.getWeaponAttackRollStructures(spear,1)
        assert(not bare.modifier and attack.getRoll(a,bare).nMod==0)
        for i=1,4 do
            assert(attack.getRoll(a,records.weaponAttack(spear,i)).nMod==sheet.calcAttackBonus(i))
        end
        spear.type=2
        pc["attackbonus.grapple.misc"]=5
        local saved=CharManager
        CharManager=builder
        local cm=records.weaponAttack(spear,1)
        CharManager=saved
        attack.ActionCore={encodeActionText=function() return "[CMB]" end}
        local roll=attack.getRoll(a,cm)
        assert(roll.sType=="grapple" and roll.sRange=="M" and roll.nMod==sheet.calcAttackBonus(1))
        local defense=script("DefenseReference",native.."/3.5E/scripts/manager_actor_35E.lua")
        defense.ActorManager={getCreatureNode=node,getCTNode=node,isPC=noop,hasCT=noop}
        defense.ActionAttackCore={decodeRangeText=function() return "M" end}
        defense.ActorManager35E={getAbilityBonus=function() return 0 end,getSizeEffectsBonusForDefender=function() return 0 end}
        defense.VisionManager={isConcealedFrom=noop}
        defense.EffectManager={getMaxMod=noop}
        b.cmd,b.ac_final=30,12
        assert(defense.getDefenseValue(a,b,roll)==30)
        b.cmd,b.ac_final,spear.type=nil,nil,nil
        DB.getChild=oldChild
        print("Native sheet and roll builder agree for all four iterative slots")
    end
    local extra={id=ct.."d",hp=50}
    nodes[extra.id]=extra
    nearby={[a.id]=a,[b.id]=b,[c.id]=c,[extra.id]=extra}
    local function swing(wounds)
        reset()
        st.suppress(function() update(b,"wounds",wounds or 15) end)
        local roll=ActionAttack.getRoll(a,records.weaponAttack(spear,2))
        ActionsManager.actionDirect(a,"attack",{roll},{{b}})
        assert(receive().target==b)
        return roll
    end
    local uses=spent
    swing(10) -- exactly zero after damage
    swing(21) -- already negative
    assert(not next(api.pending()))
    ActorManager.isVisible=function(id) return path(id)~=c.id end
    PF1MapGeometry.attackEligibility=function(_,id)
        return {geometry={inReach=true},effective={cover=id==extra.id and "total" or "none"}}
    end
    swing()
    assert(not next(api.pending()) and spent==uses)
    ActorManager.isVisible=function() return true end
    swing()
    assert(#prompt.p.alternates[cfg.id]==1)
    nearby={[extra.id]=extra}
    accept(cfg.id)
    assert(not next(api.pending()) and spent==uses and not next(packets))
    nearby={[c.id]=c}
    swing()
    local direct=ActionsManager.actionDirect
    ActionsManager.actionDirect=function() return false end
    accept(cfg.id)
    ActionsManager.actionDirect=direct
    assert(not next(api.pending()) and spent==uses and not next(packets))
    for _,bad in ipairs({"no roll","retarget","exception"}) do
        swing()
        local before=#attacks
        ActionsManager.actionDirect=function(s,k,rs)
            if bad=="exception" then error("dispatch refused") end
            if bad=="retarget" then direct(s,k,rs,{{b}}) end
        end
        accept(cfg.id)
        ActionsManager.actionDirect=direct
        assert(not next(api.pending()) and spent==uses and #attacks==before and not next(packets))
    end
    swing()
    decline()
    assert(spent==uses)
    swing()
    c.miss=true
    accept(cfg.id)
    c.miss=nil
    assert(not next(api.pending()) and #packets==0 and spent==uses+1 and removed==0)
    assert(attacks[#attacks].roll.nMod==24 and not attacks[#attacks].roll.sDesc:find("[FULL]",1,true))
    uses=spent
    nearby[extra.id]=extra
    PF1MapGeometry.attackEligibility=function() return {geometry={inReach=true},effective={cover="partial"}} end
    Session.RulesetName="PFRPG"
    TargetingManager.getFullTargets=function() error("Replay read ordinary targets") end
    local first=swing(20) -- starts at zero
    assert(first.nMod==17 and #prompt.p.alternates[cfg.id]==2)
    local e,p=prompt.e,prompt.p
    local yes={[cfg.id]=true}
    assert(not api.answer(e.id,p.key,"Ada",yes))
    assert(not api.answer(e.id,p.key,"Ada",yes,false,false,{[cfg.id]=extra.id}))
    assert(not api.answer(e.id,p.key,"Ada",yes,false,false,{[cfg.id]=3}))
    assert(not api.answer(e.id,p.key,"wrong",yes,false,false,{[cfg.id]=1}))
    local parent=st.history(e.id).context
    pc.ability=7
    extra.effect=-2
    extra.threat=true
    assert(api.answer(e.id,p.key,"Ada",yes,false,false,{[cfg.id]=2}))
    assert(not api.answer(e.id,p.key,"Ada",yes,false,false,{[cfg.id]=1}))
    local again=attacks[#attacks]
    assert(again.target==extra and again.roll.nMod==23 and again.roll.nCrit==19)
    assert(again.roll.aDice~=first.aDice and again.roll.order==1 and first.nMod==17)
    assert(d.contextOf(d.rollKey(again.roll))~=parent.autoDamage and d.isActive(parent.autoDamage))
    assert(st.history(e.id).context.attackRoll==parent.attackRoll and spent==uses+1)
    local damage=receive()
    assert(damage.target==extra and damage.roll.sDesc:match("^Longspear") and damage.roll.bCritical)
    assert(not api.context(e.id) and not next(packets))
    -- An actual weapon batch must not let a repeat displace its remaining
    -- swing. Make the repeat itself cross zero while the parent is live.
    reset()
    pc.ability=6
    nearby={[c.id]=c}
    st.suppress(function() update(c,"wounds",25) end)
    local start=#attacks
    ActionsManager.actionDirect(a,"attack",{ActionAttack.getRoll(a,records.weaponAttack(spear,1)),
        ActionAttack.getRoll(a,records.weaponAttack(spear,2))},{{b}})
    assert(#attacks==start+1 and receive().target==b)
    local outer=current("state","after")
    local original=st.history(outer).context
    add("nestedHealth","after")
    accept(cfg.id)
    assert(#attacks==start+2 and attacks[#attacks].target==c and api.context(outer))
    assert(receive().target==c)
    local inner=current("state","after")
    assert(api.parent(inner).id==outer and #prompt.p.rows==1 and prompt.p.rows[1].id=="nestedHealth")
    assert(st.history(inner).after.hp<0 and st.history(inner).before.hp>=0)
    assert(#attacks==start+2 and st.history(outer).context.attackRoll==original.attackRoll)
    api.remove("nestedHealth")
    decline()
    assert(#attacks==start+3 and attacks[#attacks].target==b and attacks[#attacks].roll.nMod==17)
    assert(receive().target==b and not next(api.pending()) and not next(packets))
    st.suppress(function() update(c,"wounds",0) end)
    ActorManager.isPC,ActorManager.getCreatureNode=oldPC,oldCreature
    TargetingManager.getFullTargets=targets
    Session.RulesetName="3.5E"
    -- Native CT parsing and ordinary clicks must retain the first bonus
    -- and exact damage even when the triggering swing is iterative.
    nearby={[c.id]=c}
    reset()
    local parsed=CombatManager2.parseAttackLine(a,"Claw +18/+13")
    local claw=parsed[1]
    claw.modifier,claw.order=13,2
    ActionsManager.actionDirect(a,"attack",{ActionAttack.getRoll(a,claw)},{{b}})
    assert(receive().roll.sDesc:match("^Claw damage"))
    accept(cfg.id)
    assert(attacks[#attacks].roll.nMod==18 and attacks[#attacks].target==c and claw.modifier==13)
    assert(receive().roll.sDesc:match("^Claw damage") and not next(api.pending()))
    print("PC and NPC iteratives, fresh modifiers, critical confirmation, selection and failed dispatch passed")
    api.remove(cfg.id)

    -- A generic Prone opportunity cannot infer a successful Trip. It
    -- accepts unknown attribution, combines live and historical comparisons
    -- and spends a native AoO only when the owner elects to attack.
    reset()
    PF1MapGeometry.freshness=function() return "valid" end
    PF1MapGeometry.squares=function(_,id) assert(id==b.id); return {} end
    PF1MapGeometry.threats=function(_,_,active)
        return {[a.id]=active and {["pf1tr.prone"]=true} or true},"valid"
    end
    a.aoo,a.aoomax=0,1
    api.register({id="prone",owner=a.id,enabled=true,event="state",phase="after",category="condition",
        property="Prone",source="all",target="enemy",range="reach",endpoint="target",destination="target",
        costs={aoo=1},link="attack:weaponlist.blade",conditions={
            {kind="powerwords_state",value="[BEFORE.T.CONDITION:Prone] = 0"},
            {kind="powerwords_state",value="[AFTER.T.CONDITION:Prone] = 1"},
            {kind="powerwords_state",value="[TARGET.HP] > 0"}}})
    local resumed=0
    local id=assert(st.publish({producer="ct",key="prone",target=b.id,category="condition",phase="after",
        before={Prone=false},after={Prone=true}},function() resumed=resumed+1 end))
    assert(resumed==0 and current("state","after")==id and not st.history(id).source,table.concat(messages," / "))
    accept("prone")
    assert(a.aoo==1 and resumed==0 and attacks[#attacks].target==b)
    receive()
    assert(resumed==1)
    api.remove("prone")
    PF1MapGeometry=nil
    print("Saved HP transition, new target in reach and original NPC attack replay inside Full Attack passed")
end
add("observe","after")
print("Nested attack links, distinct sources and targets, owner threshold and private Stored Roll seeds passed")

-- Same target, separate applications. A manual notification must never borrow
-- a recent attack. Zero survives a temp-only and nonlethal application.
reset()
b.dr=2
ActionHealthD20.apply(a,b,{sType="damage",sDesc="manual",nTotal=9,nl=5})
local manual=current("state","after")
local raw=st.history(manual)
assert(not raw.attack and not raw.context.attackRoll and not raw.context.weaponPath)
check(manual,"[ACTION.VALUE:HPREDUCTION] = 0")
check(manual,"[ACTION.VALUE:NONLETHALAPPLIED] = 5")
check(manual,"[ACTION.VALUE:TEMPABSORBED] = 2")
check(manual,"ACTION.DAMAGEAPPLIED = 7")
decline()
ActionHealthD20.apply(b,b,{sType="damage",sDesc="self",nTotal=2})
assert(not next(api.pending()))
ActionHealthD20.apply(b,b,{sType="damage",sDesc="self",nTotal=3})
assert(not st.history(current("state","after")).source)
decline()
local previous=api.stats.published
st.suppress(function() ActionHealthD20.apply(a,b,{sType="damage",sDesc="restore",nTotal=5}) end)
PF1CombatRewind={isRestoring=function() return true end}
ActionHealthD20.apply(a,b,{sType="damage",sDesc="restore",nTotal=5})
PF1CombatRewind=nil
assert(not next(api.pending()) and api.stats.published==previous)
reset()
add("effect","after",nil,"effect")
add("condition","after",nil,"condition","Prone")
for _,operation in ipairs({"add","remove"}) do
    local id=single()
    packets[1].roll.effect=operation
    receive()
    decline()
    local effect=st.history(current("state","after"))
    check(effect.id,operation=="add" and "AFTER.T.PRESENT = 1" or "BEFORE.T.PRESENT = 1")
    assert(effect.category=="effect" and effect.after.present==(operation=="add") and effect.context.autoDamage==id)
    decline()
    local condition=st.history(current("state","after"))
    local becameProne=pw.evaluateCondition("[AFTER.T.CONDITION:Prone] = 1",nil,condition.id)
    assert(becameProne==(operation=="add"))
    assert(not condition.context.maneuver)
    assert(condition.category=="condition" and condition.after.Prone==(operation=="add") and d.isActive(id))
    decline()
    assert(not d.isActive(id))
end
api.remove("effect")
api.remove("condition")
print("Mitigation, temp, nonlethal, unattributed actions, restoration, effects and conditions passed")

for _,choice in ipairs({"continue","retarget","cancel"}) do
    reset()
    count=#attacks
    full()
    packets[1].roll.status="Dying"
    receive()
    local pending=st.history(current("state","after"))
    assert(not pause and pending.changed.status and pending.after.status=="Dying")
    decline()
    assert(pause and pause.why=="dying" and #attacks==count+1)
    local key=pause.id
    ad.answerSequence(key,choice,c)
    ad.answerSequence(key,choice,c)
    if choice~="cancel" then
        assert(#attacks==count+2 and attacks[#attacks].target==(choice=="continue" and b or c))
        receive()
        decline()
    else assert(#attacks==count+1) end
    assert(ad.npcReady())
end
reset()
local spentBefore=spent
add("pre","before")
count=#attacks
full()
receive()
local cancel=current("state","before")
oldWrites=writes
assert(api.resume(cancel,"cancel") and writes==oldWrites and #attacks==count+2)
api.setAway("Ada",true)
receive()
assert(ad.npcReady() and not next(api.pending()) and writes==oldWrites+1 and spent==spentBefore)
api.setAway("Ada",false)
reset()
full()
receive()
commands.autofullattack(nil,"stop")
assert(not next(api.pending()))
assert(ad.npcReady() and writes==oldWrites+1)
api.remove("pre")
api.remove("observe")
assert(not next(api.pending()))
print("Target pause choices, GM decline, auto decline, cancellation and stale responses passed")

-- Recursively converted healing is a second application. Its actual endpoints
-- are frozen before a prompt can change either event.
reset()
add("health","after")
local id=single()
packets[1].roll.heal=4
receive()
local hit=st.history(current("state","after"))
assert(hit.after.hp==-5 and hit.context.DAMAGEAPPLIED==12 and hit.context.HPAFTER==-5)
assert(b.wounds==21 and d.isActive(id))
decline()
local converted=st.history(current("state","after"))
assert(converted.before.hp==-5 and converted.after.hp==-1 and not converted.source and d.isActive(id))
decline()
assert(not d.isActive(id))

-- Independent target receipts in reverse order, including a blocked native
-- damage/apply gate, must preserve both actor identities.
reset()
local ids={}
add("apply","apply","damage")
for _,t in ipairs({b,c}) do
    ids[t]=ad.executeNPCStep(a,t,bow,false,function() ids[t]=nil end)
end
packets[1],packets[2]=packets[2],packets[1]
for _,t in ipairs({c,b}) do
    receive()
    current("damage","apply")
    decline()
    local outcome=st.history(current("state","after"))
    assert(outcome.target==t.id and outcome.context.autoDamage==ids[t] and outcome.attack=="ranged")
    decline()
    assert(not ids[t])
end
do
    reset()
    local part=step("Volley","R")
    part.extraDamage={{application="separate"}}
    local done,first,start=0,nil,#attacks
    local id=assert(ad.executeNPCStep(a,b,part,true,function(_,why,v)
        assert(not why and v.hit and v.damageApplied)
        done=done+1
    end))
    for i=1,2 do
        receive()
        current("damage","apply")
        assert(not next(packets) and done==0)
        decline()
        local h=st.history(current("state","after")).context
        assert(h.damageIndex==i and h.autoDamage==id and done==0 and not next(packets))
        if first then assert(first.attackRoll==h.attackRoll and first.damageRoll~=h.damageRoll) end
        first=h
        decline()
    end
    assert(done==1 and #attacks==start+1 and not d.isActive(id))
    print("NPC extra damage waits for both reaction barriers and reports one verdict")
end
api.remove("apply")
api.remove("health")
reset()
add("gate","before","attack")
full()
local stale=current("attack","before")
commands.autofullattack(nil,"stop")
assert(not api.context(stale) and not api.resume(stale) and not next(packets) and ad.npcReady())
full()
nodes[b.id]=nil
decline()
assert(pause and pause.why=="gone" and not next(packets))
nodes[b.id]=b
ad.answerSequence(pause.id,"cancel")
api.remove("gate")
reset()
add("after","after")
full()
oldWrites=writes
packets[1].roll.fail=true
local failed=packets[1]
assert(not pcall(receive))
assert(st.history(current("state","after")).context.DAMAGEAPPLIED==12)
decline()
ActionHealthD20.apply(a,b,failed.roll)
assert(writes==oldWrites+1 and not next(api.pending()) and ad.npcReady())
print("Nested conversion, native application barrier, concurrent targets, deleted target and error recovery passed")

-- Simulate player and host callback paths on the same test runtime. No
-- client-supplied melee or weapon claim should be credited by the host.
reset()
DB.getOwner=function(n) if n==a then return "Ada" end end
count=#attacks
Session.IsHost=false
full()
Session.IsHost=true
assert(#packets==1 and packets[1].roll.sPF1ADMarker=="S")
packets[1].roll.sRange="M"
packets[1].roll.sPF1ADLabel="Counterfeit"
receive()
local remote=st.history(current("state","after"))
assert(not remote.attack and not remote.context.attackRoll and #sent==0)
decline()
assert(#sent==1 and sent[1].owner=="Ada" and #attacks==count+1)
local receipt=sent[1].msg
assert(receipt.outcome=="applied" and not receipt.context and not receipt.total)
Session.IsHost=false
mail[receipt.type](receipt)
mail[receipt.type](receipt)
Session.IsHost=true
assert(#attacks==count+2 and #packets==1)
receive()
decline()
Session.IsHost=false
mail[receipt.type](sent[2].msg)
Session.IsHost=true
assert(ad.npcReady() and not next(api.pending()))
print("Player-held sequence, host-only State, identifier-only receipt and duplicate acknowledgment passed")

-- Existing After Damage uses an inclusive effective-HP denominator. The
-- saved route must launch only after the State barrier and only once.
DB.getOwner=noop
local blade=nodes[a.id..".weaponlist.blade"]
local follow=a.id..".weaponlist.other"
nodes[follow]={id=follow,name="Other"}
blade.pf1ad_after_damage="damage:weaponlist.other"
for _,threshold in ipairs({50,51,50,51,0}) do
    if threshold==51 and not DB.createChild then savedRows() end
    blade.pf1ad_after_rule=nil
    reset()
    blade.pf1ad_after_percent=threshold
    st.suppress(function() update(b,"hptemp",3) end)
    b.dr=8
    local done=0
    local linkedID=assert(ad.executeLink(a,b,"attack:weaponlist.blade",{},function(_,_,err)
        assert(not err,err)
        done=done+1
    end))
    receive()
    local changed=current("state","after")
    assert(st.history(changed).context.damagePath==blade.id and done==0 and #packets==0)
    if DB.createChild then assert(st.history(changed).context.afterRule,table.concat(messages," / ")) end
    check(changed,"ACTION.DAMAGEAPPLIED * 100 = ACTION.HPBEFORE * 50")
    decline()
    local rule
    if DB.createChild then
        rule=assert(api.afterDamageRule(blade.id,threshold))
        assert(st.history(changed)==nil)
        assert(api.afterDamageRule(blade.id,threshold)==rule)
        assert(DB.getName(node(rule))==blade.pf1ad_after_rule)
        local saved=TRRecords.readReaction(node(rule))
        assert(saved.enabled and saved.auto and #saved.conditions==(threshold==0 and 1 or 3))
        assert(saved.afterrecord=="weaponlist.blade" and saved.property==nil)
        api.remove(rule)
    end
    if threshold<=50 then
        assert(#packets==1 and done==0)
        receive()
        assert(st.history(current("state","after")).context.damagePath==follow)
        decline()
    end
    assert(#packets==0 and done==1 and not d.isActive(linkedID))
end
print("Saved percentage links and exact inclusive Power Words equivalent passed")

-- A weapon click has an executable origin but no attack result. Keep two
-- different rolls live, including identically named weapons and two targets.
do
    reset()
    blade.pf1ad_after_damage="off"
    local pc={id="charsheet.direct"}
    local sword={id=pc.id..".weaponlist.sword",name="Twin",type=0,properties="keen",pf1ad_damage_link="off"}
    local crossbow={id=pc.id..".weaponlist.bow",name="Twin",type=1,pf1ad_damage_link="off"}
    for _,v in ipairs({pc,sword,crossbow}) do nodes[v.id]=v end
    local oldPC,oldCreature=ActorManager.isPC,ActorManager.getCreatureNode
    ActorManager.isPC=function(v) return path(v)==a.id end
    ActorManager.getCreatureNode=function(v) if path(v)==a.id then return pc end return oldCreature(v) end
    local function damage(action,targets)
        local r=ActionDamageD20.getRoll(a,action)
        ActionsManager.actionDirect(a,"damage",{r},{targets or {b}})
    end
    local function direct(n,targets,mode)
        local _,action=CharManager.getWeaponDamageRollStructures(n)
        action.range=mode or action.range
        damage(action,targets)
    end
    local function inspect(target,melee)
        receive()
        local event=current("state","after")
        local h=st.history(event)
        local x=h.context
        assert(h.target==target.id and h.source==a.id and h.action and h.key)
        assert(not x.attackRoll and not x.attackResult and not x.attackTotal and not x.attackDice and not x.repeatable)
        if melee==nil then
            assert(not x.weaponKey and x.MELEE==nil and not h.attack)
        else
            assert(x.weaponKey==x.damageRoll and x.weaponKey and x.MELEE==melee and x.RANGED~=melee)
            check(event,"[ACTION.VALUE:MELEE] = "..(melee and "1" or "0"))
        end
        return event,x
    end
    do
        local calls,opening=0,ActionAttack.getRoll(a,PF1AutoDamageRecords.weaponAttack(crossbow,1))
        MGAttack={linkDamage=function(s,t,r,dmg)
            if s==a and t==b and r==opening and dmg.sType=="damage" then calls=calls+1 end
        end}
        crossbow.pf1ad_damage_link=""
        ActionsManager.actionDirect(a,"attack",{opening},{{b}})
        assert(calls==1 and #packets==1)
        receive()
        decline()
        crossbow.pf1ad_damage_link="off"
        MGAttack=nil
        reset()
    end
    -- A real unrelated attack resolves first, without a damage link.
    ActionsManager.actionDirect(a,"attack",{ActionAttack.getRoll(a,PF1AutoDamageRecords.weaponAttack(crossbow,1))},{{b}})
    local count=#attacks
    direct(sword,{b,c})
    direct(crossbow)
    packets[1],packets[3]=packets[3],packets[1]
    local outer,ranged=inspect(b,false)
    assert(ranged.weaponPath==crossbow.id and ranged.damagePath==crossbow.id)
    local second,m=inspect(c,true)
    local first,other=inspect(b,true)
    assert(m.weaponPath==sword.id and m.properties=="keen" and m.weaponKey==other.weaponKey)
    assert(st.history(first).key~=st.history(second).key and m.weaponKey~=ranged.weaponKey)
    assert(#attacks==count and not ad.repeatAttack(c,b,m.autoDamage,m.weaponKey,{},noop))
    assert(not ad.repeatAttack(a,c,ranged.autoDamage,m.weaponKey,{},noop))
    assert(ad.repeatAttack(a,c,m.autoDamage,m.weaponKey,{},noop))
    assert(#attacks==count+1 and attacks[#attacks].roll.sRange=="M")
    assert(st.history(outer).context.weaponPath==crossbow.id)
    assert(api.resume(first) and api.resume(second) and api.resume(outer))
    assert(not ad.repeatAttack(a,c,m.autoDamage,m.weaponKey,{},noop))
    reset()
    add("before","before")
    local prior=writes
    direct(sword)
    receive()
    local waiting=current("state","before")
    local pending=st.history(waiting)
    assert(writes==prior and pending.context.weaponKey and not pending.context.attackRoll)
    assert(st.history(waiting).context.MELEE==true)
    direct(crossbow)
    receive()
    local nested=current("state","before")
    assert(st.history(nested).context.MELEE==false)
    assert(api.resume(nested))
    local committed=current("state","after")
    assert(st.history(committed).context.weaponPath==crossbow.id and api.resume(committed))
    assert(st.history(waiting).context.MELEE==true)
    assert(api.resume(waiting) and not api.resume(waiting))
    local resumed=st.history(current("state","after"))
    assert(resumed.key==pending.key and resumed.context.weaponKey==pending.context.weaponKey)
    assert(resumed.mechanism=="damage" and resumed.context.weaponPath==sword.id and writes==prior+2)
    decline()
    api.remove("before")
    direct(sword,nil,"R")
    local _,alt=inspect(b,false)
    assert(not ad.repeatAttack(a,c,alt.autoDamage,alt.weaponKey,{},noop))
    decline()
    for _,action in ipairs({{label="Twin",range="M"},{label="Fire",range="R",bSpell=true,weaponPath=sword.id},
            {label="Twin",weaponPath=c.id..".weaponlist.blade"},{label="Generic"}}) do
        damage(action)
        local _,unknown=inspect(b,nil)
        assert(not unknown.weaponPath)
        decline()
    end
    do
        local builder=PF1AutoDamageBuilder
        local routine={id=pc.id..".pf1ad_routines.id-00001"}
        local one={id=routine.id..".components.id-00001",action="attack:weaponlist.sword",modifier="-2",count="2"}
        local two={id=routine.id..".components.id-00002",action="attack:weaponlist.bow",offset="-5",link="disabled"}
        nodes[one.id],nodes[two.id],nodes[routine.id]=one,two,routine
        local oldList,oldName=DB.getChildList,DB.getName
        DB.getName=function(n) return n.id:match("[^.]+$") end
        DB.getChildList=function(n,k)
            if n==routine and k=="components" then return {two,one} end
            if k=="damageactions" then return n.rows or {} end
            return oldList(n,k)
        end
        sword.pf1ad_damage_link="weaponlist.missing"
        assert(not builder.compile(a,routine))
        sword.pf1ad_damage_link="off"
        local steps=assert(builder.compile(a,routine))
        assert(#steps==3 and steps[1].weaponPath==sword.id and steps[3].weaponPath==crossbow.id)
        two.slot="2"
        assert(not builder.compile(a,routine))
        two.slot=nil
        local beforeCount=#attacks
        local oldEffect=b.effect
        b.effect=0
        assert(ad.runBuilder(a,routine))
        assert(#attacks==beforeCount+3 and attacks[beforeCount+1].roll.nMod==-2
            and attacks[#attacks].roll.nMod==-5 and ad.npcReady())
        one.action="attack:weaponlist.missing"
        assert(not ad.runBuilder(a,routine))
        one.action="attack:weaponlist.sword"
        local owner=DB.isOwner
        DB.isOwner=function() return true end
        Session.IsHost=false
        assert(builder.request(pc,routine) and pc.pf1ad_request:match("^id%-00001 "))
        assert(not ad.runBuilder(a,routine))
        Session.IsHost=true
        DB.isOwner=owner
        local previousUser,resolve,parent,getOwner=User,ActorManager.resolveActor,DB.getParent,DB.getOwner
        builder.onTabletopInit()
        DB.getParent=function() return pc end
        DB.getOwner=function() return "Ada" end
        User={getActiveIdentities=function(name) assert(name=="Ada"); return {"direct"} end}
        ActorManager.resolveActor=function(n) if n==pc then return a end return resolve(n) end
        pc["pf1ad_routines.id-00001"]=routine
        local delayed=true
        EffectManager.isDelayedUpdate=function() return delayed end
        local count=#attacks
        changes["charsheet.*.pf1ad_requestonAdd"]({})
        changes["charsheet.*.pf1ad_requestonUpdate"]({})
        assert(pc.pf1ad_request=="" and #attacks==count and not ad.npcReady())
        delayed=false
        GameManager.callEventFunctions("onEffectDelayedUpdateComplete")
        assert(#attacks==count+3 and ad.npcReady())
        EffectManager.isDelayedUpdate=nil
        routine["..."]=pc
        local drag={getSlot=function() return 1 end,setSlot=noop}
        drag.getType=function() return drag.kind end
        drag.setMetaData=function(k,v) drag[k]=v end
        drag.getMetaData=function(k) return drag[k] end
        ActionsManager.performMultiAction=function(d,actor,k) assert(actor==a);d.kind=k end
        assert(ad.dragRoutine(routine,drag))
        if native then
            local drop=script("DropReference",native.."/CoreRPG/scripts/manager_combat_drop.lua")
            drop.CombatDropManager=drop
            local handled,accepted=drop.handleActionDropEvent(drag,c.id)
            assert(handled and accepted)
        else
            assert(ActionsManager.actionDrop(drag,c))
        end
        assert(#attacks==count+6 and attacks[count+4].target==c and attacks[count+6].target==c)
        Session.IsHost=false
        DB.isOwner=function() return true end
        assert(ActionsManager.actionDrop(drag,c))
        Session.IsHost=true
        DB.isOwner=owner
        changes["charsheet.*.pf1ad_requestonUpdate"]({})
        assert(#attacks==count+9 and attacks[#attacks].target==c and TargetingManager.getFullTargets()[1]==b)
        do
            local button=script("BonusControl","extensions/PF1-Auto-Damage/src/campaign/routine_bonus.lua")
            local values=builder.bonuses(a,routine)
            button.bind(routine,values[3].selection)
            assert(button.onDoubleClick() and #attacks==count+10 and attacks[#attacks].target==b)
            assert(attacks[#attacks].roll.nMod==-5 and not attacks[#attacks].roll.sDesc:find("[FULL]",1,true))
            button.bind(routine,values[2].selection)
            assert(button.onDragStart(1,0,0,drag))
            -- Reorder and change the component after drag start. Resolve by ID on the host.
            one.order,one.modifier=4,"-7"
            Session.IsHost=false
            DB.isOwner=function() return true end
            assert(ActionsManager.actionDrop(drag,c))
            Session.IsHost=true
            DB.isOwner=owner
            changes["charsheet.*.pf1ad_requestonUpdate"]({})
            assert(#attacks==count+11 and attacks[#attacks].target==c and attacks[#attacks].roll.nMod==-7)
            one.order,one.modifier,one.count=nil,"-2","1"
            assert(not ad.runBuilder(a,routine,nil,values[2].selection))
            assert(not ad.runBuilder(a,routine,nil,"id-99999:1") and #attacks==count+11)
            one.count="2"
        end
        User,ActorManager.resolveActor,DB.getParent,DB.getOwner=previousUser,resolve,parent,getOwner
        -- One confirmed attack, two independently applied arrows. A separate
        -- Haste swing inherits only the first damage row.
        local oldQ=EffectManager
        Session.RulesetName="PFRPG"
        local haste=true
        EffectManager=setmetatable({
            hasTextOrTag=function(_,tag,opt)
                assert(opt.bIgnoreExpire)
                return tag=="Haste" and haste or tag=="DEADLYAIM"
            end,
            hasCondition=function(_,key) return key=="Flat-Footed" end,
            getBonusData=function() return {} end,getCompsDataByTag=function() return {} end,
            getMaxMod=function() return 0 end
        },{__index=oldQ})
        PF1MapGeometry={version=1,attackEligibility=function() return {map="map",effective={flanking=false}} end,
            measure=function() return 30 end}
        pc["attackbonus.base"]=8
        pc["pf1ad_combat.dice"]="2d6"
        sword.type,sword.pf1ad_damage_link,one.count=2,"","1"
        b.cmd=20
        haste=false
        local before=#attacks
        assert(ad.runBuilder(a,routine))
        assert(maneuverRoll.sType=="grapple" and maneuverRoll.sResult=="hit" and maneuverRoll.nMod==-2)
        assert(#attacks==before+1 and ad.npcReady() and not next(packets))
        sword.pf1ad_damage_link="weaponlist.bow"
        b.cmd=30
        assert(ad.runBuilder(a,routine) and maneuverRoll.sResult=="miss" and not next(packets))
        b.cmd=20
        assert(ad.runBuilder(a,routine) and #packets==1 and not packets[1].roll.bCritical)
        assert(#packets[1].roll.clauses==1 and not ad.npcReady())
        receive()
        decline()
        assert(ad.npcReady() and #attacks==before+3)
        do
            -- Force the generic wrapper to return an ordinary attack even for CM.
            -- Dispatch must call the native grapple builder and retain the CMB.
            local oldRoll,oldGrapple,oldWeapon=ActionAttack.getRoll,ActionAttack.getGrappleRoll,CharManager.getWeaponAttackRollStructures
            local oldAbility,oldLaunch=ActorManager35E,ActionsManager.roll
            local priorText=EffectManager.hasTextOrTag
            EffectManager.hasTextOrTag=function(_,tag) return tag=="POWERATTACK" end
            ActorManager35E={getAbilityBonus=function() return 6 end}
            pc["attackbonus.grapple.misc"]=4
            sword.stat,sword.pf1ad_damage_link="strength",""
            b.ac_final=12
            ActionAttack.getRoll=function(actor,act)
                local result=oldRoll(actor,act)
                result.sType="attack"
                return result
            end
            local order={}
            ActionsManager.roll=function(actor,targets,r)
                order[#order+1]=r.sType
                return oldLaunch(actor,targets,r)
            end
            if native then
                -- Run actual 3.5E weapon metadata, PFRPG grapple and CMD verdict.
                sword["..."]=pc
                CharReference.ActorManager.resolveActor=function(sheet) assert(sheet==pc);return a end
                CharManager.getWeaponAttackRollStructures=function(node,...)
                    if node==sword then return CharReference.getWeaponAttackRollStructures(node,...) end
                    return oldWeapon(node,...)
                end
                local ref=AttackReference
                ref.ActionAttack=ref
                ref.ActionAttackCore.decodeRollData=noop
                ref.ActorManager35E=DefenseReference
                ref.OptionsManager={isOption=noop}
                ref.ActionCore.isActionText=function() return true end
                ref.DiceRollManager.getActorDice=function() return {{result=12}} end
                ref.onPreAttackResolve,ref.onAttackResolve,ref.onPostAttackResolve=noop,noop,noop
                ref.ActionsManager={createActionMessage=function() return {} end}
                ref.GameManager={callEventFunctions=noop}
                ActionAttack.getGrappleRoll=ref.getGrappleRoll
                nativeGrapple=ref.onGrapple
            else
                ActionAttack.getGrappleRoll=oldRoll
            end
            local oldRows=DB.getChildList
            local third={id=routine.id..".components.id-00003",action=two.action,link="disabled",order=3}
            nodes[third.id]=third
            DB.getChildList=function(node,k)
                if node==routine and k=="components" then return {one,two,third} end
                return oldRows(node,k)
            end
            two.order=1
            for _,pos in ipairs({0,2,4}) do
                one.order=pos
                for _,cmd in ipairs({20,30}) do
                    order,b.cmd={},cmd
                    maneuverRoll=nil
                    assert(ad.runBuilder(a,routine))
                    assert(maneuverRoll and maneuverRoll.nMod==13,table.concat(messages," / "))
                    assert(maneuverRoll.nDefenseVal==cmd and maneuverRoll.sResult==(cmd==20 and "hit" or "miss"))
                    assert(#order==3 and order[pos/2+1]=="grapple" and ad.npcReady() and not next(packets))
                end
            end
            -- Explicit On Hit is a distinct native damage action. Hold the
            -- following attack until its blocking State reaction is released.
            reset()
            order,one.order,b.cmd,sword.pf1ad_damage_link={},2,20,"weaponlist.bow"
            assert(ad.runBuilder(a,routine))
            assert(table.concat(order,",")=="attack,grapple,damage" and #packets==1)
            assert(not receive().roll.bCritical and not ad.npcReady() and #order==3)
            decline()
            assert(ad.npcReady() and table.concat(order,",")=="attack,grapple,damage,attack")
            one.order,b.cmd,sword.pf1ad_damage_link=4,30,""
            local bonus=script("CMBControl","extensions/PF1-Auto-Damage/src/campaign/routine_bonus.lua")
            local oldResolve=ActorManager.resolveActor
            ActorManager.resolveActor=function(v) if v==pc then return a end return oldResolve(v) end
            bonus.bind(routine,builder.bonuses(a,routine)[3].selection)
            order,c.cmd,c.ac_final={},24,12
            assert(bonus.onDragStart(1,0,0,drag))
            if native then
                assert(DropReference.handleActionDropEvent(drag,c.id))
            else assert(ActionsManager.actionDrop(drag,c)) end
            assert(#order==1 and maneuverRoll.nDefenseVal==24 and maneuverRoll.sResult=="hit")
            assert(not maneuverRoll.sDesc:find("[FULL]",1,true) and not next(packets))
            assert(bonus.onDoubleClick() and #order==2 and maneuverRoll.nDefenseVal==30 and ad.npcReady())
            ActorManager.resolveActor=oldResolve
            c.cmd,c.ac_final,b.ac_final,one.order,two.order,sword.stat=nil,nil,nil,nil,nil,nil
            nativeGrapple,DB.getChildList,EffectManager.hasTextOrTag=nil,oldRows,priorText
            ActorManager35E,ActionsManager.roll=oldAbility,oldLaunch
            ActionAttack.getRoll,ActionAttack.getGrappleRoll,CharManager.getWeaponAttackRollStructures=oldRoll,oldGrapple,oldWeapon
            print("Mixed CM first/middle/last, native CMB versus CMD, individual CM drop and double-click passed")
        end
        sword.type,sword.pf1ad_damage_link,b.cmd=0,"off",nil
        haste=true
        print("Host and owner drops, mixed grapple, implicit damage suppression and explicit On Hit passed")
        one.action,one.count,one.link,one.sneak="attack:weaponlist.bow","1","replace","on"
        one.haste,one.offset="template","-5"
        two.action="attack:weaponlist.sword"
        local firstRow={id="arrow1",action="weaponlist.bow",modifier="1"}
        local secondRow={id="arrow2",action="weaponlist.bow",critical="off",precision="off",original="on"}
        nodes.arrow1,nodes.arrow2=firstRow,secondRow
        one.rows={firstRow,secondRow}
        local plan,preview=builder.compile(a,routine)
        assert(plan and preview[1]:find("no crit") and preview[3]:find("If hasted"))
        firstRow.base="2"
        assert(not builder.compile(a,routine))
        firstRow.base=nil
        haste=false
        builder.grant(a,plan)
        haste=true
        assert(#plan==2)
        local links={}
        MGAttack={linkDamage=function(s,t,r,dmg,bases) links[#links+1]={s,t,r,dmg,bases} end}
        local function launch()
            local before=#links
            reset()
            b.threat=true
            assert(ad.runBuilder(a,routine))
            b.threat=nil
            assert(#packets==1 and packets[1].roll.bCritical)
            local l=links[#links]
            assert(#links==before+1 and l[1]==a and l[2]==b and l[3]==attacks[#attacks].roll and l[4].bCritical)
            assert(attacks[#attacks].roll.nMod==-9)
            local clauses=packets[1].roll.clauses
            assert(clauses[1].modifier==(routine.compact and 6 or 7) and clauses[2].mult==1)
            receive()
            local h=st.history(current("state","after"))
            assert(h.context.damageIndex==1 and h.context.critical and not next(packets))
            decline()
            assert(#packets==1 and not packets[1].roll.bCritical)
            assert(#packets[1].roll.clauses==1 and packets[1].roll.clauses[1].modifier==6)
            receive()
            local h2=st.history(current("state","after"))
            assert(#links==before+2 and links[#links][3]==l[3]) -- same weapon, second arrow
            assert(h2.context.damageIndex==2 and h2.context.attackRoll==h.context.attackRoll)
            assert(h2.context.damageRoll~=h.context.damageRoll and h2.key~=h.key and not next(packets))
        end
        -- Without an automatic opening, only the first successful hit
        -- gets the override. Neither a miss nor preview consumes it.
        local condition=EffectManager.hasCondition
        EffectManager.hasCondition=function() return false end
        pc["pf1ad_combat.sneakmode"]="next"
        b.miss=true
        assert(ad.runBuilder(a,routine) and ad.npcReady())
        b.miss=nil
        assert(pc["pf1ad_combat.sneakmode"]=="next")
        launch()
        assert(pc["pf1ad_combat.sneakmode"]=="auto")
        decline()
        assert(#packets[1].roll.clauses==1)
        EffectManager.hasCondition=condition
        assert(#packets==1 and attacks[#attacks].roll.nMod==-4)
        receive()
        assert(links[#links][3]==attacks[#attacks].roll)
        assert(st.history(current("state","after")).context.grant=="haste")
        decline()
        assert(not next(packets) and ad.npcReady())
        launch()
        haste=false
        decline()
        assert(not next(packets) and ad.npcReady())
        haste=true
        launch()
        commands.autofullattack(nil,"stop")
        assert(not next(api.pending()) and not next(packets) and ad.npcReady())
        routine.compact,routine.common=1,"-2"
        one.extra,one.modifier,one.link="weaponlist.bow",nil,nil
        crossbow.pf1ad_damage_link=""
        launch()
        local desc=attacks[#attacks].roll.sDesc
        assert(desc:find("[Common ATK: -2]",1,true) and desc:find("[Attack Adjustment: -5]",1,true))
        decline()
        assert(#packets==1 and attacks[#attacks].roll.nMod==-4)
        assert(not attacks[#attacks].roll.sDesc:find("Attack Adjustment",1,true))
        receive()
        decline()
        assert(not next(packets) and ad.npcReady())
        do
            reset()
            local count=#attacks
            local ability,damageBuilder=ActorManager35E,CharManager.getWeaponDamageRollStructures
            ActorManager35E={getAbilityBonus=function() return 4 end}
            CharManager.getWeaponDamageRollStructures=function(node)
                local actor,damage=damageBuilder(node)
                damage.clauses[1]={modifier=4,stat="strength",statmult=1}
                return actor,damage
            end
            one.ability,one.offmult="1.5","0.5"
            crossbow.stat,crossbow.bonus="dexterity",1
            local key=builder.bonuses(a,routine)[1].selection
            crossbow.bonus=2
            assert(ad.runBuilder(a,routine,nil,key))
            local attack=attacks[#attacks].roll
            assert(attack.nMod==5 and attack.sDesc:find("[DA: -3]",1,true) and not attack.sDesc:find("[FULL]",1,true))
            for i=1,2 do
                assert(#packets==1 and packets[1].roll.clauses[1].modifier==9)
                assert(#packets[1].roll.clauses==3-i)
                receive()
                assert(st.history(current("state","after")).context.damageIndex==i)
                decline()
            end
            assert(#attacks==count+1 and not next(packets) and ad.npcReady())
            one.ability,one.offmult,crossbow.stat,crossbow.bonus=nil,nil,nil,nil
            ActorManager35E,CharManager.getWeaponDamageRollStructures=ability,damageBuilder
            print("Single iterative with live weapon, ability, DA, Haste modifier and two ordered damage rolls passed")
        end
        do
            reset()
            one.extracombined,one.extracritical=1,1
            local key=builder.bonuses(a,routine)[1].selection
            b.threat=true
            local before=#links
            assert(ad.runBuilder(a,routine,nil,key))
            local r=receive().roll
            assert(r.bCritical and #r.clauses==3 and r.clauses[3].modifier==6 and r.clauses[3].mult~=1)
            assert(#links==before+1 and links[#links][5][2]==3)
            decline()
            assert(not next(packets) and ad.npcReady())
            one.extracombined=nil
            assert(ad.runBuilder(a,routine,nil,key))
            receive()
            decline()
            assert(receive().roll.bCritical)
            decline()
            one.extracritical,b.threat=nil,nil
        end
        crossbow.pf1ad_damage_link="off"
        reset()
        local before=#links
        assert(ad.runBuilder(a,routine,nil,builder.bonuses(a,routine)[1].selection))
        assert(#links==before+1 and #packets==1) -- explicit weapon even without the primary
        receive()
        decline()
        MGAttack=nil
        EffectManager=oldQ
        Session.RulesetName="3.5E"
        PF1MapGeometry=nil
        print("Manyshot-like ordered children, verified hit, precision, Haste template, removal and cancellation passed")
        b.effect=oldEffect
        DB.getChildList,DB.getName=oldList,oldName
        print("PC routine order, repeated offsets, invalid slots, ownership and missing records passed")
    end
    local cfg=TRRecords.cleavingFinish("source",a.id)
    cfg.enabled=true
    PF1MapGeometry={version=1,getActor=function(id) return {id=id,map="test"} end,
        registerReaction=noop,reach=function() return {status="valid",effective=10,cells={{}}} end,
        getMap=function() return {units=5} end,nearby=function() return {[b.id]=b,[c.id]=c} end,
        attackEligibility=function() return {geometry={inReach=true},effective={cover="none"}} end}
    api.register(cfg)
    local function attempt(fn,expected)
        reset()
        local previous=#attacks
        local uses=spent
        fn()
        receive()
        local event=current("state","after")
        local offered=prompt.p.alternates.source
        assert((offered~=nil)==expected)
        if expected then
            assert(#offered==1 and offered[1]==c.id)
            c.miss=true
            accept("source")
            c.miss=nil
            assert(attacks[#attacks].target==c and attacks[#attacks].roll.sRange=="M")
        else decline() end
        assert(#attacks==previous+(expected and 1 or 0) and spent==uses+(expected and 1 or 0))
        assert(not api.context(event))
    end
    attempt(function() direct(crossbow) end,false)
    attempt(function() damage({label="Generic"}) end,false)
    attempt(function() direct(sword) end,true)
    ActorManager.isPC,ActorManager.getCreatureNode=oldPC,oldCreature
    local _,components=CombatManager2.parseAttackLine(a,"pair")
    damage(components[2])
    local _,npc=inspect(b,false)
    assert(npc.attackLabel=="Spit" and not npc.weaponPath)
    c.miss=true
    assert(ad.repeatAttack(a,c,npc.autoDamage,npc.weaponKey,{},noop))
    assert(attacks[#attacks].roll.sRange=="R" and attacks[#attacks].roll.nMod==9)
    c.miss=nil
    decline()
    damage(components[1])
    inspect(b,true)
    decline()
    attempt(function() damage(components[2]) end,false)
    attempt(function() damage(components[1]) end,true)
    api.remove(cfg.id)
    PF1MapGeometry=nil
    print("Direct PC and NPC weapon origins, mode, target isolation, replay and missing evidence passed")
end

-- The State producer does not need a Power Words evaluator.
PF1StatEffects=nil
reset()
add("proposal","before")
ActionHealthD20.apply(a,b,{sType="heal",sDesc="[HEAL]",nTotal=3})
local healing=st.history(current("state","before"))
assert(healing.proposed.hp==8 and healing.before.hp==5)
decline()
assert(st.history(current("state","after")).context.HEALING==3)
decline()
if native then
    ActionHealthD20.apply(a,b,{sType="damage",sDesc="[DAMAGE] [TYPE: nonlethal (1d6=5)]",nTotal=5,nl=5})
    local nl=st.history(current("state","before"))
    assert(nl.proposed.nonlethal==5 and nl.proposed.hp==8 and nl.proposed.temp==2)
    decline()
    assert(st.history(current("state","after")).after.nonlethal==5)
    decline()
    ActionHealthD20.apply(a,b,{sType="heal",sDesc="[HEAL] [TEMP]",nTotal=8})
    local grant=current("state","before")
    assert(st.history(grant).proposed.temp==8 and api.resume(grant,"cancel"))
end
assert(not next(api.pending()))
print("Healing and optional Power Words absence passed")
