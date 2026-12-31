-- Host-only controls. Full paths avoid ambiguous display names.
function command(_,text)
    if not Session.IsHost then return end
    local verb,owner,id,arg=(text or ""):match("^(%S*)%s*(%S*)%s*(%S*)%s*(.*)$")
    local api=PF1ResourceManager
    local r
    if verb=="" then Interface.openWindow("pf1rm_gm",""); return end
    if verb=="list" then
        for path,rows in pairs(RMStore.all()) do
            if owner=="" or path==owner then
                for key,row in pairs(rows) do
                    ChatManager.SystemMessage(path.." "..key.." "..row.name.." = "..row.current)
                end
            end
        end
        return
    elseif verb=="set" then r=api.setResource(owner,id,tonumber(arg))
    elseif verb=="reset" then r=api.resetResource(owner,id)
    elseif verb=="add" then
        local ok,spec=pcall(Utility.decodeJSON,arg)
        if ok and spec then r=api.registerResource(owner,id,spec) end
    end
    ChatManager.SystemMessage(r and (r.reason or r.id or "Updated") or "/pf1rm list | add OWNER KEY JSON | set OWNER ID VALUE | reset OWNER ID")
end
function onInit()
    if Session.IsHost then Comm.registerSlashHandler("pf1rm",command,"Resource and affliction controls") end
end
