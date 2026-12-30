-- The first link stays on its original component. Further links use
-- children so old records can be opened without any write or conversion.
local node,sheet
function refresh()
    local ref=DB.getValue(node,"extra","")
    local weapon=ref~="" and DB.getChild(sheet,ref)
    PF1AutoDamageUI.text(link,weapon and DB.getValue(weapon,"name","Weapon") or ref=="" and "None" or "Missing",ref)
    local mode=DB.getValue(node,"extracombined",0)==1 and "Combined damage" or "Separate damage roll"
    PF1AutoDamageUI.text(application,mode,mode.." - click to change damage application")
end
function onInit()
    node=getDatabaseNode()
    local component=DB.getPath(node):match("%.extradamage%.[^.]+$") and DB.getChild(node,"...") or node
    sheet=DB.getChild(DB.getChild(component,"..."),"...")
    DB.addHandler(DB.getPath(node),"onChildUpdate",refresh)
    refresh()
end
function onClose()
    DB.removeHandler(DB.getPath(node),"onChildUpdate",refresh)
end
function toggle()
    DB.setValue(node,"extracombined","number",DB.getValue(node,"extracombined",0)==1 and 0 or 1)
end
function pick()
    PF1AutoDamageUI.pickWeapon(sheet,node,"extra",refresh)
end
