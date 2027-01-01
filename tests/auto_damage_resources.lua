-- Run from extensions/PF1-Resource-Manager. Use its real v2 provider,
-- transaction ledger, tagged save and immediate consequence handlers.
dofile("tests/run.lua")
local pc,ct="charsheet.id-00001","combattracker.list.id-00001"
local npc="combattracker.list.id-00003"
local rm=PF1ResourceManager
local links=setmetatable({},{__index=_G})
setfenv(assert(loadfile("../PF1-Auto-Damage/src/scripts/links.lua")),links)()
local id=assert(rm.saveResource(pc,nil,{name="Vials",maximum=3}).id)
local proof={status="injury",amount=2,target=ct,source=ct}
ActorManager.getCTNodeName=function(a) return a==pc and ct or a end
PF1AutoDamageData={isActive=function(c) return c=="context" end}
-- The matching native wound frame and opaque handles are tested in auto_damage.lua.
PF1AutoDamage={tell=function(why) error(why) end,verifyInjury=function(h) if h==proof then return proof end end,
    withInjury=function(t,h,fn) assert(t.target==pc and h==proof); proof.id=rm.newActionId(); return fn(h) end}
local roll,done=nil,0
ActionsManager.actionDirect=function(_,kind,rs)
    assert(kind=="save" and #rs==1 and not roll)
    roll=rs[1]
end
local function finish() done=done+1 end
local function run(consume,injury)
    local t={source=pc,target=pc,context="context",receipt={hit=true,injury=injury},
        route={once="row",spec={key="rm:marsh",dc=18,resource=id,consume=consume}}}
    links.expose(t,finish)
end
local function save(outcome)
    local r=assert(roll)
    assert(r.nTarget==18 and r.tActionTags[1]=="disease")
    r.sResult=outcome
    roll=nil
    emitFinal("onSavePostResolve",pc,nil,r)
    emitFinal("onSavePostResolve",pc,nil,r)
end
run("hit")
assert(done==1 and not roll and rm.getResource(pc,id).value==2)
run("delivery",proof)
assert(done==1 and rm.getResource(pc,id).value==1)
save("success")
assert(done==2 and not rm.getAfflictions().pending)
run("injury",proof)
assert(done==2 and rm.getResource(pc,id).value==0)
save("failure")
assert(done==3 and not rm.getAfflictions().pending and next(rm.getAfflictions().cases))
print("Auto Damage + RM v2 ledger, delayed saves and future disease progression passed")

-- Immediate effects use the same native queue without scheduling another case.
local shown={}
ActionsManager.createActionMessage=function(actor,r)
    assert(actor and r.aDice[1].result and r.nMod==0)
    return r
end
Comm.deliverChatMessage=function(r) if r.aDice then shown[#shown+1]=r end end
local added={}
EffectManager.isDelayedUpdate=function() return false end
EffectManager.addEffectByTable=function(_,e)
    added[#added+1]=e.sName
    return DB.findNode(ct)
end
local before=next(rm.getAfflictions().cases)
local row={value="instant",name="Touch",items={{kind="abilityDamage",ability="STR",amount="1d6"},
    {kind="abilityDrain",ability="CHA",amount=2}}}
local t={source=pc,target=pc,context="context",route={spec=row}}
links.immediate(t,finish)
assert(done==4 and #added==2 and added[1]:match("STACK; Touch; Ability Damage; STR: %-([1-6])$") and added[2]:match("CHA: %-2$"))
row.save,row.dc="will",17
for _,result in ipairs({"success","failure"}) do
    links.immediate(t,finish)
    local pending=assert(roll)
    roll=nil
    pending.sResult=result
    emitFinal("onSavePostResolve",pc,nil,pending)
    emitFinal("onSavePostResolve",pc,nil,pending)
    assert(#added==(result=="success" and 2 or 4))
end
assert(done==6 and next(rm.getAfflictions().cases)==before and not rm.getAfflictions().pending)
assert(#shown==2 and shown[1].sDesc:find("STR Ability Damage"))
for i=1,2 do assert(added[2*i-1]:match("STR: %-"..shown[i].aDice[1].result.."$")) end
local faces={}
local total=RMFormula.sample("2d6+2",false,faces)
assert(#faces==2 and faces[1].result+faces[2].result+2==total)
print("Immediate STACK links, saved and unsaved, passed")

if arg[1]=="PFRPG" then
    -- Feed real Minion profiles into the real provider catalog and delivery queue.
    local function minion(file)
        local env=setmetatable({},{__index=_G})
        setfenv(assert(loadfile("../PF1-Minion-Combat-Manager/src/scripts/"..file..".lua")),env)()
        return env
    end
    local catalog,gen=minion("catalog"),minion("generation")
    PF1AutoDamageLinks=links
    local function spider(dc)
        local a=catalog.scan({details="Poison (Ex) Bite—injury; save Fort DC "..dc..
            "; frequency 1/round for 6 rounds; effect 1d2 Str damage; cure 1 save."}).poison
        a.profile.name="giant spider Poison"
        a.link={value="affliction",key=assert(gen.registerProfile(rm,a.profile)),delivery="injury"}
        local step={}
        gen.attach({generated={poison=a}},{},step,{name="bite"},"(1d6)")
        return step.riders[1]
    end
    local first,second=spider(14),spider(14)
    assert(first.key==second.key and spider(16).key~=first.key)
    local function bite(row,injury)
        links.expose({source=pc,target=pc,context="context",receipt={hit=true,injury=injury},
            route={once="bite",spec=row}},finish)
    end
    bite(first,nil)
    assert(done==7 and not roll)
    for _,spec in ipairs({first,second}) do
        bite(spec,proof)
        local pending=assert(roll)
        assert(pending.tActionTags[1]=="poison")
        roll=nil
        pending.sResult="failure"
        emitFinal("onSavePostResolve",pc,nil,pending)
        emitFinal("onSavePostResolve",pc,nil,pending)
    end
    local found
    for _,case in pairs(rm.getAfflictions().cases) do
        if case.profile.key==first.key then
            assert(not found and case.doses==2 and case.dc==16)
            found=true
        end
    end
    assert(found and done==9 and #added==6 and #shown==4)
    local drain={value="instant",name="Touch",items={{kind="abilityDrain",ability="CHA",amount="1d4"}}}
    links.immediate({source=pc,target=pc,context="context",route={spec=drain}},finish)
    assert(#shown==5 and shown[5].sDesc:find("CHA Ability Drain") and added[7]:match("CHA: %-"..shown[5].aDice[1].result.."$"))
    print("Minion spider recognition, blocked injury and two RM doses passed")

    local p=catalog.scan({details="Poison (Ex) Bite—injury; save Fort DC 21; frequency 1/round for 4 rounds; effect 1d2 Str damage; cure 1 save."}).poison.profile
    p.name="giant spider Poison"
    local before=RMStore.fingerprint(RMStore.extra().catalog)
    local key,why,dc=gen.registerProfile(rm,p)
    assert(key=="pf1:poison-giant-spider-poison" and not why and dc==21)
    assert(before==RMStore.fingerprint(RMStore.extra().catalog))
    local spec={value="affliction",key=key,dc=dc,delivery="injury"}
    local function deliver(injury)
        links.expose({source=pc,target=pc,context="context",receipt={hit=true,injury=injury},
            route={once="spider",spec=spec}},finish)
    end
    deliver(nil)
    assert(not roll)
    deliver(proof)
    assert(roll.nTarget==21 and rm.getDefinition(key).definition.baseDC==14)
    roll.sResult="success"
    emitFinal("onSavePostResolve",pc,nil,roll)
    assert(not rm.getAfflictions().pending)
    print("Minion standard spider, no DB registration, DC override and verified delivery passed")
    roll=nil
    -- Pass Minion's unscaled recognition through the real host link builder
    -- and RM queue. Delay native installation to separate acceptance from completion.
    local attack={attack={label="Touch"},energyDrain=assert(catalog.energy("Energy drain (1 level, DC 21)"))}
    local route=assert(links.npc(npc,nil,attack))
    assert(#route.links==1)
    local dest=assert(links.nextRoute({route=route},1))
    local held,installed,finished=true,0,0
    EffectManager.isDelayedUpdate=function() return held end
    EffectManager.hasText=function() return false end
    EffectManager.addEffectByTable=function(actor,e)
        assert(actor==pc and e.sSource==npc and e.sName:match("NLVL: 1$"))
        installed=installed+1
        local node=ct..".effects.ad"..installed
        DB.setValue(node,"label","string",e.sName)
        return node
    end
    local function deliverDrain()
        local ticket={source=npc,target=pc,context="context",lease={},route=dest,
            receipt={attackId="unique-swing",hit=true,critical=true},verdict={}}
        links.drain(ticket,function() finished=finished+1 end)
        return ticket
    end
    local ticket=deliverDrain()
    assert(installed==0 and finished==0 and not roll and ticket.lease.exposure)
    held=false
    RMAffliction.pump()
    local result=assert(ticket.verdict.energyDrain)
    assert(result.status=="applied" and installed==2 and finished==1 and not roll)
    for _,id in ipairs(result.levelIds) do
        local level=rm.getAfflictions().cases[id]
        assert(level.dc==21 and level.due-level.applied==14400 and level.source.ct==npc and level.target.ct==ct)
    end
    assert(deliverDrain().verdict.energyDrain.receiptId==result.receiptId and installed==2 and finished==2)
    print("Minion profile through ordered Energy Drain, real delayed RM receipt and idempotent retry passed")
end
