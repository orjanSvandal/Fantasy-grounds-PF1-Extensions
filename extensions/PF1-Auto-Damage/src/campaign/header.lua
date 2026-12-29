local ctPath,sheet
local function watch(path,fn)
    fn(path,"onChildUpdate",refresh)
    fn(path,"onChildDeleted",refresh)
end
function refresh()
    if not sheet then return end
    local actor=ActorManager.resolveActor(sheet)
    local ct=ActorManager.getCTNode(actor)
    local path=ct and DB.getPath(ct)..".effects"
    if path~=ctPath then
        if ctPath then watch(ctPath,DB.removeHandler) end
        ctPath=path
        if path then watch(path,DB.addHandler) end
    end
    local function update(button,k,label,tag)
        local visible=DB.getValue(sheet,"pf1ad_combat."..k,0)==1 or ActorManager35E.hasFeat(actor,label)
        button.setVisible(visible)
        if visible then
            local active=ct and (EffectManager.hasTextOrTag(actor,tag,{bIgnoreExpire=true})
                or EffectManager.hasTextOrTag(actor,label,{bIgnoreExpire=true}))
            PF1AutoDamageUI.text(button,k:upper()..(active and " ON" or " OFF"),label.." • toggle persistent activation")
        end
    end
    update(window.pf1ad_pa,"pa","Power Attack","POWERATTACK")
    update(window.pf1ad_da,"da","Deadly Aim","DEADLYAIM")
    window.pf1ad_weapon_row.reflow()
end
function onInit()
    if not PF1AutoDamagePlayer.pf() then
        window.pf1ad_pa.setVisible(false)
        window.pf1ad_da.setVisible(false)
        setVisible(false)
        window.pf1ad_weapon_row.reflow()
        return
    end
    setTooltipText("Character Combat Settings")
    sheet=window.getDatabaseNode()
    watch(DB.getPath(sheet)..".featlist",DB.addHandler)
    watch(DB.getPath(sheet)..".pf1ad_combat",DB.addHandler)
    DB.addHandler("combattracker.list","onChildAdded",refresh)
    DB.addHandler("combattracker.list","onChildDeleted",refresh)
    refresh()
end
function onClose()
    if not sheet then return end
    watch(DB.getPath(sheet)..".featlist",DB.removeHandler)
    watch(DB.getPath(sheet)..".pf1ad_combat",DB.removeHandler)
    DB.removeHandler("combattracker.list","onChildAdded",refresh)
    DB.removeHandler("combattracker.list","onChildDeleted",refresh)
    if ctPath then watch(ctPath,DB.removeHandler) end
end
function onButtonPress()
    Interface.openWindow("pf1ad_character",sheet)
end
