-- Real TR registry/queue, State snapshots and Power Words, simulated DB,
-- host receipts and external dispatcher. Run from repository root.
local function noop() end
Session={IsHost=true,RulesetName="PFRPG"}
Comm={registerSlashHandler=noop,addChatMessage=noop}
GameManager={addEventFunction=noop}
OOBManager={registerOOBMsgHandler=noop}
ActionsManager={getResultHandler=noop,registerResultHandler=noop}
local function load(path)
    local t=setmetatable({},{__index=function(_,k)
        if k~="ipairs" and k~="unpack" and k~="select" then return _G[k] end
    end})
    setfenv(assert(loadfile(path)),t)()
    return t
end
for _,name in ipairs({"Power-Words","Trigger-Reaction-Manager"}) do
    local d="extensions/PF1-"..name.."/src/"
    local app={}
    for key,file in assert(io.open(d.."extension.xml")):read("*a"):gmatch('<script name="(.-)" file="(.-)"') do
        _G[key]=load(d..file)
        app[#app+1]=_G[key]
    end
    if name=="Power-Words" then
        for _,s in ipairs(app) do
            if s.onInit then s.onInit() end
            if s.onTabletopInit then s.onTabletopInit() end
        end
    end
end
local ct="combattracker.list."
local owner,t,u=ct.."hero",ct.."t",ct.."u"
local db,handlers={[owner]={},[t]={},[u]={}},{}
local base="combattracker.list.*.pf1tr.*"
local function update(n)
    local id=n:match("^(.-%.pf1tr%.[^.]+)")
    if id then handlers[base.."onChildUpdate"](id) end
end
local function identity(x) return x end
ActorManager={resolveActor=identity,getCTNodeName=identity,isOwner=function() return false end}
CombatManager=setmetatable({getCombatantNodes=function() return {} end},{__index=function() return noop end})
DB={getPath=identity,findNode=function(id) if db[id] then return id end end,
    addHandler=function(id,kind,cb) handlers[id..kind]=cb end,
    getChild=function(n,k) return DB.findNode(n.."."..k) end,
    createChild=function(n,k)
        local id=n.."."..(k or "cond")
        db[id]=db[id] or {}
        return id
    end,
    getValue=function(n,k,d) return db[n] and db[n][k] or d end,
    setValue=function(n,k,_,v) db[n][k]=v;update(n) end,
    deleteNode=function(id)
        if id:match("%.pf1tr%.[^.]+$") then handlers[base.."onDelete"](id) end
        for k in pairs(db) do if k==id or k:sub(1,#id+1)==id.."." then db[k]=nil end end
    end,
    copyNode=function(n,id) for k,v in pairs(db[n]) do db[id][k]=v end;update(id) end,
    getChildList=function(n,k)
        if k=="conditions" and db[n..".conditions.cond"] then return {n..".conditions.cond"} end
        return {}
    end}
local errors,log,changes,bound={},{},{},{}
local pending,spent
local env={live=TRRecords.live,relation=TRRecords.relation,execute=TRExternal.execute,
    error=function(msg) errors[#errors+1]=msg end,count=function() return spent or 0 end,
    spend=function() spent=(spent or 0)+1 end,reset=function() spent=0 end,
    prompt=function(e,p) pending=p end,user=function() return "Ada" end}
local api=PF1TR.new(env)
PF1TR.api=api
TRNative.catalog(api)
TRRecords.conditions(api)
TRState.install(api,env)
TRExternal.install(api,env)
TRRecords.install(api)
assert(PF1StatHistory.register())
local X=TRExternal
local hold,block
local provider={
    bind=function(x,id) bound[x.linkId]=id;return true end,
    changed=function(x,id,kind) changes[#changes+1]=kind end,
    check=function(x,id) return not block and bound[x.linkId]==id,"Inactive link" end,
    dispatch=function(x,b,begin,done)
        assert(begin() and not begin())
        log[#log+1]=b
        b.linkId=x.linkId
        if hold then hold=done else assert(done() and not done()) end
    end}
assert(X.register("ad",provider))
local function ref(stage,id,origin)
    return {provider="ad",owner=owner,origin=origin or "weapon.id1",stage=stage,linkId=id,label="Bite → Hooves"}
end
local function batch(x,action,target)
    return {provider=x.provider,owner=x.owner,source=owner,target=target or t,targets={t,u},
        stage=x.stage,phase=x.stage=="hit" and "preliminary" or "final",origin=x.origin,
        action=action,links={x.linkId},result="hit",critical="critical",attack="melee"}
end
local function send(b,n)
    local start,resumed=#log,0
    local id=assert(X.publish(b,function() resumed=resumed+1 end))
    assert(resumed==1 and #log==start+n,b.action.." "..#log.." "..table.concat(errors," / "))
    assert(not api.state.history(id))
end
local x=ref("hit","first")
local y=ref("hit","second")
local editor=load("extensions/PF1-Trigger-Reaction-Manager/src/campaign/editor.lua")
Interface={openWindow=function(class,n)
    assert(class=="pf1tr_edit")
    editor.getDatabaseNode=function() return n end
    editor.close=editor.onClose
    return editor
end,findWindow=noop}
assert(X.open(x,true)).close()
assert(not X.status(x) and not bound.first)
assert(X.open(x,true)).finishEdit()
local id=X.status(x).id
assert(changes[1]=="saved" and X.status(x).active and X.open(x).getDatabaseNode()==id)
-- Reload from persistent fields, then copy the same row under another actor.
api.remove(id)
api.register(TRRecords.readReaction(id))
assert(X.status(x).active)
local copy=u..".pf1tr.trx_ad_first"
db[copy]={}
DB.copyNode(id,copy)
local other=ref("hit","first")
other.owner=u
assert(not X.status(other) and not X.enable(other,true))
local copied=batch(other,"copy",t)
copied.source=u
send(copied,0)
assert(not X.create(x) and not api.has("attack","preliminary"))
local second=assert(X.create(y))
assert(not X.status(ref("hit","first","weapon.id2")))
DB.setValue(second,"priority","number",10)
assert(changes[#changes]=="modified")
local b=batch(x,"swing1")
b.links={"first","second","first"}
send(b,2)
assert(log[1].linkId=="second" and log[2].critical=="critical")
assert(not X.publish(b,function() error("replayed") end))
send(batch(x,"swing1",u),1)
send(batch(x,"swing2"),1)
local miss=batch(x,"miss");miss.result="miss";send(miss,0)
send(batch(ref("hit","first","weapon.id2"),"wrongWeapon"),0)
local wrong=batch(x,"wrongActor");wrong.source=u;assert(not X.publish(wrong,noop))
wrong=batch(x,"wrongTarget");wrong.targets={u};assert(not X.publish(wrong,noop))
assert(X.enable(x,false) and changes[#changes]=="disabled")
send(batch(x,"disabled"),0)
assert(X.enable(x,true) and changes[#changes]=="enabled")
block=true
send(batch(x,"routeOff"),0)
block=false
local d=ref("damage","d")
local damage=assert(X.create(d))
assert(X.status(d).phase=="final")
local function damageEvent(phase,action,amount)
    DB.setValue(damage,"phase","string",phase)
    local event=batch(d,action)
    event.phase=phase
    event.before={hp=12,max=20}
    event.after={hp=6}
    event.context={DAMAGEAPPLIED=amount,HPBEFORE=12,HPAFTER=6}
    return event
end
for _,phase in ipairs({"before","apply","final"}) do send(damageEvent(phase,"damage-"..phase,6),1) end
send(damageEvent("before","retimed",6),1)
send(damageEvent("apply","retimed",6),0)
send(damageEvent("final","retimed",6),0)
TRRecords.saveConditions(damage,{{kind="powerwords_state",value="[ACTION.DAMAGEAPPLIED] * 100 >= [BEFORE.T.HPMAX] * 30"}})
send(damageEvent("final","below",5),0)
send(damageEvent("final","equal",6),1)
assert(#errors==0,table.concat(errors," / "))
send(damageEvent("apply","early",9),0)
assert(#errors==1)
DB.setValue(damage..".conditions.cond","value","string","[AFTER.T.HP] < 10")
send(damageEvent("before","pre",6),0)
send(damageEvent("final","post",6),1)
assert(#errors==2)
errors={}
local cast=ref("cast","fire","spellset.book.level3.fire.actions.cast")
local spell=assert(X.create(cast))
assert(X.status(cast).event=="spell" and X.status(cast).phase=="final")
local area=batch(cast,"fireball",u)
area.level=3
area.context={radius=20,gate="save"}
send(area,1)
assert(log[#log].target==u and log[#log].targets[1]==t and log[#log].context.radius==20)
send(batch(cast,"fireball",t),1)
send(batch(ref("cast","fire","other.cast"),"different"),0)
-- A real waiting job, nested ancestry, mixed GM controls and usage.
local resumed=0
hold=true
local parent=assert(X.publish(batch(x,"parent"),function() resumed=resumed+1 end))
assert(resumed==0 and type(hold)=="function")
local child=batch(x,"recursive");child.parent=parent
send(child,0)
assert(hold() and resumed==1 and not hold())
hold=nil
DB.setValue(id,"auto","number",0)
DB.setValue(id,"round","number",1)
local ask=assert(X.publish(batch(x,"ask"),function() resumed=resumed+1 end))
assert(pending and api.declinePlayers()==1 and resumed==2 and not spent)
assert(not api.answer(ask,pending.key,"Ada",{[id]=true}))
local stale=assert(X.publish(batch(x,"edited"),function() resumed=resumed+1 end))
block=true
assert(api.answer(stale,pending.key,"Ada",{[id]=true}))
assert(resumed==3 and not spent and #errors==1 and errors[1]:find("skipped"))
errors={}
block=false
DB.setValue(id,"auto","number",1)
send(batch(x,"use"),1)
send(batch(x,"spent"),0)
assert(spent==1)
api.reset("round")
api.state.suppress(function() send(batch(x,"rewind"),0) end)
PF1CombatRewind={isRestoring=function() return true end}
local count=#changes
DB.setValue(id,"description","string","restored")
send(batch(x,"restore"),0)
assert(#changes==count)
PF1CombatRewind=nil
DB.deleteNode(id)
assert(changes[#changes]=="deleted" and not X.status(x))
send(batch(x,"missing"),0)
assert(X.delete(y) and not X.status(y))
X.unregister("ad")
assert(not X.status(cast).active and not X.publish(area,noop))
Session.IsHost=false
assert(not X.open(cast) and not X.delete(cast) and not X.publish(area,noop))
assert(#errors==0,table.concat(errors," / "))
print("External creation, editor, lifecycle, attack, damage, Power Words, area cast, nesting and suppression passed")
