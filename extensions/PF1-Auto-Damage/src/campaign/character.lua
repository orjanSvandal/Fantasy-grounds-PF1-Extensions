local api,node
function reset(k)
    self[k.."attack"].setValue(api.defaults.attack)
    self[k.."damage"].setValue(api.defaults.damage)
end
function categoryNext(advance)
    local values={both="melee",melee="ranged",ranged="both"}
    local v=DB.getValue(node,"pf1ad_combat.category","both")
    if advance then
        v=values[v] or "both"
        DB.setValue(node,"pf1ad_combat.category","string",v)
    end
    PF1AutoDamageUI.text(category,v:sub(1,1):upper()..v:sub(2),"Applicable attacks")
end
function onInit()
    api,node=PF1AutoDamageOffense,getDatabaseNode()
    for _,k in PF1AutoDamageRecords.ordered({"pa","da"}) do
        for kind,default in pairs(api.defaults) do
            local field=self[k..kind]
            if field.getValue()=="" then field.setValue(default) end
        end
    end
    if distance.getValue()=="" then distance.setValue("30") end
    if DB.getValue(node,"pf1ad_combat.modern",0)==0 and DB.getValue(node,"pf1ad_combat.sneak","off")~="on" then
        dice.setValue("")
    else dice.setValue(DB.getValue(node,"pf1ad_combat.dice","")) end
    categoryNext(false)
end
function save()
    local bab=DB.getValue(node,"attackbonus.base",0)
    if dice.getValue()~="" and not api.precision(dice.getValue()) then return status.setValue("Use 4d6+4, 3d8, 10 or blank.") end
    if not PF1AutoDamagePlayer.valid("distance",distance.getValue()) then return status.setValue("Invalid distance.") end
    for _,k in PF1AutoDamageRecords.ordered({"pa","da"}) do
        for kind in pairs(api.defaults) do
            if not api.formula(self[k..kind].getValue(),bab) then return status.setValue("Invalid formula for "..k.." "..kind) end
        end
    end
    if DB.getValue(node,"pf1ad_combat.modern",0)==0 then
        DB.setValue(node,"pf1ad_combat.legacydice","string",DB.getValue(node,"pf1ad_combat.dice",""))
    end
    DB.setValue(node,"pf1ad_combat.dice","string",dice.getValue())
    DB.setValue(node,"pf1ad_combat.modern","number",1)
    close()
end
