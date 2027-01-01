-- Run the actual resize handlers with FGU control doubles. Widths are local UI units.
local function loadControl(file, controls)
    local env = setmetatable({window=controls}, {__index=_G})
    setfenv(assert(loadfile("extensions/PF1-"..file)), env)()
    return env
end
local function item(width,visible)
    local c = {width=width,visible=visible}
    c.getSize = function() return c.width,20 end
    c.isVisible = function() return c.visible end
    c.setAnchoredHeight = function(h) c.height=h end
    c.setAnchor = function(side,parent,edge,relation,offset)
        c[side]={parent=parent,edge=edge,relation=relation,offset=offset}
    end
    return c
end

for _,present in ipairs({false,true}) do
    local label,row = item(114,true),item(0,true)
    local controls = {pf1rw_cast_label=label,pf1_cast_tools=row,
        pf1rw_cast=item(20,true),pf1rw_setup=item(112,true)}
    if present then controls.pf1at_target_setup=item(133,true) end
    local layout=loadControl("Combat-Rewind/src/campaign/cast_layout.lua",controls)
    for _,width in ipairs({440,402,401,264,800}) do
        layout.getSize=function() return width,0 end
        layout.onLayoutSizeChanged()
        local wrap=present and width<402
        local x=label.left.relation=="relative" and present and 143 or 0
        local y=label.top.offset-1
        assert(x+259<=width and y>=0 and y+23==row.height)
        assert(not present or x>=143 or y>=27)
        assert((row.height==50)==wrap)
    end
end

for _,present in ipairs({false,true}) do
    local row=item(0,true)
    local controls={pf1ad_pa=item(66,true),pf1ad_da=item(66,true),pf1ad_sneak=item(158,true),
        pf1ad_weapon_row=row,pf1ad_settings=item(65,true),pf1ad_add=item(90,true)}
    if present then controls.pf1rm_open=item(84,true) end
    local layout=loadControl("Auto-Damage/src/campaign/weapon_layout.lua",controls)
    for _,width in ipairs({720,175,260,300,450,558,559,560,720}) do
        layout.getSize=function() return width,row.height end
        for mask=0,9 do
            local pf=mask<8
            local pa,da,rm=pf and mask%2==1,pf and math.floor(mask/2)%2==1,present and mask%8>=4
            if mask==9 then rm=present end
            controls.pf1ad_pa.visible,controls.pf1ad_da.visible=pa,da
            controls.pf1ad_sneak.visible,controls.pf1ad_settings.visible=pf,pf
            if present then controls.pf1rm_open.visible=rm end
            layout.onLayoutSizeChanged()
            local sa,add=controls.pf1ad_sneak,controls.pf1ad_add
            local boxes={}
            local function box(x,y,w)
                assert(y>=0 and y+20<=row.height)
                for _,scale in ipairs({.75,1,1.25,1.5,2}) do
                    assert(math.floor(x*scale)>=0 and math.ceil((x+w)*scale)<=math.ceil(width*scale))
                end
                for _,other in ipairs(boxes) do
                    assert(math.abs(other.y-y)>=20 or other.right<=x or x+w<=other.x)
                end
                table.insert(boxes,{x=x,y=y,right=x+w})
            end
            if pa then box(0,0,66) end
            if da then box(pa and 72 or 0,0,66) end
            if pf then box(sa.left.relation=="relative" and ((pa and 72 or 0)+(da and 72 or 0)) or 0,sa.top.offset,158) end
            if rm then box(width-84,row.height-20,84) end
            local x=width-90-(rm and add.right.relation=="relative" and 90 or 0)
            local y=row.height-20+add.top.offset
            box(x,y,90)
            if pf then box(x-71,y,65) end
            if width>=559 or not pf and width>=180 then assert(row.height==20) end
        end
    end
end
print("Cast and Weapons resize and visibility transitions passed")

-- Exercise the same control in two palettes. Native text contrast is
-- inherited, and the state marker must be reused across repeated updates.
local function button(width)
    local c=item(width,true)
    c.setVisible=function(v) c.visible=v end
    c.addBitmapWidget=function(style)
        assert(not c.widget and style.w>0 and style.w<=width)
        c.widget={setColor=function(color) c.color=color end}
        return c.widget
    end
    return c
end
for _,theme in ipairs({"light","dark"}) do
    local controls={pf1ad_pa=button(66),pf1ad_da=button(66),pf1ad_sneak=button(158),
        pf1ad_add=button(90),pf1ad_settings=button(65),pf1rm_open=button(84),getDatabaseNode=function() return {} end}
    local header=loadControl("Auto-Damage/src/campaign/header.lua",controls)
    local current,init="auto",false
    header.super={onInit=function() init=true end}
    header.setTooltipText=function() end
    header.DB={getPath=function() return "id" end,addHandler=function() end,removeHandler=function() end,
        getValue=function() return 1 end}
    header.ActorManager={resolveActor=function(a) return a end,getCTNode=function() return {} end}
    header.EffectManager={hasTextOrTag=function(_,tag) return tag=="POWERATTACK" end}
    header.ColorManager={getUIColor=function(k) return theme..k end}
    header.PF1AutoDamagePlayer={pf=function() return true end}
    header.PF1AutoDamageMechanics={sneakMode=function() return current end}
    header.PF1AutoDamageUI={text=function(c,value) c.label=value end}
    header.onInit()
    assert(init and controls.pf1ad_pa.color==theme.."token_health_unwounded")
    assert(controls.pf1ad_da.color==theme.."token_health_wounds_critical")
    for _,v in ipairs({{"auto","Auto","unwounded"},{"on","On","unwounded"},
        {"next","Next Hit","wounds_moderate"},{"off","Off","wounds_critical"}}) do
        current=v[1]
        header.refresh()
        assert(controls.pf1ad_sneak.label=="Sneak Attack: "..v[2])
        assert(controls.pf1ad_sneak.color==theme.."token_health_"..v[3])
        assert(not controls.pf1ad_settings.widget and not controls.pf1ad_add.widget and not controls.pf1rm_open.widget)
    end
    header.onClose()
end
print("Theme lookups, state indicators and neutral commands passed")
