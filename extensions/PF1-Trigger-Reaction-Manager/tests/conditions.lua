-- Run from the monorepo root. FG_NATIVE enables the private native query tests.
local root="extensions/PF1-Trigger-Reaction-Manager/src/"
local pw="extensions/PF1-Power-Words/src/scripts/"
local native=os.getenv("FG_NATIVE")
local function load(path)
    local scope=setmetatable({},{__index=_G})
    setfenv(assert(loadfile(path..".lua")),scope)()
    return scope
end
TRState=load(root.."scripts/state")
TRSpace=load(root.."scripts/space")
TRRegistry=load(root.."scripts/registry")
TRRecords=load(root.."scripts/records")
TRConditions=load(root.."scripts/conditions")
TRNative=load(root.."scripts/native")
local editor=load(root.."campaign/editor")
local row=load(root.."campaign/condition")
local pc={path="charsheet.rider",type="humanoid",level=10,["attackbonus.base"]=7,
    ["hp.total"]=40,["hp.wounds"]=22,["hp.temporary"]=0,
    alignment="lawful good",size="Medium",skilllist={{label="Ride",ranks=6}}}
local npc={path="combattracker.list.npc",type="undead",hd="5d8+4d10+59",babgrp="+8/+10",
    hp=30,wounds=0,hptemp=0,alignment="chaotic evil",size="Large"}
local actors={[pc.path]=pc,["combattracker.list.rider"]=pc,[npc.path]=npc}
local writes=0
local function forbidden() writes=writes+1; error("unexpected mutation") end
DB={findNode=function(p) return actors[p] end,getPath=function(node) return node.path end,
    getValue=function(node,k,d) return node[k] or d end,getChildList=function(node,k) return node[k] or {} end,
    setValue=forbidden,createChild=forbidden,deleteNode=forbidden}
ActorManager={resolveActor=function(v) return actors[v] or type(v)=="table" and v or nil end,
    isPC=function(v) return v==pc end,isEqual=function(x,y) return x==y end,
    getCreatureNode=function(v) return v end,getCTNode=function(v) if v==npc then return v end end,
    isRecordType=function(v,k) return v==npc and k=="npc" end,
    getDistanceBetween=function() return nil end}
GameManager={getRecordFieldValue=DB.getValue,callFunction=function(name,data)
    assert(name=="onEffectCheckApply" and data.bIgnoreExpire)
    return true
end}
ActorEffectManager={getEffectsData=function(actor)
    if actor==pc then return {{node={path="effect.1"},nActive=1,sLabel="Prone; Sentinel"}} end
    return {}
end}
ActorHealthManager={getWoundPercent=function(v) return v==pc and 0.55 or 0 end}
PF1StatExpression=load(pw.."manager_stat_expression")
PF1StatCompat=load(pw.."manager_stat_compat")
local provider=load(pw.."manager_stat_effects")

local function ruleset(name)
    Session={RulesetName=name,IsHost=true}
    if native then
        local core=native.."/CoreRPG/scripts/manager_"
        DataCommon=load(native.."/"..name.."/scripts/data_common")
        ActorManager35E=load(native.."/3.5E/scripts/manager_actor_35E")
        StringManager=load(core.."string")
        SetManager=load(core.."set")
        UtilityManager=load(core.."utility")
        DiceManager=load(core.."dice")
        ActionCore=load(core.."action_core")
        ActorCommonManager=load(core.."actor_common")
        EffectQueryManager=load(core.."effect_query")
        EffectManager=load(core.."effect")
        EffectManagerD20=load(core.."effect_d20")
        EffectManagerD20.registerStandardConditionals()
        EffectManager.applyEffectExpiration=forbidden
        EffectManager.addEffect=forbidden
    else
        DataCommon={isPFRPG=function() return name=="PFRPG" end,abilities={}}
        StringManager={contains=function(t,v) return t[1]==v end}
        ActorCommonManager={isCreatureTypeDnD=function(v) return v==npc end}
        ActorManager35E={getAbilityScore=function(actor,key)
            if key=="level" then return actor.level end
            assert(key=="bab")
            return actor==pc and 7 or 8
        end}
    end
end

local function check(def,c,r,e,expected)
    local result,why=def.test(c,r,e)
    assert(result==expected,c.value.." expected "..tostring(expected).." got "..tostring(result).." "..tostring(why))
    if expected==nil then assert(type(why)=="string" and #why>0) else assert(why==nil) end
    return why
end

for _,name in ipairs({"PFRPG","3.5E"}) do
    ruleset(name)
    local errors={}
    local api=TRRegistry.new({live=function() return true end,
        error=function(s) errors[#errors+1]=s end,relation=function(a,b) return actors[a]==actors[b] and "self" or "enemy" end})
    TRNative.catalog(api)
    TRRecords.conditions(api)
    PF1TR={conditions=api.conditions}
    local power,standard=api.conditions.powerwords,api.conditions.native
    local hd={kind="powerwords",value="[SOURCE.HD] > [OWNER.HD] - 5"}
    local rec={path=pc.path..".pf1tr.r",enabled=1,event="damage",phase="apply",target="self",
        conditions={{kind="damage",value="fire"},hd}}
    local r=api.register(TRRecords.readReaction(rec))
    local e={event="damage",phase="apply",source=npc.path,target="combattracker.list.rider",types={fire=true}}
    local function picker()
        local rows={}
        editor.getDatabaseNode=function() return rec end
        editor.outcome={isVisible=function() return false end}
        Interface={openWindow=function() return {loadOptions=function(_,items)
            for _,item in ipairs(items) do rows[item.value]=item.label end
        end} end}
        editor.addCondition()
        assert(rows.native=="Native Condition" and rows.damage and rows.condition and not rows.attack)
        return rows.powerwords
    end
    local function control()
        local c={}
        c.setValue=function(x) c.value=x end
        c.setVisible=function(x) c.visible=x end
        c.setTooltipText=function(x) c.tip=x end
        return c
    end
    row.getDatabaseNode=function() return hd end
    row.roles,row.value,row.who,row.kindlabel=control(),control(),control(),control()
    PF1StatEffects=nil
    row.refresh()
    assert(not row.who.visible and row.roles.value=="Needs API v1")
    assert(not picker() and not power.available() and r.conditions[2].value==hd.value)
    assert(#api.query(e)==0 and #api.query(e)==0 and #errors==1 and errors[1]:find("Power Words API v1"))
    PF1StatEffects={API_VERSION=2,evaluateCondition=forbidden}
    assert(not picker() and not api.eligible(r,e))
    PF1StatEffects={API_VERSION=1}
    assert(not picker() and not api.eligible(r,e))
    PF1StatEffects=provider
    assert(picker()=="Power Words Condition" and #api.query(e)==1,errors[#errors])
    e.target=npc.path
    assert(#api.query(e)==0)
    e.target="combattracker.list.rider"
    e.types={cold=true}
    assert(#api.query(e)==0)
    e.types={fire=true}
    local function expression(text,expected)
        return check(power,{value=text},r,e,expected)
    end
    expression("[SOURCE.HD] == 9",true)
    expression("[OWNER.HD] == 10",true)
    expression("[SOURCE.BAB] > [OWNER.BAB]",true)
    expression("[OWNER.HP] < [OWNER.HPMAX] * 0.5",true)
    expression("[SOURCE.HD] >= [TARGET.HD] * 2",false)
    expression("[SOURCE.RANKS:Ride] > 5",nil)
    expression("[SOURCE.UNKNOWN] > 0",nil)
    expression("[SOURCE.HD] >",nil)
    e.source=pc.path
    expression("[SOURCE.RANKS:Ride] > 5",true)
    pc.skilllist[1].ranks=5
    expression("[SOURCE.RANKS:Ride] > 5",false)
    pc.skilllist[1].ranks=6
    e.source=npc.path
    e.target=nil
    expression("[TARGET.HD] > 3",nil)
    expression(hd.value,true)
    e.target=pc.path
    local invoked=0
    PF1StatEffects={API_VERSION=1,evaluateCondition=function(text,ctx)
        invoked=invoked+1
        assert(text==" [TARGET.FUTURE] > 0 " and ctx.OWNER==pc and ctx.SOURCE==npc and ctx.TARGET==pc)
        return false
    end}
    r.conditions[2].value=" [TARGET.FUTURE] > 0 "
    Session.IsHost=false
    assert(not api.eligible(r,e) and invoked==0)
    Session.IsHost=true
    local count=#errors
    e.conditionResults={powerwords=true}
    assert(not api.eligible(r,e) and invoked==1 and #errors==count)
    PF1StatEffects.evaluateCondition=function() error("provider failure") end
    assert(not api.eligible(r,e) and errors[#errors]:find("provider failure"))
    PF1StatEffects=provider
    r.conditions[2].value=hd.value
    local function predicate(text,expected,who)
        return check(standard,{who=who or "owner",value=text},r,e,expected)
    end
    if native then
        predicate("IF: prone; IFT: TYPE(undead)",true)
        ActorManager.getCTNodeName=function() return "combattracker.list.rider" end
        PF1MapGeometry={version=1,mountedStatus=function(id)
            if id==npc.path then return {id=id,rider="combattracker.list.rider"} end
            return {id=id,mount=npc.path}
        end}
        predicate("IF: TYPE(undead); IFT: prone",true,"owner_mount")
        predicate("IF: prone; IFT: undead",true,"source_rider")
        expression("[OWNER_MOUNT.HD] == [SOURCE.HD]",true)
        expression("[SOURCE_RIDER.HD] == [TARGET.HD]",true)
        PF1MapGeometry=nil
        predicate("IF: !prone",nil,"owner_mount")
        expression("[OWNER_MOUNT.HD] > 0",nil)
        predicate("IF: !prone OR CUSTOM(Sentinel)",true)
        predicate("IF: wounded AND !TYPE(undead)",true)
        predicate("IF: TYPE(undead); IFT: prone",true,"source")
        predicate("IF: TYPE(undead)",false,"target")
        predicate("IF: SIZE(>=large) AND ALIGN(chaotic evil)",true,"source")
        predicate("TYPE(undead)",true,"source")
        predicate("IF: !UNKNOWN(test)",nil)
        predicate("IF: prone OR !bogus",nil)
        predicate("IF: !TYPE(bogus)",nil)
        predicate("IF: !STATUS(bogus)",nil)
        predicate("IF: !CONDITION(bogus)",nil)
        predicate("IF: !RANGE(5)",nil)
        predicate("IF: prone; ATK: 5",nil)
        predicate("IF: 1d6 prone",nil)
        predicate("IF:",nil)
        e.source,e.target="combattracker.list.rider",npc.path
        predicate("IFT: TYPE(undead)",true)
        e.target=nil
        predicate("IFT: !prone",nil,"source")
        predicate("IF: !prone",nil,"target")
        predicate("IF: !enemy",nil,"source")
        predicate("IF: prone",true)
        e.source,e.target=npc.path,pc.path
        Session.IsHost=false
        predicate("IF: prone",nil)
        Session.IsHost=true
        r.conditions[3]={kind="native",value="IF: prone; IFT: undead"}
        r.conditions[4]={kind="required",who="owner",value="Sentinel"}
        assert(api.eligible(r,e))
        r.conditions[3].value="IF: !prone"
        assert(not api.eligible(r,e))
    else
        assert(predicate("IF: prone",nil):find("unavailable"))
    end
    assert(writes==0)
    print(name.." conditions passed with Power Words v1 and "..(native and "native query scripts" or "no native provider"))
end
