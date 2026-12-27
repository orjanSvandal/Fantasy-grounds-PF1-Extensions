local function sorted()
    local items=DB.getChildList(getDatabaseNode(),"pf1tr") or {}
    table.sort(items,function(a,b)
        local x,y=DB.getValue(a,"order",0),DB.getValue(b,"order",0)
        if x==y then return DB.getPath(a)<DB.getPath(b) end
        return x<y
    end)
    return items
end
function move(node,direction)
    local items=sorted()
    for i,item in TRSpace.ordered(items) do
        if DB.getPath(item)==DB.getPath(node) and items[i+direction] then
            items[i],items[i+direction]=items[i+direction],item
            break
        end
    end
    for i,item in TRSpace.ordered(items) do DB.setValue(item,"order","number",i) end
    entries.applySort()
end
function choosePreset()
    local rows={{label="Blank reaction"}}
    if TRSpace.mountedAvailable() then
        rows[#rows+1]={label="Mounted Combat",preset=true}
    end
    -- Templates can be prepared offline. Execution still requires every
    -- provider and explicit enablement.
    local ready=TRState.hasHistory() and TRState.canRepeat() and TRSpace.canSelectOther()
    rows[#rows+1]={label=ready and "Cleaving Finish" or "Cleaving Finish (setup only)",preset="cleave"}
    if TRSpace.service() then
        for _,kind in TRSpace.ordered({"movement","ranged","stand"}) do
            local r=TRRecords.opportunity(kind)
            local phases=PF1TR.catalog and PF1TR.catalog[r.event]
            if kind~="stand" or phases and type(phases.stand)=="table" then
                rows[#rows+1]={label=r.name,preset=kind}
            end
        end
    end
    Interface.openWindow("pf1tr_picker","").loadOptions("Add Trigger",rows,function(item)
        add(nil,item.preset)
    end)
end
function add(copy,preset)
    if preset==true and not TRSpace.mountedAvailable() then return end
    local root=getDatabaseNode()
    if not ActorManager.isOwner(root) then return end
    local list=DB.createChild(root,"pf1tr")
    local item=DB.createChild(list)
    if copy then DB.copyNode(copy,item) end
    DB.setValue(item,"enabled","number",0)
    DB.setValue(item,"order","number",#sorted())
    DB.setValue(item,"name","string",copy and (DB.getValue(copy,"name","").." copy") or "New reaction")
    if preset then
        local id,path=DB.getPath(item),DB.getPath(root)
        local config
        if preset=="cleave" then config=TRRecords.cleavingFinish(id,path)
        elseif preset==true then
            config=TRRecords.mountedCombat(id,path)
            config.description="Link Ride vs Stored Roll TARGET.TOTAL +1. Disable damage on the Ride action."
        else config=TRRecords.opportunity(preset,id,path) end
        for _,key in TRSpace.ordered({"name","description","event","phase","category","property","source","target",
            "destination","link","outcome","mode","pass","fail","range","endpoint","pool"}) do
            if config[key] and config[key]~="" then DB.setValue(item,key,"string",config[key]) end
        end
        for key,value in pairs(config.costs) do DB.setValue(item,key,"number",value) end
        if config.conditions then TRRecords.saveConditions(item,config.conditions) end
    end
    local editor=Interface.openWindow("pf1tr_edit",item)
    if preset and preset~="cleave" and editor then editor.selectAction(false) end
end
function refresh()
    for _,row in TRSpace.ordered(entries.getWindows()) do row.refresh() end
end
function onInit()
    local root=getDatabaseNode()
    heading.setValue("Reactions   /   "..ActorManager.getDisplayName(root))
    create.setVisible(ActorManager.isOwner(root))
    local c=TRManager.capabilities()
    status.setValue((c.links and "Auto Damage ready" or "Manual actions only")..
        (c.checks and "   |   Skill Checks ready" or "   |   Skill Checks unavailable")..
        (c.geometry and "   |   Geometry ready" or "   |   Geometry unavailable"))
end
