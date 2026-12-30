-- Run the actual page controllers without the FGU renderer or a writable campaign.
local root="extensions/PF1-Auto-Damage/src/"
local function script(file,env)
    env=setmetatable(env or {},{__index=function(_,k) if k~="ipairs" then return _G[k] end end})
    setfenv(assert(loadfile(root..file..".lua")),env)()
    return env
end
local nodes,serial={},0
local function register(path)
    local n={path=path}
    nodes[path]=n
    return n
end
local sheet=register("charsheet.id-00001")
local weapon=register(sheet.path..".weaponlist.id-00001")
weapon.name="Greatsword"
DB={getPath=function(n) return n.path end,findNode=function(id) return nodes[id] end,
    getName=function(n) return n.path:match("[^.]+$") end,
    isReadOnly=function() return false end,
    getChild=function(n,k) return nodes[n.path.."."..k] end,
    getValue=function(n,k,v) return n[k] or v end,
    setValue=function(n,k,_,v) n[k]=v end,
    getChildList=function(n,key)
        local list={}
        for path,v in pairs(nodes) do
            if path:match("^(.*)%.[^.]+$")==n.path.."."..key then list[#list+1]=v end
        end
        return list
    end,
    createChild=function(n,k)
        serial=serial+1
        return register(n.path.."."..(k or string.format("id-%05d",serial)))
    end,
    copyNode=function(a,b) for k,v in pairs(a) do if k~="path" then b[k]=v end end end,
    deleteNode=function(n) nodes[n.path]=nil end}
DataCommon={isPFRPG=function() return true end}
ActorManager={resolveActor=function(n) return n end,isPC=function() return true end,
    getCreatureNode=function(n) return n end,getCTNode=function() end}
local clause={modifier=6,statmult=1.5,stat="strength",dice={"d6","d6"},dmgtype="slashing"}
ActorManager35E={getAbilityBonus=function() return 4 end}
CharManager={getWeaponAttackRollStructures=function(n) return sheet,{label=n.name,modifier=14} end,
    getWeaponDamageRollStructures=function() return sheet,{clauses={clause}} end}
PF1AutoDamageRecords=script("scripts/manager_auto_damage_records")
PF1AutoDamagePlayer=script("scripts/player")
PF1AutoDamageBuilder=script("scripts/builder")
PF1AutoDamageMechanics=script("scripts/mechanics")
PF1AutoDamage={chooseLink=function(items,accept) assert(#items==1); accept(items[1]) end}
local function control()
    local c={}
    c.setValue=function(s)
        local changed=c.text~=s
        c.text=s
        if changed and c.onValueChanged then c.onValueChanged() end
    end
    c.setReadOnly=function(b) c.locked=b end
    c.setText=c.setValue
    c.setTooltipText=function(s) c.tooltip=s end
    c.setVisible=function(b) c.visible=b end
    c.getValue=function() return c.text end
    return c
end
local rows,summary={},control()
Interface={openWindow=function(class) assert(class=="pf1ad_summary"); return {summary=summary} end}
local function view()
    local v={fields={closeAll=function() rows={} end,createWindow=function()
        local r=script("campaign/setting",{caption=control(),entry=control(),option=control()})
        rows[#rows+1]=r
        return r
    end}}
    for _,name in ipairs({"title","actionbutton","deeper","back","status","pa","aim"}) do v[name]=control() end
    return v
end
local function field(prefix)
    for _,r in ipairs(rows) do if r.caption.text:sub(1,#prefix)==prefix then return r end end
    error(prefix)
end
local combat=script("campaign/combat",view())
combat.loadWeapon(sheet,weapon)
field("Power Attack multiplier").entry.setValue("1.1")
assert(not combat.persist() and not weapon["pf1ad_offense.role"])
field("Power Attack multiplier").entry.setValue("1.5")
field("Character • automatic").change()
assert(combat.persist() and sheet["pf1ad_combat.sneak"]=="on" and weapon["pf1ad_offense.pamult"]=="1.5")
local b=script("campaign/builder",view())
b.loadSheet(sheet)
local go=b.navigate
go("add")
field("Routine name").entry.setValue("Cleave test")
go("deeper")
go("add")
go("pick")
field("Attack adjustment").entry.setValue("-2")
go("duplicate")
field("Iterative offset").entry.setValue("-5")
go("up")
go("previous")
go("next")
assert(field("Iterative offset").read()=="-5")
go("down")
go("duplicate")
go("remove")
go("previous")
field("On Hit link mode").change()
go("deeper")
go("add")
go("pick")
field("Ability multiplier").entry.setValue("1")
go("duplicate")
field("Multiply").change()
field("Original only").change()
go("preview")
assert(summary.text and summary.text:find("Cleave test") and summary.text:find("d6+d6+4",1,true),b.status.text)
assert(summary.text:find("no crit") and summary.text:find("original only"))
assert(clause.modifier==6 and clause.statmult==1.5)
go("back")
go("back")
go("add")
go("previous")
assert(field("Routine name").read()=="Cleave test")
local routines=PF1AutoDamageBuilder.rows(sheet,"pf1ad_routines")
local steps=assert(PF1AutoDamageBuilder.compile(sheet,routines[1]))
assert(#routines==2 and #steps==2 and steps.template==1 and steps[2].offset==-5)
assert(#steps[1].damageRows==2 and steps[2].link=="inherit")
print("Combat Settings, routine editing, action selection, copy, move, delete and native preview passed")
PF1AutoDamageUI=script("scripts/combat_ui")
local ui=PF1AutoDamageUI
local legacy=routines[1]
local routine=routines[2]
routine.compact,routine.common=1,"-2"
local first=ui.addRow(routine)
local second=ui.addRow(routine)
assert(first.haste=="template" and second.haste=="exclude")
local child=DB.getChild
DB.getChild=function(n,k)
    if k=="..." then return nodes[n.path:match("^(.*)%.[^.]+%.[^.]+$")] end
    if k==".." then return nodes[n.path:match("^(.*)%.[^.]+$")] end
    return child(n,k)
end
local oldList=DB.getChildList
DB.getChildList=function(n,k)
    if k then return oldList(n,k) end
    return oldList(DB.getChild(n,".."),DB.getName(n))
end
first.action="attack:weaponlist.id-00001"
second.action=first.action
second.offset="-5"
second.extra="weaponlist.id-00001"
ui.selectHaste(second)
assert(first.haste=="exclude" and second.haste=="template")
local plan=assert(PF1AutoDamageBuilder.compile(sheet,routine))
assert(plan.template==2 and plan[2].modifier==-2 and plan[2].offset==-5)
assert(#plan[2].damageRows==2 and not plan[2].damageRows[2].critical)
do
    assert(second.extracombined==nil and second.extracritical==nil)
    local extra=DB.createChild(DB.createChild(second,"extradamage"))
    extra.extra=second.extra
    extra.extracritical=1
    local mode
    DB.addHandler,DB.removeHandler=function() end,function() end
    local button={setText=function(v) mode=v end,setTooltipText=function() end}
    local editor=script("campaign/extra",{getDatabaseNode=function() return second end,link=button,application=button})
    editor.onInit()
    assert(mode=="Separate damage roll")
    editor.toggle()
    editor.refresh()
    assert(mode=="Combined damage")
    local row=assert(PF1AutoDamageBuilder.compile(sheet,routine))[2]
    assert(#row.damageRows==2 and not row.damageRows[1].combined[1].critical and row.damageRows[2].critical)
    editor.toggle()
    editor.onClose()
    DB.deleteNode(extra)
    print("Existing link defaults, editor cycle and multiple independent links passed")
end
ui.selectHaste(second)
assert(not PF1AutoDamageBuilder.compile(sheet,routine).template)
ui.move(second,-1)
assert(second.order==1 and first.order==2)
ui.move(first,0)
assert(#PF1AutoDamageBuilder.compile(sheet,routine)==1)
local calls=0
Session={IsHost=true}
PF1AutoDamage.runBuilder=function(a,r) assert(a==sheet and r==routine);calls=calls+1;return true end
ui.run(routine)
assert(calls==1)
b.loadSheet(sheet,legacy)
go("next")
assert(field("Routine name").read()=="Cleave test")
print("Compact routine editing, Haste exclusivity, inherited damage, legacy isolation and one-click dispatch passed")
local settingsView=view()
settingsView.self=settingsView
settingsView.getDatabaseNode=function() return sheet end
local saved=false
settingsView.close=function() saved=true end
for _,key in ipairs({"category","dice","distance","pacustom","dacustom","paattack","padamage","daattack","dadamage"}) do
    settingsView[key]=control()
    settingsView[key].setValue("")
end
PF1AutoDamageOffense=script("scripts/offense")
DiceManager={evalDiceMathExpression=function() return 3 end}
local character=script("campaign/character",settingsView)
local defaults=PF1AutoDamageOffense.defaults
for _,key in ipairs({"pa","da"}) do
    character[key.."custom"].onValueChanged=function() character.toggleFormula(key) end
    for kind in pairs(defaults) do
        character[key..kind].onValueChanged=function() character.editFormula(key,kind) end
    end
end
character.onInit()
assert(character.pacustom.text==0 and character.dacustom.text==0)
assert(character.paattack.locked and character.padamage.locked and character.daattack.locked and character.dadamage.locked)
assert(character.paattack.text==defaults.attack and character.dadamage.text==defaults.damage)
sheet["pf1ad_combat.paattack"]="-(1 + bab // 4)"
sheet["pf1ad_combat.dadamage"]="BAB+1"
character.onInit()
assert(character.pacustom.text==0 and character.dacustom.text==1 and sheet["pf1ad_combat.dacustom"]==1)
assert(not character.daattack.locked and not character.dadamage.locked and character.dadamage.text=="BAB+1")
character.dacustom.setValue(0)
assert(character.dadamage.locked and character.dadamage.text==defaults.damage)
character.pacustom.setValue(1)
assert(not character.paattack.locked and not character.padamage.locked and character.daattack.locked)
character.paattack.setValue("-4")
character.padamage.setValue("8")
character.pacustom.setValue(0)
character.reset("pa")
character.onInit()
assert(character.paattack.text==defaults.attack and character.padamage.text==defaults.damage)
assert(character.pacustom.text==0 and character.dacustom.text==0)
character.pacustom.setValue(1)
character.dacustom.setValue(1)
assert(character.paattack.text=="-4" and character.padamage.text=="8" and character.dadamage.text=="BAB+1")
character.reset("pa")
assert(sheet["pf1ad_combat.paattack"]==defaults.attack and sheet["pf1ad_combat.padamage"]==defaults.damage)
assert(sheet["pf1ad_combat.dadamage"]=="BAB+1")
character.pacustom.setValue(0)
character.dacustom.setValue(0)
for _,key in ipairs({"pa","da"}) do
    local row={name=key,label="IF: CUSTOM(Rage); DMG: 2",apply="onceperturn",scale=1,durunit="round"}
    Interface.openWindow=function(class,node)
        assert(class=="power_action_editor" and node==row and node.type=="effect")
        local editor={main={}}
        local native=os.getenv("FG_NATIVE")
        if native then
            editor.type={getValue=function() return node.type end}
            editor.title=control()
            editor.getDatabaseNode=function() return node end
            editor.main.setValue=function(view,target)
                assert(view=="power_action_editor_effect" and target==node)
                editor.main.subwindow={name=control()}
            end
            editor.main.setVisible=function(show) assert(show) end
            editor.self=editor
            Interface.getString=function(k) return k end
            setfenv(assert(loadfile(native.."/CoreRPG/campaign/scripts/power_action_editor.lua")),setmetatable(editor,{__index=_G}))()
            editor.onInit()
            assert(editor.title.text=="power_title_effect")
        else editor.main.subwindow={name=control()} end
        node.label="IFT: Prone; DMG: 3"
        return editor
    end
    ui.editEffect(row)
    assert(row.label=="IFT: Prone; DMG: 3" and row.scale==1 and row.apply=="onceperturn" and row.durunit=="round")
end
print("Independent formula locks, legacy migration, custom retention and native editor routing passed")
assert(character.category.text=="Both" and character.distance.text=="30")
character.categoryNext(true)
assert(character.category.tooltip:find("Melee"))
character.dice.setValue("4d6+4")
character.save()
assert(saved and sheet["pf1ad_combat.dice"]=="4d6+4" and sheet["pf1ad_combat.modern"]==1)
local ctl=control()
ui.multiplier(weapon,"pf1ad_offense.offmult",ctl,false)
assert(ctl.tooltip:find("1.5",1,true))
weapon["pf1ad_offense.offmult"]="0"
ui.multiplier(weapon,"pf1ad_offense.offmult",ctl,true)
assert(ctl.tooltip:find("0.5",1,true))
print("Character form defaults, saving precision and live value tooltips passed")

local dialog=script("campaign/custom",{caption=control(),amount=control(),close=function() end})
Interface.openWindow=function(class) assert(class=="pf1ad_custom");return dialog end
for _,pair in ipairs({{weapon,"pf1ad_offense.offmult"},{second,"ability"},{second,"offmult"}}) do
    local row,key=pair[1],pair[2]
    row[key]="1.5"
    ui.multiplier(row,key,ctl,true)
    dialog.amount.setValue("0.75")
    dialog.apply()
    assert(row[key]=="0.75")
    ui.multiplier(row,key,ctl,true)
    dialog.amount.setValue("9")
    dialog.advance()
    assert(row[key]==(row==weapon and "0" or ""))
    row[key]="1.5"
    ui.multiplier(row,key,ctl,true)
    assert(dialog.amount.getValue()=="0.75")
    dialog.advance()
end
local list,callbacks={},{}
DB.getPath=function(n,path) return path and n.path.."."..path or n.path end
DB.addHandler=function(path,event,fn) callbacks[path..event]=fn end
DB.removeHandler=function(path,event) callbacks[path..event]=nil end
WindowManager={getWindowReadOnlyState=function() return false end}
CharManager.getWeaponAttackRollStructures=function(n) return sheet,{modifier=n.bonus,label=n.name} end
weapon.bonus=15
for i=2,12 do
    local row=ui.addRow(routine)
    row.action=second.action
    row.offset=tostring(1-i)
end
local entry=script("campaign/routine_entry",{getDatabaseNode=function() return routine end,
    idelete={setLockMode=function(locked) assert(not locked) end},
    bonuses={closeAll=function() list={} end,createWindow=function()
        local row={invalid=control(),bonus=script("campaign/routine_bonus",control())}
        list[#list+1]=row
        return row
    end}})
entry.onInit()
assert(#list==12 and list[1].bonus.text==8 and list[12].bonus.text==2)
weapon.bonus=17
callbacks[sheet.path..".weaponlist.*onChildUpdate"]()
assert(list[1].bonus.text==10)
routine.common="-3"
callbacks[routine.path..".commononUpdate"]()
assert(list[1].bonus.text==9 and not second.bonus)
local chosen,dragged
PF1AutoDamage.runBuilder=function(actor,record,target,key)
    assert(actor==sheet and record==routine and not target)
    chosen=assert(PF1AutoDamageBuilder.compile(sheet,record,key))
    return true
end
PF1AutoDamage.dragRoutine=function(record,drag,key)
    assert(record==routine and drag=="drag")
    dragged=assert(PF1AutoDamageBuilder.compile(sheet,record,key))
    return true
end
assert(list[12].bonus.onDoubleClick() and #chosen==1 and not chosen.full and not chosen.template)
assert(chosen[1].offset==-11 and chosen[1].common==-3)
assert(list[1].bonus.onDragStart(1,0,0,"drag") and #dragged==1 and dragged[1].offset==-5)
entry.onClose()
assert(not next(callbacks))
local xml=assert(io.open(root.."campaign/actions.xml"))
local markup=xml:read("*a")
xml:close()
for _,pattern in ipairs({"button_listitem_idelete_left","button_details","button_action_attack","onDragStart","<columns","Hit Bonus"}) do
    assert(markup:find(pattern,1,true))
end
print("Native controls, dynamic twelve-attack display and Custom Apply / Next passed")

-- Number real components, even when the list delivers windows in reverse order.
local windows={}
local function rebuild()
    windows={}
    for _,node in ipairs(PF1AutoDamageBuilder.rows(routine,"components")) do
        table.insert(windows,1,{getDatabaseNode=function() return node end,attack_number=control()})
    end
end
rebuild()
local numbers=script("campaign/component_numbers",{
    window={getDatabaseNode=function() return routine end},getWindows=function() return windows end})
numbers.onInit()
local function checkNumbers()
    for _,w in ipairs(windows) do
        local node=w.getDatabaseNode()
        assert(w.attack_number.text==tostring(node.order) and node.attack_number==nil)
    end
end
checkNumbers()
local updateOrder=assert(callbacks[routine.path..".components.*.orderonUpdate"])
local last=windows[1].getDatabaseNode()
last.haste="template"
last.count="3"
ui.move(last,-1)
updateOrder()
checkNumbers()
assert(windows[1].attack_number.text=="11")
ui.move(last,1)
updateOrder()
checkNumbers()
ui.addRow(routine)
rebuild()
numbers.onListChanged()
checkNumbers()
assert(windows[1].attack_number.text=="13")
ui.move(last,0)
rebuild()
numbers.onListChanged()
checkNumbers()
assert(windows[1].attack_number.text=="12")
numbers.onClose()
assert(not next(callbacks))
print("Read-only Attack # updates for Up, Down, add and delete passed")
