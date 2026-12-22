-- Optional local integration test. Pass the directory containing CoreRPG.
-- Execute native Lua while simulating the database, effects and engine tokens.
local root=assert(arg[1],"supply a native ruleset reference directory")
local add,ct,events,m=dofile("extensions/PF1-Map-Geometry-Manager/tests/token_fixture.lua")
local function loadManager(name)
    local env=setmetatable({},{__index=_G})
    setfenv(assert(loadfile(root.."/CoreRPG/scripts/manager_"..name..".lua")),env)()
    return env
end
ActorCommonManager=loadManager("actor_common")
TokenManager=loadManager("token")
local A,geo=ActorCommonManager,PF1MapGeometry
A.setDefaultSizeHandling(true)
ActorManager.getCTNode=function(c) return c end
GameManager.callEventFunctions=function(name,c) if events[name] then events[name](c) end end
ActionCore={getCreatureSizes=function() return {medium=0,large=1,huge=2} end}
StringManager={capitalize=function(s) return s end}
A.getSpaceReach=function(c)
    return A.getSpaceReachFromActorSizeD20(A.getCreatureSizeWithEffects(c,0))
end
EffectManager={
    getMaxMod=function(c,k) return c[k] end,
    getBonusMod=function(c,k) return c[k] or 0 end,
    getCompsDataByTag=function(c,k) return c[k] and {{mod=c[k],sRemainder=""}} or {} end
}
CombatManager.getFactionFromCT=function() return "friend" end
ColorManager={getUIColor=function() return "000000" end}
local function noop() end
TokenManager.getReachUnderlayGridUnits=function(c) return (c.reach or 5)/5 end
TokenManager.updateNameHelper=noop
TokenManager.updateActiveHelper=noop
TokenManager.isDefaultHealthEnabled=noop
DB.getParent=function(f) return f.parent end
DB.setValue=function(c,k,_,v)
    if c[k]==v then return end
    c[k]=v
    if k=="space" then
        TokenManager.updateSizeHelper(c.token,c)
        c.token.setScale(c.token.gridSize)
    end
    if events[k] then events[k]({parent=c}) end
end
local function actor(id,size)
    local t=add(id,5,5,size).instance
    t.removeAllUnderlays,t.addUnderlay=noop,noop
    t.setGridSize=function(n) t.gridSize=n end
    t.getScale=function() return t.scale end
    t.setScale=function(v) t.scale=v end
    t.scale=size
    return ct[id]
end
local r,h=actor("r",1),actor("h",2)
r.REACH=15
A.onSizeChanged(r)
assert(geo.setMount("r","on","h"))
assert(r.token.gridSize==2 and r.token.scale==1 and r.reach==15)
r.SPACE,r.ADDSPACE=15,5
A.onSizeChanged(r)
assert(r.space==10 and r.token.gridSize==2 and r.reach==15)
assert(geo.setMount("r","off") and r.space==20 and r.token.gridSize==4)
assert(geo.setMount("r","on"))
r.SPACE,r.ADDSPACE,r.SIZE=nil,nil,1
A.onSizeChanged(r) -- native size now equals mounted space, no field change
assert(geo.setMount("r","off") and r.space==10 and r.reach==15)
assert(geo.setMount("r","on"))
h.SIZE=2
A.onSizeChanged(h)
assert(r.space==15 and r.token.gridSize==3 and #geo.squares(m.id,"r")==9)
r.SIZE,r.REACH=nil,10
A.onSizeChanged(r)
assert(r.space==15 and r.reach==10)
assert(geo.setMount("r","off") and r.space==5 and r.token.gridSize==1 and r.reach==10)
print("CoreRPG native size, token grid, SPACE, ADDSPACE, SIZE, REACH and restoration passed")
