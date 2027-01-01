-- Reuse the tactical harness with real Geo, Auto Damage and native parser
-- where authorized private rulesets are available. No live token or dice.
local env=...
local mover,target,put,map,loadScript=env.mover,env.target,env.put,env.map,env.loadScript
local manager,geo,ad=MCMManual,PF1MapGeometry,PF1AutoDamageMechanics
local function check(a,b) assert(math.abs(a-b)<1e-7,tostring(a).." not "..tostring(b)) end
local function noop() end
local old={}
for _,key in ipairs({"Interface","TargetingManager","Input","EffectManager","OptionsManager","CombatManager2",
    "ActionCore","StringManager","DiceManager","ActionDamageCore","ActorManager35E","ActionsManager","PF1AutoDamage",
    "CombatRecordManager","ModifierManager","ActorManager","CombatManager","DB","DataCommon"}) do old[key]={_G[key]} end
local function copy(t)
    local x={}
    for k,v in pairs(t or {}) do x[k]=v end
    return x
end
local orig=copy(mover)
ActorManager,DB,CombatManager=copy(ActorManager),copy(DB),copy(CombatManager)
ActorManager.getCTNode=function(a) if not a.sheet then return a end end
ActorManager.getCreatureNode=function(a) return a end
local on,after,adds={},nil,0
DB.addHandler=function(_,event,fn) on[event]=fn end
DB.removeHandler=function(_,event) on[event]=nil end
DB.getParent=function(list) return list.parent end
local external={label="Staggered",duration=2}
EffectManager={hasCondition=function(a,key,o)
    assert(o.bIgnoreExpire)
    for _,v in ipairs(a.effects or {}) do if v.label==key and v.isactive~=0 then return true end end
end,addEffectByTable=function(a,e)
    assert(e.sName=="Staggered" and e.nDuration==0)
    adds=adds+1
    a.effects={{label=e.sName,duration=0}}
    return a.effects[1]
end}
CombatRecordManager={getRecordTypePostAddCallback=function() return after end,
    setRecordTypePostAddCallback=function(_,fn) after=fn end}
local native=function(info)
    info.nodeCT.effects={external}
    return "native"
end
after=native
CombatManager.getAllCombatantNodes=function() return {mover} end
mover.specialqualities="Undead traits, Staggered (Ex)"
MCMQualities.onTabletopInit()
assert(adds==1 and MCMActor.read("m").state.one)
MCMQualities.existing()
assert(adds==1)
mover.effects={}
assert(after({nodeCT=mover})=="native" and adds==1 and mover.effects[1]==external)
mover.effects={}
on.onChildDeleted({parent=mover})
assert(adds==2 and external.duration==2)
mover.effects={}
mover.specialqualities="Zombie, undead traits, immune to staggered"
MCMQualities.reconcile(mover)
assert(adds==2)
MCMQualities.onTabletopClose()
assert(after==native and not next(on))
print("Native-first Staggered post-add, reconciliation and expiry passed")

MGRegistry.remove("guard1")
MGRegistry.remove("guard2")
mover.specialattacks,mover.specialqualities,mover.feats="pounce","",""
local function options(x,spent)
    put("victim",x,5)
    local n=MCMActor.read("m")
    n.state=MCMEconomy.state(n,spent)
    local p=MCMPlan.generate(n,{id=1009},MCMTemplates.get("Mindless"))
    local items={}
    for _,v in ipairs(p.pool) do
        items[v.kind=="approach" and v.target..v.movement or v.kind]=v
        if v.kind=="approach" then assert(not v.attack and v.path and v.cost>0) end
    end
    return items,p
end
local rows=options(14)
assert(rows.charge and rows.pounce and rows.victimdouble.cost==40)
-- Render actual returned points without a second planning call or token write.
local oldPreview,oldSearch=geo.previewPath,geo.tacticalSearch
local shown,clears=nil,0
local button={setValue=noop,setVisible=noop,setStateText=noop,setTooltipText=noop}
Interface={openWindow=function() return setmetatable({close=noop},{__index=function() return button end}) end}
geo.tacticalSearch=function() error("Hover searched") end
geo.previewPath=function(actor,path,snapshot,kind)
    assert(geo.isCurrent(snapshot) and actor=="m" and (kind=="normal" or kind=="double"))
    shown=path
    return function() shown=nil; clears=clears+1 end
end
local actions={rows.charge,rows.pounce,rows.victimdouble,{kind="end"}}
env.select({npc={name="test"},plan={template={name="test"},groups={{indices={1}},{indices={2}},{indices={3}}},actions=actions}})
for i=1,3 do
    MCMUI.hover(i,true)
    assert(shown==actions[i].path and shown[#shown].x==actions[i].destination.x)
end
MCMUI.hover(3,false)
assert(not shown and clears==3 and geo.getActor("m").x==5)
MCMUI.hover(1,true)
env.close()
assert(not shown and clears==4)
geo.previewPath,geo.tacticalSearch=oldPreview,oldSearch
local saved=mover.attacks
mover.attacks={}
assert(options(24).victimdouble,"Movement depends on an executable attack")
mover.attacks=saved
local far=options(24)
assert(not far.charge and far.victimdouble.cost==60 and far.victimdouble.destination.x<23)
assert(options(18).victimdouble.cost==60)
put("other",24,15)
local two=options(23)
assert(two.victimdouble and two.otherdouble)
MGRegistry.remove("other")
MGRegistry.geometry(map,{{ax=8,ay=4,bx=8,by=7}})
local detour=options(14)
assert(not detour.charge and detour.victimdouble)
MGRegistry.geometry(map,{{ax=8,ay=0,bx=8,by=24}})
assert(not options(14).victimdouble)
-- If a sealed target exhausts bounded lookahead, the second target
-- must still receive a verified prefix. Slow terrain leaves a frontier.
assert(geo.setTerrainProvider(map.id,function() return 2 end))
put("other",5,20)
local progress,limited=options(10)
assert(limited.reason=="lookahead limit" and progress.otherdouble and not progress.victimdouble,limited.reason)
MGRegistry.remove("other")
assert(geo.setTerrainProvider(map.id,nil))
MGRegistry.geometry(map,{})
for _,spent in ipairs({{standard=true},{move=true}}) do
    local one=options(20,spent)
    assert(one.victimnormal and not one.victimdouble and not one.charge)
end
mover.effects={{label="Staggered"}}
local short=options(11)
assert(short.charge and short.charge.cost<=30 and not short.pounce and not short.victimdouble)
local long=options(14)
assert(not long.charge and not long.pounce and long.victimnormal and not long.victimdouble)
assert(not options(6).full)
mover.effects={}
print("Charge, Pounce and Double Move previews, detours, partial and restricted movement passed")

-- Shared hit 50%, confirmed critical 5%, first arrow 5/10, second 5,
-- DR 2 on each. 6 damage on hit exactly reaches 0 HP, only crit kills.
local step={attack={modifier=0,crit=19},damage={clauses={{modifier=4,dice={},mult=2}}}}
local r={key="bow",line="composite longbow",full=true,steps={step},profiles={{type="ranged",name="composite longbow"}}}
local n={id="test",feats="Rapid Shot, Manyshot",bab=6,effects=""}
local t={id="target",ac=12,hp=6,dr=2}
MCMAbilities.inspect(n,"")
r.manyshot=MCMAbilities.bowSlot(n,r)
assert(r.manyshot==1)
local sc={attackBonus=1,damageBonus=1,distance=30}
local out=MCMStats.compare({},n,r,t,sc)
check(out.expected,3.25)
check(out.effective,3)
check(out.kill,.05)
assert(not step.extraDamage and step.damage.clauses[1].modifier==4)
local da=MCMStats.compare({},n,r,t,sc,{key="Deadly Aim",ranged=2})
check(da.expected,.4*14+.04*9)
n.sneak={count=1,sides=6}
t.flat=t.ac
sc.denied=true
local sneak=MCMStats.compare({},n,r,t,sc)
check(sneak.expected,out.expected+.5*3.5)
r.full=false
assert(not MCMAbilities.bowSlot(n,r))
r.full=true
for _,name in ipairs({"heavy crossbow","sling","dart"}) do
    r.profiles[1].name=name
    assert(not MCMAbilities.bowSlot(n,r))
end
r.profiles[1].name="shortbow"
r.line="shortbow (two arrows)"
assert(not MCMAbilities.bowSlot(n,r))
r.line="shortbow"
step.attack.bOpportunity=true
assert(not MCMAbilities.bowSlot(n,r))
step.attack.bOpportunity=nil
step.extraDamage={{damage={clauses={{dice={"d6"}}}}}}
MCMAbilities.prepare(n,t.id,r,1)
assert(#step.extraDamage==2 and #ad.damageApplications(step)==3)
n.feats="Rapid Shot"
MCMAbilities.inspect(n,"")
assert(not MCMAbilities.bowSlot(n,r))
print("Detached Manyshot shared hit, PBS, critical, DR, precision, Deadly Aim and defeat passed")
local report=Comm
local messages={}
Comm={addChatMessage=function(msg) messages[#messages+1]=msg.text end}
local selected,dialogs,window,ordinary,forwarded,opportunity={target},0,nil,0,0,false
local sent,queue={},{}
local function native(drag) ordinary=ordinary+1; return true end
local function drop() forwarded=forwarded+1; return true end
ActionsManager={actionDrop=drop}
manager.onTabletopInit()
ModifierManager={getRawKey=function(k) assert(k=="ATT_OPP"); return opportunity end}
Input={isControlPressed=function() return false end,isShiftPressed=function() return false end}
TargetingManager={getFullTargets=function() return selected end}
Interface={openWindow=function(name)
    assert(name=="mcm_manual")
    dialogs=dialogs+1
    window={heading=button,remember={getValue=function() return 0 end},group={getValue=function() return 0 end},close=manager.closed}
    window.nextChoices={setVisible=function(v) window.moreVisible=v end}
    window.pounce={setVisible=function(v) window.canPounce=v end,
        setValue=function(v) window.charged=v end,getValue=function() return window.charged end}
    window.pounceLabel={setVisible=function(v) window.pounceLabelVisible=v end}
    window.remember={setValue=function(v) window.saved=v end,getValue=function() return window.saved or 0 end}
    for i=1,4 do
        window["choice"..i]={setVisible=noop,setTooltipText=noop,setStateText=function(_,text) window[i]=text end}
    end
    return window
end}
PF1AutoDamage={npcVerdictVersion=function() return 1 end,npcReady=function() return true end,
    awaitingChoice=function() return false end,executeNPCStep=function(src,dst,step,full,done)
        assert(src==mover and dst==target)
        sent[#sent+1]={step=step,full=full}
        local id="test"..#sent
        queue[#queue+1]=function(hit)
            done(id,nil,{hit=hit,critical=hit})
            done(id,nil,{hit=true})
        end
        return id
    end}
local function receipt(hit) table.remove(queue,1)(hit) end
local function drag()
    local slot,metadata=2,{}
    return {getType=function() return "attack" end,getSlotCount=function() return 2 end,
        getSlot=function() return slot end,setSlot=function(n) slot=n end,
        setMetaData=function(k,v) assert(slot==1); metadata[k]=v end,
        getMetaData=function(k) assert(slot==1); return metadata[k] end}
end

-- Test the actual three XML delegates through the same drop callback
-- used by CoreRPG for both CT and map destinations.
local f=assert(io.open("extensions/PF1-Minion-Combat-Manager/src/windows.xml"))
local xml=f:read("*a")
local dialog=assert(xml:find('<windowclass name="mcm_manual"',1,true))
assert(xml:find('name="cancel"',dialog,true)<xml:find('name="nextChoices"',dialog,true))
f:close()
local function request(sheet,full,method,combo)
    local field=sheet and (full and "fullatk" or "atk") or "value"
    local row=mover.attacks[full and 2 or 1]
    local code=assert(xml:match('name="'..field..'" merge="join">%s*<script>(.-)</script>'))
    local scope=setmetatable({super={actionAttack=native,getActor=function()
        if sheet then return {sheet=true,id=mover.source} end
        return mover
    end},window={getDatabaseNode=function() return row end},getValue=function() return row.value end},{__index=_G})
    setfenv(assert(loadstring(code)),scope)()
    local d=method~="click" and drag() or nil
    assert(scope.actionAttack(d,combo or {1}))
    if d then
        assert(d.getSlot()==2)
        assert(ActionsManager.actionDrop(d,target))
        assert(ActionsManager.actionDrop(d,target))
        assert(d.getSlot()==2)
    end
end

mover.babgrp,mover.strength,mover.dexterity="+11",18,18
mover.feats="Deadly Aim, Point-Blank Shot, Rapid Shot, Manyshot, Hammer the Gap, Vital Strike"
mover.specialattacks=""
mover.attacks={{id="a",value="longbow"},{id="b",value="longbow"}}
local private=arg[1]
if private then
    local core=private.."/CoreRPG/scripts/"
    loadScript("CombatManager2",private.."/3.5E/scripts/manager_combat2.lua")
    loadScript("ActionCore",core.."manager_action_core.lua")
    loadScript("StringManager",core.."manager_string.lua")
    loadScript("DiceManager",core.."manager_dice.lua")
    ActionDamageCore={getDamageTypeArray=function() return {} end}
    ActorManager35E={getAbilityBonus=function() return 4 end}
    DataCommon=copy(DataCommon)
    DataCommon.naturaldmgtypes,DataCommon.weapondmgtypes={},{}
    OptionsManager={getOption=function() return "off" end,isOption=function() return false end}
    mover.atk="longbow +12 ranged (1d8+4/x3)"
    mover.fullatk="longbow +10/+10/+5 ranged (1d8+4/x3)"
    mover.attacks={{id="z",value=mover.atk},{id="b",value=mover.fullatk}}
else
    local parser=CombatManager2.parseAttackLine
    CombatManager2={parseAttackLine=function(a,line)
        local attacks,d,combos=parser(a,"longbow")
        attacks[1].modifier=line=="bow" and "+12" or "+10/+10/+5"
        return attacks,d,combos
    end}
    mover.attacks[1].value="bow"
end
local ruleset=Session.RulesetName
Session.RulesetName="PFRPG"
for _,x in ipairs({10,12,11}) do
    put("victim",x,5)
    local archer=MCMActor.read("m")
    local victim=MCMActor.target("victim",archer)
    for _,ref in ipairs(archer.attacks) do
        local view=assert(MCMPlan.details(archer,ref,victim,archer,{}))
        local bonus=x<=11 and 1 or 0
        assert(view[1].damageBonus==bonus and view[1].attackBonus==bonus)
        if ref.full then
            assert(ref.manyshot==1)
            local shot=ref.steps[1]
            local h=PF1AutoDamageRecords.copy(ref)
            archer.grants={{key="haste",count=1}}
            MCMWeapons.sequence(archer,h)
            MCMAbilities.prepare(archer,"victim",h,h.haste)
            assert(h.haste==4 and not h.steps[h.haste].extraDamage and not shot.extraDamage)
        end
    end
end
for _,sheet in ipairs({false,true}) do
    for _,full in ipairs({false,true}) do
        for _,method in ipairs({"click","ct","token"}) do
            selected=method=="click" and {target} or method=="ct" and {} or {mover}
            local before,count=dialogs,#sent
            MCMAbilities.clear()
            request(sheet,full,method)
            assert(dialogs==before+1 and #sent==count and forwarded==0,method)
            assert(not window.canPounce and not window.pounceLabelVisible)
            local printed
            for i=1,4 do if window[i] and window[i]:find("Printed attack") then printed=i end end
            assert(printed and (not full or not window[3]))
            manager.pick(printed)
            for i=1,full and 3 or 1 do
                assert(#sent==count+i and #queue==1 and sent[#sent].full==full)
                local step=sent[#sent].step
                assert((step.extraDamage~=nil)==(full and i==1))
                assert(step.attack.modifier==(full and (i==3 and 5 or 10) or 12))
                if step.extraDamage then assert(#ad.damageApplications(step)==2) end
                receipt(i~=1 or method~="ct")
            end
            assert(not manager.busy() and #queue==0 and dialogs==before+1)
            if full then assert(MCMAbilities.initial({id="m"},"victim").streak==(method=="ct" and 2 or 3)) end
        end
    end
end
assert(ordinary==8 and forwarded==0)
selected={target}
local count=#sent
request(false,true,"click")
manager.pick(nil)
assert(#sent==count and not manager.busy())
selected={target,mover}
request(false,true,"click")
assert(ordinary==9 and #sent==count)
selected={target}
opportunity=true
request(true,true,"click")
opportunity=false
assert(ordinary==10 and #sent==count)
MCMTemplates.attackPreference(mover,"full","use:",false)
request(true,true,"click")
assert(#sent==count+1 and manager.busy())
manager.discard()
receipt(true)
assert(#sent==count+1 and not manager.busy())
MCMTemplates.attackPreference(mover,"full","",false)
if private then
    local prior=copy(mover)
    local saved,rm,links=Utility,PF1ResourceManager,PF1AutoDamageLinks
    Utility={decodeJSON=function(s) return {id=s} end}
    PF1AutoDamageLinks={consequenceVersion=1}
    PF1ResourceManager={API_VERSION=2,resolveImmediate=noop}
    mover.atk="incorporeal touch +4 melee (1d6 Strength damage)"
    mover.feats,mover.fullatk="",""
    mover.attacks={{id="a",value=mover.atk}}
    mover.mcmabilities={{definition="loss"}}
    put("victim",6,5)
    local shadow=MCMActor.read("m")
    local step=shadow.attacks[1].steps[1]
    local enemy=MCMActor.target("victim",shadow)
    local out=MCMStats.compare({},shadow,shadow.attacks[1],enemy,{}, {key=""})
    assert(out.riders["STR damage"])
    assert(step.noWeaponDamage and step.riders[1].items[1].amount=="1d6","Shadow rider")
    request(true,false,"click")
    assert(sent[#sent].step.noWeaponDamage,"Native Shadow sheet delivery")
    receipt(true)
    local turn=CombatManager.getActiveCT
    CombatManager.getActiveCT=function() return target end
    local manualCount=dialogs
    for _,method in ipairs({"click","ct","token"}) do
        opportunity=method=="ct"
        request(method=="click",false,method)
        assert(#queue==1 and sent[#sent].step.noWeaponDamage and dialogs==manualCount)
        receipt(true)
    end
    opportunity=false
    local raw=PF1AutoDamageRecords.npcChoices(mover,mover.atk)[1].steps[1]
    local bound=assert(MCMGeneration.prepareNPCStep(mover,raw,mover.atk))
    assert(bound.noWeaponDamage and not raw.noWeaponDamage and #bound.riders==1)
    assert(#MCMGeneration.prepareNPCStep(mover,bound,mover.atk).riders==1)
    assert(not MCMGeneration.prepareNPCStep(target,bound,mover.atk))
    mover.fullatk="2 slams +8 melee (1d8+2 plus 1d4 Constitution drain)"
    mover.attacks[2]={id="b",value=mover.fullatk}
    request(false,true,"click")
    for i=1,2 do
        local mixed=sent[#sent].step
        assert(not mixed.noWeaponDamage and #mixed.damage.clauses==1 and mixed.damage.clauses[1].modifier==2)
        assert(mixed.riders[1].items[1].kind=="abilityDrain")
        receipt(true)
    end
    assert(#queue==0)
    mover.fullatk,mover.attacks[2]="",nil
    local data={web={id="web",price={id="web"},attack=7,increment=10,link={value="instant",name="Web DC 14"}}}
    Utility.decodeJSON=function(s) return data[s] end
    mover.mcmabilities={{definition="web"}}
    mover.atk="web +7 ranged touch (entangled)"
    mover.attacks[1].value=mover.atk
    local web=MCMActor.read("m").attacks[1]
    assert(web and web.web and web.profiles[1].maxRange==50 and web.steps[1].noWeaponDamage)
    -- Native lines, actual XML delegates, and attacks beyond melee reach.
    put("victim",10,5)
    data.poison={id="poison",profile={kind="poison",baseDC=14,save="fortitude",effects={failure={}}},link={value="affliction",key="spider",delivery="injury"}}
    mover.mcmabilities={{definition="poison"}}
    mover.atk="bite +7 melee (1d6 plus poison)"
    mover.attacks[1].value=mover.atk
    local spider=MCMActor.read("m")
    local dst=MCMActor.target("victim",spider)
    assert(not MCMPlan.details(spider,spider.attacks[1],dst,spider,MCMPlan.partners(spider)))
    local result={target="victim",attack=spider.attacks[1],feat={key=""},outcome={components={{hit=.5,damage={[0]=.5}}}}}
    MCMActive.utility({npc=spider,cache={}},dst,result)
    assert(MCMUI.describe(result):find("Poison"))
    local priorDialogs=dialogs
    request(false,false,"token")
    assert(dialogs==priorDialogs and #queue==1 and sent[#sent].step.riders[1].key=="spider")
    receipt(true)
    CombatManager.getActiveCT=turn
    data.stunning={id="stunning",price={id="stun"},dc=17,link={value="instant",name="Stunning Fist",items={{kind="condition",name="Stunned"}}}}
    mover.mcmabilities={{definition="stunning"}}
    mover.atk="unarmed strike +8 melee (1d6+3)"
    mover.fullatk="flurry of blows unarmed strikes +8/+8/+3 melee (1d6+3)"
    mover.attacks={{id="a",value=mover.atk},{id="b",value=mover.fullatk}}
    local paid=0
    PF1ResourceManager.getAvailability=function() return {ok=true,ready=true,available=4} end
    PF1ResourceManager.newActionId=function() return "mock" end
    PF1ResourceManager.reserveUse=function() return {reserved=true,ticket=1} end
    PF1ResourceManager.commitUse=function() paid=paid+1; return {committed=true} end
    for _,full in ipairs({false,true}) do
        MCMTemplates.attackPreference(mover,full and "full" or "single","",false)
        for _,sheet in ipairs({false,true}) do
            for _,method in ipairs({"click","ct","token"}) do
                local before=dialogs
                selected={target}
                request(sheet,full,method)
                assert(dialogs==before+1 and window[2]:find("Stunning Fist"),method..tostring(full))
                manager.pick()
            end
        end
    end
    put("victim",6,5)
    target.fortitudesave=4
    mover.feats="Power Attack"
    for _,auto in ipairs({false,true}) do
        local plan=MCMPlan.generate(MCMActor.read("m"),{id=210,auto=auto},MCMTemplates.get("High"))
        local combo
        for _,option in ipairs(plan.pool) do
            if option.target=="victim" and option.attack and option.attack.full and option.feat and option.feat.stun and option.feat.melee then
                assert(option.riderValue>0 and MCMUI.describe(option):find("Stunning Fist",1,true))
                combo=true
            end
        end
        assert(combo and paid==0)
    end
    target.fortitudesave=nil
    mover.feats="Power Attack, Vital Strike"
    request(false,false,"click")
    assert(window.moreVisible)
    local top=window[1]
    manager.nextChoices()
    assert(window[1]~=top and window[4]:find("Stunning Fist"))
    manager.nextChoices()
    assert(window[1]==top)
    manager.pick()
    mover.feats="Power Attack"
    request(false,true,"ct")
    assert((window[1]..window[2]..window[3]..window[4]):find("Power Attack + Stunning Fist",1,true))
    for i=1,4 do if window[i]:find("^Stunning Fist") or window[i]:find("^%* Stunning Fist") then manager.pick(i); break end end
    assert(paid==1 and sent[#sent].step.riders[1].name=="Stunning Fist",messages[#messages])
    receipt(false)
    for i=2,3 do assert(not sent[#sent].step.riders); receipt(true) end
    assert(paid==1 and not manager.busy())
    mover["mcm.stunRound"]=nil
    mover.mcmabilities=nil
    for k,v in pairs(prior) do mover[k]=v end
    Utility,PF1ResourceManager,PF1AutoDamageLinks=saved,rm,links
end
if private then
    local prior=copy(mover)
    local function archer(full,feats,weapon)
        mover.babgrp="+6"
        mover.feats=feats or "Rapid Shot"
        weapon=weapon or "longbow"
        mover.atk=weapon.." +12 ranged (1d8+4)"
        mover.fullatk=weapon.." "..full.." ranged (1d8+4)"
        mover.attacks={{id="a",value=mover.atk},{id="b",value=mover.fullatk}}
        local src=MCMActor.read("m")
        assert(not src.attacks[1].alternate)
        return src.attacks[2],src
    end
    local function bonuses(ref,line,damage)
        local result={}
        for i,step in ipairs(ref.steps) do
            assert(step.damage.clauses[1].modifier==(damage or 4))
            result[i]=step.attack.modifier
        end
        assert(table.concat(result,",")==line,table.concat(result,","))
    end
    mover.babgrp="+4"
    mover.feats="Rapid Shot, Deadly Aim"
    mover.atk="mwk composite longbow +8 (1d8+1/x3)"
    mover.fullatk="mwk composite longbow +6/+6 (1d8+1/x3)"
    mover.attacks={{id="a",value=mover.atk},{id="b",value=mover.fullatk}}
    local probe=MCMActor.read("m")
    assert(probe.attacks[2].rapid and probe.attacks[2].alternate)
    bonuses(probe.attacks[2],"6,6",1)
    local opened=dialogs
    request(false,true,"token")
    assert(dialogs==opened+1 and window[2] and not window[3])
    assert((window[1]..window[2]):find("Deadly Aim") and not (window[1]..window[2]):find("Without Rapid Shot"))
    manager.pick(window[1]:find("Printed attack") and 1 or 2)
    for i=1,2 do
        assert(#queue==1 and sent[#sent].step.attack.modifier==6)
        receipt(true)
    end
    assert(#queue==0)
    request(true,true,"ct")
    assert(dialogs==opened+2 and window[2] and not window[3])
    local oldAdd,oldEffects=EffectManager.addEffectByTable,mover.effects
    local count=0
    EffectManager.addEffectByTable=function(src,e)
        assert(src==mover and e.sName=="Deadly Aim; ATK: -2 ranged; DMG: 4 ranged")
        count=count+1
        mover.effects={{label=e.sName}}
        return mover.effects[1]
    end
    manager.pick(window[1]:find("Deadly Aim") and 1 or 2)
    for i=1,2 do
        local shot=sent[#sent].step
        assert(#queue==1 and shot.attack.modifier==6 and shot.offense.deadlyAim.active)
        receipt(true)
    end
    assert(count==1 and #queue==0)
    EffectManager.addEffectByTable,mover.effects=oldAdd,oldEffects
    local printed=archer("+10/+10/+5")
    assert(printed.rapid and printed.alternate)
    bonuses(printed.alternate,"12,7")
    bonuses(printed,"10,10,5")
    assert(not archer("+12/+12/+7").alternate)
    assert(not archer("+10/+10/+5","Rapid Shot, Two-Weapon Fighting").alternate)
    assert(not archer("+12/+7","Rapid Shot","heavy crossbow").alternate)
    assert(not archer("+12/+7","Manyshot").alternate)
    local base,shooter=archer("+12/+7")
    for _,ac in ipairs({14,30}) do
        local defender={id="test",ac=ac,hp=100}
        local before=MCMStats.compare({},shooter,base,defender,{})
        local after=MCMStats.compare({},shooter,base.alternate,defender,{})
        assert((after.expected>before.expected)==(ac==14) and after.expected~=before.expected)
    end
    local normal,src=archer("+12/+7","Rapid Shot, Manyshot, Deadly Aim")
    bonuses(normal,"12,7")
    bonuses(normal.alternate,"10,10,5")
    assert(normal.alternate.manyshot==1 and normal.alternate.steps[2].rapid)
    local victim=MCMActor.target("victim",src)
    local view=MCMPlan.details(src,normal,victim,src,{})
    local plan={npc=src,choices={[normal.key]=MCMFeats.alternatives(src,normal)},cache={},base=10,template=MCMTemplates.get("High")}
    local variants=MCMObjectives.variants(plan,victim,normal,view)
    assert(#variants==4)
    local h=copy(normal)
    h.alternate=nil
    src.grants={{key="haste",count=1}}
    MCMWeapons.sequence(src,h)
    src.attacks[2]=h
    MCMWeapons.rapidShots(src)
    assert(h.alternate.haste==4 and h.alternate.manyshot==1)
    bonuses(h.alternate,"10,10,5,10")
    local currentTurn=CombatManager.getActiveCT
    CombatManager.getActiveCT=function() return target end
    local function fire(sheet,method,rapid)
        selected={target}
        local before=dialogs
        request(sheet,true,method)
        assert(dialogs==before+1 and window[2] and not window[3] and window.moreVisible==false)
        manager.pick(window[1]:find("Rapid Shot") and 1 or 2)
        for i,bonus in ipairs({10,10,5}) do
            local slot=sent[#sent].step
            assert(slot.attack.modifier==bonus and #queue==1)
            assert((slot.extraDamage~=nil)==(rapid and i==1))
            receipt(i~=1)
        end
        assert(not manager.busy())
    end
    for _,sheet in ipairs({true,false}) do
        for _,method in ipairs({"click","ct","token"}) do
            archer("+12/+7")
            fire(sheet,method,false)
        end
    end
    archer("+12/+7","Rapid Shot, Manyshot")
    fire(false,"click",true)
    CombatManager.getActiveCT=currentTurn
    local ref,npc=archer("+12/+7")
    for _,auto in ipairs({false,true}) do
        local result=MCMPlan.generate(npc,{id=321,auto=auto},MCMTemplates.get("Ranged"))
        local step,ordinary,rapid
        for _,v in ipairs(result.pool) do
            if v.attack and v.attack.rapid then
                assert(v.attack.full and (not v.path or v.movement=="step"))
                assert(MCMUI.describe(v):find("Rapid Shot"))
                if v.path then step=true else rapid=true end
            elseif v.attack and v.attack.full then ordinary=true end
        end
        assert(ordinary and rapid and step)
        assert(result.actions[1].attack.rapid)
        for i,bonus in ipairs({10,10,5}) do
            local _,slot=MCMPlan.dispatchStep(MCMActor.read("m"),result.actions[1],i)
            assert(slot.attack.modifier==bonus)
        end
    end
    for k,v in pairs(prior) do mover[k]=v end
    print("Rapid Shot native routines, tactical selection, manual paths and grants passed")
end
if private then
    local prior=copy(mover)
    local adLinks,rm=PF1AutoDamageLinks,PF1ResourceManager
    PF1AutoDamageLinks={energyDrainVersion=1}
    PF1ResourceManager={hasCapability=function(key) return key=="energyDrain" end}
    put("victim",6,5)
    mover.specialattacks="energy drain (1 level, DC 21), rock throwing (180 ft.)"
    mover.feats=""
    for _,line in ipairs({"mwk spiked chain +26/+21/+16 (2d6+18/19-20 plus energy drain)",
        "2 slams +25 (1d8+12 plus energy drain)","rock +16 ranged (1d8+12/19-20 plus energy drain)",
        "touch +12 melee (energy drain)"}) do
        mover.atk,mover.fullatk="slam +12 melee (1d8+12)",line
        mover.attacks={{id="a",value=mover.atk},{id="b",value=line}}
        local n=MCMActor.read("m")
        assert(not n.attacks[1].steps[1].energyDrain and n.attacks[2],line)
        for _,slot in ipairs(n.attacks[2].steps) do
            assert((not not slot.noWeaponDamage)==(line:find("^touch")~=nil))
            assert(slot.energyDrain.levels==1 and slot.energyDrain.criticalMultiplier==2)
            assert(slot.energyDrain and slot.energyDrain.dc==21 and not slot.riders,line)
            assert(MCMCatalog.energyCount(slot,{hit=false})==0)
            assert(MCMCatalog.energyCount(slot,{hit=true,threat=true,critical=false})==1)
            assert(MCMCatalog.energyCount(slot,{hit=true,critical=true})==2)
        end
    end
    mover.atk=mover.fullatk
    mover.attacks[1].value=mover.atk
    local n=MCMActor.read("m")
    local enemy=MCMActor.target("victim",n)
    local ref=n.attacks[1]
    local out=MCMStats.compare({},n,ref,enemy,{},{key=""})
    assert(out.expected==0 and out.levels>0 and out.riders["Energy Drain"])
    assert(math.abs(out.levels-out.components[1].hit-out.components[1].critical)<1e-6)
    assert(MCMUtility.direct(MCMTemplates.get("High"),out,10)>0)
    local prepared=assert(MCMGeneration.prepareNPCStep(mover,PF1AutoDamageRecords.npcChoices(mover,mover.atk)[1].steps[1],mover.atk))
    assert(prepared.energyDrain.dc==21 and prepared.noWeaponDamage)
    local manualCount=dialogs
    for _,full in ipairs({false,true}) do
        request(full,full,full and "ct" or "click")
        assert(#queue==1 and sent[#sent].step.noWeaponDamage and sent[#sent].step.energyDrain.dc==21 and dialogs==manualCount)
        receipt(true)
    end
    for _,auto in ipairs({false,true}) do
        local result=MCMPlan.generate(n,{id=322,auto=auto},MCMTemplates.get("High"))
        local action=result.actions[1]
        assert(action.attack and action.outcome.levels>0)
        local _,slot=MCMPlan.dispatchStep(MCMActor.read("m"),action,1)
        assert(slot.noWeaponDamage and slot.energyDrain.levels==1)
    end
    local turn=CombatManager.getActiveCT
    CombatManager.getActiveCT=function() return target end
    opportunity=true
    request(false,false,"token")
    assert(#queue==1 and sent[#sent].step.energyDrain and dialogs==manualCount)
    receipt(false)
    opportunity=false
    mover.fullatk="2 slams +25 (1d8+12 plus energy drain)"
    mover.attacks[2].value=mover.fullatk
    request(true,true,"click")
    for i=1,2 do
        assert(#queue==1 and sent[#sent].step.energyDrain.levels==1 and not sent[#sent].step.noWeaponDamage)
        receipt(true)
    end
    assert(#queue==0 and dialogs==manualCount)
    CombatManager.getActiveCT=turn
    local priorType=target.type
    target.type="Undead"
    assert(not MCMStats.compare({},n,ref,enemy,{},{key=""}).levels)
    target.type=priorType
    mover.atk="slam +12 melee (1d8+2 plus energy drain)"
    mover.attacks[1].value=mover.atk
    request(false,false,"token")
    local slam=sent[#sent].step
    assert(#queue==1 and slam.energyDrain and not slam.noWeaponDamage and slam.damage.clauses[1].modifier==2)
    receipt(true)
    PF1ResourceManager=nil
    assert(not MCMStats.compare({},n,ref,enemy,{},{key=""}).levels)
    PF1AutoDamageLinks,PF1ResourceManager=adLinks,rm
    for k,v in pairs(prior) do mover[k]=v end
end
local function giant(feats,feet)
    mover.feats=feats or ""
    mover.specialattacks="rock throwing ("..(feet or 120).." ft.)"
    mover.atk="rock +6 (1d8+10)"
    mover.fullatk="rock +6/+1 ranged (1d8+10)"
    mover.attacks={{id="a",value=mover.atk},{id="b",value=mover.fullatk}}
    put("victim",11,5)
    return MCMActor.read("m")
end
if private then
    local prior=copy(mover)
    local giantNPC=giant("Power Attack, Deadly Aim")
    assert(#giantNPC.attacks==2 and not giantNPC.melee,"Rock absent or classified as melee")
    local ref=giantNPC.attacks[1]
    local p=ref.profiles[1]
    assert(p.type=="ranged" and p.category=="thrown" and p.maxRange==600 and p.increments==5)
    local dst=MCMActor.target("victim",giantNPC)
    dst.flat=dst.ac
    local out=MCMStats.compare({},giantNPC,ref,dst,{})
    check(out.components[1].hit,.55)
    check(out.expected,.55*1.05*14.5)
    local feats=MCMFeats.alternatives(giantNPC,ref)
    assert(#feats==2 and feats[2].key=="Deadly Aim")
    assert(MCMStats.compare({},giantNPC,ref,dst,{},feats[2]).components[1].hit<.55)
    local oldBounds=map.bounds.right
    map.bounds.right=140
    for _,feet in ipairs({120,60}) do
        for _,far in ipairs({false,true}) do
            local n=giant(far and "Far Shot" or "",feet)
            local profile=n.attacks[1].profiles[1]
            for i=1,6 do
                local dist=i<=5 and i*feet or 5*feet+5
                local shot=assert(geo.rangedAttack("m","victim",profile.weapon,{targetPosition={x=5+dist/5,y=5}}))
                assert(shot.band==i and shot.penalty==-(i-1)*(far and 1 or 2))
                assert(MCMWeapons.usable(shot)==(i<=5))
            end
        end
    end
    map.bounds.right=oldBounds
    -- A full attack cannot reach this position. Move into range and throw.
    giant("",10)
    put("victim",17,5)
    local moving=MCMPlan.generate(MCMActor.read("m"),{id=390,auto=false},MCMTemplates.get("Ranged"))
    local progress=false
    for _,a in ipairs(moving.actions) do
        if a.kind=="advanceShot" then
            assert(a.path and not a.attack.full and a.scenarios[1].shot.inRange)
            progress=true
        end
    end
    assert(progress,"No legal move and throw")
    -- Reproduce Geo's native label handoff. The PFRPG roll drops custom fields.
    giant("Far Shot",20)
    local src=MCMActor.read("m")
    local plan=MCMPlan.generate(src,{id=391,auto=false},MCMTemplates.get("Mindless"))
    local a=plan.actions[1]
    assert(a.penalty==-1 and a.kind=="full")
    local options,strings=OptionsManager.getOption,Interface.getString
    OptionsManager.getOption=function(k) return k=="PF1MG_RANGE" and "all" or "off" end
    Interface.getString=function(k) return k end
    local _,slot=MCMPlan.dispatchStep(src,a,1)
    assert(slot.attack.modifier==6)
    local encoded=ActionCore.encodeActionText(slot.attack,"action_attack_tag")
    local desc=MGAttack.describe({sType="attack",sRange=slot.attack.range,sDesc=encoded,
        sLabel=ActionCore.decodeLabelText(encoded,"action_attack_tag")})
    assert(MGAttack.decision("m","victim",desc).penalty==-1)
    OptionsManager.getOption,Interface.getString=options,strings
    local _,fallback=MCMPlan.dispatchStep(MCMActor.read("m"),a,1)
    assert(fallback.attack.modifier==5)
    mover.specialattacks=""
    local function custom(line)
        mover.atk,mover.fullatk=line,""
        mover.attacks={{id="a",value=line}}
        return MCMActor.read("m")
    end
    for _,line in ipairs({"spore +6 ranged (1d8+10) range increment 40 ft.",
            "Ranged: spore +6 (1d8+10) range increment 40 ft."}) do
        local customNPC=custom(line)
        local profile=customNPC.attacks[1].profiles[1]
        assert(profile.type=="ranged" and profile.category=="unknown" and profile.maxRange==40)
    end
    local unknown=custom("spore +6 ranged (1d8+10)")
    assert(#unknown.attacks==0 and unknown.entries[1].problem:find("unknown range increment"))
    mover.specialattacks="Rock Throwing (Ex) (60 ft.)"
    local mixed=custom("rock +6 melee (1d8+10) or rock +6 ranged (1d8+10)")
    assert(mixed.attacks[1].melee and mixed.attacks[2].profiles[1].maxRange==300)
    mover.specialattacks="rock throwing"
    local missing=custom("rock +6 (1d8+10)")
    assert(#missing.attacks==0 and missing.entries[1].problem:find("Special Attacks"))
    giant()
    for _,sheet in ipairs({false,true}) do
        for _,full in ipairs({false,true}) do
            request(sheet,full,sheet and "click" or "token")
            for i=1,full and 2 or 1 do
                assert(#queue==1)
                local step=sent[#sent].step
                assert(step.attack.range=="R" and step.attack.stat=="dexterity" and step.damage.range=="R")
                assert(step.attack.modifier==(i==1 and 6 or 1) and step.damage.clauses[1].modifier==10)
                assert(geo.rangedWeapon(step.attack.label,"m").increment==120)
                receipt(true)
            end
        end
    end
    for k,v in pairs(prior) do mover[k]=v end
end

-- Reported SA, with real parser and Auto Damage application expansion.
local function claws(line)
    mover.feats,mover.specialattacks="","rend (2 claws, 1d6+7)"
    mover.atk="claw +8 melee (1d4+5)"
    mover.fullatk=line or "2 claws +8 melee (1d4+5)"
    mover.attacks={{id="a",value=mover.atk},{id="b",value=mover.fullatk}}
    put("victim",6,5)
    MCMAbilities.clear()
end
local function verifyClaw(extra)
    assert(#queue==1)
    local step=sent[#sent].step
    local apps=assert(ad.damageApplications(step))
    local c=apps[1].damage.clauses
    assert(#apps==1 and #c==(extra and 2 or 1),step.damage.label)
    if extra then
        assert(c[2].mult==1 and c[2].modifier==7 and #c[2].dice==1 and c[2].dice[1]=="d6")
    end
end
if private then
    local prior=copy(mover)
    claws()
    local src=MCMActor.read("m")
    local dst=MCMActor.target("victim",src)
    dst.hp=18
    local r=src.attacks[2]
    local model=MCMStats.compare({},src,r,dst,{})
    mover.specialattacks=""
    local plain=MCMStats.compare({},MCMActor.read("m"),r,dst,{})
    check(model.expected-plain.expected,10.5*model.components[1].hit*model.components[2].hit)
    assert(model.kill>plain.kill and model.effective>plain.effective)
    assert(not MCMWeapons.naturalKind("claw blade"))
    mover.specialattacks="Rend (Ex) (2 claws, 1d6 + 7)"
    assert(MCMActor.read("m").abilities.rend.mod==7)
    for _,line in ipairs({mover.fullatk,"2 front claws +8 (1d4+5)","2 claws +8 (1d4+5), bite +8 (1d6+5)"}) do
        claws(line)
        request(true,true,"click")
        verifyClaw(false)
        receipt(true)
        verifyClaw(true)
        receipt(true)
        if line:find("bite") then
            verifyClaw(false)
            assert(sent[#sent].step.damage.label:lower()=="bite")
            receipt(true)
        end
        assert(#queue==0 and MCMAbilities.initial(src,dst.id).rend)
        request(false,false,"ct")
        verifyClaw(false)
        receipt(true)
    end
    claws("bite +8 (1d6+5), 2 claws +8 (1d4+5)")
    request(false,true,"ct")
    for i=1,3 do
        verifyClaw(i==3)
        receipt(true)
    end
    local stale=MCMAbilities.prepare(src,dst.id,src.attacks[1],1)
    claws()
    assert(not MCMAbilities.record(stale,"pre-rewind",{hit=true}))
    request(false,true,"ct")
    verifyClaw(false)
    receipt(false)
    verifyClaw(false)
    receipt(true)
    local other=MCMActor.read("m").attacks[1]
    local pending=MCMAbilities.prepare(src,"guard1",other,1)
    assert(#other.steps[1].damage.clauses==1 and not other.steps[1].extraDamage)
    assert(MCMAbilities.record(pending,"other",{hit=true}))
    request(true,false,"click")
    verifyClaw(true)
    receipt(false)
    assert(not MCMAbilities.initial(src,dst.id).rend)
    request(true,false,"click")
    verifyClaw(true)
    receipt(true)
    assert(MCMAbilities.initial(src,"guard1").rend and #queue==0)
    local get=DB.getValue
    DB.getValue=function(path,...)
        if path=="combattracker.round" then return 999 end
        return get(path,...)
    end
    assert(not MCMAbilities.initial(src,dst.id).rend and MCMAbilities.initial(src,dst.id).hits==0)
    DB.getValue=get

    -- Native roll construction and critical expansion, with no dice thrown.
    local oldDamage=ActionDamageD20
    loadScript("ActionDamageD20",private.."/CoreRPG/scripts/manager_action_damage_d20.lua")
    local nativeDamage=ActionDamageD20
    ActionDamageD20=oldDamage
    nativeDamage.GameManager={hasOption=function() return false end,callMultiKeyFunctionPostLayered=noop}
    nativeDamage.ActionDamageCore={encodeActionText=function(a) return a.label end}
    nativeDamage.ActionCore={encodeRollClauses=noop}
    nativeDamage.UtilityManager={copyDeep=PF1AutoDamageRecords.copy}
    nativeDamage.DiceRollManager={addDamageDice=function(pool,dice)
        for _,die in ipairs(dice) do pool[#pool+1]=die end
    end}
    local final=sent[#sent].step
    assert(#final.damage.clauses==1 and #final.extraDamage==1 and final.extraDamage[1].critical==false)
    local roll=nativeDamage.getRoll(mover,assert(ad.damageApplications(final))[1].damage)
    assert(roll.nMod==12 and #roll.aDice==2)
    roll.bCritical=true
    nativeDamage.applyModCritical35E(mover,target,roll)
    assert(roll.nMod==17 and #roll.aDice==3 and roll.aDice[3]=="d4")
    MCMAbilities.clear()
    for k,v in pairs(prior) do mover[k]=v end
    put("victim",11,5)
end

-- Compound CT full attack has one decision and two distinct hand roles.
if private then
    local archer=copy(mover)
    mover.feats="Power Attack, Two-Weapon Fighting, Improved Two-Weapon Fighting, Double Slice, Two-Weapon Rend"
    mover.atk="rapier +11 melee (1d6+4/18-20)"
    mover.fullatk="rapier +9/+4 melee (1d6+4/18-20) and dagger +9/+4 melee (1d4+4/19-20)"
    mover.attacks={{id="a",value=mover.atk},{id="b",value=mover.fullatk}}
    put("victim",6,5)
    MCMAbilities.clear()
    local opened=dialogs
    request(true,true,"ct",{1,2})
    assert(dialogs==opened+1 and (window[1]..window[2]):find("Power Attack"))
    manager.pick(window[1]:find("Printed") and 1 or 2)
    for i=1,4 do
        local s=sent[#sent].step
        assert(s.scale==(i<=2 and 2 or 1) and s.damage.clauses[1].modifier==4)
        assert(#s.damage.clauses==(i==3 and 2 or 1))
        receipt(true)
    end
    assert(dialogs==opened+1 and not manager.busy())
    for k,v in pairs(archer) do mover[k]=v end
    put("victim",11,5)
end
-- The GM owns charge movement. Test both native delegates and both
-- explicit drop destinations without an optional feat or a valid route.
if private then
    local prior,add=copy(mover),EffectManager.addEffectByTable
    local penalties=0
    EffectManager.addEffectByTable=function(src,e)
        assert(src==mover and e.sName=="Charge; AC: -2" and e.nDuration==1 and e.sSource=="m")
        penalties=penalties+1
        return {}
    end
    mover.feats,mover.specialattacks="","Pounce, Rake (2 claws +8, 1d4+2)"
    mover.atk="bite +10 melee (1d6+4)"
    mover.fullatk="bite +10 melee (1d6+4) and 2 claws +8 melee (1d4+2)"
    mover.attacks={{id="a",value=mover.atk},{id="b",value=mover.fullatk}}
    local function forbid() error("Manual Pounce requested movement") end
    local search,move,validate=geo.tacticalSearch,geo.executeMovement,geo.validatePath
    geo.tacticalSearch,geo.executeMovement,geo.validatePath=forbid,forbid,forbid
    put("victim",23,5)
    for _,sheet in ipairs({false,true}) do
        for _,method in ipairs({"click","ct","token"}) do
            selected=method=="click" and {target} or {mover}
            local before,count,oldPenalty=dialogs,#sent,penalties
            request(sheet,true,method,{1,2})
            assert(dialogs==before+1 and #sent==count and window.canPounce and window.pounceLabelVisible,messages[1] or method)
            assert(window.charged==0 and window[1]:find("Printed") and not window[2])
            window.pounce.setValue(1)
            manager.refreshChoices()
            assert(window[1]:find("expected damage"))
            window.remember.setValue(1)
            manager.pick(1)
            assert(MCMTemplates.attackPreference(mover,"full")=="use:")
            for i=1,5 do
                assert(#sent==count+i and #queue==1 and sent[#sent].full,messages[1] or i)
                local step=sent[#sent].step
                assert(step.attack.modifier==(i==1 and 12 or 10))
                assert((step.rake==true)==(i>3))
                receipt(true)
            end
            assert(penalties==oldPenalty+1 and not manager.busy())
        end
    end
    -- Unchecked at the same distance still sends only the printed routine.
    selected={target}
    local before,count=dialogs,#sent
    request(true,true,"click",{1,2})
    assert(dialogs==before+1 and window.charged==0 and window.saved==1)
    manager.pick(1)
    for i=1,3 do
        assert(sent[#sent].step.attack.modifier==(i==1 and 10 or 8))
        receipt(false)
    end
    assert(#sent==count+3 and #queue==0 and penalties==6)
    put("victim",6,5)
    mover.specialattacks="Pounce"
    request(false,true,"click",{1,2})
    window.pounce.setValue(1)
    manager.pick(nil)
    assert(not manager.busy() and penalties==6 and #sent==count+3)
    request(true,true,"click",{1,2})
    assert(window.charged==0)
    window.pounce.setValue(1)
    manager.pick(1)
    for i=1,3 do receipt(true) end
    assert(penalties==7 and #sent==count+6 and not manager.busy())
    before=dialogs
    request(true,false,"click")
    assert(dialogs==before and #sent==count+6)
    mover.feats="Power Attack"
    request(false,true,"click",{1,2})
    assert(window.canPounce and window.charged==0 and (window[1]..window[2]):find("Power Attack"))
    manager.pick(nil)
    MCMTemplates.attackPreference(mover,"full","",false)
    geo.tacticalSearch,geo.executeMovement,geo.validatePath=search,move,validate
    EffectManager.addEffectByTable=add
    for k,v in pairs(prior) do mover[k]=v end
    put("victim",11,5)
    print("Manual Pounce across six routes, reset, remember, cancellation, charge bonuses and Rake passed")
end
manager.onTabletopClose()
assert(ActionsManager.actionDrop==drop)

-- Both automated modes dispatch the same clean, ordered routine.
local selection,advanced=nil,0
local saved={MCMUI.select,MCMUI.status,MCMUI.closeExecution,Comm}
MCMUI.select=function(e) selection=e end
MCMUI.status,MCMUI.closeExecution=noop,noop
CombatManager.nextActor=function() advanced=advanced+1 end
mover.feats="Manyshot, Point-Blank Shot, Rapid Shot"
for _,auto in ipairs({false,true}) do
    local start=#sent
    MCMAbilities.clear()
    MCMRun.start("m",auto,MCMTemplates.get("Mindless"))
    if not auto then
        assert(selection.plan.actions[1].kind=="full" and selection.plan.actions[1].attack.manyshot==1)
        MCMRun.choose(selection.id,1)
    end
    for i=1,3 do
        assert(#sent==start+i and #queue==1 and sent[#sent].full)
        assert(sent[#sent].step.damage.clauses[1].modifier==4)
        assert(sent[#sent].step.attack.modifier==(i==3 and 5 or 10))
        assert((sent[#sent].step.extraDamage~=nil)==(i==1))
        receipt(i>1)
    end
    assert(#queue==0 and not MCMRun.running())
end
assert(advanced==2)
if private then
    for _,auto in ipairs({false,true}) do
        claws()
        MCMRun.start("m",auto,MCMTemplates.get("Mindless"))
        if not auto then
            assert(selection.plan.actions[1].kind=="full")
            MCMRun.choose(selection.id,1)
        end
        verifyClaw(false)
        receipt(true)
        verifyClaw(true)
        receipt(true)
        assert(#queue==0 and not MCMRun.running())
    end
    assert(advanced==4)
    for _,auto in ipairs({false,true}) do
        giant()
        MCMRun.start("m",auto,MCMTemplates.get("Mindless"))
        if not auto then
            assert(selection.plan.actions[1].kind=="full")
            MCMRun.choose(selection.id,1)
        end
        for i=1,2 do
            assert(#queue==1 and sent[#sent].step.attack.range=="R")
            receipt(true)
        end
    end
    assert(advanced==6 and #queue==0)
    print("Rock Throwing manual, semi, automatic and Geo range bands passed")
    MCMAbilities.clear()
    print("Reported natural Rend, native Full Attack, manual and both tactical modes passed")
end
MCMUI.select,MCMUI.status,MCMUI.closeExecution,Comm=unpack(saved)
Session.RulesetName=ruleset
MCMUtility.clearHistory()
print("12 manual routes, targeted drops, one popup, cancellation, delayed receipts and both tactical Manyshot modes passed")

assert(#messages==0,messages[1])
Comm=report
for k,v in pairs(old) do _G[k]=v[1] end
for k in pairs(mover) do mover[k]=nil end
for k,v in pairs(orig) do mover[k]=v end
put("victim",9,5)
for i,id in ipairs({"guard1","guard2"}) do
    put(id,4,4+i).ac_final=55
    assert(geo.registerReaction(id,"pf1tr."..id,id))
end
MCMAbilities.clear()
