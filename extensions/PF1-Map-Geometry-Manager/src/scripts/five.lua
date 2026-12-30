-- 5E inputs and policy only. ActionAttack owns all live range, feat,
-- effect, advantage cancellation, roll encoding and damage decisions.
function speed(record,pc)
    if pc then return tonumber(DB.getValue(record,"speed.total",nil)) end
    return tonumber(tostring(DB.getValue(record,"speed","")):match("^%s*(%d+)"))
end

local function fromSheet(a,name)
    if not a or not a.pc or not a.record or not DB or not DB.getChildren then return end
    local node
    for _,w in pairs(DB.getChildren(a.record,"weaponlist") or {}) do
        if DB.getValue(w,"name",""):lower()==name:lower() then
            if node then return end
            node=w
        end
    end
    if not node then return end
    local kind=DB.getValue(node,"type",0)
    return {sLabel=name,sRange=(kind==1 or kind==2) and "R" or "M",
        bWeapon=true,properties=DB.getValue(node,"properties","")}
end
local function positive(n)
    n=tonumber(n)
    if n and n>0 and n<math.huge then return n end
end

-- Accept 5E attack actions, rolls or an exact unambiguous sheet weapon.
-- NPC attack text is accepted only with an explicit native attack type.
function weapon(a,input)
    if type(input)=="string" then input=fromSheet(a,input) end
    if type(input)~="table" then return nil,"unknown weapon" end
    local kind=input.sRange or input.range
    if kind~="M" and kind~="R" then return nil,"unknown attack type" end
    local text=type(input.properties)=="string" and input.properties:lower():gsub(",","") or ""
    local w={name=input.sLabel or input.label or input.name,spell=input.bSpell==true or input.spell==true,
        weapon=input.bWeapon==true or input.weapon==true,sRange=kind,type=kind=="R" and "ranged" or "melee"}
    if kind=="M" then
        w.reach=positive(input.reach) or positive(text:match("%f[%a]reach%s+(%d+)"))
        if not w.reach and a then
            w.reach=a.effective
            if w.weapon and text:match("%f[%a]reach%f[%A]") then w.reach=w.reach+5 end
        end
        return w
    end
    local normal,long=text:match("%f[%a]range%s+(%d+)%s*/%s*(%d+)")
    w.normal=positive(input.nRange or input.normal) or positive(normal or text:match("%f[%a]range%s+(%d+)"))
    if not w.normal then return nil,"unknown normal range" end
    w.long=math.max(w.normal,positive(input.nRangeLong or input.long) or positive(long) or w.normal)
    return w
end

-- Never ask the effect system to consume/test an effect in a planning query.
-- Only use native record predicates. Unknown editions get no inferred feat.
local function feat(a,method,key)
    local check=ActorManager5E and ActorManager5E[method]
    if not check or not CharManager or not CharManager[key] then return false end
    local ok,has=pcall(function() return check(ActorManager.resolveActor(a.id),CharManager[key]) end)
    return ok and has
end
function range(a,b,input,opt)
    if not a or not b or a==b or a.map~=b.map or type(opt)~="table" then return nil,"invalid ranged attack" end
    local m=MGRegistry.maps[a.map]
    local from,to=MGEligibility.position(a,opt.position,m),MGEligibility.position(b,opt.targetPosition,m)
    if not from or not to then return nil,"invalid position" end
    local w,why=weapon(a,input)
    if not w or w.sRange~="R" then return nil,why or "expected ranged attack" end
    local d,source=MGGrid.rangedDistance(m,a,b,from,to)
    return bands(a,w,d,source)
end
function bands(a,w,d,source)
    local normal=w.normal
    if w.spell then
        if feat(a,"hasFeat2024","FEAT_SPELL_SNIPER") then
            if normal>=10 then normal=normal+60 end
        elseif feat(a,"hasFeat2014","FEAT_SPELL_SNIPER") then normal=normal*2 end
    elseif w.weapon and w.long>normal and feat(a,"hasFeat","FEAT_SHARPSHOOTER") then normal=w.long end
    local maximum=math.max(normal,w.long)
    return {weapon=w,distance=d,distanceSource=source,normalRange=normal,maxRange=maximum,
        inRange=d<=maximum,longRange=d>normal and d<=maximum,disadvantage=d>normal and d<=maximum}
end

function describe(r)
    if not r or r.sType~="attack" or r.sMGApplied or not r.sDesc then return end
    if r.sRange~="R" and r.sRange~="M" then return end
    return {type=r.sRange=="M" and "melee" or "ranged",
        properties={spell=r.bSpell==true,weapon=r.bWeapon==true,label=r.sLabel}}
end
-- Grid convention. One or two blocked corners grant half cover,
-- three or four grant three-quarters when an opening still exists.
function cover(clear,n)
    if clear*4<=n then return "threeQuarters",5 end
    return "half",2
end
local keys={half="DEF_COVER",threeQuarters="DEF_SCOVER"}
function decision(a,b,attack,cover,flank)
    if not cover and not flank then return end
    local r=MGEligibility.evaluate(a.id,b.id,attack)
    if not r then return end
    local e=r.effective
    if cover and e.cover=="total" then
        Comm.addChatMessage({font="systemfont",text="[MG] Total cover. Attack continues."})
    end
    return {key=cover and keys[e.cover] or nil,advantage=flank and e.flanking or false}
end
