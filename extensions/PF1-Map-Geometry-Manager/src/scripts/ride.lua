-- Player requests are writes on the player's own character sheet. The
-- authoritative selection and relationship live on CT entries on the host.
function open(sheet)
    local ct=ActorManager.getCTNode(sheet)
    if not ct or (DB.getPath(sheet)~=DB.getPath(ct) and not DB.getPath(sheet):match("^charsheet%.")) or (not Session.IsHost and not DB.isOwner(sheet)) then
        ChatManager.SystemMessage("Open the individual rider from the Combat Tracker.")
        return
    end
    Interface.openWindow("pf1mg_mount",ct)
end

function selected()
    local mount
    for _,image in pairs(ImageManager.getActiveImages()) do
        for _,token in pairs(image.getSelectedTokens()) do
            if mount then return end
            local ct=CombatManager.getCTFromToken(token)
            if not ct then return end
            mount=DB.getPath(ct)
        end
    end
    return mount
end

function request(field)
    if not Session.IsHost then return end
    local sheet=DB.getParent(field)
    local raw=DB.getValue(sheet,"mg_mount_request","")
    if raw=="" then return end
    DB.setValue(sheet,"mg_mount_request","string","")
    local owner=DB.getOwner(sheet)
    if not owner or owner=="" or type(raw)~="string" or #raw>512 then return end
    local id,action,other=raw:match("^([%w_.%-]+)|(%a+)|([%w_.%-]*)$")
    local a=MGRegistry.actors[id]
    local function owned(b)
        return b and b.pc and DB.getOwner(b.record)==owner
    end
    local ok,why
    if owned(a) and DB.getPath(a.record)==DB.getPath(sheet) then
        -- A GM selection authorizes remounting that specific CT creature.
        -- Never take a mount ID from a player-supplied activation command.
        if action=="select" then
            local h=MGRegistry.actors[other]
            if owned(h) then ok,why=MGMounted.change(a,action,h,"owner")
            else why="Ask the GM to select that mount once." end
        elseif action=="off" then
            ok,why=MGMounted.change(a,action)
        elseif action=="on" then
            local selected=MGMounted.status(a).selected
            if selected and DB.getValue(DB.findNode(id),"mg_mount_grant","")==selected then
                ok,why=MGMounted.change(a,action)
            elseif owned(MGRegistry.actors[selected]) then
                ok,why=MGMounted.change(a,action,nil,"owner")
            else why="Ask the GM to select that mount once." end
        end
    end
    if not ok then Comm.deliverChatMessage({font="systemfont",text="Mount request declined. "..(why or "Check ownership.")},owner) end
end
