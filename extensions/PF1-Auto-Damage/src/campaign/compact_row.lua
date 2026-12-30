local node,sheet
function refresh()
    local ui=PF1AutoDamageUI
    local function show(button,key,empty)
        local ref=DB.getValue(node,key,""):gsub("^attack:","")
        local n=ref~="" and DB.getChild(sheet,ref)
        ui.text(button,n and DB.getValue(n,"name","Weapon") or ref=="" and empty or "Missing",ref)
    end
    show(weapon,"action","Link weapon")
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
    DB.removeHandler(DB.getPath(node),"onChildUpdate",refresh)
end
function pick(key)
    PF1AutoDamageUI.pickWeapon(sheet,node,key,refresh)
end
