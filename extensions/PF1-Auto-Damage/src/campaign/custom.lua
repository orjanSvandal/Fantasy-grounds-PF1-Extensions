local record,key,control
function setup(n,k,c)
    record,key,control=n,k,c
    amount.setValue(DB.getValue(n,k.."_custom",DB.getValue(n,k,"")))
end
function apply()
    local v=amount.getValue()
    if v=="" or not PF1AutoDamagePlayer.valid("ability",v) then
        return caption.setValue("Use 0–10 with up to two decimals.")
    end
    DB.setValue(record,key.."_custom","string",v)
    DB.setValue(record,key,"string",v)
    PF1AutoDamageUI.multiplier(record,key,control)
    close()
end

function advance()
    local v=DB.getValue(record,key,"")
    if v~="" and v~="0" and v~="0.5" and v~="1" and v~="1.5" then
        DB.setValue(record,key.."_custom","string",v)
    end
    DB.setValue(record,key,"string",key=="pf1ad_offense.offmult" and "0" or "")
    PF1AutoDamageUI.multiplier(record,key,control)
    close()
end
