-- Simulate native CT notifications, including effects already resolved to
-- CT values. No sheet/CT writes or invented default speeds during hydration.
local function check(system)
    Session={IsHost=true,RulesetName=system}
    local add,ct,events,m=dofile("extensions/PF1-Map-Geometry-Manager/tests/token_fixture.lua")
    local A,D=PF1MapGeometry,MGActorData
    local sheet={path="charsheet.alice",mg_profile="2",mg_mode2="add",mg_value2=5,
        mg_min2=10,mg_ignore_allies=1,["speed.total"]=30,["speed.special"]="swim 15 ft."}
    local linked
    ActorManager.getRecordType=function(c) return c.sheet and "charsheet" or "npc" end
    ActorManager.getCreatureNode=function(c) return c.sheet end
    ActorManager.getCTNode=function(n) if n==sheet then return linked end end
    ActorCommonManager={getSpaceReach=function() return 5,5 end}
    DB.getParent=function(field) return field.parent end
    DB.setValue=function() error("unexpected record write") end
    assert(D.sheetReach(sheet)==5)
    add("pc",2,3,2)
    linked=ct.pc
    linked.sheet,linked.owner,linked.reach,linked.mg_disabled=sheet,"Alice",10,1
    linked.token.height=-50
    events.onAdd(linked.token)
    local a=A.getActor("pc")
    assert(a.pc and a.record==sheet and a.owner=="Alice" and a.faction=="friend")
    assert(a.size==2 and a.space==10 and a.x==2 and a.y==3 and a.z==-50)
    assert(D.sheetReach(sheet)==10 and a.base==10 and a.config.ignoreAllies)
    assert(a.config.enabled and a.effective==15 and a.minimum==10)
    assert(A.mountedMovement(a).speed==30 and A.mountedMovement(a).modes.swim==15)
    sheet["speed.final"]=0
    assert(A.mountedMovement(a).speed==0 and D.sheetSpeed(sheet,30)==0)
    linked.reach=0
    events.reach({parent=linked})
    assert(A.reach(a).effective==5 and D.sheetReach(sheet)==0)
    linked.reach=nil
    events.reach({parent=linked})
    assert(A.reach(a).base==m.units and D.sheetReach(sheet)==5)
    linked.sheet=nil
    events.link({parent=linked})
    assert(A.getActor("pc").record==linked and not A.reach(a).config.enabled)

    add("npc",10,10,1)
    local n=ct.npc
    n.space,n.reach,n.friendfoe,n.mg_mode1,n.mg_value1=nil,nil,nil,"static",10
    events.onAdd(n.token)
    local b=A.getActor("npc")
    assert(b.record==n and not b.pc and b.owner=="" and b.faction=="neutral")
    assert(b.space==5 and b.size==1 and b.base==5 and b.effective==10)
    assert(A.mountedMovement(b).speed==nil and D.sheetSpeed(n,0)==0)
    n.speed="20 ft., fly 60 ft. (good), climb 10 ft."
    local modes=A.mountedMovement(b).modes
    assert(modes.land==20 and modes.fly==60 and modes.climb==10)
    local calls=0
    TokenManager.calcTokenSpace=function(space)
        calls=calls+1
        assert(space==12)
        return 1.75
    end
    local space,size=D.tokenSize(m,{space=12})
    assert(space==12 and size==2 and calls==1)
    space,size=D.tokenSize({units=3},{space=12})
    assert(space==12 and size==4 and calls==1)
    TokenManager.calcTokenSpace=nil
    assert(not D.read(m,{space=165}))
    n.pf1at_marker=1
    events.pf1at_marker({parent=n})
    assert(not A.getActor("npc"))
    n.pf1at_marker,n.pf1wd_wall=0,"paint"
    events.onAdd(n.token)
    assert(not A.getActor("npc"))
    assert(MGNative.canContinue("pc"))
    ActorHealthManager={isDyingOrDead=function(id) return id=="pc" end}
    assert(not MGNative.canContinue("pc") and MGNative.canContinue("other"))
    ActorHealthManager=nil
end
check("PFRPG")
check("3.5E")
print("Passed PC/NPC actor reads, CT overrides, profiles, elevation, modes, map scales and exclusions on both d20 fixtures")
