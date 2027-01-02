local node,sheet,watched

-- Compact attacks inherit the weapon's On Hit list, including its link IDs.
local function watch(path)
    if watched==path then return end
    for _,event in PF1AutoDamageRecords.ordered({"onAdd","onUpdate","onDelete"}) do
        if watched then DB.removeHandler(watched..".pf1ad_links_hit",event,refresh) end
        if path then DB.addHandler(path..".pf1ad_links_hit",event,refresh) end
    end
    watched=path
end

function editCondition()
    local source=watched and DB.findNode(watched)
    if not source or DB.isReadOnly(source) then return end
    if Interface.findWindow("pf1ad_action_links","") then
        windowlist.window.status.setValue("Save or close the open Action Links editor first.")
        return
    end
    local rows=PF1AutoDamageLinks.get(source,"hit")
    local row=rows[1]
    if #rows~=1 or not row.linkId or row.disabled or row.value=="off" then
        PF1AutoDamage.editLink(source)
        return
    end
    local ok,why=PF1AutoDamageConditional.configure(source,"hit",row,DB.getValue(source,"name","Weapon").." On Hit")
    if not ok then windowlist.window.status.setValue(why) end
end

function refresh()
    local ui=PF1AutoDamageUI
    local function show(button,key,empty)
        local ref=DB.getValue(node,key,""):gsub("^attack:","")
        local n=ref~="" and DB.getChild(sheet,ref)
        ui.text(button,n and DB.getValue(n,"name","Weapon") or ref=="" and empty or "Missing",ref)
        return n
    end
    local source=show(weapon,"action","Link weapon")
    watch(source and DB.getPath(source) or nil)
    local rows=source and PF1AutoDamageLinks.get(source,"hit") or {}
    link_mode.setVisible(#rows>0)
    if #rows>0 then
        local mode="Always"
        for _,row in PF1AutoDamageRecords.ordered(rows) do
            mode=PF1AutoDamageConditional.describe(source,"hit",row)
            if mode=="Conditional" then break end
        end
        local hint=#rows>1 and "Choose among "..#rows.." On Hit links" or rows[1].linkId and "Edit On Hit condition" or "Save the On Hit link first"
        ui.text(link_mode,mode,hint..". Shared by every use of this weapon.")
    end
    show(extra,"extra","None")
    ui.multiplier(node,"ability",ability)
    ui.multiplier(node,"offmult",offmult)
    ui.text(haste,DB.getValue(node,"haste","")=="template" and "[X]" or "[ ]","Use if hasted")
end
function onInit()
    node=getDatabaseNode()
    sheet=DB.getChild(DB.getChild(node,"..."),"...")
    local pf=PF1AutoDamagePlayer.pf()
    haste.setVisible(pf)
    offmult.setVisible(pf)
    DB.addHandler(DB.getPath(node),"onChildUpdate",refresh)
    refresh()
end
function onClose()
    watch(nil)
    DB.removeHandler(DB.getPath(node),"onChildUpdate",refresh)
end
function pick(key)
    PF1AutoDamageUI.pickWeapon(sheet,node,key,refresh)
end
