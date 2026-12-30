-- Five steady-state CPU samples. No GUI, module export or networking.
for _,system in ipairs({"CoreRPG","5E"}) do
    for _,mixed in ipairs({false,true}) do
        Session={RulesetName=system}
        local add,ct,events,m=dofile("extensions/PF1-Map-Geometry-Manager/tests/token_fixture.lua")
        local A,G=PF1MapGeometry,MGGrid
        local function actor(id,x,y,z,side)
            add(id,x,y,1)
            ct[id].friendfoe=side or "friend"
            ct[id].token.height=mixed and z*10 or 0
            ct[id].mg_mapreach=10
            events.onAdd(ct[id].token)
        end
        actor("a",5,5,0); actor("b",6,5,5,"foe"); actor("c",7,5,15)
        actor("d",13,6,20,"foe"); actor("screen",9,6,0)
        A.registerReaction("b","exit",true,{index=true})
        local path={G.point(5,5),G.point(5,6),G.point(5,7)}
        for i=0,5 do
            collectgarbage("collect")
            G.reset()
            local start=G.clock()
            for j=1,200 do
                assert(A.measure(m.id,"a","b","occupied"))
                assert(A.measure(m.id,"a","d","spatial"))
                assert(A.cover(m.id,"a","d",{ranged=true}))
                assert(A.threats(m.id,path,true,{mover="a"}))
                assert(A.validatePath("a",path).valid)
            end
            local middle=G.clock()
            for j=1,10 do assert(A.reachable("a",20,{safe=true})) end
            local t=G.measurements()
            assert(t.searches==10 and t.coverEvaluations==200)
            if i>0 then
                print(system,mixed,i,string.format("%.2f %.2f",middle-start,G.clock()-middle),
                    t.searches,t.states,t.coverEvaluations,t.areaHits)
            end
        end
    end
end
