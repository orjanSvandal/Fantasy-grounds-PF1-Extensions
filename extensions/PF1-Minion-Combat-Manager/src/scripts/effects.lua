-- Only native non-expiring queries. The live attack and defense handlers
-- also consume effects, so they must never run as a planning probe.
local function context(other,range,opportunity)
    local filter=ActionCore and ActionCore.buildEffectFilter and ActionCore.buildEffectFilter({sRange=range,bOpportunity=opportunity})
        or {range=="R" and "ranged" or "melee","weapon"}
    return {rTarget=other,tFilter=filter,bIgnoreExpire=true}
end

local function addDice(dest,list)
    for _,die in ipairs(list or {}) do dest[#dest+1]=die end
end

local touchIgnore={armor=true,armorenhancement=true,shield=true,shieldenhancement=true,
    natural=true,naturalenhancement=true,naturalsize=true}
local function armor(values,base,touch,flat)
    local total=0
    for k,v in pairs(values) do
        if not (touch and touchIgnore[k] or flat and k=="dodge") then
            local kind=DataCommon and DataCommon.actypes and DataCommon.actypes[k] or k
            local old=base[kind] or 0
            local amount=v.mod
            if old>0 and amount>0 and kind~="dodge" and kind~="size" then amount=math.max(0,amount-old) end
            total=total+amount
        end
    end
    return total
end

local function hasEffects(cache,actor)
    if not ActorEffectManager or not ActorEffectManager.getEffectsData then return true end
    cache.active=cache.active or {}
    if cache.active[actor]==nil then
        local data=ActorEffectManager.getEffectsData(actor,{bIncludeGlobal=true})
        cache.active[actor]=data and next(data)~=nil or false
    end
    return cache.active[actor]
end

local function read(cache,n,t,range)
    local q=EffectManager
    local v={atk=0,cc=0,ac=0,flatAC=0,touchAC=0,cover=0,attackDice={},extra={},immune={},
        denied=t.denied,conceal=t.conceal or 0,noCrit=t.noCrit,noPrecision=t.noPrecision,dr=t.dr,resist=t.resist or {}}
    if not (q and q.getBonusData and q.getCompsDataByTag and n.native and t.native) then
        v.precision=(n.effects or ""):find("precision") or (n.effects or ""):find("sneak")
        return v
    end
    local src,dst=n.native,t.native
    if not hasEffects(cache,src) and not hasEffects(cache,dst) then return v end
    local a,b=context(dst,range,cache.opportunity),context(src,range,cache.opportunity)
    local function condition(actor,name,opt)
        return q.hasCondition(actor,name,opt)
    end
    local function has(tag) return q.hasTextOrTag(dst,tag,b) end
    local function add(actor,tag,opt)
        local dice,mod=q.getBonusDiceMod(actor,tag,opt)
        addDice(v.attackDice,dice)
        v.atk=v.atk+mod
    end
    add(src,"ATK",a)
    add(dst,"@ATK",b)
    v.atk=v.atk-q.getBonusMod(src,"NLVL",a)
    v.crit=q.getMinMod(src,"CRIT",a)
    v.keen=condition(src,"KEEN",a)
    v.cc=q.getBonusMod(src,"CC",a)-q.getBonusMod(dst,"ACCC",b)
    if condition(src,"Dazzled",a) then v.atk=v.atk-1 end
    if condition(src,"Slowed",a) then v.atk=v.atk-1 end
    if condition(src,"Entangled",a) then v.atk=v.atk-2 end
    if condition(src,"Pinned",a) or condition(src,"Grappled",a) then v.atk=v.atk-2; v.boundPenalty=2 end
    if condition(src,"Shaken",a) or condition(src,"Frightened",a) or condition(src,"Panicked",a) then v.atk=v.atk-2 end
    if condition(src,"Sickened",a) then
        v.atk=v.atk-2
        v.extra[1]={modifier=-2,dice={},mult=1}
    end
    if condition(src,"Prone",a) and range=="M" then v.atk=v.atk-4 end
    local stunned=condition(dst,"Stunned",b) or condition(dst,"Cowering",b)
    local blind=condition(dst,"Blinded",b)
    local uncanny=t.uncanny or has("Uncanny Dodge") or has("Improved Uncanny Dodge")
    v.noFlank=t.noFlank or has("Improved Uncanny Dodge")
    local unseen=(condition(src,"Invisible",a) or blind) and not (range=="M" and t.blindFight)
    if unseen then v.atk=v.atk+2 end
    v.denied=stunned or blind or condition(dst,"Pinned",b) or condition(dst,"Running",b)
        or condition(dst,"Climbing",b) or has("@CA") or q.hasTextOrTag(src,"CA",a)
        or (not uncanny and (unseen or condition(dst,"Flat-Footed",b) or condition(dst,"Flatfooted",b)))
    local adjustment=(stunned and -2 or 0)+(blind and -2 or 0)+(condition(dst,"Pinned",b) and -4 or 0)
    if condition(dst,"Prone",b) then adjustment=adjustment+(range=="M" and -4 or 4) end
    local ac=q.getBonusData(dst,"AC",b)
    local existing=t.armor or {}
    local cmd={}
    local ignore={alchemical=true,competence=true,enhancement=true,naturalsize=true,racial=true,resistance=true,size=true,trait=true}
    for k,v in pairs(ac) do if not ignore[k] then cmd[k]=v end end
    v.cmdAC=armor(cmd,existing,true,v.denied)+adjustment
    v.ac=armor(ac,existing,false,false)+adjustment
    v.flatAC=armor(ac,existing,false,true)+adjustment
    v.touchAC=armor(ac,existing,true,v.denied)+adjustment
    v.cover=has("SCOVER") and 8 or has("COVER") and 4 or has("PCOVER") and 2 or 0
    v.conceal=math.min(1,math.max(t.conceal or 0,(q.getMaxMod(dst,"VCONC",b) or 0)/100,
        (q.getMaxMod(src,"@VCONC",a) or 0)/100,
        (has("TCONC") or condition(dst,"Invisible",b) or condition(src,"Blinded",a) or has("Displacement")) and .5
        or (has("CONC") or has("Blur")) and .2 or 0))
    for _,c in ipairs(q.getCompsDataByTag(dst,"IMMUNE",b)) do
        for _,kind in ipairs(c.remainder or {}) do v.immune[kind:lower()]=true end
    end
    v.noPrecision=v.noPrecision or v.immune.precision or v.immune.all
    v.noCrit=v.noCrit or v.immune.critical or v.immune.all
    v.resist={}
    for _,c in ipairs(q.getCompsDataByTag(dst,"RESIST",b)) do
        for _,kind in ipairs(c.remainder or {}) do v.resist[kind]=math.max(v.resist[kind] or 0,c.mod) end
    end
    v.reductions=q.getCompsDataByTag(dst,"DR",b)
    local function damage(actor,tag,opt)
        for k,data in pairs(q.getBonusData(actor,tag,opt)) do
            local precision=k:find("precision")~=nil
            v.precision=v.precision or precision
            v.extra[#v.extra+1]={dmgtype=k,dice=data.dice,modifier=data.mod,precision=precision,critical=k:find("critical")~=nil}
        end
    end
    damage(src,"DMG",a)
    damage(dst,"@DMG",b)
    return v
end

function ability(n,stat,data)
    local score=n[stat]
    if not score or score<=0 or not n.native or not EffectManager or not EffectManager.getBonusMod then return 0 end
    data=data or {bIgnoreExpire=true}
    local key=stat=="strength" and "STR" or stat=="dexterity" and "DEX" or "CHA"
    local base=EffectManager.getMaxMod and EffectManager.getMaxMod(n.native,"B"..key,data) or score
    local mod=EffectManager.getBonusMod(n.native,key,data) or 0
    local c=n.state.conditions
    if key~="CHA" then
        if c.Exhausted then mod=mod-6 elseif c.Fatigued then mod=mod-2 end
        if key=="DEX" then mod=mod-(c.Entangled and 4 or 0)-(c.Grappled and 4 or 0) end
    end
    return math.floor((base+mod)/2)-math.floor(score/2)
end

-- Preview the numeric skill adjustments from ActionSkill.modSkill. The
-- actual check always receives the unmodified skill and situational DC.
function skill(n,name,stat)
    local q=EffectManager
    if not (q and q.getBonusDiceMod and q.hasCondition and n.native) then return 0,{} end
    local data={bIgnoreExpire=true}
    local dice,value=q.getBonusDiceMod(n.native,"SKILL",{bIgnoreExpire=true,tFilter={stat,name}})
    local function has(key) return q.hasCondition(n.native,key,data) end
    if has("Frightened") or has("Panicked") or has("Shaken") then value=value-2 end
    if has("Sickened") then value=value-2 end
    if stat=="dexterity" and has("Blinded") then value=value-4 end
    return value+ability(n,stat,data)-(q.getBonusMod(n.native,"NLVL",data) or 0),dice
end

function snapshot(cache,n,t,profile)
    cache.effects=cache.effects or {}
    local range=profile.type=="ranged" and "R" or "M"
    local key=(n.id or "").."/"..t.id.."/"..range..(cache.opportunity and "/aoo" or "")
    if not cache.effects[key] then
        cache.effects[key]=read(cache,n,t,range)
        cache.effects[key].opportunity=cache.opportunity
    end
    return cache.effects[key]
end
