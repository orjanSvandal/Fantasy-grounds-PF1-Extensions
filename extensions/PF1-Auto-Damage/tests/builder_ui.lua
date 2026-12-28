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
    c.setValue=function(s) c.text=s end
    c.setText=c.setValue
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
