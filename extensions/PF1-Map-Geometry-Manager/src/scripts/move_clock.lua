-- A successful arm returns a cancellation function. A host without a
-- deferred callback leaves the executor in its ordinary transition loop.
-- CoreRPG OOB messages provide no timing or deferral guarantee.
function after(ms,callback)
    local pending=callback
    local started,why=MGNative.later(ms/1000,function()
        local fn=pending
        pending=nil
        if fn then fn() end
    end)
    if not started then return nil,why end
    return function() pending=nil end
end
