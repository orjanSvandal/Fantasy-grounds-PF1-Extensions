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
Session={IsHost=true}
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
local results={}
ActionsManager.actionRoll=function(s,groups,rolls)
    for _,group in ipairs(groups) do
        ModifierManager.lock()
        for _,r in ipairs(deep(rolls)) do
            mod(s,group[1],r)
            assert(not r.nMGRequest)
            results[#results+1]=r.nMod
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
