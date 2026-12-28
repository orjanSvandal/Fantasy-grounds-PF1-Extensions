function finish(done)
    local node=getDatabaseNode()
    local actor=ActorManager.resolveActor(DB.getChild(node,"..."))
    local steps,lines=PF1AutoDamageBuilder.compile(actor,node)
    if not steps then return status.setValue(lines) end
    if done then return close() end
    local w=Interface.openWindow("pf1ad_summary","")
    if w then w.summary.setValue(name.getValue().." / Before effects\n\n"..table.concat(lines,"\n\n")) end
end
