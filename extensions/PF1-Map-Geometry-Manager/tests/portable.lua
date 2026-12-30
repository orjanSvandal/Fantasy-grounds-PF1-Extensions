-- Lua 5.1. Simulated host, map, CT and token callbacks, actual public facade.
local dir="extensions/PF1-Map-Geometry-Manager/tests/"
local function exercise(system)
    Session={RulesetName=system}
    local add,ct,events,m=dofile(dir.."token_fixture.lua")
    local A,G,R=PF1MapGeometry,MGGrid,MGRegistry
    local p=G.point
    local caps=MGStartup.capabilities()
    assert(caps.square and caps.exposure=="exit" and not caps.tacticalSearch and not caps.clientTeleport)
    assert(caps.attackEligibility==(system=="5E"))
    assert(not A.setMount("a","on","b") and not A.tacticalSearch("a",{}))
    local units=GameSystem.getDistanceUnitsPerGrid
    GameSystem.getDistanceUnitsPerGrid=function() return 1 end
    local scaled=MGActorData.read(m,{space=2,reach=2})
    assert(scaled.space==10 and scaled.size==2 and scaled.bodyHeight==10 and scaled.base==10)
    assert(MGActorData.read(m,{space=2,reach=2,mg_mapreach=5}).base==5)
    GameSystem.getDistanceUnitsPerGrid=units
    local a=add("a",4,4,1)
    assert(a.effective==(system=="CoreRPG" and 0 or 5))
    local b=add("b",5,4,1)
    ct.b.friendfoe,ct.b.mg_mapreach,ct.b.speed="foe",5,"35 ft., swim 30 ft."
    events.onAdd(ct.b.token)
    b=A.getActor("b")
    assert(b.effective==5 and (not m.five or b.speed==35))
    assert(A.registerReaction("b","exit",true,{index=true}))
    assert(A.threats(m.id,A.squares(m.id,"a"),true,{mover="a"}).b)
    local path={p(4,4),p(4,5),p(4,6)}
    local function validate(opt) return assert(A.validatePath("a",path,opt)) end
    local v=validate()
    assert(v.valid and not next(v.transitions[1].movementExposure) and v.transitions[2].movementExposure.b)
    assert(not validate({safe=true}).valid and validate({safe=true,disengage=true}).valid)
    assert(not next(validate({type="forced"}).movementExposure))
    assert(not A.validatePath("a",path,{type="step"}))
    assert(not A.path("a",p(4,6),10,{safe=true}))
    assert(A.path("a",p(4,6),10,{safe=true,disengage=true}).cost==10)
    assert(A.traceMovement("a",path).transitions[2].movementExposure.b)
    local lease=assert(A.suppressThreat(m.id,{mover="a",transitions={2}}))
    assert(validate({safe=true}).valid and A.releaseSuppression(lease))
    ct.b.token.height=110
    events.onMove(ct.b.token)
    assert(not next(validate().movementExposure))
    assert(A.measure(m.id,"a","b","occupied")==10)
    ct.b.token.height=10
    events.onMove(ct.b.token)
    local observed={}
    A.subscribe("test",function(e) observed[#observed+1]=e end)
    local _,status=A.executeMovement("a",path,{delayMs=0})
    assert(status.status=="completed" and #observed==2 and observed[2].movementExposure.b)
    assert(not next(observed[1].movementExposure))
    assert(not next(observed[1].transitions[1].reachExited) and observed[2].transitions[1].reachExited.b)
    local forced=A.traceMovement("a",{p(4,6),p(4,5),p(4,6)},{type="forced"})
    assert(forced.transitions[1].reachEntered.b and forced.transitions[2].reachExited.b)
    assert(not next(forced.movementExposure) and forced.exposure.b)
    assert(not next(A.traceMovement("a",path,{type="teleport"}).movementExposure))
    local shot=A.cover(m.id,"a","b",{ranged=true})
    assert(shot.kind=="none" and shot.clearSamples==4 and not shot.reflex and not shot.ac)
    local snap=A.reachable("a",10)
    assert(A.isCurrent(snap))
    R.geometry(m,{{ax=0,ay=5.5,bx=20,by=5.5}})
    assert(not A.isCurrent(snap) and not A.measure(m.id,"a","b","effect") and not A.measure(m.id,"a","b","sight"))
    assert(A.cover(m.id,"a","b").kind=="total")
    local req={anchor="a",tokens={"a"},position=p(6,4)}
    assert(A.validateTeleport(req).valid and A.executeTeleport(req).status=="completed")
    assert(A.getActor("a").x==6 and #observed==2)
    R.geometry(m,{})
    assert(A.occupants(m.id,p(6,4)).a)
    assert(A.hypothetical("a",p(7,4),{}).occupiable)
    assert(not A.hypothetical("a",p(7,4),{profiles={}}))
    local large=add("large",3,3,2)
    assert(#A.squares(m.id,large)==4 and large.bodyHeight==10)
    assert(A.placement("a",p(3,3)).traverse==m.five)
    local big=assert(A.validatePath("large",{p(3,3,2),p(3,4,2),p(3,5,2),p(3,6,2)}))
    assert(big.valid and not next(big.transitions[1].movementExposure) and not next(big.transitions[2].movementExposure)
        and big.transitions[3].movementExposure.b)
    for _,diag in ipairs({1,1.5,"*"}) do
        m.diagonal=diag
        local d=diag==1 and 10 or diag==1.5 and 15 or 10*math.sqrt(2)
        assert(math.abs(A.measure(m.id,p(0,0),p(2,2))-d)<1e-6)
        assert(math.abs(A.path("a",p(8,2),16).cost-d)<1e-6)
        if diag==1.5 then assert(not G.inRange(m,p(0,0),p(2,2),0,10)) end
    end
    assert(A.setTerrainProvider(m.id,function(_,x,y) return x==7 and y==4 and 2 or 1 end))
    assert(A.validatePath("a",{p(6,4),p(7,4)}).cost==10)
    if not m.five then
        assert(not A.flanking("a","b") and not A.rangedWeapon("Longbow"))
        assert(not A.attackEligibility("a","b",{type="melee"}))
    end
    -- Exercise actual image hooks twice. Supply a simulated empty export.
    local function scale() return 50,50 end
    local node={path=m.id}
    local grid="square"
    local image={getDatabaseNode=function() return node end,getGridSize=scale,
        getGridType=function() return grid end,getGridOffset=function() return 7,11 end,
        getSize=scale,getViewpoint=function() return 0,0,0 end}
    Image={getGridSize=scale,getSize=function() return 1250,1250 end,
        getDistanceBaseUnits=function() return 5 end,getDistanceSuffix=function() return "ft" end}
    Interface={getDistanceDiagMult=function() return 1.5 end}
    DB.removeHandler=function() end
    CombatManager.getCombatantNodes=function() return ct end
    MGWalls.capture=function() return {segments={},empty=true} end
    for i=1,2 do
        events.onImageInit(image)
        assert(not MGNative.problems()[m.id],MGNative.problems()[m.id])
        assert(A.getMap(m.id).diagonal==1.5 and A.getActor("b").effective==5)
        events.onImageClose(image)
        assert(not A.getActor("b"))
    end
    grid="hex"
    events.onImageInit(image)
    assert(not A.getMap(m.id))
    events.onImageClose(image)
    Session.IsHost=false
    assert(not A.getActor("a") and not A.requestTeleport(req) and not A.calculateTeleport(req))
    assert(not A.rangedAttack("a","b","Longbow") and not A.cover(m.id,"a","b"))
    MGNative.onClose()
    print(system,"map, host, movement, suppression, reach exits, volume, walls and teleport passed")
end
exercise("CoreRPG")
exercise("5E")
