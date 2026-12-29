-- Exercise the actual CoreRPG modifier entry point with synthetic handlers.
local root=os.getenv("FG_NATIVE")
if not root then return end
local function load(path)
    local env=setmetatable({},{__index=_G})
    setfenv(assert(loadfile(path..".lua")),env)()
    return env
end
local base=root.."/CoreRPG/scripts/manager_"
Session={IsHost=true}
ModifierManager=load(base.."modifier")
ActionsManager=load(base.."actions")
local function noop() end
ModifierManager.makeKeyCallback=noop
ModifierStack={unlock=noop,getStack=function() return "GM",99 end,reset=function() error("GM reset") end}
EffectManager={endDelayedUpdates=noop}
Input={isShiftPressed=function() return true end}
GameManager={isAction=function() return false end,callMultiKeyFunctionPreLayered=noop,callMultiKeyFunctionPostLayered=noop}
ActionCore={setupModRoll=noop,finalizeModRoll=noop}
ActionsManager.doesRollHaveDice=function() return true end
local close
PF1AutoDamageData={getRollContext=function(r) return r.context end,actorId=function(a) return a.id end,
    onContextClosed=function(_,fn) close=fn end}
local mm=ModifierManager
local actor={id="npc"}
local m=load("extensions/PF1-Minion-Combat-Manager/src/scripts/modifiers")
local function roll(kind,id) return {sType=kind,context=id,aDice={"d20"},nMod=0} end
ActionsManager.getModHandler=function() return function(_,_,r)
    if r.context=="manual" then assert(Input.isShiftPressed() and mm.getKey("DEF_CONC")); return end
    assert(not Input.isShiftPressed() and not mm.getKey("DEF_CONC") and not mm.getRawKey("ATT_CA"))
    mm.setKey("DEF_PCOVER",true)
    assert(mm.getKey("DEF_PCOVER"))
    r.nMod=r.nMod+4
    if r.context=="nested" then
        local manual=roll("attack","manual")
        assert(ActionsManager.applyModifiers(actor,nil,manual) and manual.nMod==99)
        assert(not mm.getKey("DEF_CONC") and mm.getKey("DEF_PCOVER"))
    end
    if r.context=="bad" then error("handler") end
end end
m.onTabletopInit()
mm.setKey("DEF_CONC",true)
mm.setKey("ATT_CA",true)
local function dispatch(kind,id)
    local r=roll(kind,id)
    assert(not ActionsManager.applyModifiers(actor,nil,r))
    assert(r.nMod==4 and mm.getRawKey("DEF_CONC") and not mm.getRawKey("DEF_PCOVER"))
end
assert(m.ready())
mm.lock()
m.call(actor,"attack",dispatch,"attack","nested")
mm.unlock(false)
close()
mm.lock()
m.call(actor,"attack",dispatch,"attack","one")
mm.unlock(false)
local manual=roll("attack","manual")
assert(ActionsManager.applyModifiers(actor,nil,manual) and manual.nMod==99)
mm.setKey("DEF_CONC",true)
dispatch("critconfirm","one")
dispatch("damage","one")
close()
for _,kind in ipairs({"grapple","skill","damage"}) do m.call(actor,kind,dispatch,kind,kind);close() end
assert(not pcall(m.call,actor,"attack",dispatch,"attack","bad"))
assert(mm.getRawKey("DEF_CONC") and mm.getRawKey("ATT_CA") and Input.isShiftPressed())
m.onTabletopClose()
print("Native modifier isolation, delayed children, reactions and errors passed")
