-- Printed CT CMB is a generic total. Do not add BAB, size or the base
-- ability to it a second time. Native attack handlers apply live effects.
local function feat(n,name)
    return (n.feats or ""):find(name,1,true)~=nil
end

local function sizeMod(size)
    size=math.min(4,math.max(-4,size or 0))
    if size==0 then return 0 end
    return (size<0 and -1 or 1)*2^(math.abs(size)-1)
end

function inspect(n,printed)
    local generic=n.cmb
    n.houseBase,n.houseStat=nil,nil
    n.recordedCMB=generic
    n.cmbStat="strength"
    local base=n.str
    if (n.baseSize or 0)<=-2 or feat(n,"agile maneuvers") and n.dex and n.dex>(base or -100) then
        n.cmbStat="dexterity"
        base=n.dex
    end
    local fixed=n.bab and n.bab+sizeMod(n.baseSize)
    if fixed and base and (generic==nil or generic==0 and not printed or
        n.cmbStat=="dexterity" and n.str and generic==fixed+n.str) then
        n.cmb=fixed+base
    end
end

local light={rapier=true,whip=true,dagger=true,kukri=true,kama=true,handaxe=true,
    sickle=true,sap=true,starknife=true,["short sword"]=true,shortsword=true,
    ["light mace"]=true,["light hammer"]=true,["light pick"]=true,
    ["spiked chain"]=true,["elven curve blade"]=true}
local function weapon(n,r,i)
    local atk,p=r.steps[i].attack,r.profiles[i]
    local label=(atk.label or ""):lower()
    local mod=tonumber(atk.enhancement) or tonumber(label:match("^%s*%+(%d+)")) or 0
    if label:find("mwk") or label:find("masterwork") then mod=math.max(1,mod) end
    for name in (n.feats or ""):gmatch("%f[%a]weapon focus%s*%(([^)]+)%)") do
        if MCMWeapons.normalize(name)==p.name then mod=mod+1 end
    end
    local finesse=feat(n,"weapon finesse") and (atk.light or atk.finesse or p.category=="natural" or light[p.name])
    local delta=finesse and n.str and n.dex and math.max(0,n.dex-n.str) or 0
    return mod,delta
end

local function specific(text,tag,name)
    text=(text or ""):lower():gsub("−","-"):gsub("%s+"," ")
    local note=text:match("%f[%a]"..tag.."%s*:?%s*[+-]?%d+%s*(%b())")
    if note then
        return tonumber(note:match("([+-]?%d+)%s+"..name.."%f[%A]") or
            note:match("([+-]?%d+)%s+vs%.?%s+"..name.."%f[%A]") or
            note:match(name.."%s+([+-]?%d+)"))
    end
end

function defense(t,name,legs)
    return specific(t.maneuverText,"cmd",name) or t.cmd+legs
end

-- Cache per actor snapshot, never across a reaction or a turn. Native
-- modAttack applies these deltas itself, so return an unmodified roll base.
local function houseBase(n)
    if n.houseBase then return n.houseBase,n.houseStat end
    local value=n.recordedCMB or n.cmb
    local stat=n.cmbStat or "strength"
    if feat(n,"weapon finesse") and n.bab and n.dex then
        local alt=n.bab+n.dex+sizeMod(n.baseSize)
        if alt+MCMEffects.ability(n,"dexterity")>value+MCMEffects.ability(n,stat) then
            value,stat=alt,"dexterity"
        end
    end
    n.houseBase,n.houseStat=value,stat
    return value,stat
end

function base(n,r,m,rules)
    assert(m.kind~="Feint","Feint requires Bluff")
    local name=m.kind=="Blind" and "dirty trick" or m.kind=="Trip" and "trip" or "grapple"
    local printed=specific(n.maneuverText,"cmb",name)
    local value=printed or n.cmb
    local stat=n.cmbStat or "strength"
    if rules.replace and not printed then
        value,stat=houseBase(n)
    end
    for _,prefix in ipairs({"improved ","greater "}) do
        if not printed and feat(n,prefix..name) then value=value+2 end
    end
    if name=="grapple" and m.kind~="Escape" and m.kind~="Reverse" and not printed and
        (m.grab or n.hasGrab or n.abilities and n.abilities.grab) then value=value+4 end
    if m.cost=="replace" then
        local i=m.slot
        local w,d=weapon(n,r,i)
        local first,fd=weapon(n,r,1)
        local slot=r.steps[i].attack
        -- Remove different weapon bonuses before isolating the slot penalty.
        local penalty=tonumber(slot.iterativePenalty) or math.min(0,
            slot.modifier-r.steps[1].attack.modifier-(w+d-first-fd))
        value=value+penalty
        if not printed and name=="trip" and not rules.replace and not r.onlySlot then
            value=value+w
            if stat=="strength" and d>0 then value=value+d; stat="dexterity" end
        end
    end
    return value+(m.maintain and 5 or 0),stat
end

function modifiers(plan,t,stat)
    local n=plan.npc
    local fx=MCMEffects.snapshot(plan.cache,n,t,{type="melee"})
    local bonus,dc=fx.atk+(fx.boundPenalty or 0),fx.cmdAC or 0
    local dice={}
    for _,die in ipairs(fx.attackDice) do dice[#dice+1]=die end
    local q=EffectManager
    if q and q.getBonusMod then
        local filter=ActionCore and ActionCore.buildEffectFilter and ActionCore.buildEffectFilter({sType="grapple",sRange="M"}) or {"melee"}
        local x={rTarget=t.native,bIgnoreExpire=true,tFilter=filter}
        local y={rTarget=n.native,bIgnoreExpire=true,tFilter=filter}
        local function add(actor,tag,opt)
            if not q.getBonusDiceMod then return q.getBonusMod(actor,tag,opt) or 0 end
            local list,mod=q.getBonusDiceMod(actor,tag,opt)
            for _,die in ipairs(list or {}) do dice[#dice+1]=die end
            return mod or 0
        end
        bonus=bonus+add(n.native,"CMB",x)+add(t.native,"@CMB",y)+MCMEffects.ability(n,stat)
        dc=dc+(q.getBonusMod(t.native,"CMD",y) or 0)-(q.getBonusMod(t.native,"NLVL",y) or 0)
            +MCMEffects.ability(t,"strength",y)+MCMEffects.ability(t,"dexterity",y)
    end
    if n.sizeCategory then bonus=bonus+sizeMod(n.sizeCategory)-sizeMod(n.baseSize) end
    if t.sizeCategory and t.baseSize then dc=dc+sizeMod(t.sizeCategory)-sizeMod(t.baseSize) end
    if n.state.conditions.Squeezing then bonus=bonus-4 end
    if fx.denied and t.ac and t.flat then dc=dc-(t.ac-t.flat) end
    if t.state.conditions.Stunned then dc=dc-4 end
    return {attack=bonus,defense=dc,cover=fx.cover,noFlank=fx.noFlank,dice=dice}
end
