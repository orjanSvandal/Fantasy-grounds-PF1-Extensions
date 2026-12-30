-- Lua 5.1 from the repo root. No native files required. This checks the
-- declared XML boundaries, not the FGU launcher's merge implementation.
local src="extensions/PF1-Map-Geometry-Manager/src/"
local function read(path)
    local f=assert(io.open(src..path))
    local data=f:read("*a")
    f:close()
    return data
end
local manifest=read("extension.xml")
local names={}
for name in manifest:gmatch("<ruleset><name>(.-)</name></ruleset>") do names[#names+1]=name end
assert(table.concat(names,",")=="3.5E,PFRPG,CoreRPG,5E")
local expected={charsheet_combat=2,npc=1,char_weapon=1,char_weapon_editor_main=1,imagewindow_toolbar=1}
for path in manifest:gmatch('<includefile source="(.-)"') do
    local xml=read(path)
    for name,attrs in xml:gmatch('<windowclass name="(.-)"([^>]*)>') do
        if attrs:find('merge="join"',1,true) then
            expected[name]=assert(expected[name],name)-1
            if name=="imagewindow_toolbar" then
                assert(path=="campaign/refresh.xml" and not attrs:find("ruleset"))
                assert(xml:find('insertbefore="image_separator_mode"') and xml:find("<gmvisibleonly />"))
            else
                assert(attrs:find('ruleset="PFRPG|3.5E"',1,true),name)
            end
        end
    end
end
for name,left in pairs(expected) do assert(left==0,name) end

-- Optional local reference check. PFRPG imports the 3.5E sheet classes.
if arg[1] then
    local function anchor(file,name,control)
        local f=assert(io.open(arg[1].."/"..file..".xml"))
        local body=f:read("*a"):match('<windowclass name="'..name..'"(.-)</windowclass>')
        f:close()
        assert(body and (not control or body:find('name="'..control..'"',1,true)),name)
    end
    anchor("CoreRPG/campaign/record_image","imagewindow_toolbar","image_separator_mode")
    anchor("3.5E/campaign/record_char_combat","charsheet_combat","attackframe")
    anchor("3.5E/campaign/record_npc","npc","area_controls")
    anchor("3.5E/campaign/record_char_weapon","char_weapon")
    anchor("3.5E/campaign/record_char_weapon","char_weapon_editor_main","header_attack")
    print("Passed private native class and anchor checks")
end

local function noop() end
local function check(system,host,late,network,chain)
    local w=setmetatable({},{__index=_G})
    local scripts={}
    for name,file in manifest:gmatch('<script name="(.-)" file="(.-)"') do
        local env={}
        setfenv(assert(loadfile(src..file)),env)()
        w[name]=env
        scripts[#scripts+1]=env
    end
    for _,env in ipairs(scripts) do setmetatable(env,{__index=w}) end
    local function record(out)
        return function(key,value)
            assert(not out[key],"duplicate "..key)
            out[key]=value or true
        end
    end
    local opts,cmd,events,ct,oob,db,buttons={},{},{},{},{},{},{}
    local properties,calls=0,0
    local function original(_,_,_,v) calls=calls+1; return v end
    local handler=original
    w.Session={IsHost=host}
    if not late then w.Session.RulesetName=system end
    w.ActionsManager={getModHandler=function(key) assert(key=="attack"); return handler end,
        registerModHandler=function(key,f) assert(key=="attack"); handler=f end,actionRoll=original}
    w.OptionsManager={registerOptionData=function(o)
        assert(not opts[o.sKey] and o.bLocal==false and o.tCustom.default==(system=="5E" and "none" or "all"))
        opts[o.sKey]=true
    end,registerCallback=record(events),getOption=function() return "none" end}
    w.Comm={registerSlashHandler=record(cmd),deliverOOBMessage=noop,addChatMessage=noop}
    w.TokenManager={getReachUnderlayGridUnits=original}
    w.Token={addEventHandler=record(events),removeEventHandler=function(k,fn)
        assert(events[k]==fn)
        events[k]=nil
    end}
    w.DB={addHandler=record(db)}
    w.GameManager={addEventFunction=record(events)}
    w.ImageManager={getActiveImages=function() return {} end}
    w.CombatManager={getTrackerPath=function() return "ct" end,addAllCombatantFieldChangeHandler=record(ct)}
    w.ToolbarManager={registerButton=record(buttons)}
    w.PF1TR={version=1}
    w.TRState={registerProperty=function() properties=properties+1 end}
    if network then
        w.Utility={encodeJSON=noop,decodeJSON=noop}
        w.OOBManager={registerOOBMsgHandler=record(oob)}
    end
    for _,env in ipairs(scripts) do if env.onInit then env.onInit() end end
    local supported=system=="PFRPG" or system=="3.5E"
    assert((next(opts)~=nil)==((supported or system=="5E") and not late))
    w.Session.RulesetName=system
    for _,env in ipairs(scripts) do if env.onTabletopInit then env.onTabletopInit() end end
    w.MGAttack.onTabletopInit()
    w.MGNative.onTabletopInit()
    assert((events.onSelectionChanged~=nil)==(host and system~=nil))
    assert((buttons.pf1mg_refresh~=nil)==host)
    if supported then
        assert(opts.PF1MG_COVER and opts.PF1MG_FLANK and opts.PF1MG_RANGE and opts.PF1MG_FIREARM)
        assert(handler~=original and handler(nil,nil,{},"pass")=="pass" and calls==1)
        assert(properties==13)
        if host then
            assert(cmd.mgcombat and cmd.mgcharge and cmd.mgrefresh and cmd.mgmove)
            assert(events.onImageInit and events.onMove and events.HRDD and ct.reach and ct.initresult)
            assert(db["charsheet.*.mg_profile"] and w.TokenManager.getReachUnderlayGridUnits~=original)
            if network then assert(oob["pf1mg.attack.ask"] and oob["pf1mg.range.request"]
                and db["charsheet.*.pf1mg_teleport_request"]) end
        else
            assert(not next(ct) and not next(db) and not cmd.mgcombat and not cmd.mgrefresh)
            assert((w.ActionsManager.actionRoll~=original)==network)
            if network then assert(cmd.mgattackresume and oob["pf1mg.attack.reply"]
                and oob["pf1mg.range.result"] and oob["pf1mg.teleport.result"]) end
        end
        if not network then assert(not next(oob)) end
    elseif system=="CoreRPG" or system=="5E" then
        assert(not opts.PF1MG_COVER and not opts.PF1MG_RANGE and not opts.PF1MG_FIREARM)
        assert(not cmd.mgcombat and not cmd.mgcharge and not ct.initresult and not db["charsheet.*.mg_profile"])
        assert(properties==0 and not oob["pf1mg.teleport.result"])
        assert((oob[host and "pf1mg.range.request" or "pf1mg.range.result"]~=nil)==network)
        assert((events.onHover~=nil)==(host or network))
        assert(w.TokenManager.getReachUnderlayGridUnits==original)
        assert((cmd.mgrefresh~=nil)==host and (events.onMove~=nil)==(host or network) and (ct.reach~=nil)==host)
        if host then assert(cmd.mgroute and cmd.mgmove and cmd.mgteleport and cmd.mgreach and ct.mg_mapreach) end
        if system=="5E" then
            assert(opts.MG5_COVER and opts.MG5_FLANK and handler~=original)
            assert(handler(nil,nil,{},"pass")=="pass" and calls==1)
            assert((w.ActionsManager.actionRoll~=original)==(not host and network))
        else
            assert(not next(opts) and handler==original)
            for k in pairs(oob) do assert(k==(host and "pf1mg.range.request" or "pf1mg.range.result")) end
        end
    else
        w.MGAttackClient.install()
        assert(handler==original and w.ActionsManager.actionRoll==original and properties==0)
        assert(not next(opts) and not next(cmd) and not next(oob) and not next(ct))
        assert(not next(events) and not next(db) and w.TokenManager.getReachUnderlayGridUnits==original)
    end
    -- A later extension may own all three handlers at shutdown.
    if chain then handler,w.ActionsManager.actionRoll,w.TokenManager.getReachUnderlayGridUnits=noop,noop,noop end
    for i=#scripts,1,-1 do if scripts[i].onClose then scripts[i].onClose() end end
    local restored=chain and noop or original
    assert(not events.onSelectionChanged)
    assert(handler==restored and w.ActionsManager.actionRoll==restored and w.TokenManager.getReachUnderlayGridUnits==restored)
end
for _,host in ipairs({true,false}) do
    for _,system in ipairs({"PFRPG","3.5E","CoreRPG","5E"}) do
        check(system,host,false,true,false)
        check(system,host,true,true,true)
        check(system,host,false,false,false)
    end
    check(nil,host,false,true,false)
end
print("Passed 26 simulated host/client startups, native handler restoration and XML isolation")
