-- Character policy. Only commitUses and tracker lifecycle hooks write effects.
local ordered=ipairs or function(t) return PF1AutoDamageRecords.ordered(t) end
defaults={attack="-(1+BAB//4)",damage="2*(1+BAB//4)"}

-- Legacy sheets have expressions but no switch. Resolve them without
-- writing during evaluation, even before the character window is opened.
function customFormulas(sheet,key)
    local prefix="pf1ad_combat."..key
    local flag=DB.getValue(sheet,prefix.."custom",-1)
    if flag~=-1 then return flag==1 end
    for kind,standard in pairs(defaults) do
        local value=DB.getValue(sheet,prefix..kind,"")
        if value~="" and value:upper():gsub("%s","")~=standard then return true end
    end
    return false
end

function precision(text)
    local s=(text or ""):lower():gsub("%s","")
    local n,d,b=s:match("^(%d+)d(%d+)(.*)$")
    if not n and s:match("^%d+$") then n,d,b="0","6",s
    elseif not n or b~="" and not b:match("^[+-]%d+$") then return end
    n,d,b=tonumber(n),tonumber(d),tonumber(b) or 0
    if n<=50 and d>=2 and d<=100 and math.abs(b)<=10000 and (n>0 or b>0) then
        return {count=n,sides=d,modifier=b,text=s}
    end
end

-- Restrict native dice math to integer arithmetic. Never evaluate dice.
function formula(text,bab)
    local s=text:upper():gsub("%s",""):gsub("BAB",tostring(bab))
    if #s>100 or s:find("[^%d%+%-%*/()]") or not DiceManager or not DiceManager.evalDiceMathExpression then return end
    local reduced=s:gsub("//","/"):gsub("%d+","n")
    repeat
        local old=reduced
        reduced=reduced:gsub("^([+-])n","n"):gsub("%(([+-])n","(n"):gsub("n[+*/%-]n","n"):gsub("%(n%)","n")
    until reduced==old
    if reduced~="n" then return end
    local ok,v=pcall(DiceManager.evalDiceMathExpression,s)
    if ok and type(v)=="number" and math.abs(v)<=10000 and v%1==0 then return v end
end

local function restoring()
    return PF1CombatRewind and PF1CombatRewind.isRestoring and PF1CombatRewind.isRestoring()
end

local function condition(_,key,check)
    if not check.pf1ad then return false end
    return check.pf1ad[key:lower()]==true
end

local function consume(node)
    if Session.IsHost then EffectManager.handleAddUseEffect({sEffectNode=DB.getPath(node)})
    else EffectManager.notifyAddUse(node) end
end

local function added(actor,node,e)
    if not e or restoring() or not ActorManager.isPC(actor) then return end
    if e.bPF1ADKeep and (e.sName=="POWERATTACK" or e.sName=="DEADLYAIM") then
        DB.setValue(node,"pf1ad_keep","number",1)
    elseif e.bPF1ADSpent and e.sName:match("^PF1ADUSE ") then consume(node) end
end

function onTabletopInit()
    if not PF1AutoDamagePlayer.pf() then return end
    if EffectManager.setConditionalCheck then EffectManager.setConditionalCheck("AD",condition) end
    if not Session.IsHost then return end
    GameManager.addEventFunction("onEffectAdd",added)
    local previous=EffectManager.processEffectDecrementDuration
    if not previous then return end
    -- Renew in place at the native expiry boundary. Ownership lives on
    -- the effect itself so deleting or rewinding it cannot leave a timer.
    EffectManager.processEffectDecrementDuration=function(data)
        local node=data.nodeEffect
        if node and DB.getValue(node,"pf1ad_keep",0)==1 and not restoring() then
            local label=DB.getValue(node,"label","")
            if (label=="POWERATTACK" or label=="DEADLYAIM") and DB.getValue(node,"duration",0)==1 then
                return false
            end
        end
        return previous(data)
    end
end

local function amount(source,target,entry,label,tag,mode,flags,roll)
    local q=EffectQueryManager
    if not q or not q.checkDataBuild then return 0 end
    local check=q.checkDataBuild(source,tag,false,{bIgnoreExpire=true,rTarget=target,tActionTags=roll.tActionTags,
        tFilter=ActionCore.buildEffectFilter({sRange=mode=="melee" and "M" or "R",bOpportunity=flags.aoo})})
    check.tEffectsData={{node=entry,nActive=1,sLabel=label}}
    check.pf1ad=flags
    q.checkDataEffects(check)
    local total=0
    for _,comp in ordered(q.getCheckCompResults(check)) do
        if #(comp.dice or {})==0 then total=total+(comp.mod or 0) end
    end
    return total
end

function configure(input,source,target,sheet,weapon,roll,hit)
    local melee=input.attack.mode=="melee"
    local key=melee and "pa" or "da"
    local feat=melee and "powerAttack" or "deadlyAim"
    if not input.facts[feat] then return end
    local prefix="pf1ad_combat."..key
    local data={attackExtra=0,flat=0,scaled=0,uses={}}
    input.actor.bonuses={[feat]=data}
    local custom=customFormulas(sheet,key)
    for name in pairs(defaults) do
        local expr=custom and DB.getValue(sheet,prefix..name,"") or ""
        if expr~="" then
            data[name]=formula(expr,input.actor.bab)
            if not data[name] then data.invalid=true end
        end
    end
    if hit and roll.sPF1ADExtras then
        local a,b=roll.sPF1ADExtras:match("^([%-0-9]+),([%-0-9]+)$")
        data.flat,data.scaled=tonumber(a) or 0,tonumber(b) or 0
        return
    end
    local ct=ActorManager.getCTNode(source)
    if not ct or not DB.getChildList then return end
    local props=","..DB.getValue(weapon,"properties",""):lower():gsub("%s*,%s*",",")..","
    local flags={own=DB.getValue(ct,"active",0)==1,twohanded=props:find(",two%-handed,")~=nil,
        aoo=roll.bOpportunity or ModifierManager and ModifierManager.getKey and ModifierManager.getKey("ATT_OPP")
            or Input and Input.isShiftPressed and Input.isShiftPressed() or false}
    flags.first=roll.bPF1ADFirst==true
    for _,entry in ordered(DB.getChildList(sheet,prefix.."effects")) do
        local mode=DB.getValue(entry,"apply","")
        local name="PF1ADUSE "..key.." "..DB.getName(entry)
        local counter
        if mode~="" then
            for _,e in ordered(DB.getChildList(ct,"effects")) do
                if DB.getValue(e,"label","")==name then counter=e; break end
            end
        end
        if not counter or DB.getValue(counter,"isactive",0)==1 then
            local label=DB.getValue(entry,"label",""):gsub("{(.-)}",function(expr)
                return tostring(formula(expr,input.actor.bab) or 0)
            end)
            local atk=amount(source,target,entry,label,"ATK",input.attack.mode,flags,roll)
            if roll.sType=="grapple" then atk=atk+amount(source,target,entry,label,"CMB","melee",flags,roll) end
            local dmg=amount(source,target,entry,label,"DMG",input.attack.mode,flags,roll)
            data.attackExtra=data.attackExtra+atk
            local k=DB.getValue(entry,"scale",0)==1 and "scaled" or "flat"
            data[k]=data[k]+dmg
            if mode~="" and (atk~=0 or dmg~=0) then
                data.uses[#data.uses+1]={entry=entry,node=counter,name=name,mode=mode}
            end
        end
    end
end

local function spend(source,uses)
    for _,use in ordered(uses) do
        if use.node then consume(use.node)
        else
            local limited=use.mode=="onceperturn" or use.mode=="onceperround" or use.mode=="twiceperround"
            local ct=ActorManager.getCTNode(source)
            local counter={sName=use.name,sApply=limited and use.mode or "",nDuration=1,
                nInit=DB.getValue(ct,"initresult",0),bSkipAnnounce=true,bPF1ADSpent=true}
            if use.entry and SpellManager and SpellManager.getActionEffectDuration then
                local dice,n=SpellManager.getActionEffectDuration(source,use.entry)
                if #dice>0 then n=DiceManager.evalDice(dice,n) end
                if n>0 then
                    counter.nDuration=n
                    counter.sUnits=DB.getValue(use.entry,"durunit","")
                end
                counter.sExpiration=DB.getValue(use.entry,"expiration","")
                counter.sInitSource=DB.getValue(use.entry,"initsource","")
            end
            EffectManager.addEffectByTable(source,counter)
        end
    end
end

function commitUses(source,data,roll)
    if not data or restoring() or (roll.sType~="attack" and roll.sType~="grapple") or roll.sPF1ADExtras then return end
    roll.sPF1ADExtras=data.flat..","..data.scaled
    spend(source,data.uses)
end

-- Account for the first attack even when the opening weapon does not
-- qualify. No per-actor LAST cache. Rewind restores the native counter.
function opening(source,roll)
    if restoring() or roll.bPF1ADFirst~=nil or not PF1AutoDamagePlayer.pf() then return end
    local sheet=ActorManager.getCreatureNode(source)
    if not sheet or not DB.getChild(sheet,"pf1ad_combat") then return end
    local ct=ActorManager.getCTNode(source)
    if not ct or DB.getValue(ct,"active",0)~=1 then return end
    local track=false
    for _,key in ordered({"pa","da"}) do
        for _,node in ordered(DB.getChildList(sheet,"pf1ad_combat."..key.."effects")) do
            if DB.getValue(node,"label",""):lower():find("ad(first)",1,true) then track=true end
        end
    end
    if not track then return end
    local use={name="PF1ADUSE first",mode="onceperturn"}
    for _,node in ordered(DB.getChildList(ct,"effects")) do
        if DB.getValue(node,"label","")==use.name then use.node=node; break end
    end
    roll.bPF1ADFirst=not use.node or DB.getValue(use.node,"isactive",0)==1
    if roll.bPF1ADFirst then spend(source,{use}) end
end
