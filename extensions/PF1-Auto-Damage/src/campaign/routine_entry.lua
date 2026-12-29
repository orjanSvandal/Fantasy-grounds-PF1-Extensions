-- Unbound windows wrap at the available width. Never write computed
-- bonuses into the character or construct damage to display a routine.
local record,sheet
local watches={}
function refresh()
    if not record or not DB.findNode(DB.getPath(record)) then return end
    local values=PF1AutoDamageBuilder.bonuses(ActorManager.resolveActor(sheet),record)
    bonuses.closeAll()
    for i,v in PF1AutoDamageRecords.ordered(values) do
        local row=bonuses.createWindow()
        row.invalid.setVisible(v.value==nil)
        row.bonus.setVisible(v.value~=nil)
        if v.value then
            row.bonus.bind(record,v.selection)
            row.bonus.setValue(v.value)
            row.bonus.setTooltipText(string.format("%d. %s  %+d — Double-click or drag for this attack only",i,v.label,v.value))
        end
    end
end
function onLockModeChanged(locked)
    idelete.setLockMode(locked)
end
function onInit()
    record=getDatabaseNode()
    sheet=DB.getChild(record,"...")
    onLockModeChanged(WindowManager.getWindowReadOnlyState(self))
    local function watch(node,path,event)
        local full=DB.getPath(node,path)
        watches[#watches+1]={full,event}
        DB.addHandler(full,event,refresh)
    end
    watch(record,"common","onUpdate")
    watch(record,"components.*","onChildUpdate")
    watch(record,"components","onChildDeleted")
    watch(record,"components","onChildAdded")
    watch(sheet,"abilities.*.bonus","onUpdate")
    watch(sheet,"attackbonus.base","onUpdate")
    watch(sheet,"attackbonus.*","onChildUpdate")
    watch(sheet,"weaponlist.*","onChildUpdate")
    watch(sheet,"weaponlist","onChildDeleted")
    watch(sheet,"weaponlist","onChildAdded")
    refresh()
end
function onClose()
    record=nil
    for _,w in PF1AutoDamageRecords.ordered(watches) do DB.removeHandler(w[1],w[2],refresh) end
end
