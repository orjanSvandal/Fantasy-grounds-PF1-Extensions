local record,key,control
function setup(n,k,c)
    record,key,control=n,k,c
    amount.setValue(DB.getValue(n,k,""))
end
function apply()
    local v=amount.getValue()
    if v=="" or not PF1AutoDamagePlayer.valid("ability",v) then
        return caption.setValue("Use 0–10 with up to two decimals.")
    end
    DB.setValue(record,key,"string",v)
    PF1AutoDamageUI.multiplier(record,key,control)
    close()
end
