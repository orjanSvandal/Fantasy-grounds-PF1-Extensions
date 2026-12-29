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

local controls = {pf1ad_pa=item(55,true),pf1ad_da=item(55,true),
    pf1ad_settings=item(65,true),pf1ad_add=item(90,true),pf1ad_right=item(0,true)}
local layout=loadControl("Auto-Damage/src/campaign/weapon_layout.lua",controls)
local height
layout.setAnchoredHeight=function(h) height=h end
for _,width in ipairs({450,277,276,175,700}) do
    layout.getSize=function() return width,height end
    for mask=0,7 do
        local pa,da,settings=mask%2==1,math.floor(mask/2)%2==1,mask>=4
        controls.pf1ad_pa.visible,controls.pf1ad_da.visible,controls.pf1ad_settings.visible=pa,da,settings
        layout.onLayoutSizeChanged()
        local left=(pa and 59 or 0)+(da and 59 or 0)
        local right=width-90-(settings and 69 or 0)
        local y=controls.pf1ad_right.top.offset
        assert(right>=0 and left<=width and y+20==height)
        assert(y==(left>right and 24 or 0))
    end
end
print("Cast and Weapons resize and visibility transitions passed")
