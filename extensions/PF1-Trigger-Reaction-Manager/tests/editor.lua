-- Run from repository root with Lua 5.1. Optionally point FG_NATIVE at
-- private references to exercise the shared 3.5E ability calculation.
local root="extensions/PF1-Trigger-Reaction-Manager/src/"
local function load(path)
    local scope=setmetatable({},{__index=_G})
    setfenv(assert(loadfile(path..".lua")),scope)()
    return scope
end
TRSpace=load(root.."scripts/space")
TRRecords=load(root.."scripts/records")
TRState=load(root.."scripts/state")
TRNative=load(root.."scripts/native")
TRState.registerProperty("resource","pool","Shared pool","after")
TRState.registerProperty("resource","pool","Shared pool","after")
local editor=load(root.."campaign/editor")
local picker=load(root.."campaign/picker")
local function noop() end
local function control()
    local c={v=""}
    c.setVisible=function(v) c.visible=v end
    c.setValue=function(v) c.v=v end
    c.getValue=function() return c.v end
    c.setText=c.setValue
    c.setFocus,c.setTooltipText,c.initialize,c.refreshSourceData,c.refreshDisplay=noop,noop,noop,noop,noop
    return c
end
for k in ("base baselabel rate ratelabel statisticbutton statname resultlabels mode pass fail passlabel faillabel "..
    "producer producername origlabel selected outcome original linkname notice property propertylabel destination targeting actionbutton eventbutton"):gmatch("%w+") do editor[k]=control() end
for k in ("caption search side status flowheader"):gmatch("%w+") do picker[k]=control() end
local rows={}
picker.matches={closeAll=function() rows={} end,applyFilter=noop,getWindows=function() return rows end,
    createWindow=function()
        local row={timing=control(),select=control(),flow=control()}
        rows[#rows+1]=row
        return row
    end}
picker.close=noop
local owner="charsheet.id-00001"
local actor={["abilities.dexterity.score"]=16,["abilities.strength.score"]=10,["abilities.wisdom.score"]=8}
for _,key in ipairs({"constitution","intelligence","charisma"}) do actor["abilities."..key..".score"]=12 end
local rec={event="attack",phase="before",range="unlimited",base=5,rate="2.5",stat="Ride"}
local class={id="id-00002",label="Wizard",cl=7}
local path="spellset."..class.id
actor[path..".cl"]=class.cl
editor.getDatabaseNode=function() return rec end
Interface={openWindow=function() return picker end}
ActorManager={resolveActor=function(p) return p==owner and actor end,getCreatureNode=function(a) return a end,
    isPC=function() return true end}
TRManager={unavailable=function() return "Manual resolution" end}
DB={getPath=function() return owner..".pf1tr.id-00001" end,
    findNode=function(p) return p==owner and actor or p==owner.."."..path and class or nil end,
    getValue=function(n,k,default) return n[k] or default end,
    setValue=function(n,k,_,v) n[k]=v end,
    getName=function(n) return n.id end,
    getChildList=function(p)
        if p==owner..".skilllist" then return {{label="Ride",ranks=4}} end
        if p==owner..".spellset" then return {class} end
        return {}
    end}
StringManager={contains=function(items,key) for _,v in ipairs(items) do if v==key then return true end end end}
local native=os.getenv("FG_NATIVE")
for _,name in ipairs({"PFRPG","3.5E"}) do
    Session={RulesetName=name}
    if native then
        DataCommon=load(native.."/"..name.."/scripts/data_common")
        ActorManager35E=load(native.."/3.5E/scripts/manager_actor_35E")
    else
        DataCommon={abilities={"strength","dexterity","constitution","intelligence","wisdom","charisma"},
            ability_ltos={strength="STR",dexterity="DEX",constitution="CON",intelligence="INT",wisdom="WIS",charisma="CHA"}}
        ActorManager35E={getAbilityBonus=function(_,key)
            return ({constitution=1,intelligence=1,charisma=1,strength=0,wisdom=-1,dexterity=actor["abilities.dexterity.score"]==16 and 3 or 4})[key]
        end}
    end
    PF1TR={catalog={state={before={cancel=true},after={}}}}
    TRNative.catalog({registerEvent=function(k,v) PF1TR.catalog[k]=v end})
    rec.range,rec.stat,rec.stat_caster,rec.stat_ability,rec.stat_ranks="unlimited","Ride",nil,nil,nil
    editor.onInit()
    editor.triggerPicker()
    assert(picker.flowheader.visible)
    local phases={}
    local hp,named,custom
    for _,row in ipairs(rows) do
        local item=row.item
        if item.event=="state" then
            assert(item.phase=="after")
            if item.property=="hp" then hp=item end
            if item.category=="resource" then assert(not custom); custom=item end
            if item.category=="condition" then named=item end
        end
    end
    picker.pick(assert(custom))
    editor.onInit()
    assert(rec.property=="pool" and editor.selected.v=="After / Shared pool")
    editor.triggerPicker()
    picker.pick(assert(named))
    assert(editor.property.visible and not editor.mode.visible)
    rec.property="Prone"
    editor.onInit()
    assert(editor.property.visible and editor.selected.v:find("Prone"))
    editor.triggerPicker()
    picker.pick(assert(hp))
    assert(rec.property=="hp" and not editor.property.visible and rec.category=="health")
    PF1AutoDamageAfter={captureState=noop}
    editor.triggerPicker()
    local before
    for _,row in ipairs(rows) do
        if row.item.phase=="before" and row.item.property=="hp" then before=row.item end
    end
    picker.pick(assert(before))
    editor.onInit()
    assert(editor.selected.v=="Before / HP" and editor.mode.visible)
    PF1AutoDamageAfter=nil
    editor.triggerPicker()
    for _,row in ipairs(rows) do
        assert(row.timing.visible and row.flow.visible and not row.select.visible)
        if row.item.event=="attack" then phases[#phases+1]=row.item end
    end
    assert(#phases==4 and phases[1].phase=="beforeRoll" and phases[1].flow=="Continues")
    assert(phases[2].phase=="before" and phases[2].flow=="Waits for reactions")
    assert(phases[3].phase=="preliminary" and phases[4].flow=="Already resolved")
    picker.search.setValue("attack / before")
    assert(picker.matchesFilter(phases[2]) and not picker.matchesFilter(phases[3]))
    picker.pick(phases[3])
    assert(rec.phase=="preliminary" and editor.mode.visible and not editor.pass.visible)
    editor.changeOutcome("always")
    assert(rec.phase=="before" and rec.outcome=="" and editor.mode.visible and not editor.original.visible)
    editor.changeOutcome("miss")
    assert(rec.phase=="preliminary" and rec.outcome=="miss")
    rec.mode="conditional"
    editor.refreshResults()
    assert(editor.pass.visible and editor.passlabel.visible and editor.fail.visible and editor.faillabel.visible)
    rec.mode="replace"
    editor.refreshResults()
    assert(not editor.pass.visible and not editor.faillabel.visible)
    for _,kind in ipairs({"unlimited","static","bab","level","reach"}) do
        rec.range=kind
        editor.refreshRange()
        assert(not editor.statisticbutton.visible and not editor.statname.visible)
        assert(editor.rate.visible==(kind=="bab" or kind=="level"))
    end
    local function selectMode(kind)
        rec.range=kind
        editor.refreshRange()
        editor.statistic()
        assert(editor.statisticbutton.visible and not picker.flowheader.visible)
        assert(rows[1].select.visible and not rows[1].timing.visible)
    end
    local function maximum() return TRSpace.distance(TRRecords.readReaction(rec)) end
    selectMode("ranks")
    assert(editor.statisticbutton.v=="Select stat" and editor.statname.v=="Ride")
    picker.pick(rows[1].item)
    assert(maximum()==15)
    selectMode("caster")
    picker.pick(rows[1].item)
    assert(maximum()==22 and editor.statname.v=="Wizard (CL 7)")
    selectMode("ability")
    assert(editor.statisticbutton.v=="Select ability" and #rows==6 and not maximum())
    assert(rows[2].select.v=="Dexterity  (+3)")
    picker.pick(rows[2].item)
    assert(maximum()==12)
    actor["abilities.dexterity.score"]=18
    assert(maximum()==15)
    actor["abilities.dexterity.score"]=16
    picker.pick(rows[1].item)
    assert(maximum()==5)
    picker.pick(rows[5].item)
    assert(maximum()==2)
    for _,index in ipairs({3,4,6}) do
        picker.pick(rows[index].item)
        assert(maximum()==7)
    end
    actor["abilities.charisma.score"]=nil
    assert(not maximum())
    actor["abilities.charisma.score"]=12
    selectMode("ranks")
    assert(editor.statname.v=="Ride")
    rec.stat,rec.stat_caster=path,nil
    selectMode("caster")
    assert(maximum()==22)
    print(name.." editor, phase order, legacy search, conditional fields and dynamic ranges passed")
end

TRExternal=load(root.."scripts/external")
for _,key in ipairs({"sourcelabel","source","targetlabel","conditionhint","done","cancelnew"}) do editor[key]=control() end
rec={ext_provider="ad",ext_stage="damage",ext_label="Bite → Hooves",event="damage",phase="final",source="self",destination="target"}
DB.getPath=function() return owner..".pf1trdraft.trx_ad_row" end
editor.onInit()
assert(editor.done.v=="Save" and editor.cancelnew.visible and editor.eventbutton.visible)
assert(not editor.source.visible and not editor.destination.visible and not editor.actionbutton.visible)
assert(editor.linkname.v:find(rec.ext_label,1,true))
for i,phase in ipairs({"before","apply","final"}) do
    editor.triggerPicker()
    assert(#rows==3 and rows[i].item.phase==phase)
    picker.pick(rows[i].item)
    editor.onInit()
    assert(rec.phase==phase and editor.selected.v==TRNative.triggerLabel("damage",phase))
end
rec.ext_stage,rec.event="cast","spell"
editor.onInit()
assert(not editor.eventbutton.visible and editor.selected.v:find("After Cast"))
rec.ext_stage,rec.event,rec.phase="hit","attack","preliminary"
editor.onInit()
assert(not editor.outcome.visible and not editor.mode.visible and editor.selected.v:find("Hit only"))
print("External draft controls, persisted timing picker and pinned link identity passed")
