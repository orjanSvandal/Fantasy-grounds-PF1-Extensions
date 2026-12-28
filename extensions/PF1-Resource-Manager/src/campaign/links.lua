local owner,weapon
function addLink(op)
    local w=entries.createWindow()
    local choices={{sValue="swift",sText="Swift"},{sValue="immediate",sText="Immediate"},
        {sValue="aoo",sText="Attack of opportunity"}}
    for _,item in RMStore.ordered(PF1ResourceManager.listResources(owner).resources) do
        local row=item.resource
        if not row.pool then
            choices[#choices+1]={sValue=row.id,sText=row.name.." ("..row.id..")"}
        end
    end
    op=op or {}
    if op.id and not PF1ResourceManager.hasResource(owner,op.id) then
        choices[#choices+1]={sValue=op.id,sText="Missing "..op.id}
    end
    w.resource.setItems(choices)
    w.resource.setValue(op.native or op.id or "")
    w.kind.setValue(op.op or "consume")
    w.compare.setValue(op.compare or ">=")
    w.amount.setValue(tostring(op.amount or 1))
    w.timing.setValue(op.timing or "before")
    w.scope.setValue(op.scope or "action")
    w.channel.setVisible(weapon)
    w.channel.setValue(op.channel or "attack")
end
function onInit()
    local node=getDatabaseNode()
    local path=DB.getPath(node)
    owner=path:match("^(charsheet%.id%-%d+)%.")
    weapon=path:find(".weaponlist.",1,true)~=nil
    heading.setValue(weapon and "Weapon resources" or "Action resources")
    for _,op in RMStore.ordered(RMBridge.links(node)) do addLink(op) end
end
function save()
    local ops={}
    for _,w in RMStore.ordered(entries.getWindows()) do
        local key=w.resource.getValue()
        if key=="" then return RMBridge.report("Choose a resource for every row") end
        local op={op=w.kind.getValue(),compare=w.compare.getValue(),amount=w.amount.getValue(),
            timing=w.timing.getValue(),scope=w.scope.getValue(),channel=w.channel.getValue()}
        if op.op=="require" and op.timing~="before" then
            return RMBridge.report("Set requirements to Before")
        end
        if key=="swift" or key=="immediate" or key=="aoo" then
            if op.op~="require" and op.op~="consume" then
                return RMBridge.report("Native actions support Require and Consume")
            end
            op.native=key
        else op.id=key end
        ops[#ops+1]=op
    end
    DB.setValue(getDatabaseNode(),"pf1rmlinks","string",#ops>0 and Utility.encodeJSON(ops) or "")
    close()
end
