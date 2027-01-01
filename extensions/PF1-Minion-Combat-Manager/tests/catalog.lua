-- Run from repository root. Real Minion / AD / Spell Targeting modules with a memory CT.
local function load(name,package,file)
    local env=setmetatable({},{__index=_G})
    _G[name]=env
    setfenv(assert(loadfile("extensions/PF1-"..package.."/src/scripts/"..file..".lua")),env)()
    return env
end
local m="Minion-Combat-Manager"
local c=load("MCMCatalog",m,"catalog")
local gen=load("MCMGeneration",m,"generation")
local ai=load("MCMActive",m,"active")
local stats=load("MCMStats",m,"stats")
local shapes=load("PF1SpellTargetRules","Spell-Targeting","target_rules")
load("PF1AutoDamageRecords","Auto-Damage","manager_auto_damage_records")
local links=load("PF1AutoDamageLinks","Auto-Damage","links")
Session={IsHost=true,RulesetName="PFRPG"}
local spider="Poison (Ex) Bite—injury; save Fort DC 14; frequency 1/round for 6 rounds; effect 1d2 Str damage; cure 1 save."
local rows=c.scan({specialattacks="poison, grab, rend (2 claws, 1d6+7), constrict, pounce, rake, rock throwing (60 ft.)",details=spider})
for _,k in ipairs({"grab","rend","constrict","pounce","rake","rock"}) do assert(rows[k].owner=="routine") end
assert(not rows.poison.reason,rows.poison.reason)
local p=rows.poison.profile
assert(p.checks==6 and p.frequency.unit=="round" and p.effects.failure[1].ability=="STR" and p.baseDC==14)
local d=c.scan({specialattacks="disease",details="Disease (Ex) Bite injury; save Fortitude DC 18; onset 1d3 days; frequency 1/day; effect 1d3 Dex and 1d3 Con damage; cure 2 consecutive saves."}).disease
assert(not d.reason and d.profile.onset.unit=="day" and #d.profile.effects.failure==2 and d.profile.cure.consecutive)
assert(c.scan({specialattacks="poison"}).poison.reason)
assert(c.scan({spelllike="1/day - poison"}).poison.owner=="spell")
assert(c.scan({specialattacks="breath weapon (fire)"}).breath.reason)
local direct=c.direct("1d6 Strength damage and 2 Cha drain")
assert(#direct.items==2 and direct.items[1].amount=="1d6" and direct.items[2].kind=="abilityDrain")
for _,stat in ipairs({"Str","Dex","Con","Int","Wis","Cha"}) do
    assert(c.direct("2 "..stat.." penalty for 1d4 rounds").items[1].duration.amount=="1d4")
end
assert(not c.direct("1d4 Str penalty"))
for _,s in ipairs({"rage","smite evil","trample","frightful presence","active gaze","passive gaze","swallow whole","web"}) do
    local _,item=next(c.scan({specialattacks=s}))
    assert(item and item.reason,s)
end
local native=c.scan({defensiveabilities="regeneration 10 (fire), fast healing 5",sr=16})
assert(native.fast and native.regen and native.sr)
local ct="combattracker.list.id-00001"
local db,children,encoded={},{},{}
local function create(path)
    if not db[path] then
        local parent=path:match("^(.*)%.[^.]+$")
        if parent then
            create(parent)
            children[parent][#children[parent]+1]=path
        end
        db[path],children[path]={},{}
    end
    return path
end
create(ct)
local function field(path,k) return k and path.."."..k or path end
DB={getPath=field,findNode=function(path) return db[path] and path end,
    getName=function(p) return p:match("[^.]+$") end,isReadOnly=function() return false end,
    getChild=function(p,k) return DB.findNode(field(p,k)) end,
    createChild=function(p,k) return create(field(p,k)) end,
    getValue=function(p,k,default) return db[p] and db[p][k] or default end,
    getChildList=function(p,k) return children[field(p,k)] or {} end,
    setValue=function(p,k,typ,v)
        local sub,f=k:match("^(.*)%.([^.]+)$")
        if sub then create(field(p,sub));db[field(p,sub)][f]=v end
        db[p][k]=v
    end}
Utility={encodeJSON=function(v) encoded[#encoded+1]=v; return tostring(#encoded) end,
    decodeJSON=function(s) return encoded[tonumber(s)] end}
ActorManager={isPC=function() return false end,isRecordType=function() return true end,getCreatureNode=function(a) return a end,
    getCTNode=function(a) return a end,resolveActor=function(a) return a end}
local definitions,charges={},1
local rm={API_VERSION=2,listDefinitions=function() return {definitions=definitions} end,
    defineAffliction=function(def) definitions[def.key]=def;return {ok=true} end,
    registerResource=function(owner,key,spec)
        assert(owner==ct and spec.recharge.amount=="1d4")
        return {ok=true,owner=ct,id=key}
    end,bindAction=function(owner,path)
        assert(path:match("%.actions%.id%-%d+$"))
        db[path].pf1rmbound=1
        return {ok=true}
    end,getAvailability=function() return {ok=true,available=charges,ready=charges>0} end,
    resolveImmediate=function() end}
PF1ResourceManager=rm
assert(gen.registerProfile(rm,p)==gen.registerProfile(rm,c.scan({details=spider}).poison.profile))
assert(gen.registerProfile(rm,c.scan({details=spider:gsub("14","15")}).poison.profile)~=p.key)
local src=db[ct]
src.specialattacks="breath weapon (30-ft. cone, 6d6 fire, Reflex DC 17 half, usable every 1d4 rounds), poison"
src.text=spider
src.atk="touch +5 melee (1d6 Strength damage) or claw +2 (1d4 plus poison, Fort DC 14)"
PF1SpellTargeting={castNative=function() error("Planning dispatched an action") end}
local function generate()
    local list=gen.generate(ct)
    local b=list.breath
    assert(not b.reason,b.reason)
    assert(b.path and db[b.path].savedcmod==17)
    return gen.read(ct)
end
local data=generate()
local breath=data.breath
local actor={id=ct,generated=data,state={standard=true},x=0,y=0,map="map"}
local step={attack={range="M"},damage={clauses={{dice={"d6"}}}}}
gen.attach(actor,{},step,{},"(1d6 strength damage)")
assert(step.lossBound and step.noWeaponDamage and step.riders[1].items[1].ability=="STR")
local fang={}
gen.attach(actor,{},fang,{},"(1d6 plus poison)")
assert(fang.riders[1].key==p.key)
local claw={}
gen.attach(actor,{},claw,{},"(1d4)")
assert(not claw.riders)
local cast=db[breath.path]
assert(cast["pf1at.shape"]=="cone" and cast.onmissdamage=="half")
assert(links.route(breath.path,"hit").links[1].onSaveSuccess)
cast.gmnote="edited"
local srcToken={x=0,y=0,size=1,id=ct}
local victim={x=3,y=0,size=1,id="victim"}
local map={actors={[ct]=srcToken,victim=victim}}
local geo={getActor=function() return srcToken end,getMap=function() return map end,cover=function() return {kind="none"} end}
PF1MapGeometry=geo
local t={native=create("victim"),hp=10,id="victim"}
db.victim.reflexsave=6
MCMActor={opponent=function(id) return id=="victim" end}
MCMEffects={snapshot=function() return {immune={},resist={}} end}
PF1AutoDamageCasts={executeTracked=function() end}
local function offer()
    local plan={cache={},npc=actor,template={allowRanged=1},owner={},byID={victim=t},targets={t}}
    local choice
    ai.offer(plan,nil,function(_,v) choice=v end)
    return choice
end
local action=assert(offer())
assert(math.abs(action.outcome.expected-15.625)<1e-7 and action.outcome.kill>0)
map.actors.ally={x=2,y=0,size=1}
assert(not offer())
map.actors.ally=nil
local calls=0
rm.newActionId=function() return "one" end
rm.reserveUse=function(q) assert(q.source==breath.path);return {reserved=true,ticket=1} end
rm.commitUse=function() charges=charges-1;return {committed=true} end
rm.dispatchPaid=function(_,path,fn) fn();return {ok=true} end
MCMModifiers={ownCast=function() end}
PF1SpellTargeting.castNative=function(path,_,targets) assert(path==breath.path and targets.actors[1]=="victim"); calls=calls+1;return true end
PF1AutoDamageCasts.executeTracked=function(_,ids,fn,done) assert(fn("ctx"));done("ctx");return "ctx" end
assert(ai.cast(actor,action,function() end) and calls==1 and charges==0)
assert(generate().breath.path==breath.path and cast.gmnote=="edited" and not offer())
assert(#DB.getChildList(ct,"spellset.mcmabilities.levels.level0.spells")==1)
local ui=load("MCMUI",m,"ui")
assert(ui.describe(action):find("Breath Weapon") and ui.detail(action):find("DC 17"))
charges=1
local dmg=db[breath.path:gsub("00001$","00002")..".damagelist.base"]
dmg.bonus=4
assert(not offer() and gen.generate(ct).breath.reason and dmg.bonus==4)
dmg.bonus=0
local function parse(s) return c.scan({specialattacks=s}) end
local web=c.scan({specialattacks="web (8/day, 50 ft., Escape Artist DC 14, 6 hp)",atk="web +7 ranged touch (entangled)"}).web
assert(web.owner=="weapon" and not web.reason and web.attack==7 and web.escape==14)
assert(parse("stunning fist (4/day, Will DC 15)").stunning.reason)
local stun=parse("stunning fist (4/day, DC 15)").stunning
assert(stun.dc==15 and stun.link.items[1].name=="Stunned")
local economy=load("MCMEconomy",m,"economy")
actor.generated={web=web,stunning=stun}
web.price,stun.price={id="web"},{id="stun"}
actor.sizeCategory,t.sizeCategory=0,1
assert(ai.canWeb(actor,t))
t.sizeCategory=2
assert(not ai.canWeb(actor,t))
t.sizeCategory,t.effects=0,"entangled"
assert(not ai.canWeb(actor,t))
t.effects=nil
local ref={profiles={{name="unarmed strike"}},steps={{},{}}}
assert(ai.stunSlot({profiles={{name="staff"},{name="unarmed strike"}},steps={{},{}}})==2)
db["combattracker.round"]={[0]=1}
rm.reserveUse=function(q) assert(q.uses[1].id=="stun");return {reserved=true,ticket=2} end
assert(ai.canStun(actor,ref))
ai.declare(actor,t,ref,1,{stun=true})
ai.declare(actor,t,ref,2,{stun=true})
assert(not ai.canStun(actor,ref) and ref.steps[1].riders[1].dc==15 and not ref.steps[2].riders and charges==0)
local disease={generated={disease=d}}
d.link={value="affliction",key="d"}
local bite={}
gen.attach(disease,{},bite,{name="bite"},"(1d8)")
assert(bite.riders and bite.riders[1].key=="d")
local mixed={damage={clauses={{modifier=1},{modifier=2},{modifier=3},{modifier=4}}}}
gen.attach({generated=data},{},mixed,{},"(1d6 plus 1d4 fire plus 1d4 con damage plus 1d4 cold)")
assert(#mixed.damage.clauses==3 and mixed.damage.clauses[3].modifier==4 and mixed.riders[1].items[1].ability=="CON")
local effect=create(ct..".effects.web")
db[effect].label,db[effect].isactive="STACK; Web DC 14; Entangled",1
MCMRun,MCMManual,MCMTurn={running=function() end},{busy=function() end},{suspended=function() end,tell=error}
MCMActor.incapacitated=function() end
CombatManager={getActiveCT=function() return ct end}
local callback,removed
PF1SkillChecks={apiVersion=1,execute=function(q,fn)
    assert(q.dc==14 and q.skill=="Escape Artist")
    callback=fn
    return function() end
end}
EffectManager={removeEffectByNode=function(n,e) assert(not removed and e==effect);removed=true end}
gen.escape(ct)
gen.cancel()
callback({status="resolved",success=true})
assert(not removed)
gen.escape(ct)
callback({status="resolved",success=false})
assert(not removed)
gen.escape(ct)
callback({status="resolved",success=true})
callback({status="resolved",success=true})
assert(removed)
PF1CombatRewind={isRestoring=function() return true end}
assert(not gen.generate(ct))
PF1CombatRewind=nil
PF1ResourceManager=nil
assert(gen.generate(ct).breath.reason)
print("Ability catalog, canonical profiles, direct and injury links, native generation, area scoring, payment, refresh and rewind passed")

-- Host-confirmed modes, target isolation and session reminders.
PF1ResourceManager=rm
local modes=load("MCMModes",m,"modes")
local registrations={}
PF1TR={api={register=function(r) registrations[r.id]=r end,remove=function(k) registrations[k]=nil end}}
src.specialattacks="rage (6 rounds/day), smite evil 1/day (+3 attack, +6 damage, +3 deflection), frightful presence (60 ft., Will DC 16), gaze (30 ft., Fort DC 18)"
src.atk,src.text="",""
for _,id in ipairs({"fear","gaze","rage","smite"}) do
    DB.setValue(ct,"mcmabilities."..id..".confirmed","number",1)
end
rm.registerResource=function(owner,key,spec)
    assert(spec.maximum==6 or spec.maximum==1)
    return {owner=owner,id=key,ok=true}
end
local modesList=gen.generate(ct)
assert(modesList.rage.price and modesList.smite.price)
assert(registrations["mcm:gaze:"..ct].phase=="turnStart" and registrations["mcm:fear:"..ct].costs.turn==1)
gen.reminders(ct)
assert(not next(registrations))
CombatManager.getAllCombatantNodes=function() return {ct} end
gen.reconcile()
assert(registrations["mcm:gaze:"..ct].source=="enemy")
local effects={}
DB.getParent=function(p) return p:match("^(.*)%.[^.]+$") end
EffectManager.addEffectByTable=function(n,e)
    local id=create(ct..".effects.e"..(#effects+1))
    db[id].label=e.sName
    effects[#effects+1]=e
    return id
end
EffectManager.removeEffectByNode=function(n,e) db[e].isactive=0 end
rm.reserveUse=function(q) return {reserved=true,ticket=q.uses[1].id} end
charges=3
actor.generated=gen.read(ct)
local option=assert(modes.offer({npc=actor,base=4,template={allowMelee=1}},t,{
    attack={hasMelee=true,profiles={{type="melee"}},steps={{attack={stat="strength"}}}},
    outcome={components={{hit=.75}}}}))
assert(option.rage and option.control==1.5 and charges==3)
modes.activate(ct)
assert(charges==2 and not pcall(modes.activate,ct))
modes.upkeep(ct)
assert(charges==2)
db["combattracker.round"][0]=2
modes.upkeep(ct)
assert(charges==1)
modes.command(ct,"calm")
assert(effects[2].sName=="Fatigued" and effects[2].nDuration==4)
ActorHealthManager={isDyingOrDead=function() return false end}
TargetingManager={getFullTargets=function() return {"victim"} end}
assert(not pcall(modes.command,ct,"smite") and charges==1)
db.victim.alignment="Lawful Evil"
modes.command(ct,"smite")
assert(charges==0 and effects[3].sTargets=="victim" and not pcall(modes.command,ct,"smite"))
print("Rage activation, upkeep, fatigue, Smite alignment and TRM registration lifecycle passed")
src.specialattacks="trample (2d8+12, DC 20), swallow whole (1d6 acid, AC 12, 8 hp)"
for _,id in ipairs({"trample","swallow"}) do DB.setValue(ct,"mcmabilities."..id..".confirmed","number",1) end
local list=gen.generate(ct)
assert(list.trample.path and not list.trample.reason and db[list.trample.path].onmissdamage=="half" and not db[list.trample.path]["pf1at.shape"])
assert(list.swallow.internal=="1d6 acid" and not list.swallow.reason)
print("Trample single victim save and Swallow Whole profile passed")
