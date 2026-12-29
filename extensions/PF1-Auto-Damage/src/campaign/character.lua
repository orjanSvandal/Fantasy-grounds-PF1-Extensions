local api,node,updating
local function display(k,custom)
    updating=true
    self[k.."custom"].setValue(custom and 1 or 0)
    for kind,standard in pairs(api.defaults) do
        local field=self[k..kind]
        local saved=custom and DB.getValue(node,"pf1ad_combat."..k..kind,"") or ""
        field.setValue(saved~="" and saved or standard)
        field.setReadOnly(not custom or DB.isReadOnly(node))
    end
    updating=false
end

function toggleFormula(k)
    if not node or updating then return end
    if DB.isReadOnly(node) then return display(k,api.customFormulas(node,k)) end
    local value=self[k.."custom"].getValue()
    DB.setValue(node,"pf1ad_combat."..k.."custom","number",value)
    display(k,value==1)
end

function editFormula(k,kind)
    if not node or updating or self[k.."custom"].getValue()~=1 or DB.isReadOnly(node) then return end
    DB.setValue(node,"pf1ad_combat."..k..kind,"string",self[k..kind].getValue())
end

function reset(k)
    if self[k.."custom"].getValue()~=1 or DB.isReadOnly(node) then return end
    for kind,standard in pairs(api.defaults) do
        self[k..kind].setValue(standard)
    end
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
        local custom=api.customFormulas(node,k)
        if custom and DB.getValue(node,"pf1ad_combat."..k.."custom",-1)==-1 and not DB.isReadOnly(node) then
            DB.setValue(node,"pf1ad_combat."..k.."custom","number",1)
        end
        display(k,custom)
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
