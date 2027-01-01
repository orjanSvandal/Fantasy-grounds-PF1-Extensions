-- Conditions are intersected with a monotonically consumed turn ledger.
-- No action restrictions are inferred from the selected intelligence profile.
function condition(a,name,opponent)
    if a.native and EffectManager and EffectManager.hasCondition then
        local data={bIgnoreExpire=true,rTarget=opponent and opponent.native}
        if EffectManager.hasCondition(a.native,name,data) then return true end
        -- Named condition components may also be qualified tags.
        return opponent and EffectManager.hasTag and EffectManager.hasTag(a.native,name:upper(),data) or false
    end
    return (";"..(a.effects or "")..";"):find(";%s*"..name:lower().."%s*;")~=nil
end

-- Targeted and IFT conditions are relative to the acting opponent. Keep
-- this separate from an actor's unconditional movement restrictions.
function maneuverConditions(target,source)
    local values={}
    for _,name in ipairs({"Prone","Blinded","Pinned","Grappled","Flat-Footed","Flatfooted","@CA"}) do
        values[name]=condition(target,name,source)
    end
    return values
end

function state(a,spent)
    spent=spent or {}
    local c={}
    for _,name in ipairs({"Flying","Prone","Staggered","Slowed","Stunned","Dazed","Paralyzed","Unconscious",
        "Dead","Exhausted","Fatigued","Pinned","Grappled","Blinded","Helpless","Cowering","Entangled","Disabled","Nauseated","Squeezing","Flat-footed"}) do
        c[name]=condition(a,name)
    end
    local blocked=a.incapacitated or c.Dead or c.Stunned or c.Dazed or c.Paralyzed or c.Unconscious or c.Helpless or c.Cowering
    local one=c.Staggered or c.Slowed or c.Disabled or a.disabled
    local bound=c.Pinned or c.Grappled
    local available=not blocked and not c.Pinned and not spent.full
    local standard=available and not spent.standard and not (one and spent.move) and not c.Nauseated
    local move=available and not spent.move and not (one and spent.standard)
    local speed=a.speed or 0
    if c.Slowed or c.Entangled or c.Blinded then speed=speed/2 end
    local mobile=not bound and not c.Prone and not spent.step
    return {conditions=c,standard=standard,move=move,full=standard and move and not one,
        swift=available and not spent.swift and not c.Nauseated,free=available and not c.Nauseated,
        speed=speed,remaining=math.max(0,speed-(spent.distance or 0)),
        walk=mobile and (move or standard),step=available and mobile and not spent.walk and speed>5,
        stand=move and c.Prone and not bound,one=one,prone=c.Prone,bound=bound,blocked=blocked,
        charge=mobile and standard and not spent.walk and not spent.move and (one or move) and not c.Entangled and not c.Fatigued and not c.Exhausted and not c.Blinded,
        chargeBudget=one and speed or speed*2,
        react=not blocked and not bound and not c.Nauseated and
            (not c["Flat-footed"] or (a.feats or ""):find("combat reflexes",1,true)~=nil)}
end

function usableBound(ref,i)
    local p=ref.profiles[i]
    return not (ref.steps[i].attack.twohanded or MCMFeats.multiplier(ref,i)==3 and p.category~="natural"
        or p.type=="ranged" and p.category=="projectile")
end

function weapon(st,ref,stand,first,paid)
    if st.blocked or not st.standard then return false end
    for i=first or 1,#ref.profiles do
        local p=ref.profiles[i]
        if i~=paid then
            if st.prone and not stand and p.type=="ranged" and not p.name:find("crossbow") then return false end
            if i~=ref.onlySlot and st.bound and not usableBound(ref,i) and (not first or first==i) then return false end
        end
    end
    return not ref.full or st.full and not stand
end

function legal(st,a)
    if a.special and a.special.cost=="replace" and not MCMWeapons.replaceable(a.attack,a.special.slot) then return false end
    if st.blocked then return false end
    if a.stand and not st.stand then return false end
    if a.movement=="step" and not (st.step or a.stand and st.speed>5) then return false end
    if a.movement=="charge" and (not st.charge or a.stand or a.special or not a.attack or not a.attack.melee
        or a.attack.full and not a.pounce or a.cost<10 or a.cost>st.chargeBudget) then return false end
    if a.movement=="normal" and (not st.walk or a.attack and not st.full) then return false end
    if a.movement=="double" and not (st.walk and st.full) then return false end
    if a.stand and st.one and a.attack then return false end
    return not a.attack or weapon(st,a.attack,a.stand)
end

function cost(st,kind)
    if kind=="standard" then return st.standard end
    if kind=="move" then return st.move end
    if kind=="swift" then return st.swift end
    if kind=="free" then return st.free end
    return kind=="replace" and st.standard or false
end

function options()
    local function on(key) return OptionsManager and OptionsManager.getOption(key)=="on" or false end
    return {noProvoke=on("MCM_NO_PROVOKE"),replace=OptionsManager and OptionsManager.getOption("MCM_REPLACE")~="off" or false,noBackfire=on("MCM_NOBACKFIRE")}
end

function onInit()
    if not Session.IsHost or not OptionsManager or not OptionsManager.registerOptionData then return end
    OptionsManager.registerOptionData({sKey="MCM_NO_PROVOKE",sGroup="Minion Combat Manager - Homebrew",
        sLabel="Combat Maneuvers Never Provoke AoO",bLocal=false,sType="option_entry_cycler",
        tCustom={labels="Off|On",values="off|on",default="off"}})
    for key,label in pairs({MCM_REPLACE="Maneuver and Feint replacements with Finesse CMB",
        MCM_NOBACKFIRE="Ignore special maneuver failure consequences"}) do
        OptionsManager.registerOptionData({sKey=key,sGroup="Minion Combat Manager - Homebrew",sLabel=label,bLocal=false,
            sType="option_entry_cycler",tCustom={labels="Off|On",values="off|on",default=key=="MCM_REPLACE" and "on" or "off"}})
    end
end

function spend(ledger,kind,distance)
    if kind=="charge" then
        ledger.walk,ledger.distance,ledger.charging=true,distance,true
    elseif kind=="normal" or kind=="double" then
        local usedMove=ledger.move
        ledger.move,ledger.walk,ledger.distance=true,true,distance
        if kind=="double" or usedMove then ledger.standard=true end
    elseif kind=="step" then ledger.step=true
    elseif kind=="full" then ledger.full,ledger.standard,ledger.move=true,true,true
    elseif kind~="free" and kind~="replace" then ledger[kind]=true end
end

-- A full attack is a single commitment. Losing full-round availability
-- interrupts its remaining slots, never grants a new standard action.
function remaining(n,ledger,ref,first,paid)
    local st=state(n,ledger)
    if ledger.full then
        st=state(n)
        if not st.full then return false end
    end
    return weapon(st,ref,false,first,paid)
end
