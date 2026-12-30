-- Run from repository root with the private reference directory as arg[1].
local src="extensions/PF1-Map-Geometry-Manager/src/"
local function loadScript(path)
    local env=setmetatable({},{__index=_G})
    setfenv(assert(loadfile(path)),env)()
    return env
end
for name,file in assert(io.open(src.."extension.xml")):read("*a"):gmatch('<script name="(.-)" file="(.-)"') do
    _G[name]=loadScript(src..file)
end
local base=arg[1] or "/tmp/fg-native-rulesets/current"
local function native(system,name) return loadScript(base.."/"..system.."/scripts/manager_"..name..".lua") end
local function noop() end
local function no() return false end
local function zero() return 0,0 end
local function deep(t)
    if type(t)~="table" then return t end
    local out={}
    for k,v in pairs(t) do out[k]=deep(v) end
    return out
end
Session={RulesetName="PFRPG",IsHost=true}
UtilityManager={performAllKeyCallbacks=noop,copyDeep=deep}
ModifierManager=native("CoreRPG","modifier")
ModifierStack={reset=noop}
ActionAttack=native("3.5E","action_attack")
DiceRollManager=native("CoreRPG","dice_roll")
DiceRollManager.addRollActorDice=noop
ActionAttackCore={clearCritState=noop,decodeRollData=noop,decodeRangeText=noop}
ActionCore={isActionText=no,buildEffectFilter=noop}
ActorManager35E={hasRollSpecialAbility=no,hasRollFeat=no}
ActorManagerD20={getAbilityEffectsBonus=zero}
ActorCommonManager={getSize=zero}
ActorManager={getCTNodeName=function(a) return a.id end,isVisible=function() return true end}
Input={isShiftPressed=no}
VisionManager={isConcealedFrom=no}
DataCommon={isPFRPG=function() return Session.RulesetName=="PFRPG" end}
EffectManager={getBonusDiceMod=function() return {},0,0 end,hasCondition=no,getMinMod=noop,getBonusMod=zero}
StringManager={appendLine=function(x,y) return x.." "..y end}
local msgs,opts={},{}
Comm={addChatMessage=function(v) msgs[#msgs+1]=v end}
OptionsManager={registerOptionData=function(v) opts[v.sKey]=v.tCustom.default end,getOption=function(k) return opts[k] end}
local mod=ActionAttack.modAttack
ActionsManager={getModHandler=function() return mod end,registerModHandler=function(k,v) assert(k=="attack");mod=v end}
MGAttack.onInit()
MGAttack.onTabletopInit()
local G,R,A=MGGrid,MGRegistry,PF1MapGeometry
local m=R.register({id="test",bounds={left=0,top=0,right=30,bottom=30}})
local function put(id,x,y,f,size,reach)
    return R.put({id=id,token=id,name=id,map=m.id,x=x,y=y,faction=f,size=size or 1,base=reach or 5},0,nil,true)
end
local a=put("a",3,5,"friend")
local t=put("t",4,5,"foe")
local partner=put("p",5,5,"friend")
local far=put("far",8,5,"foe")
local function roll(range)
    return {sType="attack",sRange=range,nMod=10,sDesc="[ATTACK]",aDice={}}
end
local function run(s,b,range,key)
    local r=roll(range)
    if key then ModifierManager.setKey(key,true) end
    ModifierManager.lock()
    mod(s,b,r)
    ModifierManager.unlock(true)
    return r
end
local function config(c,f) opts.PF1MG_COVER,opts.PF1MG_FLANK=c,f end
assert(opts.PF1MG_COVER=="all" and opts.PF1MG_FLANK=="all")
assert(opts.PF1MG_RANGE=="all" and opts.PF1MG_FIREARM=="all")
assert(MGAttack.active() and run(a,t,"M").nMod==12)
config("none","none")
opts.PF1MG_RANGE,opts.PF1MG_FIREARM="none","none"
assert(not MGAttack.active() and run(a,t,"M").nMod==10)
local function query(opt) return assert(A.attackEligibility(a,t,opt or {type="melee"})) end
assert(query().effective.flanking)
assert(not query({type="melee",position=G.point(1,5)}).effective.flanking)
assert(not query({type="melee",targetPosition=G.point(4,6)}).effective.flanking)
assert(not query({type="melee",min=10,max=15}).effective.flanking)
assert(not query({type="melee",partners={}}).effective.flanking)
assert(a.x==3 and t.y==5 and m.occupied["4,5"].t==t)
local epoch=m.epoch
local order={}
local function handler(k,priority,fn)
    assert(A.registerAttackEligibility(k,function(ctx) order[#order+1]=k;return fn(ctx) end,priority))
end
handler("z",0,function(c) c.geometry.cover.kind="total";return {cover="cover",flanking=false} end)
handler("first",-1,function() error("consumer error") end)
handler("a",0,function() return {cover="partial"} end)
handler("last",1,function(c)
    assert(c.geometry.cover.kind=="none" and c.effective.cover=="cover")
    return {cover="none"}
end)
local check=query()
assert(table.concat(order,",")=="first,a,z,last" and #check.errors==1 and m.epoch==epoch)
assert(check.geometry.flanking.flanking and not check.effective.flanking and check.effective.cover=="none")
config("all","all")
assert(run(a,t,"M").nMod==10)
for _,k in ipairs({"first","a","z","last"}) do assert(A.unregisterAttackEligibility(k)) end
local other=put("other",4,6,"friend")
local second=put("second",4,7,"foe")
for _,system in ipairs({"3.5E","PFRPG"}) do
    Session.RulesetName=system
    for _,mode in ipairs({"none","all","foe","friend"}) do
        config(mode,mode)
        local allied=mode=="all" or mode=="friend"
        local hostile=mode=="all" or mode=="foe"
        assert(run(a,t,"M").nMod==(allied and 12 or 10))
        assert(run(t,other,"M").nMod==(hostile and 12 or 10))
        assert(run(a,t,"R").nMod==10)
        assert(run(a,far,"R").nMod==(allied and 6 or 10))
        assert(run(far,a,"R").nMod==(hostile and 6 or 10))
        assert(run(a,t,nil).nMod==10)
    end
    config("none","all")
    local r=run(a,t,"M")
    assert(r.nMod==12 and r.sDesc:find("Flanke +2",1,true))
    mod(a,t,r)
    assert(r.nMod==12)
    assert(run(a,far,"R").nMod==10)
    config("all","none")
    assert(run(a,t,"M").nMod==10)
    assert(A.attackEligibility(a,far,{type="ranged"}).effective.cover=="soft")
    for _,type in ipairs({"partial","cover","soft"}) do
        local key=type=="partial" and "DEF_PCOVER" or "DEF_COVER"
        config("none","none")
        local manual=run(a,t,"R",key)
        config("all","none")
        assert(A.registerAttackEligibility("rule",function() return {cover=type} end))
        local auto=run(a,t,"R")
        local both=run(a,t,"R",key)
        assert(manual.nMod==auto.nMod and auto.nMod==both.nMod and auto.nMod<10)
        assert(manual.sDesc==both.sDesc and auto.sDesc:find(manual.sDesc,1,true))
        assert(run(a,t,"R","DEF_SCOVER").nMod==2)
        A.unregisterAttackEligibility("rule")
    end
    print(system,"native modAttack, keys, identical manual selection and option checks passed")
end
-- Suppressing cover must leave raw geometry and the manual key intact.
assert(A.registerAttackEligibility("noSoft",function(ctx)
    if ctx.effective.cover=="soft" then return {cover="none"} end
end))
local soft=A.attackEligibility(a,far,{type="ranged"})
assert(soft.geometry.cover.kind=="cover" and soft.effective.cover=="none")
assert(run(a,far,"R").nMod==10 and run(a,far,"R","DEF_COVER").nMod==6)
assert(A.unregisterAttackEligibility("noSoft"))
ModifierManager.setKey("DMG_HALF",true)
ModifierManager.lock()
local x,y=roll("R"),roll("R")
mod(a,far,x);mod(a,t,y)
assert(x.nMod==6 and y.nMod==10)
ModifierManager.unlock(true)
assert(ModifierManager.getRawKey("DMG_HALF"))
R.geometry(m,{{ax=4,ay=0,bx=4,by=20}})
assert(run(a,t,"M").nMod==10 and #msgs==1)
R.geometry(m,{},"unavailable")
assert(run(a,far,"R").nMod==10 and not A.attackEligibility(a,t,{type="melee"}))
R.geometry(m,{})
local big=put("big",7,12,"foe",2,10)
local largeTarget=put("large",10,12,"friend",2)
put("opposite",12,12,"foe")
config("none","foe")
assert(run(big,largeTarget,"M").nMod==12)
assert(run(big,largeTarget,"R").nMod==10)
print("Eligibility, hypothetical positions, multi-target scope, fallback and large reach passed")

-- Run the native hit comparison and confirmation builder against a fixed AC.
ActorManager.isPC=no
ActorManager35E.getDefenseValue=function(_,_,r) r.nDefenseVal=21 end
OptionsManager.isOption=function(k,v) return k=="HRCC" and v=="on" end
GameManager={callEventFunctions=noop}
ActionsManager.createActionMessage=function(_,r) return {text=r.sDesc} end
Comm.deliverChatMessage=noop
ActionAttack.notifyApplyAttack=noop
ActionAttackCore.setCritState=noop
DiceRollManager.getActorDice=function() return {{}} end
DiceRollManager.addRollEffectDice=noop
local confirmation
ActionsManager.roll=function(_,_,r) confirmation=r end
local function compare(b,kind,die)
    local r=run(a,b,kind)
    r.aDice={{result=die}}
    r.nTotal=r.nMod+die
    ActionAttack.onAttack(a,b,r)
    return r.sResult
end
config("none","none")
assert(compare(t,"M",10)=="miss" and compare(far,"R",11)=="hit")
config("all","all")
assert(compare(t,"M",10)=="hit" and compare(far,"R",11)=="miss")
assert(compare(t,"M",20)=="hit" and confirmation.nMod==12)
assert(compare(far,"R",20)=="hit" and confirmation.nMod==6)
confirmation.aDice={{result=14}}
confirmation.nTotal=20
ActionAttack.onAttack(a,far,confirmation)
assert(confirmation.sResult=="miss")
ActorHealthManager={getHealthStatus=function() return "dead" end,isDyingOrDeadStatus=function() return true end}
assert(run(a,t,"M").nMod==10)
ActorHealthManager=nil
print("Native hit comparison, confirmation and unavailable partner passed")

-- A single screen intersects one of four rays from the best firing corner.
do
    local previous=m
    m=R.register({id="screens",bounds={left=0,top=0,right=30,bottom=30}})
    local from=put("archer",1,1,"friend",1,25)
    local to=put("mark",5,2,"foe")
    local screen=put("screen",3,2,"friend")
    config("all","none")
    local controls=MGNative.controls
    local shade
    m.grid,m.ox,m.oy=100,0,0
    local image={getViewpoint=function() return 500,500,1 end,getSize=function() return 1000,1000 end}
    function image.addBitmapWidget()
        local target
        return {setBitmap=noop,setSize=noop,destroy=noop,setVisible=noop,
            setPosition=function(_,x,y) target=x==550 and y==250 end,
            setColor=function(color) if target then shade=color end end}
    end
    MGNative.controls=function() return {[m.id]=image} end
    MGOverlay.hover(m.id,from.token,true)
    local function check(kind,hard,visible,combined,ac,reflex,meleeAC)
        meleeAC=meleeAC or ac
        shade=nil
        MGOverlay.changed(m.id)
        MGOverlay.draw()
        assert(shade==(meleeAC==2 and "8563D8FF" or "8297ACFF"),tostring(shade))
        local r=A.cover(m.id,from,to,{ranged=true})
        assert(r.kind==kind and r.hard==hard and r.visible==visible and r.rays==4)
        assert(r.combinedVisible==combined and r.ac==ac and r.reflex==reflex)
        assert(MGCover.test(m,from,to,{shadeOnly=true,limit=25}).ac==meleeAC)
        assert(A.attackEligibility(from,to,{type="ranged"}).effective.cover==(ac==4 and "soft" or kind))
        for _,system in ipairs({"3.5E","PFRPG"}) do
            Session.RulesetName=system
            assert(run(from,to,"R").nMod==10-ac)
            assert(run(from,to,"M").nMod==10-meleeAC)
            assert(run(from,to,"R",ac==2 and "DEF_PCOVER" or "DEF_COVER").nMod==10-ac)
        end
        return r
    end
    assert(check("partial","none",4,3,2,0).softAlly)
    local ignored=A.cover(m.id,from,to,{ranged=true,ignoreAllies=true})
    assert(ignored.kind=="none" and ignored.combinedVisible==4 and ignored.softAlly)
    screen=put("screen",3,2,"foe")
    assert(A.cover(m.id,from,to,{ranged=true,ignoreAllies=true}).kind=="partial")
    -- Wall on the screened ray, then on a different ray.
    R.geometry(m,{{ax=4,ay=2.3,bx=4,by=2.4}})
    assert(check("partial","partial",3,3,2,1).softOther)
    R.geometry(m,{{ax=4,ay=1.98,bx=4,by=2.02}})
    check("partial","partial",3,2,2,1,4)
    R.geometry(m,{})
    for x=2,4 do
        for y=1,2 do
            if x~=3 or y~=2 then put("block"..x..y,x,y,"foe") end
        end
    end
    assert(check("cover","none",4,2,4,0).exposed==0)
    assert(A.measure(m.id,from,to,"effect"))
    MGOverlay.hover(m.id,from.token,false)
    MGNative.controls=controls
    print("Soft cover, combined rays, native keys, reach and simulated overlay shades passed")
    m=previous
    config("all","all")
end
-- Host and owner use separate transport environments. Simulate delayed OOB,
-- each-target roll copies, duplicate responses and position changes.
local sheet={path="charsheet.id-00001"}
local function attach(body)
    body.record=sheet
    body.px,body.py=body.x*50,body.y*50
    body.instance={getId=function() return body.id end,isVisible=function() return true,true end,
        getPosition=function() return body.px,body.py end}
end
attach(a);attach(t);attach(far)
DB={findNode=function(id) return id==sheet.path and sheet or m.actors[id] end,
    getPath=function(n) return n.path end,getOwner=function() return "Alice" end,isOwner=function() return true end}
CombatManager={getTokenFromCT=function(v) return v.instance end}
ActorManager.getCreatureNode=function() return sheet end
local data,box,handlers={},nil,{}
Utility={encodeJSON=function(v) data[#data+1]=deep(v);return tostring(#data) end,
    decodeJSON=function(k) return data[tonumber(k)] end}
OOBManager={registerOOBMsgHandler=function(k,v) handlers[k]=v end}
Comm.deliverOOBMessage=function(msg,user)
    assert(user==(Session.IsHost and "Alice" or ""))
    box=msg
end
local resume
Comm.registerSlashHandler=function(_,fn) resume=fn end
local results,descriptions={},{}
ActionsManager.actionRoll=function(s,groups,rolls)
    for _,group in ipairs(groups) do
        ModifierManager.lock()
        for _,r in ipairs(deep(rolls)) do
            mod(s,group[1],r)
            assert(not r.nMGRequest)
            results[#results+1]=r.nMod
            descriptions[#results]=r.sDesc
        end
        ModifierManager.unlock(true)
    end
end
config("all","all")
MGAttackClient.install()
Session.IsHost=false
MGAttackClient=loadScript(src.."scripts/attack_client.lua")
MGAttackClient.install()
local function dispatch()
    ActionsManager.actionRoll(a,{{t},{far}},{sDragType="attack",roll("M"),roll("R")})
end
local function deliver()
    Session.IsHost=true
    handlers[box.type](box)
    Session.IsHost=false
    local msg=box
    handlers[msg.type](msg)
    handlers[msg.type](msg)
end
dispatch()
assert(#results==0)
deliver()
assert(table.concat(results,",")=="12,10,6,6")
dispatch()
far.px=99
deliver()
assert(#results==8 and results[8]==10)
dispatch()
resume()
assert(#results==12 and results[9]==10)
deliver()
assert(#results==12)
config("none","none")
dispatch()
assert(#results==16 and results[13]==10)
print("Private owner advice, full attacks, stale targets, duplicate and late replies passed")

-- Native label decoder, attack modifier, defense calculation and confirmation.
Session.IsHost=true
Session.RulesetName="PFRPG"
Interface={getString=function(k) return k=="action_attack_tag" and "ATTACK" or "" end}
StringManager.trim=function(s) return s:match("^%s*(.-)%s*$") end
ActionCore.decodeLabelText=native("CoreRPG","action_core").decodeLabelText
ActionAttackCore.decodeLabelText=native("CoreRPG","action_attack").decodeLabelText
ActorManager35E.getDefenseValue=native("3.5E","actor_35E").getDefenseValue
ActorManager35E.getSizeEffectsBonusForDefender=zero
ActorManager35E.getAbilityBonus=zero
ActorManager.hasCT=no
ActorManager.isPC=function(v) return v==a or v==t or v==far end
EffectManager.getMaxMod=zero
DB.getValue=function(node,key,fallback) return node[key] or fallback end
DB.getChildList=function(node,key) return node[key] or {} end
sheet["ac.totals.general"],sheet["ac.totals.touch"]=21,12
sheet.weaponlist={{type=1,name="Pistol",rangeincrement=20},{type=1,name="Custom",rangeincrement=15,properties="thrown"}}
sheet.featlist={{name="Dodge",description="Far Shot"}}
local npc=put("gunner",1,5,"foe")
npc.record={path="combattracker.list.id-00010",feats="Dodge, Feat05 Far Shot Gratis",notes="not a weapon"}
local function shot(s,b,name,extra)
    local r=roll("R")
    r.sDesc="[ATTACK #2 (R)] "..name.." [FULL]"
    for k,v in pairs(extra or {}) do r[k]=v end
    ModifierManager.lock()
    mod(s,b,r)
    ModifierManager.unlock(true)
    return r
end
local function resolve(r,b,die)
    r.aDice={{result=die}}
    r.nTotal=r.nMod+die
    ActionAttack.onAttack(a,b,r)
    return r
end
assert(opts.PF1MG_RANGE=="none" and opts.PF1MG_FIREARM=="none")
assert(shot(a,far,"Pistol").nMod==10 and not shot(a,t,"Pistol").sDesc:find("TOUCH"))
assert(A.rangedWeapon("+2 mwk composite longbow +13/+8 ranged (1d8+5)").increment==110)
assert(A.rangedWeapon("Crossbow, Heavy").increment==120)
assert(A.rangedWeapon("masterwork dagger pistol").kind=="early")
assert(A.rangedWeapon("2 throwing axes").increment==10)
assert(MGRanged.limit(sheet.weaponlist[1])==100 and MGRanged.limit(sheet.weaponlist[2])==75)
assert(not A.rangedWeapon("unknown magic ray") and not A.rangedWeapon("pistol or rifle"))
assert(A.rangedWeapon("Custom",a).maxRange==75)
assert(A.rangedWeapon("net").maxRange==10)
assert(A.rangedWeapon("Longbow (composite)").increment==110)
assert(A.rangedWeapon({label="Custom thrown",rangeIncrement=20}).maxRange==100)
assert(A.rangedWeapon({name="Custom",kind="advanced",increment=40}).touchIncrements==5)
local copy=A.rangedWeapon("Pistol")
copy.increment=1
assert(A.rangedWeapon("Pistol").increment==20)
assert(A.rangedWeapon("Arc (range increment 30 ft.)").increment==30)
local function at(name,d)
    return assert(A.rangedAttack(a,far,name,{position={x=0,y=0},targetPosition={x=d/5,y=0}}))
end
assert(at("Pistol",20).band==1 and at("Pistol",20).touch)
assert(at("Pistol",25).band==2 and not at("Pistol",25).touch and at("Pistol",25).penalty==-2)
assert(at("Pistol",100).inRange and not at("Pistol",105).inRange)
assert(at("revolver",100).touch and not at("revolver",105).touch)
assert(at("revolver",105).penalty==-10 and at("revolver",105).inRange)
assert(at("dagger",50).inRange and not at("dagger",55).inRange)
assert(at("longbow",100).maxRange==1000)
assert(A.rangedAttack(big,largeTarget,"pistol").distance==10)
assert(not A.rangedAttack(a,t,"pistol",{position={x=-1,y=1}}))
assert(a.x==3 and far.x==8 and m.occupied["3,5"].a==a)
for _,name in ipairs({"Far Shot","Feat05 Far Shot","Feat05 FAR SHOT Gratis"}) do
    sheet.featlist[1].name=name
    assert(at("Pistol",45).farShot and at("Pistol",45).penalty==-2)
end
sheet.featlist[1].name="Dodge"
assert(not at("Pistol",45).farShot and at("Pistol",45).penalty==-4)
sheet.weaponlist[1].rangeincrement=30
assert(at("Pistol",25).touch and at("Pistol",25).penalty==0)
sheet.weaponlist[1].rangeincrement=20
assert(A.rangedAttack(npc,far,"+1 Pistol +12/+7 ranged").penalty==-1)
opts.PF1MG_RANGE,opts.PF1MG_FIREARM="foe","friend"
assert(shot(npc,far,"Pistol").nMod==9 and shot(a,far,"Pistol").nMod==10)
assert(not shot(npc,t,"Pistol").sDesc:find("TOUCH") and shot(a,t,"Pistol").sDesc:find("TOUCH"))
opts.PF1MG_RANGE,opts.PF1MG_FIREARM="all","all"
assert(shot(a,far,"Unknown").nMod==10 and shot(a,far,"Pistol",{bSpell=true}).nMod==10)
assert(shot(npc,far,"Unknown",{rangeincrement=20}).nMod==9)
assert(shot(a,far,"Pistol",{nRangePenalty=-2,nMod=8}).nMod==8)
assert(shot(a,far,"Pistol [RANGE -2]",{nMod=8}).nMod==8)
assert(shot(a,far,"Pistol [TOUCH]").sDesc:find("TOUCH"))
config("all","none")
local mixed=shot(a,far,"Revolver")
assert(mixed.nMod==4 and mixed.sDesc:find("TOUCH") and mixed.sDesc:find("COVER"))
config("none","none")
assert(shot(a,far,"Net").sDesc:find("Beyond maximum range"))
ModifierManager.setKey("ATT_TCH",true)
local manual=shot(a,t,"Pistol")
assert(select(2,manual.sDesc:gsub("%[TOUCH%]",""))==1)
local near=resolve(shot(a,t,"Pistol"),t,5)
assert(near.nDefenseVal==12 and near.sResult=="hit")
local distant=resolve(shot(a,far,"Pistol"),far,12)
assert(distant.nMod==8 and distant.nDefenseVal==21 and distant.sResult=="miss")
local advanced=shot(a,far,"Revolver")
mod(a,far,advanced)
assert(advanced.nMod==8)
resolve(advanced,far,20)
assert(confirmation.nMod==8 and confirmation.sDesc:find("[AC 12]",1,true))
Session.RulesetName="3.5E"
assert(not A.rangedWeapon("Pistol") and not shot(a,t,"Pistol").sDesc:find("TOUCH"))
assert(shot(a,far,"Custom").nMod==8)
sheet.featlist[1].name="Far Shot"
assert(shot(a,far,"Custom").nMod==10)
sheet.featlist[1].name="Dodge"
Session.RulesetName="PFRPG"
Session.IsHost=false
assert(not A.rangedAttack(a,t,"Pistol"))
local p=roll("R")
p.sDesc="[ATTACK (R)] Pistol [FULL]"
ActionsManager.actionRoll(a,{{t},{far}},{sDragType="attack",p,deep(p)})
deliver()
assert(#results==20 and results[17]==10 and results[18]==10 and results[19]==8 and results[20]==8)
assert(descriptions[17]:find("TOUCH") and not descriptions[19]:find("TOUCH"))
print("Weapon matching, feats, bands, native defense, confirmation and multi-target owner rolls passed")

-- Emulate only the engine distance boundary. The native roll handler runs above.
far.instance.getHeight=function() return 0 end
ActionsManager.actionRoll(a,{{far}},{sDragType="attack",p})
far.instance.getHeight=function() return 200 end
deliver()
assert(results[#results]==10)
Session.IsHost=true
m.grid=50
local sky=put("sky",a.x,a.y,"foe")
attach(sky)
ActorManager.isPC=function(v) return v.record==sheet end
local z=200
a.instance.getHeight=function() return -50 end
sky.instance.getHeight=function() return z end
local engine=45
Token={getDistanceBetween=function(s,b)
    assert(s==a.instance and b==sky.instance)
    return engine
end}
local live=assert(A.rangedAttack(a,sky,"Pistol"))
assert(live.distance==45 and live.distanceSource=="native" and live.band==3 and live.penalty==-4 and not live.touch)
local high=resolve(shot(a,sky,"Pistol"),sky,14)
assert(high.nDefenseVal==21 and high.nMod==6 and high.sResult=="miss")
engine=105
assert(shot(a,sky,"Pistol").sDesc:find("Beyond maximum range"))
assert(not A.rangedAttack(a,sky,"Revolver").touch)
local function vertical(h)
    return A.rangedAttack(a,sky,"Pistol",{position={x=1,y=1,elevation=-5},targetPosition={x=1,y=1,elevation=h}})
end
assert(vertical(15).touch and vertical(15).distance==20 and vertical(20).penalty==-2)
assert(not vertical(100).inRange and not vertical(math.huge))
assert(not A.rangedAttack(a,sky,"Pistol",{position={x=1,y=1,z=0,elevation=0}}))
Token.getDistanceBetween=function() error("not available") end
live=assert(A.rangedAttack(a,sky,"Pistol"))
assert(live.distance==25 and live.distanceSource=="estimated" and not live.touch)
z=150
assert(A.rangedAttack(a,sky,"Pistol").touch and G.distance(m,a,sky)==0)
local positions={position={x=0,y=0,z=-100},targetPosition={x=4,y=5,elevation=50}}
for rule,expected in pairs({["*"]=65,[1]=60,[1.5]=70}) do
    m.diagonal=rule
    assert(A.rangedAttack(big,largeTarget,"Pistol",positions).distance==expected)
end
assert(a.x==sky.x and a.y==sky.y and a.instance.getHeight()==-50 and sky.instance.getHeight()==150)
print("Native distance delegation, height-only changes, stacked tokens, firearm bands and projected Large footprints passed")

-- Simulate the future caller at the Auto Damage builder boundary.
MGAttack=loadScript(src.."scripts/attack.lua")
PF1AutoDamageRecords=loadScript("extensions/PF1-Auto-Damage/src/scripts/manager_auto_damage_records.lua")
local originalBuilder=PF1AutoDamageRecords.damageRoll
ActionDamageD20=native("CoreRPG","action_damage_d20")
ActionCore=native("CoreRPG","action_core")
ActionCore.isActionText=no
ActionCore.buildEffectFilter=noop
StringManager.capitalizeAll=function(v) return v end
ActionDamageCore={encodeActionText=function(v) return "[DAMAGE] "..v.label end}
GameManager={hasOption=no,callMultiKeyFunctionPostLayered=noop}
UtilityManager.encodeTableToString=Utility.encodeJSON
UtilityManager.decodeStringToTable=Utility.decodeJSON
DiceRollManager.addDamageDice=noop
local function nativeDamage(s,t,r)
    ActionCore.decodeRollClauses(r)
    ActionDamageD20.applyModCritical35E(s,t,r)
end
local hooks,group={attack=ActionAttack.modAttack,damage=nativeDamage}
ActionsManager={getModHandler=function(k) return hooks[k] end,registerModHandler=function(k,f) hooks[k]=f end,
    getTargetingHandler=function() return group end,registerTargetingHandler=function(_,f) group=f end,
    unregisterTargetingHandler=function() group=nil end}
MGAttack.onTabletopInit()
mod=hooks.attack
config("none","none")
opts.PF1MG_FIREARM="none"
Token=nil
R.remove("sky")
a.instance=nil
a.record=sheet
sheet.featlist[1]={name="Feat 11 Point-Blank Shot Gratis"}
npc.record.feats="Dodge, POINT BLANK SHOT"
local function target(id,d)
    return put(id,a.x+d,a.y,"foe")
end
local one,two,three=target("inside",5),target("edge",6),target("outside",7)
assert(A.rangedAttack(a,one,"Longbow").pointBlankShot)
assert(A.rangedAttack(a,two,"Longbow").damageBonus==1 and not A.rangedAttack(a,three,"Longbow").pointBlankShot)
assert(A.rangedAttack(npc,t,"Longbow").attackBonus==1)
assert(not A.rangedAttack(a,two,"Longbow",{targetPosition={x=two.x,y=two.y,elevation=15}}).pointBlankShot)
local predicted=A.attackEligibility(a,two,{type="ranged"})
assert(predicted.effective.damageBonus==1 and predicted.geometry.distance==30)
local tactics=A.tacticalSearch(a,{profiles={{type="ranged",id="bow",increment=100,increments=10}},
    objectives={{id="fire",movement="stationary",target=two.id,profile="bow"}}})
assert(tactics.results[1].attackBonus==1 and tactics.results[1].damageBonus==1)
local function fire(b,extra) return shot(a,b,"Longbow",extra) end
local first,second,third=fire(two),fire(three),fire(two)
assert(first.nMod==11 and second.nMod==10 and third.nMod==11 and first.sDesc:find("Point%-Blank Shot"))
assert(shot(npc,t,"Longbow").nMod==11 and run(a,one,"M").nMod==10)
assert(fire(two,{bSpell=true}).nMod==10 and fire(two,{sMGPBSApplied="1"}).nMod==10)
mod(a,two,first)
assert(first.nMod==11)
local dmg={range="R",label="Longbow",clauses={{modifier=3,dice={},mult=3,dmgtype="piercing"}}}
local function damage(b,opening,crit)
    local r=PF1AutoDamageRecords.damageRoll(a,{damage=dmg},opening and {target=b,openingRoll=opening})
    if opening then
        r.sPF1ADTicketId="test"
        MGAttack.linkDamage(a,b,opening,r)
    end
    r.bCritical=crit
    hooks.damage(a,b,r)
    return r
end
local unlinked=ActionDamageD20.getRoll(a,deep(dmg))
unlinked.sPF1ADTicketId="no opening roll"
hooks.damage(a,two,unlinked)
assert(unlinked.nMod==3 and PF1AutoDamageRecords.damageRoll==originalBuilder)
local roll=damage(two)
assert(roll.nMod==4 and roll.sDesc:find("Point%-Blank Shot") and damage(three).nMod==3)
assert(#group(a,{{two,three}},{ActionDamageD20.getRoll(a,deep(dmg))})==2)
R.raise(m,two,500)
assert(damage(two).nMod==3 and damage(two,third).nMod==4 and damage(three,first).nMod==3)
assert(damage(three,second).nMod==3)
local crit=damage(two,first,true)
assert(crit.nMod==12 and crit.clauses[1].modifier==4 and crit.clauses[2].modifier==8)
do
    local multi=deep(dmg)
    multi.clauses[2]={modifier=2,dice={},dmgtype="precision",mult=1}
    multi.clauses[3]={modifier=3,dice={},dmgtype="piercing",mult=1}
    local r=ActionDamageD20.getRoll(a,multi)
    assert(not MGAttack.linkDamage(a,two,first,r,{1,1}))
    assert(MGAttack.linkDamage(a,two,first,r,{1,3}))
    r.bCritical=true
    hooks.damage(a,two,r)
    assert(r.nMod==18 and r.clauses[3].modifier==2 and r.clauses[4].modifier==4)
end
R.raise(m,two,0)
a.effects={{label="Point-Blank Shot; ATK: 1 ranged; DMG: 1 ranged",isactive=1}}
assert(fire(two).nMod==10 and damage(two).nMod==3)
a.effects[1].isactive=0
assert(fire(two).nMod==11 and damage(two).nMod==4)
-- Run both native hooks through the simulated owner/host request transport.
attach(a); attach(two); attach(three)
local delivered={}
ActionsManager.actionRoll=function(s,groups,rolls)
    if rolls.sDragType=="damage" then groups=group(s,groups,rolls) end
    for _,targets in ipairs(groups) do
        assert(#targets==1)
        for _,r in ipairs(deep(rolls)) do
            ModifierManager.lock()
            hooks[r.sType](s,targets[1],r)
            ModifierManager.unlock(true)
            delivered[#delivered+1]=r.nMod
        end
    end
end
MGAttackClient=loadScript(src.."scripts/attack_client.lua")
MGAttackClient.install()
Session.IsHost=false
MGAttackClient=loadScript(src.."scripts/attack_client.lua")
MGAttackClient.install()
local pcShot={sType="attack",sRange="R",sLabel="Longbow",nMod=10,sDesc="[ATTACK (R)] Longbow [FULL]",aDice={}}
ActionsManager.actionRoll(a,{{two},{three}},{sDragType="attack",pcShot,deep(pcShot)})
deliver()
ActionsManager.actionRoll(a,{{two,three}},{sDragType="damage",ActionDamageD20.getRoll(a,deep(dmg))})
deliver()
assert(table.concat(delivered,",")=="11,11,10,10,4,3")
Session.IsHost=true
sheet.featlist[1]={name="Dodge",description="Point Blank Shot"}
assert(fire(one).nMod==10 and damage(one).nMod==3)
Session.RulesetName="3.5E"
assert(not MGWeapons.hasPointBlank(npc))
MGAttack.onClose()
assert(PF1AutoDamageRecords.damageRoll==originalBuilder and not group and hooks.damage==nativeDamage)
print("Point-Blank Shot, PC/NPC feats, range, tactical results, split targets, simulated delayed handoff and native x3 critical passed")
