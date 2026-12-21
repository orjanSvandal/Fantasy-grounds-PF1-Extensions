-- PFRPG only. Resolve BAB once, never from a printed attack modifier.
function inspect(n,bab,feats)
    n.feats=feats:lower()
    if not n.feats:find("power attack",1,true) and not n.feats:find("deadly aim",1,true) then return end
    local pw=PF1StatEffects
    if pw and pw.API_VERSION==1 and pw.evaluateNumber then
        n.power=pw.evaluateNumber("1 + [SOURCE.BAB] // 4",{SOURCE=n.native})
    end
    local base=tonumber(bab:match("[+-]?%d+"))
    if base and base>=1 then n.power=n.power or (1+math.floor(base/4))
    elseif not base or base<1 then n.power=nil end
end

local secondary={wing=true,wings=true,hoof=true,hooves=true,tentacle=true,tentacles=true,["tail slap"]=true}
local two={greatsword=true,greataxe=true,earthbreaker=true,falchion=true,scythe=true,quarterstaff=true,
    greatclub=true,halberd=true,spear=true,["heavy flail"]=true,["earth breaker"]=true,["elven curve blade"]=true}
function multiplier(ref,i)
    local p,a=ref.profiles[i],ref.steps[i].attack
    local label=(a.label or ""):lower()
    if a.touch then return 0 end
    if p.type=="ranged" then return 2 end
    if a.offhand or a.secondary or label:find("off[%s%-]?hand") or label:find("secondary") then return 1 end
    if a.twohanded or label:find("two[%s%-]?hand") then return 3 end
    local ratio=tonumber(ref.steps[i].damage and ref.steps[i].damage.statmult)
    if ratio==1.5 then return 3 end
    if ratio==.5 then return 1 end
    if p.category=="natural" then
        if a.primary then return 2 end
        for _,other in ipairs(ref.profiles) do
            if other.type=="melee" and other.category~="natural" then return 1 end
        end
        if secondary[p.name] then return 1 end
        return 2
    end
    if two[p.name] or (p.category=="reach" and not p.name:find("whip")) then return 3 end
    return 2
end

local labels={melee="Power Attack",ranged="Deadly Aim"}
function alternatives(n,ref)
    local list={{key=""}}
    if not n.power or not EffectManager or not EffectManager.addEffectByTable then return list end
    for _,kind in ipairs({"melee","ranged"}) do
        local name=labels[kind]
        if n.feats:find(name:lower(),1,true) and not n.effects:find(name:lower(),1,true) then
            local lowest
            for i,p in ipairs(ref.profiles) do
                if p.type==kind then lowest=math.min(lowest or 3,multiplier(ref,i)) end
            end
            if lowest and lowest>0 then
                local prior=#list
                for j=1,prior do
                    local f=list[j]
                    local nextChoice={key=f.key=="" and name or f.key.." + "..name,melee=f.melee,ranged=f.ranged}
                    nextChoice[kind]=lowest
                    list[#list+1]=nextChoice
                end
            end
        end
    end
    return list
end

function apply(n,a,ref,index)
    local choice=a.feat
    if not choice or choice.key=="" then return end
    assert(n.power==a.power,"BAB changed")
    if index==1 then
        for _,kind in ipairs({"melee","ranged"}) do
            local scale=choice[kind]
            if scale then
                local name=labels[kind]
                assert(n.feats:find(name:lower(),1,true) and not n.effects:find(name:lower(),1,true),"Feat state changed")
                local text=string.format("%s; ATK: -%d %s; DMG: %d %s",name,n.power,kind,n.power*scale,kind)
                assert(EffectManager.addEffectByTable(n.native,{sName=text,nDuration=1,
                    nInit=DB.getValue(DB.findNode(n.id),"initresult",0),sSource=n.id}),"Could not apply "..name)
            end
        end
    end
    local kind=ref.profiles[index].type
    if not choice[kind] then return end
    if index>1 then assert(n.effects:find(labels[kind]:lower(),1,true),"Offensive feat removed") end
    -- One native effect carries the common bonus through the next turn.
    -- Only the difference between hands is specific to a component.
    local extra=n.power*(multiplier(ref,index)-choice[kind])
    if extra~=0 then
        local clause=ref.steps[index].damage.clauses[1]
        clause.modifier=(clause.modifier or 0)+extra
    end
end
