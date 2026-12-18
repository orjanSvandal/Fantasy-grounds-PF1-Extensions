-- One-shot movement timers. No polling when idle or awaiting a reaction.
-- If the ruleset lacks Timer.start, try an asynchronous host-local pulse.
-- The message contains only a ticket. A synchronous delivery must never
-- recurse. Bound retries in case the runtime clock cannot measure frames.
local channel="pf1mg.move.tick"
local pending,serial,installed={},0,false
local function wake(msg)
    if not Session.IsHost then return end
    local p=pending[msg.ticket]
    if not p then return end
    pending[msg.ticket]=nil
    if p.sending then p.inline=true; return end
    local now=MGGrid.clock()
    if now>=p.due then p.callback(true); return end
    p.left=p.left-1
    if p.left<=0 or now<p.last or now-p.last<.25 then
        p.callback(false)
        return
    end
    p.last=now
    if not p.send() then p.callback(false) end
end

local function pulse(ms,callback)
    if not (OOBManager and OOBManager.registerOOBMsgHandler and Comm and Comm.deliverOOBMessage
        and os and os.clock and Session.IsHost) then return end
    if not installed then
        if not pcall(OOBManager.registerOOBMsgHandler,channel,wake) then return end
        installed=true
    end
    local now=MGGrid.clock()
    local p={callback=callback,due=now+ms,last=now,left=math.ceil(ms/2)+12}
    function p.send()
        serial=serial+1
        p.ticket=tostring(serial)
        pending[p.ticket]=p
        p.sending=true
        local ok,accepted=pcall(Comm.deliverOOBMessage,{type=channel,ticket=p.ticket},"")
        p.sending=false
        if not ok or accepted==false or p.inline then pending[p.ticket]=nil; return false end
        return true
    end
    if p.send() then return function() pending[p.ticket]=nil end,"host pulse" end
end

function after(ms,callback)
    local live,arming,inline=true,true,false
    local function fire(ok)
        if not live then return end
        if arming then inline=true; return end
        live=false
        callback(ok)
    end
    local started=MGNative.later(ms/1000,function() fire(true) end)
    arming=false
    if started and not inline then return function() live=false end,"timer" end
    live=false
    return pulse(ms,callback)
end

function onClose()
    pending={}
    if installed then OOBManager.registerOOBMsgHandler(channel,nil); installed=false end
end
