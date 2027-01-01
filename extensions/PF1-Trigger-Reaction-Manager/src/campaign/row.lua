function refresh()
    local node=getDatabaseNode()
    local r=TRRecords.readReaction(node)
    local info=r.enabled and "Enabled" or "Disabled"
    if r.enabled then
        if PF1TR.api then
            local _,why=PF1TR.api.usage(r)
            info=TRRecords.present(r) and why or "Owner outside CT"
        else info=DB.getValue(r.owner..".pf1trstatus."..DB.getName(node),"Waiting for GM") end
        local unavailable=TRManager.unavailable(r)
        if unavailable then info=info.."  /  "..unavailable end
    end
    trigger.setValue((r.event=="state" and TRState.title(r) or r.event.." / "..r.phase).." "..r.outcome.."    "..(r.auto and "Auto" or "Ask"))
    local phases=PF1TR.catalog[r.event]
    local label,flow=TRNative.triggerLabel(r.event,r.phase,phases and phases[r.phase])
    trigger.setTooltipText(label.."   /   "..flow)
    if r.external then info="Linked Action — "..r.external.label.."  /  "..info end
    summary.setValue(info)
    summary.setTooltipText(info)
end
function onInit()
    reset.setVisible(Session.IsHost)
    DB.addHandler(DB.getPath(getDatabaseNode()),"onChildUpdate",refresh)
    refresh()
end
function onClose()
    DB.removeHandler(DB.getPath(getDatabaseNode()),"onChildUpdate",refresh)
end
function click(action)
    local node=getDatabaseNode()
    if not ActorManager.isOwner(DB.getChild(node,"...")) then return end
    if action=="edit" then Interface.openWindow("pf1tr_edit",node)
    elseif action=="copy" then
        if TRRecords.readReaction(node).external then return TRManager.report("Duplicate the Action Link at its source.") end
        windowlist.window.add(node)
    elseif action=="remove" then DB.deleteNode(node)
    elseif action=="reset" and Session.IsHost then
        for _,kind in TRSpace.ordered({"day","round","turn","once"}) do PF1TR.api.reset(kind,nil,DB.getPath(node)) end
        windowlist.window.refresh()
    else windowlist.window.move(node,action=="up" and -1 or 1) end
end
