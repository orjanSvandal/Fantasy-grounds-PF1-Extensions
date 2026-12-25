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
    for i,item in ipairs(items) do
        if DB.getPath(item)==DB.getPath(node) and items[i+direction] then
            items[i],items[i+direction]=items[i+direction],item
            break
        end
    end
    for i,item in ipairs(items) do DB.setValue(item,"order","number",i) end
    entries.applySort()
end
function add(copy,preset)
    if preset and not TRSpace.mountedAvailable() then return end
    local root=getDatabaseNode()
    if not ActorManager.isOwner(root) then return end
    local list=DB.createChild(root,"pf1tr")
    local item=DB.createChild(list)
    if copy then DB.copyNode(copy,item) end
    DB.setValue(item,"enabled","number",0)
    DB.setValue(item,"order","number",#sorted())
    DB.setValue(item,"name","string",copy and (DB.getValue(copy,"name","").." copy") or "New reaction")
    if preset then
        local config=TRRecords.mountedCombat(DB.getPath(item),DB.getPath(root))
        for _,key in ipairs({"name","event","phase","source","target","outcome","destination","mode","pass","fail"}) do
            DB.setValue(item,key,"string",config[key])
        end
        DB.setValue(item,"round","number",config.costs.round)
        DB.setValue(item,"description","string","Link Ride vs Stored Roll TARGET.TOTAL +1. Disable damage on the Ride action.")
    end
    local editor=Interface.openWindow("pf1tr_edit",item)
    if preset and editor then editor.selectAction(false) end
end
function refresh()
    for _,row in ipairs(entries.getWindows()) do row.refresh() end
end
function onInit()
    local root=getDatabaseNode()
    heading.setValue("Reactions   /   "..ActorManager.getDisplayName(root))
    mounted.setVisible(TRSpace.mountedAvailable() and ActorManager.isOwner(root))
    create.setVisible(ActorManager.isOwner(root))
    local c=TRManager.capabilities()
    status.setValue((c.links and "Auto Damage ready" or "Manual actions only")..
        (c.checks and "   |   Skill Checks ready" or "   |   Skill Checks unavailable")..
        (c.geometry and "   |   Geometry ready" or "   |   Geometry unavailable"))
end
