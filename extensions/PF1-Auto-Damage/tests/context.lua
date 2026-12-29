local d=setmetatable({},{__index=_G})
setfenv(assert(loadfile("extensions/PF1-Auto-Damage/src/scripts/manager_auto_damage_data.lua")),d)()
PF1AutoDamage={nextId=function() return 'test-1' end}
Session={IsHost=true}
ActionsManager={}
local id,owner=d.acquire(nil,'grapple')
local child=assert(d.retain(id))
local observed,closed=false,false
d.onResolved(function(k)
 observed=true
 assert(d.onContextClosed(k,function(key,issue)
 assert(key==k and not issue); closed=true
 end))
end)
d.publish("a","b",{sType="grapple",sDesc="Trip",nTotal=21},"hit",nil,id)
d.release(owner)
assert(observed and d.isActive(id) and not closed)
print("Result observed before child released",d.isActive(id))
d.release(child)
assert(not d.isActive(id))
assert(closed)
PF1AutoDamage.abandon=function() end
local nextId,lease=d.acquire(nil,"cancel")
local roll={sType="grapple"}
d.associate(lease,"a",roll,{"b"})
assert(d.getRollContext(roll)==nextId)
local fired=0
local stop=d.onContextClosed(nextId,function() fired=fired+100 end)
stop(); stop()
d.onContextClosed(nextId,function(_,issue) assert(issue); fired=fired+1 end)
d.cancel(nextId)
assert(fired==1 and not d.getRollContext(roll) and not d.release(lease))
