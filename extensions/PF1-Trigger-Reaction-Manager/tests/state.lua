-- Run from repo root with Lua 5.1. Only the optional setter is ruleset code.
local root="extensions/PF1-Trigger-Reaction-Manager/src/"
local function load(name,path)
    local scope=setmetatable({},{__index=function(_,key)
        if key=="type" then return function(v) return v==nil and "undefined" or type(v) end end
        if key~="ipairs" and key~="unpack" and key~="select" then return _G[key] end
    end})
    _G[name]=scope
    setfenv(assert(loadfile(path)),scope)()
    return scope
end
Session={IsHost=true}
for name,path in assert(io.open(root.."extension.xml")):read("*a"):gmatch('<script name="(.-)" file="(.-)"') do
    load(name,root..path)
end
local ct="combattracker.list"
local t,s=ct..".victim",ct..".source"
local handlers,nodes,rows={},{[t]={hp=10,wounds=5},[s]={hp=30}},{}
local scans,reads=0,0
DB={getPath=function(node) return node end,findNode=function(id) return nodes[id] and id end,
    getValue=function(id,key,d) reads=reads+1; local n=nodes[id]; if n and n[key]~=nil then return n[key] end; return d end,
    getChildList=function(path) return rows[path] or {} end,
    addHandler=function(path,name,fn) handlers[path..name]=fn end}
local function update(id,k,v)
    nodes[id][k]=v
    handlers[ct..".*."..k.."onUpdate"](id.."."..k)
end
local function identity(v) return v end
ActorManager={getCTNodeName=identity,getCreatureNode=identity,resolveActor=identity}
CombatManager={getCombatantNodes=function() scans=scans+1; return {t,s} end}
CombatRecordManager={onRecordTypePostAddEvent=function() return true end}
ActorHealthManager={getHealthStatus=function(id) return (nodes[id].wounds or 0)>10 and "Dying" or "Awake" end}
EffectManager={hasCondition=function(id,k,opt)
    assert(opt.bIgnoreExpire)
    for _,path in pairs(rows[id..".effects"] or {}) do
        if nodes[path].label==k and nodes[path].isactive==1 then return true end
    end
    return false
end}
local native=os.getenv("FG_NATIVE")
local function setter(id,r,data)
    local hp=data.tHealth.hp
    update(id,"hptemp",hp.nTemp)
    update(id,"wounds",hp.nWounds)
    update(id,"nonlethal",hp.nNonlethal)
end
if native then
    setter=load("HealthReference",native.."/CoreRPG/scripts/manager_action_health_d20.lua").applySetHealthDefault
end
GameManager={hasOption=function(k) return k=="nonlethal" end,
    setRecordFieldValue=function(id,k,_,v) update(id,k,v) end}
ActionHealthD20={applySetHealth=setter,apply=function(source,id,r)
    ActionHealthD20.applySetHealth(id,r,{sType=r.sType,tHealth={hp=r.hp}})
    if r.heal then ActionHealthD20.apply(nil,id,r.heal) end
end}
local errors,runs,spent={}, {},0
local function noop() end
local env={error=function(why) errors[#errors+1]=why end,live=function() return true end,
    user=function() return "Ada" end,prompt=noop,close=noop,
    count=function() return spent end,spend=function() spent=spent+1 end}
local a=PF1TR.new(env)
local st=TRState.install(a,env)
TRStateDB.install(a,env)
local function add(id,phase,category,prop,auto,opts)
    local r=opts or {}
    r.id,r.owner,r.enabled,r.auto=id,s,true,auto
    r.event,r.phase,r.category,r.property="state",phase,category,prop
    return a.register(r)
end
env.execute=function(r,e,job,begin,done)
    assert(begin())
    local h=assert(st.history(e.id,r.id))
    runs[#runs+1]={id=r.id,h=h}
    if r.run then r.run(e,h,done) else done() end
end
local start=os.clock()
for i=1,100000 do
    assert(not st.interested("health","after","hp"))
    update(t,"wounds",5)
end
assert(scans==0 and reads==0)
print(string.format("100k unobserved checks + DB callbacks %.3f s (zero reads/scans)",os.clock()-start))

-- Fake sequencer. Each gate owns exactly one continuation. The proposed
-- value is deliberately different from the result after mitigation.
add("guard","before","health","hp",false,{costs={round=1}})
local cutoff=-2
a.registerCondition("cross",{test=function(c,r,e)
    local prev=st.read(e.id,r.id,"TARGET","before","hp")
    local now=st.read(e.id,r.id,"TARGET","after","hp")
    return prev and now and prev>c.value and now<=c.value
end})
local rule={{kind="cross",value=cutoff}}
local childID
add("heal","after","health","hp",true,{priority=10,conditions=rule,run=function(e,h,done)
    assert(h.after.hp==-3 and h.before.hp==5)
    st.write(t,"health",function() update(t,"wounds",7) end)
    childID=assert(st.publish({phase="after",category="health",producer="spell",key="heal",
        target=t,before={hp=-3},after={hp=3}},noop))
    local child=assert(st.history(childID,"recovery"))
    assert(child.parent==e.id and child.parentReaction=="heal" and child.parentAction=="swing")
    done()
end})
add("recovery","after","health","hp",false,{conditions={{kind="up"}}})
a.registerCondition("up",{test=function(_,r,e) return st.read(e.id,r.id,"TARGET","after","hp")==3 end})
add("reward","after","health","hp",false,{conditions=rule})
add("low","after","health","hp",true,{conditions={{kind="cross",value=-5}}})
local nextSwing,writes=0,0
local proposal={phase="before",category="health",producer="test",key="hit",action="swing",
    source=s,target=t,before={hp=5},proposed={hp=-9},context={roll={total=24}}}
local committed={phase="after",category="health",producer="test",key="hit",action="swing",
    source=s,target=t,before={hp=5},after={hp=-3},actors={[s]={before={hp=30},after={hp=29}}}}
assert(not st.publish(proposal))
local afterID
local beforeID=assert(st.publish(proposal,function(status)
    assert(status=="continue")
    writes=writes+1
    st.write(t,"health",function() update(t,"wounds",13) end)
    afterID=assert(st.publish(committed,function(result,id)
        assert(result=="continue" and st.history(id).after.hp==-3)
        nextSwing=nextSwing+1
    end))
end))
proposal.context.roll.total=99
local h=st.history(beforeID,"guard")
assert(h.context.roll.total==24 and not h.after and h.proposed.hp==-9)
h.proposed.hp=777
assert(st.read(beforeID,"guard","TARGET","proposed","hp")==-9 and not st.read(beforeID,"guard","TARGET","after","hp"))
assert(not st.publish(proposal,noop) and writes==0)
assert(a.declinePlayers("Ada")==1 and writes==1 and spent==0,table.concat(errors,"/"))
assert(not st.history(beforeID) and nextSwing==0 and #runs==1 and childID)
committed.after.hp=100
assert(st.read(afterID,"reward","SELF","before","hp")==30)
assert(st.read(afterID,"reward","TARGET","after","hp")==-3 and nodes[t].wounds==7)
assert(a.declinePlayers()==1 and nextSwing==0 and not st.history(childID))
local key=next(a.context(afterID).prompts)
assert(a.answer(afterID,key,"Ada",{reward=true}))
assert(not a.answer(afterID,key,"Ada",{reward=true}))
assert(nextSwing==1 and #runs==2 and runs[2].id=="reward" and runs[2].h.after.hp==-3)
assert(not st.history(afterID) and not st.publish(committed,noop))
assert(not next(a.pending()) and #errors==0,table.concat(errors,"/"))
proposal.key="cancel"
local cancelled=0
local cancelID=st.publish(proposal,function(result) assert(result=="cancel"); cancelled=cancelled+1 end)
assert(a.resume(cancelID,"cancel") and cancelled==1 and not a.resume(cancelID))
a.setAway("Ada",true)
proposal.key="away"
local passed=0
assert(st.publish(proposal,function() passed=passed+1 end))
assert(passed==1 and spent==0)
a.setAway("Ada",false)
for id in pairs(a.saved) do a.remove(id) end
print("Blocking proposal, real commit, nested healing, configurable thresholds and GM recovery passed")

add("observe","after","health",nil,true,{captureOwnerHealth=true})
local function last() return runs[#runs].h end
update(t,"wounds",8)
assert(last().before.hp==3 and last().after.hp==2 and not last().source)
local n=#runs
update(t,"wounds",8)
assert(#runs==n)
update(t,"hptemp",4)
assert(last().changed.temp and not last().changed.hp)
update(t,"nonlethal",1)
assert(last().after.nonlethal==1 and #runs==n+2)
assert(not pcall(st.suppress,function() update(t,"wounds",1); error("restore failed") end))
assert(not st.suppressed())
local rewind=load("PF1CombatRewind","extensions/PF1-Combat-Rewind/src/scripts/manager_combat_rewind.lua")
assert(not rewind.isRestoring())
-- Toggle the actual local flag in this fixture only, without running a tabletop.
assert(debug.setupvalue(rewind.isRestoring,1,true)=="bRestoring" and rewind.isRestoring())
update(t,"wounds",2)
PF1CombatRewind=nil
assert(#runs==n+2)
update(t,"wounds",8)
assert(last().before.hp==8 and last().after.hp==2)
local function roll(w)
    return {sType="damage",nTotal=7,aDice={{type="d6",result=4}},hp={nWounds=w,nTemp=0,nNonlethal=3}}
end
local damage=roll(14)
damage.heal=roll(4)
damage.heal.sType="heal"
n=#runs
ActionHealthD20.apply(s,t,damage)
assert(#runs==n+2,table.concat(errors,"/"))
local attack=runs[n+1].h
assert(attack.actors[s].before.hp==30 and attack.actors[s].after.hp==30)
assert(attack.before.hp==2 and attack.after.hp==-4 and attack.source==s and attack.changed.status)
assert(attack.changed.nonlethal and attack.changed.temp and attack.dice[1].result==4 and not attack.attack)
assert(last().before.hp==-4 and last().after.hp==6 and not last().source)
n=#runs
st.write(t,"health",function() ActionHealthD20.apply(s,t,roll(7)) end)
assert(#runs==n)
for _,target in ipairs({t,s}) do
    assert(st.publish({phase="after",category="health",producer="batch",key="shared",target=target,
        before={hp=6},after={hp=3}}))
    assert(last().target==target)
end
assert(#runs==n+2)
local new=ct..".added"
nodes[new]={hp=50}
handlers[ct.."onChildAdded"](ct,new)
update(new,"wounds",10)
CombatRecordManager.onRecordTypePostAddEvent("npc",{nodeCT=new})
assert(#runs==n+2)
update(new,"wounds",11)
assert(#runs==n+3 and last().before.hp==40)
handlers[ct..".*onDelete"](new)
nodes[new]=nil

add("effect","after","effect",nil,true)
add("condition","after","condition","Prone",true)
local list=t..".effects"
local path=list..".one"
local effect=handlers[ct..".*.effects.*.isactiveonUpdate"]
n=#runs
rows[list]={path}
nodes[path]={label="Prone",isactive=1}
effect(path..".isactive")
assert(#runs==n+2 and last().before.Prone==false and last().after.Prone==true)
nodes[path].isactive=0
effect(path..".isactive")
assert(last().after.Prone==false and runs[#runs-1].h.after.active==0)
nodes[path].isactive=1
effect(path..".isactive")
rows[list]={}
handlers[ct..".*.effectsonChildDeleted"](list)
assert(#runs==n+8 and runs[#runs-1].h.after.present==false and not last().source)
assert(#errors==0,table.concat(errors,"/"))
print("Manual changes, native health readback, effects, activation, restore and multi-target dedup passed")

-- Unknown endpoints, false, zero, missing references and error cleanup.
local pool=add("pool","after","resource","balance",false)
local item={producer="bank",subject="pool1",phase="after",key="p1",category="resource",
    before={balance=3,open=true},after={balance=0,open=false}}
local released=0
local receipt=assert(st.publish(item,function() released=released+1; error("producer fault") end))
assert(st.read(receipt,pool.id,"SUBJECT","after","balance")==0)
assert(st.read(receipt,pool.id,"SUBJECT","after","open")==false)
assert(st.read(receipt,pool.id,"TARGET","after","balance")==nil)
assert(not st.read(receipt,"wrong","SUBJECT","after","balance"))
assert(not a.modify(receipt,"cancel"))
assert(a.resume(receipt) and released==1 and not st.history(receipt))
assert(#errors==1 and errors[1]:find("producer fault"))
item.key="p2"
item.before={}
item.unknown={balance="old balance unavailable"}
item.parent="expired"
assert(not st.publish(item))
item.parent=nil
receipt=assert(st.publish(item))
assert(st.history(receipt).changed.balance and st.read(receipt,pool.id,"SUBJECT","before","balance")==nil)
assert(a.declinePlayers()==1)
local scansBefore=scans
a.enable("observe",false)
local beforeReads=reads
update(t,"wounds",1)
assert(reads==beforeReads)
a.enable("observe",true)
update(t,"wounds",4)
assert(last().before.hp==9 and scans==scansBefore)
print("Unattributed pool, false/zero, expired parents, error cleanup and local reactivation passed")

-- Invalid history fails before claiming the receipt or offering a prompt.
item.key="validation"
local function reject(context,part)
    item.context=context
    local ok,why=st.publish(item)
    assert(not ok and why:find(part,1,true),tostring(why))
    assert(not next(a.pending()))
end
local circular={}
circular.self=circular
reject(circular,"publish.envelope.context.self; type=table; depth=2")
reject({callback=noop},"publish.envelope.context.callback; type=function")
reject({total=math.huge},"type=number")
reject({bad=0/0},"type=number")
reject({[{}]=true},"Invalid state key")
reject({[math.huge]=true},"Invalid state key")
local deep={}
for i=1,12 do deep={child=deep} end
reject(deep,"depth=12")
local shared={hp=2}
item.context={left=shared,right=shared,tag="undefined"}
local verified=assert(st.publish(item))
local history=st.history(verified)
history.context.left.hp=100
assert(history.context.right.hp==2 and st.history(verified).context.left.hp==2)
assert(history.context.tag=="undefined" and not history.ancestors and not history.location and not history.dice)
assert(a.declinePlayers()==1)
print("FG undefined fields, path diagnostics, unsafe history rejection and detached snapshots passed")
