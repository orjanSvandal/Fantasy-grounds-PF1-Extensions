local ctPath,sheet
local labels={auto="Auto",on="On",next="Next Hit",off="Off"}
local indicators={}
local function state(button,mode,value,hint)
    PF1AutoDamageUI.text(button,value,hint)
    -- Keep native text contrast and the pressed/hover frames in both themes.
    if not indicators[button] then
        indicators[button]=button.addBitmapWidget({icon="healthbar",position="bottom",
            x=0,y=-3,w=button.getSize()-14,h=3})
    end
    local color=mode=="off" and "token_health_wounds_critical"
        or mode=="next" and "token_health_wounds_moderate" or "token_health_unwounded"
    indicators[button].setColor(ColorManager.getUIColor(color))
end
local function layout()
    if window.pf1ad_layout and window.pf1ad_layout.reflow then window.pf1ad_layout.reflow() end
end
local function watch(path,fn)
    fn(path,"onChildAdded",refresh)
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
            state(button,active and "on" or "off",k:upper()..(active and " ON" or " OFF"),label.." • toggle persistent activation")
        end
    end
    update(window.pf1ad_pa,"pa","Power Attack","POWERATTACK")
    update(window.pf1ad_da,"da","Deadly Aim","DEADLYAIM")
    local mode=PF1AutoDamageMechanics.sneakMode(sheet)
    state(window.pf1ad_sneak,mode,"Sneak Attack: "..labels[mode],"Cycle Auto, On, Next Hit and Off. Configure damage in Settings.")
    layout()
end
function onInit()
    super.onInit()
    if not PF1AutoDamagePlayer.pf() then
        window.pf1ad_pa.setVisible(false)
        window.pf1ad_da.setVisible(false)
        setVisible(false)
        window.pf1ad_sneak.setVisible(false)
        layout()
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
