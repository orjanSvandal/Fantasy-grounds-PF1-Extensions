-- Run inside the real RM module harness after the affliction fixtures.
local rm=PF1ResourceManager
local function ok(r) assert(r.ok,r.reason); return r end
local function search(...) return ok(rm.searchDefinitions(...)) end
local function get(key) return ok(rm.getDefinition("pf1:"..key)).definition end
local wyvern="pf1:poison-wyvern-poison"
assert(rm.hasCapability("catalogSearch"))
Session.IsHost=false
assert(not rm.searchDefinitions("").ok and not rm.getDefinition("oil").ok and not rm.getReference(wyvern).ok)
assert(not rm.listDefinitions().ok and not rm.matchDefinition({}).ok)
Session.IsHost=true
assert(search("custom oil").total>0 and search("example").total>=5)
if not DataCommon.isPFRPG() then
    assert(search("standard").total==0 and not rm.getDefinition(wyvern).ok)
    return
end
local original=RMStore.fingerprint(RMStore.extra())
local start=os.clock()
local visited,n,manual={},0,0
local prior=ActionCore.isCondition
local valid={}
for k in ("blinded confused dazed deafened nauseated paralyzed shaken sickened slowed stunned unconscious"):gmatch("%a+") do valid[k]=true end
ActionCore.isCondition=function(name) return valid[name] end
local defs=ok(rm.listDefinitions()).definitions
for offset=0,648,47 do
    local page=search("standard",offset,47)
    assert(page.total==649 and #page.rows<=47)
    for _,item in ipairs(page.rows) do
        assert(not visited[item.key] and item.origin=="standard")
        visited[item.key]=true
        n=n+1
        local detail=ok(rm.getReference(item.key))
        assert(detail.reference.source and detail.reference.effect)
        if item.manual then
            manual=manual+1
            assert(not defs[item.key] and not detail.definition and not rm.getDefinition(item.key).ok)
        else
            local p=assert(defs[item.key])
            assert(p.key==item.key and p.baseDC>0 and p.cure and p.frequency and next(p.effects))
            -- This guard is reached only after the engine validates the whole schema.
            local check=rm.exposeAffliction({key=item.key,actionId="validate",verified=false})
            assert(not check.ok and check.reason:find("Delivery must be verified"),item.key.." "..tostring(check.reason))
        end
    end
end
ActionCore.isCondition=prior
assert(n==649 and manual==317 and search("standard poison").total==527)
assert(search("standard disease").total==122 and search("variant Bloodroot").total==2)
assert(search("liquid leprosy manual").total==1 and search("liquid leprosy automated").total==0)
assert(search("standard injury dire rat").rows[1].key=="pf1:disease-filth-fever")
assert(search("standard injury dire rat").rows[1].creature.baseDC==11)
assert(not search("standard filth fever").rows[1].creature)
assert(search("standard",0,4000).rows[101]==nil)
local p=get("poison-wyvern-poison")
assert(p.baseDC==17 and p.checks==6 and p.cure.consecutive and p.effects.failure[1].amount=="1d4")
p.name,p.baseDC="Mythic Wyvern Poison",23
local m=ok(rm.matchDefinition(p))
assert(m.key==wyvern and m.overrides.baseDC==23)
p.effects.failure[1].amount="1d8"
assert(not rm.matchDefinition(p).ok)
defs[wyvern].effects.failure[1].amount=100
assert(get("poison-wyvern-poison").effects.failure[1].amount=="1d4")
assert(not rm.defineAffliction(p).ok)
local manualKey="pf1:poison-liquid-leprosy"
assert(rm.getReference(manualKey).reference.special:find("distinct"))
assert(not rm.exposeAffliction({key=manualKey,verified=true,actionId="manual"}).ok)
assert(not rm.listDefinitions(true).definitions[wyvern])
local elapsed=os.clock()-start
start=os.clock()
for i=1,200 do assert(search("standard automated poison injury wyvern").total>0) end
local seconds=os.clock()-start
assert(seconds<5 and original==RMStore.fingerprint(RMStore.extra()))
print(string.format("Catalog: %d validated in %.3fs, 200 filtered searches in %.3fs",n,elapsed,seconds))
-- Imported campaigns may have used a future built-in key before it was reserved.
local custom=RMStore.extra().catalog
custom[wyvern]=RMStore.copy(custom.oil)
custom[wyvern].key=wyvern
assert(rm.getDefinition(wyvern).definition.name=="Oil" and rm.getReference(wyvern).origin=="custom")
p.effects.failure[1].amount="1d4"
assert(search("standard mythic wyvern").total==0 and not rm.matchDefinition(p).ok)
custom[wyvern]=nil
