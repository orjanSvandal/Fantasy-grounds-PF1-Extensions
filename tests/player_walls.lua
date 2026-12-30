-- Separate client/host script environments, mocked FG transport and map.
local function run(ruleset)
    local sheet, ct = {path="charsheet.id-1"}, {path="combattracker.list.id-2",space=10}
    local action = {path=sheet.path..".spellset.id-1.actions.id-1", type="cast"}
    local spell, group = {name="Wall of Stone"}, {cl=8}
    local map = {path="image.id-1.image"}
    local owner, x, approval, blocked = "Alice", 0, "off", false
    local receive, reply, dialog, request, response, disconnect
    local created, casts, failures = 0,0,0
    local db = {
        findNode=function(path) return ({[sheet.path]=sheet,[action.path]=action,[ct.path]=ct})[path] end,
        getPath=function(node) return node.path end,
        getChild=function(_,field) return field=="..." and spell or group end,
        getParent=function() return sheet end,
        getValue=function(node,key,default) return node[key] or default end,
        setValue=function(node,key,_,v) node[key]=v; if v~="" then request=v end end,
        isOwner=function(node) return node==sheet end,
        getOwner=function() return owner end,
        addHandler=function(_,_,fn) receive=fn end,
    }
    local packets={}
    local token={getContainerNode=function() return map end,getPosition=function() return x,0 end}
    local image={window={pf1at_map_capture={}},getGridType=function() return "square" end,
        getGridSize=function() return 50 end,getGridOffset=function() return 0,0 end}
    local globals=setmetatable({
        DB=db, Session={IsHost=true,RulesetName=ruleset},
        Utility={encodeJSON=function(q) packets[q.id]=q; return q.id end,decodeJSON=function(k) return packets[k] end},
        Comm={addChatMessage=function() end,deliverOOBMessage=function(msg,user) assert(user=="Alice"); response=msg end},
        OOBManager={registerOOBMsgHandler=function(_,fn) reply=fn end},
        OptionsManager={registerOption2=function(_,_,_,_,_,o) assert(o.default=="off") end,getOption=function() return approval end},
        DialogManager={openDialog=function(_,t) dialog=t.fnCallback end},
        User={addEventHandler=function(_,fn) disconnect=fn end},
        CombatManager={getTokenFromCT=function() return token end},
        ActorManager={resolveActor=function(a) return a end,getCTNode=function() return ct end},
        ImageManager={getImageControl=function() return image end}, Image={getDistanceBaseUnits=function() return 5 end},
        PF1SpellTargetSuggestions={readInformation=function() return {range="60 ft."} end},
        PF1SpellTargetWallMap={capture=function() return {} end},
        PF1SpellTargetWallEffect={hasDirectPath=function() return not blocked end}
    },{__index=_G})
    local function load(kind,name)
        local env=setmetatable({},{__index=globals})
        setfenv(assert(loadfile("extensions/PF1-"..kind.."/src/scripts/"..name..".lua")),env)()
        return env
    end
    local function targeting(name) return load("Spell-Targeting",name) end
    local function wall(name) return load("Wall-Draw",name) end
    local profiles, geo=wall("wall_profiles"),wall("wall_geometry")
    globals.PF1WallDrawProfiles,globals.PF1WallDrawGeometry=profiles,geo
    globals.PF1SpellTargetRules=targeting("target_rules")
    globals.PF1SpellTargetRules.resolveRange=function() return 60 end
    globals.PF1SpellTargetCubes=targeting("target_cubes")
    local st=targeting("manager_spell_targeting")
    globals.PF1SpellTargeting=st
    st.registerWallPlacementProvider(function() end,profiles.matchesSpell)
    local host,client=wall("wall_requests"),wall("wall_requests")
    local function setup()
        local preset=profiles.presetFor(spell.name)
        return spell.name,group.cl,profiles.defaults(preset,group.cl),preset
    end
    local function geometry(p)
        return {shape=p.radius and "circle" or "line",multiple=p.form=="Shapable",partialHeight=true,
            size=p.radius or p.length, trace=function(area,side) return geo.trace(p,area,side) end}
    end
    host.install(setup,geometry,function(layout,p)
        assert(layout.map==map.path and #layout.blocks>0 and p.hardness==8)
        created=created+1
        return true
    end)
    globals.Session.IsHost=false
    client.install(setup)
    local function submit(form)
        local _,cl,fields,preset=setup()
        fields.form=form or fields.form
        local profile=assert(profiles.placementProfile(preset,cl,fields))
        local points={{x=0,y=0,z=0}}
        if not profile.radius then points[2]={x=50,y=0,z=0} end
        local layout={points=points,map=map.path,scale=10,grid=50}
        local function done(ok) if ok then casts=casts+1 else failures=failures+1 end end
        globals.Session.IsHost=false
        assert(client.send(action,fields,profile,layout,done)=="pending")
        assert(not client.send(action,fields,profile,layout,done))
        globals.Session.IsHost=true
        response,dialog=nil,nil
        return packets[request]
    end
    local function result(expected)
        assert(response and response.result==expected,response and response.message)
        reply(response); reply(response)
    end
    submit(); receive(); result("ok")
    sheet.pf1wd_request=request; receive()
    assert(created==1 and casts==1)
    approval="on"
    submit("Circle"); receive(); assert(dialog and not response); dialog("cancel"); result("no")
    submit("Straight"); receive(); dialog("ok"); dialog("ok"); result("ok")
    submit(); receive(); owner="Bob"; dialog("ok"); result("no"); owner="Alice"
    submit(); receive(); x=900; dialog("ok"); result("no"); x=0
    approval="off"
    blocked=true; submit(); receive(); result("no"); blocked=false
    submit().map="other"; receive(); result("no")
    submit().points[2].x=500; receive(); result("no")
    submit().points[2].x=15; receive(); result("no")
    submit().action="charsheet.other.actions.id-1"; receive(); result("no")
    assert(created==2 and casts==2 and failures==8)
    -- Real client Cast provider, map input, reset, cancel and deferred replay.
    globals.Session.IsHost=false
    globals.PF1WallRequests=client
    local noop=function() end
    local clears,native=0,0
    local input=image.window.pf1at_map_capture
    setmetatable(image.window,{__index=function(t,k)
        t[k]=setmetatable({getValue=function() return "" end,hasFocus=function() return false end},{__index=function() return noop end})
        return t[k]
    end})
    input.setVisible=noop
    globals.PF1SpellTargetPreview={view=function() return {w=800,h=600} end,
        toMap=function(_,a,b) return {x=a,y=b} end,toScreen=function(_,p) return p.x,p.y end,
        clear=function() clears=clears+1 end,draw=noop,logClick=noop}
    globals.TargetingManager={notifyAddTarget=noop,removeTarget=noop,getFullTargets=noop}
    globals.CombatManager.getCTFromToken=noop
    globals.Debug={console=print}
    globals.Interface={findWindow=noop,openWindow=function(kind)
        assert(kind=="pf1wd_setup",kind)
        return {beginSetup=function(_,cl,fields,preset,begin,save)
            assert(not save)
            assert(begin(assert(profiles.placementProfile(preset,cl,fields)),fields))
        end}
    end}
    local wd=wall("manager_wall_draw")
    wd.onTabletopInit()
    request=nil
    local function resume() native=native+1 end
    st.open(action,resume)
    st.click(input,0,0)
    st.stop(input)
    assert(clears==1 and not request)
    st.open(action,resume)
    st.click(input,100,100)
    st.reset(input)
    st.click(input,0,0)
    st.click(input,50,0)
    st.confirm(input)
    st.confirm(input)
    assert(request and #packets[request].points==2 and native==0 and not st.active(input))
    globals.Session.IsHost=true
    receive()
    globals.Session.IsHost=false
    result("ok")
    assert(native==1 and created==3)
    print("Passed player wall requests, approval, revalidation and duplicate delivery",ruleset)
end
run("PFRPG")
run("3.5E")
