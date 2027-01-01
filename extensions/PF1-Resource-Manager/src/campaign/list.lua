local owner
local watched={"pf1rmview","level","attackbonus.base","abilities.*.score","abilities.*.damage",
    "abilities.*.bonusmodifier","classes.*.level","skilllist.*.ranks","spellset.*.cl"}
function refresh()
    entries.closeAll()
    for _,item in RMStore.ordered(PF1ResourceManager.listResources(owner).resources) do
        if not item.resource.pool then entries.createWindow().display(item) end
    end
end
local function refreshPoison()
    local names=DB.getValue(getDatabaseNode(),"pf1rmpoison","")
    poison.setVisible(names~="")
    poison.setTooltipText("Roll due poison saves: "..names)
    hint.setValue(names~="" and ("Due now: "..names) or "Reset uses the initial formula. Recover runs manual recovery rules.")
end
function savePoison()
    RMBridge.send(owner,{cmd="poison"})
end
function onInit()
    owner=DB.getPath(getDatabaseNode())
    heading.setValue(DB.getValue(getDatabaseNode(),"name","PC").."  /  Resources")
    for _,field in RMStore.ordered(watched) do DB.addHandler(owner.."."..field,"onUpdate",refresh) end
    DB.addHandler(owner..".pf1rmpoison","onUpdate",refreshPoison)
    refreshPoison()
    refresh()
end
function onClose()
    DB.removeHandler(owner..".pf1rmpoison","onUpdate",refreshPoison)
    for _,field in RMStore.ordered(watched) do DB.removeHandler(owner.."."..field,"onUpdate",refresh) end
end
function edit(r)
    DialogManager.openDialog("pf1rm_editor",{owner=owner,row=r})
end
