-- Native widgets, transport and actor records simulated in Lua 5.1.
local base="extensions/PF1-Auto-Damage/src/"
local function loadScript(file,env)
    env=setmetatable(env or {},{__index=_G})
    setfenv(assert(loadfile(base..file)),env)()
    return env
end
local sheet={id="charsheet.id-00001"}
local weapon={id=sheet.id..".weaponlist.id-00001",pf1ad_damage_link=""}
local target={id="combattracker.list.id-00002"}
local inbox={id=sheet.id..".pf1ad_queue.id-00003.body"}
local nodes={[sheet.id]=sheet,[weapon.id]=weapon,[target.id]=target}
local functions,data,serial,owned,active,restoring,busy={}, {},0,true,true,false,false
local function clone(t)
    if type(t)~="table" then return t end
    local out={}
    for k,v in pairs(t) do out[k]=clone(v) end
    return out
end
Utility={encodeJSON=function(t) table.insert(data,clone(t)); return tostring(#data) end,
    decodeJSON=function(id) return clone(data[tonumber(id)]) end}
DB={getValue=function(n,k,v) if not k then return n.body end; return n[k] or v end,
    getName=function(n) return n.id:match("[^.]+$") end,
    getPath=function(n) return n.id end,findNode=function(p) return nodes[p] end,
    getOwner=function() return "alice" end,isOwner=function() return owned end,
    isReadOnly=function() return false end,
    setValue=function(n,k,_,v) n[k]=v end,
    addHandler=function(_,key,fn) functions[key]=fn end,
    getChild=function() end,createChild=function() return inbox end,
    getParent=function() return inbox end,deleteNode=function() end,
    getChildList=function() return {} end}
Session={IsHost=true,UserName="alice"}
User={getActiveIdentities=function() return active and {"id-00001"} or {} end}
ActorManager={isPC=function(n) return n==sheet end,getCreatureNode=function(n) return n end,
    getCTNode=function(n) return n end,resolveActor=function(n) return n end,
    getCTNodeName=DB.getPath,getCreatureNodeName=DB.getPath}
CombatManager={isCTHidden=function(n) return n.hidden end}
local participant,dispatch
PF1CombatRewind={registerParticipant=function(k,p) assert(k=="pf1ad"); participant=p end,
    isRestoring=function() return restoring end}
PF1AutoDamage={enabled=function() return true end,nextId=function() serial=serial+1; return tostring(serial) end,
    linksBusy=function() return busy end,tell=error,
    chooseLink=function(items,fn) fn(items[1]) end}
PF1AutoDamageRecords=loadScript("scripts/manager_auto_damage_records.lua")
PF1AutoDamageLinks=loadScript("scripts/links.lua")
local api=PF1AutoDamageLinks
api.onTabletopInit()
busy=true
local pending=participant.capture()
assert(participant.busy() and not participant.validate(pending))
busy=false
assert(participant.validate(participant.capture()) and not participant.validate(pending) and participant.restore())
-- Only tracked characters participate. Reading, previewing or missing the
-- owner permission must not mutate the saved state.
DataCommon={isPFRPG=function() return true end}
PF1AutoDamagePlayer=loadScript("scripts/player.lua")
PF1AutoDamageMechanics=loadScript("scripts/mechanics.lua")
nodes["combattracker.list"]={}
DB.getChildList=function() return {target,sheet} end
local function mode() return PF1AutoDamageMechanics.sneakMode(sheet) end
local function cycle() PF1AutoDamagePlayer.cycleSneak(sheet) end
local original=participant.capture()
assert(mode()=="auto")
Session.IsHost,owned=false,false
cycle(); assert(mode()=="auto")
owned=true
cycle(); assert(mode()=="on")
cycle(); assert(mode()=="next")
Session.IsHost=true
local armed=participant.capture()
assert(armed.modes[sheet.id]=="next" and not armed.modes[target.id])
cycle(); assert(mode()=="off")
cycle(); assert(mode()=="auto")
restoring=true
assert(participant.restore(armed))
cycle(); assert(mode()=="next")
assert(participant.restore(original) and mode()=="auto")
restoring=false
nodes["combattracker.list"]=nil
DB.getChildList=function() return {} end
print("Sneak Attack owner, cycle and rewind participant passed")
local ui={entries={closeAll=function() end,createWindow=function() return {bind=function() end} end,
    applySort=function() end},close=function() end}
for name in ("subject hit after reset_mode delivery dc dc_label resource cost cost_label consume status save_success filter_attack edit_damage"):gmatch("%S+") do
    local w={}
    w.setVisible=function(v) w.visible=v end
    w.setText=function(v) w.value=v end
    w.setTooltipText=function() end
    w.getValue=function() return w.value end
    w.setFrame=function(name) w.frame=name end
    w.setValue=w.setText
    ui[name]=w
end
PF1AutoDamageConditional=loadScript("scripts/conditional.lua")
loadScript("campaign/edit_action_links.lua",ui)
PF1ResourceManager={API_VERSION=2,hasCapability=function() return true end,
    listDefinitions=function() return {definitions={oil={name="Oil",method="injury",kind="poison"}}} end,
    listResources=function() return {resources={{resource={id="dose",name="Dose"}}}} end}
ui.loadLinks(weapon)
assert(not weapon.pf1ad_links_hit)
local down,up="pf1ad_dialog_button_pressed_frame","pf1ad_dialog_button_frame"
assert(ui.hit.frame==down and ui.after.frame==up)
ui.selectStage("after")
assert(ui.hit.frame==up and ui.after.frame==down)
ui.selectStage("hit")
assert(ui.hit.frame==down and ui.after.frame==up and not weapon.pf1ad_links_hit)
ui.change(1,"add")
ui.choose("catalog")
ui.dc.setValue("19")
ui.cycle("consume")
ui.change(2,"up")
ui.change(1,"toggle")
ui.change(1,"add")
ui.change(3,"delete")
ui.saveLinks()
local rows=api.get(weapon,"hit")
assert(#rows==2 and rows[2].value=="" and rows[1].disabled and rows[1].key=="oil")
assert(rows[1].consume=="hit" and rows[1].dc=="19")
PF1ResourceManager=nil
ui.loadLinks(weapon)
assert(ui.status.value:find("unavailable"))
ui.change(1,"toggle")
ui.change(1,"down")
ui.saveLinks()
assert(api.get(weapon,"hit")[2].key=="oil")
-- The host must rebuild from the owned live sheet and reject replay,
-- a different identity, a hidden target or a different owner's action.
PF1AutoDamageRecords.weaponAttack=function(n,i) assert(n==weapon and i==2); return {bonus=9} end
PF1AutoDamageRecords.attackManager=function() return {getRoll=function(_,a) return {sType="attack",nMod=a.bonus} end} end
ActionsManager={actionDirect=function(source,kind,rolls,targets)
    assert(kind=="attack" and source==sheet and targets[1][1]==target and rolls[1].nMod==9)
    dispatch=(dispatch or 0)+1
end}
local function request()
    Session.IsHost=false
    local sent=api.request(sheet,{{sType="attack",sDesc="[PF1AD W "..weapon.id.."]",nMod=999,sPF1ADSlot=2}},{{target}})
    Session.IsHost=true
    return sent
end
owned=false
assert(not request())
owned=true
assert(request())
active=false
functions.onUpdate(inbox)
active=true
restoring=true
functions.onUpdate(inbox)
restoring=false
assert(not dispatch)
functions.onUpdate(inbox)
functions.onChildAdded(nil,inbox)
assert(dispatch==1)
target.hidden=true
assert(request())
functions.onUpdate(inbox)
target.hidden=nil
assert(request())
data[tonumber(inbox.body)].actions[1].path="charsheet.id-00003.weaponlist.id-00001"
functions.onUpdate(inbox)
assert(dispatch==1)
print("Action Links drafts, migration, ownership, replay and rewind guards passed")

-- A plain tracked owner attack uses the host while Next is armed. A second
-- queued attack is still valid after the first has spent the selection.
weapon.pf1ad_links_hit=nil
assert(not request())
sheet["pf1ad_combat.sneakmode"]="next"
assert(request())
functions.onUpdate(inbox)
assert(dispatch==2 and request())
sheet["pf1ad_combat.sneakmode"]="auto"
functions.onUpdate(inbox)
assert(dispatch==3 and not request())

-- Detached AD editor with simulated trigger windows. No draft is bound until
-- the trigger Save callback. The integrated host test uses real TRExternal.
Session.IsHost=true
local provider=PF1AutoDamageConditional
-- FG calculates siblings in declaration order on each row creation.
local xml=assert(io.open(base.."campaign/windows_auto_damage.xml"))
local script,row=xml:read("*a"):match('<windowclass name="pf1ad_ordered_link">.-<script>(.-)</script>.-<sheetdata>(.-)</sheetdata>')
xml:close()
local names={"delete_link","down","up","state","condition","label"}
for _,width in ipairs({480,638,820}) do
    for _,scale in ipairs({0.8,1,1.25,1.5}) do
        local right,index=width,0
        for name,body in row:gmatch('<pf1ad_dialog_button name="(.-)">(.-)</pf1ad_dialog_button>') do
            index=index+1
            assert(names[index]==name)
            if name=="label" then
                assert(body:find('<left offset="1"/><right parent="condition" anchor="left" offset="-5"/>',1,true))
                assert(not body:find('width=') and right-6>120)
            else
                local position=index==1 and 'position="insidetopright"' or 'to="'..names[index-1]..'" position="lefthigh"'
                assert(body:find(position,1,true))
                local gap=tonumber(body:match('offset="(%d+),'))
                local size=tonumber(body:match('width="(%d+)"'))
                assert(math.floor((right-gap)*scale)<math.floor(right*scale))
                if name=="condition" then assert(size>=108) end
                right=right-gap-size
            end
        end
        assert(index==#names)
    end
end
PF1AutoDamageUI=loadScript("scripts/combat_ui.lua")
local function button()
    local b={}
    b.setVisible=function(v) b.visible=v end
    b.setText=function(v) b.value=v end
    b.setTooltipText=function(v) b.tip=v end
    return b
end
local registered,window,mode,count
local records={}
ui.entries.closeAll=function() count=0 end
ui.entries.createWindow=function()
    count=count+1
    local w=setmetatable({windowlist={window=ui},label=button(),condition=button(),state=button()},{__index=_G})
    setfenv(assert(loadstring(script)),w)()
    local bind=w.bind
    w.bind=function(...)
        bind(...)
        assert(w.condition.visible)
        mode=w.condition.value
    end
    return w
end
TRExternal={version=1,register=function(name,p) assert(name=="pf1ad"); registered=p; return true end,
    open=function(x,new) window={ref=x,new=new}; return window end,
    status=function(x)
        local rec=records[x.linkId]
        if rec then return {active=rec.enabled and registered.check(x,rec.id),id=rec.id} end
    end,
    delete=function(x) records[x.linkId]=nil; return true end}
provider.onTabletopInit()
local spell={id=sheet.id..".spellset.s.levels.level1.spells.b.actions.c",type="cast"}
nodes[spell.id]=spell
local damage={id=spell.id:gsub("%.c$",".damage"),type="damage"}
nodes[damage.id]=damage
for _,case in ipairs({{weapon,"hit","hit"},{weapon,"after","damage"},{spell,"hit","cast"},{damage,"after","damage"}}) do
    local source,stage,expected=unpack(case)
    local dest={id=sheet.id..".weaponlist.second",name="Other"}
    nodes[dest.id]=dest
    assert(api.save(source,{[stage]={{value="weaponlist.second"}}}))
    ui.loadLinks(source); ui.selectStage(stage)
    assert(count==1 and mode=="Always")
    ui.change(1,"add")
    assert(count==2 and mode=="Always")
    ui.loadLinks(source); ui.selectStage(stage)
    assert(count==1)
    ui.change(1,"toggle"); window=nil; ui.change(1,"condition")
    assert(not window and ui.status.value:find("Save"))
    ui.change(1,"toggle")
    ui.loadLinks(source); ui.selectStage(stage)
    ui.change(1,"condition")
    assert(window.new and window.ref.stage==expected)
    window=nil
    assert(not api.get(source,stage)[1].conditional)
    ui.change(1,"condition")
    local ref=window.ref
    local id=sheet.id..".pf1tr.trx_pf1ad_"..ref.linkId
    Session.IsHost=false
    ActorManager.isOwner=function() return false end
    assert(not registered.bind(ref,id))
    ActorManager.isOwner=function() return true end
    assert(registered.bind(ref,id))
    Session.IsHost=true
    records[ref.linkId]={enabled=true,id=id}
    registered.changed(ref,id,"saved")
    assert(mode=="Conditional" and registered.check(ref,id))
    ui.saveLinks()
    ui.loadLinks(source); ui.selectStage(stage); ui.change(1,"condition")
    assert(not window.new and mode=="Conditional")
    records[ref.linkId].enabled=false
    ui.change(1,"toggle"); ui.saveLinks()
    assert(not registered.check(ref,id))
    ui.loadLinks(source); ui.selectStage(stage); ui.change(1,"toggle"); ui.saveLinks()
    assert(not TRExternal.status(ref).active and registered.check(ref,id))
    records[ref.linkId]=nil
    registered.changed(ref,id,"deleted")
    local x=TRExternal
    TRExternal=nil
    ui.loadLinks(source); ui.selectStage(stage)
    assert(mode=="Conditional")
    ui.change(1,"condition")
    assert(ui.status.value:find("required"))
    local route=api.route(source,stage)
    assert(not api.nextRoute({route=route},1))
    ui.resetSelected()
    assert(ui.reset_mode.visible and ui.reset_mode.value=="Sure?" and mode=="Conditional")
    ui.resetSelected()
    assert(not ui.reset_mode.visible and mode=="Always" and api.get(source,stage)[1].linkId~=ref.linkId)
    TRExternal=x
end
print("All conditional editor stages, owner validation, draft cancellation, disable, missing provider and reset passed")

-- A compact attack references the same saved weapon link, even after reordering.
local component={id=sheet.id..".routine.components.a",action="attack:weaponlist.id-00001"}
local listeners={}
DB.addHandler=function(path,event,fn) listeners[path..event]=fn end
DB.removeHandler=function(path,event,fn)
    assert(listeners[path..event]==fn)
    listeners[path..event]=nil
end
DB.getChild=function(n,path)
    if path=="..." then return sheet end
    return nodes[n.id.."."..path]
end
local opened,draft
Interface={findWindow=function() return draft end}
PF1AutoDamage.editLink=function(source) opened=source end
local compact=loadScript("campaign/compact_row.lua",{
    getDatabaseNode=function() return component end,
    weapon=button(),link_mode=button(),ability=button(),offmult=button(),haste=button(),extra=button(),
    windowlist={window=ui}})
compact.onInit()
assert(compact.link_mode.visible and compact.link_mode.value=="Always")
compact.editCondition()
local saved=api.get(weapon,"hit")[1]
assert(window.new and window.ref.linkId==saved.linkId and window.ref.stage=="hit")
local id=sheet.id..".pf1tr.trx_pf1ad_"..saved.linkId
assert(registered.bind(window.ref,id))
records[saved.linkId]={enabled=true,id=id}
local update=weapon.id..".pf1ad_links_hitonUpdate"
listeners[update]()
assert(compact.link_mode.value=="Conditional")
compact.editCondition()
assert(not window.new and window.ref.linkId==saved.linkId)
assert(api.save(weapon,{hit={{value="weaponlist.second"},api.get(weapon,"hit")[1]}}))
listeners[update]()
assert(compact.link_mode.value=="Conditional")
draft=true
compact.editCondition()
assert(not opened and ui.status.value:find("close"))
draft=nil
compact.editCondition()
assert(opened==weapon)
component.action="attack:weaponlist.second"
compact.refresh()
assert(not listeners[update] and compact.link_mode.value=="Always")
compact.editCondition()
assert(opened==nodes[sheet.id..".weaponlist.second"])
component.action=""
compact.refresh()
assert(not compact.link_mode.visible)
compact.onClose()
assert(not next(listeners))
print("Compact On Hit identity, live state, multiple choices, drafts and relinking passed")
