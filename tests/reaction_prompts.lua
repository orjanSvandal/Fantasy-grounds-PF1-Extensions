-- Exercise host decision validation through a mock of the FG owner-only
-- reply record. Validate the serialized model, not just the queue state.
local values,owners,reply,delivered={},{}
local ack,decline=0,0
local function noop() end
Session={IsHost=true}
DB={getValue=function(path,default) return values[path] or default end,
    setValue=function(path,k,v,w)
        if w~=nil then values[path.."."..k]=w else values[path]=v end
    end,
    findNode=function(p) return p end,getPath=function(p) return p end,
    createNode=function(p) return p end,createChild=function(p) return p..".id-00001" end,
    setOwner=function(p,v) owners[p]=v end,getOwner=function(p) return owners[p] end,
    getParent=function(p) return p:match("(.*)%.reply") end,
    deleteNode=function(p) owners[p]=nil end,
    getChildList=function() return {} end,
    addHandler=function(path,_,f) reply=f end}
User={getActiveUsers=function() return {"Ada"} end}
Comm={deliverOOBMessage=function(msg,user) assert(user=="Ada"); delivered=msg.data end}
Interface={findWindow=noop}
local messages={}
Utility={encodeJSON=function(data) messages[#messages+1]=data; return tostring(#messages) end,
    decodeJSON=function(id) return messages[tonumber(id)] end}
local id="charsheet.rider"
owners[id]="Ada"
local r={id="private",name="Guard",description="My guard",owner=id}
TRPrompt.install()
local a=PF1TR.new({error=error,user=TRPrompt.user,save=TRPrompt.save,close=TRPrompt.close,prompt=TRPrompt.offer,
    live=function() return true end,execute=function(_,_,_,begin,done) assert(begin()); ack=ack+1; done() end})
PF1TR.api=a
a.registerEvent("test",{rolled={}})
r.event,r.phase,r.enabled="test","rolled",true
a.register(r)
local function publish()
    local e={event="test",phase="rolled",source="secret enemy",secret=true,total=111,defense=222,result="hit"}
    a.publish(e,function() decline=decline+1 end)
    return e,messages[tonumber(delivered)]
end
local e,p=publish()
assert(not p.summary:find("enemy") and not p.summary:find("111") and not p.summary:find("222"))
assert(not p.rows[1].yes)
local function respond(save,yes)
    local path=p.mail..".reply"
    values[path]=Utility.encodeJSON({key=p.key,choices={private=yes},save=save})
    reply(path)
end
respond(true,true)
assert(not e.finished and ack==0)
respond(false,false)
assert(e.finished and decline==1 and ack==0)
respond(false,true)
assert(ack==0)
e,p=publish()
assert(p.rows[1].yes and not e.finished)
owners[id]="Other"
respond(false,true)
assert(not e.finished and ack==0)
owners[id]="Ada"
respond(false,true)
assert(e.finished and ack==1 and decline==2)
User.getActiveUsers=function() return {} end
assert(TRPrompt.user(r)=="")
print("Host mailboxes, private prompt fields, saved defaults and stale replies passed")

-- Individual GM declines rotate the mailbox and invalidate outstanding replies.
User.getActiveUsers=function() return {"Ada"} end
a.register({id="second",name="Other",owner=id,event="test",phase="rolled",enabled=true})
e,p=publish()
local old=p.key
assert(a.declinePlayers(nil,old,1)==1 and not e.finished)
assert(TRPrompt.isClosed(old) and a.declinePlayers(nil,old,1)==0)
respond(false,true)
assert(not e.finished and ack==1)
p=messages[tonumber(delivered)]
assert(p.key~=old and #p.rows==1 and p.rows[1].id=="second")
assert(a.declinePlayers("Other")==0 and a.declinePlayers("Ada")==1)
assert(e.finished and ack==1 and decline==3)
a.setAway("Ada",true)
User.getActiveUsers=function() return {} end
e=publish()
assert(e.finished and decline==4 and ack==1 and not next(e.prompts))
a.setAway("Ada",false)
assert(TRPrompt.user(r)=="")
print("Individual decline, stale mailbox, named player and absent owner passed")
