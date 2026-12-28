local sheet,weapon,actor
local rows={}
local switches={"inherit","on","off"}

local function field(parent,key,label,list)
    local row=fields.createWindow()
    row.setup(label,DB.getValue(parent,key,""),list)
    rows[#rows+1]={parent=parent,key=key,row=row,list=list}
end

local function refresh()
    local f=PF1AutoDamageMechanics.snapshot(actor,nil,{mode="melee"}) or {}
    pa.setText(f.powerAttack and "Power Attack: On" or "Power Attack: Off")
    aim.setText(f.deadlyAim and "Deadly Aim: On" or "Deadly Aim: Off")
end

function loadWeapon(owner,node)
    sheet,weapon,actor=owner,node,ActorManager.resolveActor(owner)
    title.setValue("Combat Settings  /  "..DB.getValue(node,"name",""))
    fields.closeAll()
    rows={}
    local pf=PF1AutoDamagePlayer.pf()
    pa.setVisible(pf)
    aim.setVisible(pf)
    if pf then
        field(sheet,"pf1ad_combat.sneak","Character • automatic Sneak",{"off","on"})
        field(sheet,"pf1ad_combat.dice","Character • Sneak dice (e.g. 3d6)")
        field(sheet,"pf1ad_combat.distance","Character • ranged limit (default 30)")
        field(node,"pf1ad_offense.role","Weapon role",{"mainhand","offhand","primary","secondary"})
        field(node,"pf1ad_offense.pa","Power Attack applicable",{"on","off"})
        field(node,"pf1ad_offense.pamult","Power Attack multiplier (default 1)")
        field(node,"pf1ad_offense.aim","Deadly Aim applicable",{"on","off"})
        field(node,"pf1ad_offense.penalty","PA / Aim penalty already included",{"no","yes"})
        field(node,"pf1ad_offense.included","PA / Aim damage already included",{"no","yes"})
        field(node,"pf1ad_offense.firearm","Firearm targeting touch AC",{"no","yes"})
        field(node,"pf1ad_offense.sneak","Weapon • automatic Sneak",switches)
        field(node,"pf1ad_offense.dice","Weapon • Sneak dice override")
        field(node,"pf1ad_offense.distance","Weapon • ranged limit override")
        field(node,"pf1ad_offense.base","Base damage clause (default 1)")
        refresh()
    end
    status.setValue(pf and "Save to opt this weapon into combat mechanics. Leave overrides blank to inherit. Set the Power Attack multiplier explicitly for secondary or two-handed use. Buttons toggle one-round tracker effects." or "Pathfinder offensive mechanics are unavailable in this ruleset.")
end

function persist()
    if not weapon or DB.isReadOnly(weapon) or DB.isReadOnly(sheet) then return end
    for _,r in PF1AutoDamageRecords.ordered(rows) do
        if not r.list and not PF1AutoDamagePlayer.valid(r.key:match("([^.]+)$"),r.row.read()) then
            status.setValue("Invalid "..r.key..". Check dice, distance, multiplier or clause.")
            return
        end
    end
    for _,r in PF1AutoDamageRecords.ordered(rows) do DB.setValue(r.parent,r.key,"string",r.row.read()) end
    status.setValue("Saved combat settings.")
    return true
end

function toggle(tag)
    if not persist() then return end
    PF1AutoDamagePlayer.toggle(actor,tag)
    PF1AutoDamage.defer(function() if pa then refresh() end end)
end

function openBuilder()
    PF1AutoDamageBuilder.open(sheet)
end
