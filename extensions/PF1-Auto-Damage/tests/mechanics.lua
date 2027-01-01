local root="extensions/PF1-Auto-Damage/"
local api={}
setfenv(assert(loadfile(root.."src/scripts/mechanics.lua")),setmetatable(api,{__index=_G}))()
local f={noPrecision=false,conceal=0,haste=true,represented={haste={attack=1}}}
local input={ruleset="PFRPG",actor={bab=11,requested={powerAttack=true,deadlyAim=true}},
    attack={mode="melee"},facts=f,routine={full=true},geometry={flanking=true,hypothetical=true},
    sneakAttack={requested=true,available=true,dice={count=2,sides=6}},damage={clauses={{dmgtype="piercing"}}}}
for _,row in ipairs({{"greatsword",1.5,1.5,9},{"primary",1,1,6},{"secondary",.5,.5,3},{"offhand",1,.5,3}}) do
    input.attack.role,input.attack.abilityMultiplier,input.attack.powerAttackMultiplier=row[1],row[2],row[3]
    local r=api.evaluate(input)
    assert(r.attack.modifier==-3 and r.damage.modifier==row[4] and r.damage.precision.mult==1)
end
local function eligible() return api.evaluate(input).damage.precision~=nil end
input.geometry.flanking=false
assert(not eligible())
for _,mode in ipairs({"on","next"}) do
    input.sneakAttack.mode=mode
    assert(eligible() and eligible() and api.evaluate(input).mechanics.sneakAttack.mode==mode)
    for _,k in ipairs({"noPrecision","precision","conceal"}) do
        local old=f[k]; f[k]=k=="conceal" and .2 or true; assert(not eligible()); f[k]=old
    end
    input.damage.clauses[2]={dmgtype="Sneak Attack"}
    assert(not eligible())
    input.damage.clauses[2]=nil
    input.attack.mode="ranged"
    assert(not eligible())
    input.geometry.distance=31
    assert(not eligible())
    input.attack.mode,input.geometry.distance="melee",nil
end
f.sneakMode="off"
f.denied=true
assert(not eligible())
f.sneakMode,input.sneakAttack.mode=nil,nil
assert(eligible())
input.attack.mode="ranged"
assert(not eligible() and api.evaluate(input).damage.modifier==6)
input.geometry.distance=30
assert(eligible())
input.geometry.distance=31
assert(not eligible())
input.sneakAttack.maxRange=60
assert(eligible())
for _,k in ipairs({"noPrecision","precision","conceal"}) do
    local old=f[k]; f[k]=k=="conceal" and .2 or true; assert(not eligible()); f[k]=old
end
input.damage.clauses[2]={dice={"d6"}}
assert(not eligible())
input.damage.clauses[2]=nil
assert(#api.evaluateRoutine(input).grants==1)
input.routine.full=false
assert(#api.evaluateRoutine(input).grants==0)
input.attack.mode="melee"
input.attack.powerAttackMultiplier=1.5
EffectManager={hasTextOrTag=function(_,tag,opt) assert(opt.bIgnoreExpire); return tag=="Power Attack" end}
EffectQueryManager={getEffectsDataByTag=function(_,tag,opt)
    assert(opt.bIgnoreExpire)
    return {{nActive=1,sLabel="Power Attack; ATK: -3 melee; DMG: 3 melee"}}
end}
input.facts=api.snapshot({},nil,{mode="melee"})
local r=api.evaluate(input)
assert(r.attack.modifier==0 and r.damage.modifier==6)
assert(input.damage.clauses[1].mult==nil and input.facts.represented.powerAttack.damage==3)
input.ruleset="3.5E"
assert(not api.evaluate(input))
print("Shared mechanics: mixed roles, Double Slice, precision, range, Haste and Minion effects passed")
input.ruleset="PFRPG"
input.actor.requested.powerAttack=false
local off=api.evaluate(input)
assert(off.attack.modifier==3 and off.damage.modifier==-3)
assert(api.abilityAdjustment(-2,1,.5)==0 and api.abilityAdjustment(7,1,1.5,4)==2)
input.actor.requested.powerAttack=true
input.attack.abilityMultiplier=1
input.damage.abilityBonus,input.damage.nativeMultiplier=6,.5
local mixed=api.evaluate(input)
assert(mixed.damage.abilityAdjustment==3 and mixed.damage.modifier==9)
local detached={ruleset="PFRPG",actor={bab=11,requested={deadlyAim=true}},
    attack={mode="ranged",deadlyAimMultiplier=0.75},facts={haste=false}}
assert(api.evaluate(detached).damage.modifier==4)
detached.attack.deadlyAimMultiplier=0
local none=api.evaluate(detached)
assert(none.attack.modifier==0 and none.damage.modifier==0)

-- Exercise the public prediction surface without a private ruleset checkout.
local function forbidden() error("side effect during mechanics evaluation") end
local function query(_,_,opt) assert(opt.bIgnoreExpire); return {} end
EffectManager.hasCondition=function(_,_,opt) assert(opt.bIgnoreExpire); return false end
EffectManager.getCompsDataByTag=query
EffectManager.getBonusData=query
EffectManager.getMaxMod=function(_,_,opt) assert(opt.bIgnoreExpire); return 0 end
ModifierManager={getKey=forbidden}
local function predict(expected)
    for i=1,3 do
        input.facts=api.snapshot({}, {}, {mode="melee",precision=true})
        assert(input.facts.conceal==expected)
        assert(api.evaluate(input) and api.evaluateRoutine(input))
        assert(input.facts.conceal==expected)
    end
end
predict(0)
local keys={DEF_CONC=true,DEF_TCONC=true}
ModifierManager.getRawKey=function(key) return keys[key] end
predict(.5)
keys.DEF_TCONC=nil
predict(.2)
ModifierManager=nil
predict(0)
