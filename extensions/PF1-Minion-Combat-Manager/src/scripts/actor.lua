function hostile(node)
    return Session.IsHost and node and DB.getValue(node,"friendfoe","")=="foe"
        and ActorManager.isRecordType(node,"npc") and not ActorManager.isPC(node)
end

function identity(node)
    local _,source=DB.getValue(node,"sourcelink","","")
    local name=DB.getValue(node,"name","")
    local base=CombatManager.stripCreatureNumber and CombatManager.stripCreatureNumber(name) or name:gsub("%s+%d+%s*$","")
    return source or "",base:lower()
end

function identical(a,b)
    local x,n=identity(a)
    local y,m=identity(b)
    if x~="" and y~="" then return x==y end
    return n~="" and n==m
end

local function field(node,key)
    local value=DB.getValue(node,key,"")
    if value~="" then return tostring(value) end
    local path=identity(node)
    local source=path~="" and DB.findNode(path)
    return source and tostring(DB.getValue(source,key,"")) or ""
end

function caster(node)
    local path=identity(node)
    local source=path~="" and DB.findNode(path)
    if #DB.getChildList(node,"spellclasslist")>0 or (source and #DB.getChildList(source,"spellclasslist")>0) then return true end
    local text=(field(node,"specialattacks").." "..field(node,"specialqualities").." "..field(node,"text")):lower()
    return text:find("spell[%s%-]like")~=nil or text:find("spellcasting")~=nil
        or text:find("spells known")~=nil or text:find("spells prepared")~=nil or field(node,"spells")~="" or field(node,"spelllike")~=""
end

function canAct(node)
    if not hostile(node) or DB.getValue(node,"hp",0)<=0 then return false end
    local h=ActorHealthManager
    local status=h.getHealthStatus(node)
    if h.isDyingOrDeadStatus(status) or status==h.STATUS_UNCONSCIOUS or status==h.STATUS_DISABLED then return false end
    if EffectManager and EffectManager.hasCondition then
        local actor=ActorManager.resolveActor(node)
        for _,condition in ipairs({"Dead","Unconscious","Paralyzed","Stunned"}) do
            if EffectManager.hasCondition(actor,condition) then return false end
        end
    end
    return true
end

function opponent(id,map)
    local node=DB.findNode(id)
    if not node or DB.getValue(node,"friendfoe","")~="friend" or ActorHealthManager.isDyingOrDead(node) then return end
    if not ActorManager.isPC(node) and not ActorManager.isRecordType(node,"npc") then return end
    local a=PF1MapGeometry.getActor(id)
    if a and a.map==map and a.token then return a end
end

-- Only use explicit increment information belonging to this component.
local function ranged(line,attack)
    local text=line:sub(attack.startpos,attack.endpos-1):lower()
    local tail=line:sub(attack.endpos):lower()
    text=text.." "..(tail:match("^%s*[,;]?%s*(range[%w%s%.:]+)") or "")
    local explicit=text:match("range%s+increment%s*:?%s*(%d+)%s*ft")
    local increment=tonumber(explicit or text:match("range%s*:?%s*(%d+)%s*ft"))
    if increment and increment>0 then
        local count=explicit and (text:find("thrown") and 5 or (text:find("projectile") and 10)) or 1
        return {id="attack",type="ranged",increment=increment,increments=count}
    end
end

local function entries(npc,node)
    local rows=DB.getChildList(node,"attacks")
    table.sort(rows,function(a,b) return DB.getPath(a)<DB.getPath(b) end)
    for i,row in ipairs(rows) do
        local line=DB.getValue(row,"value","")
        local full=i==2 or (i==1 and field(node,"atk")=="" and field(node,"fullatk")~="")
        if i<=2 and line~="" then
            for k,choice in ipairs(PF1AutoDamageRecords.npcChoices(npc.native,line)) do
                local first=choice.steps[1].attack
                local melee=first.range=="M"
                local uniform=true
                for _,step in ipairs(choice.steps) do
                    if step.attack.range~=first.range then uniform=false end
                    -- The native parser can consume a pre-damage range as the attack bonus.
                    if step.attack.range=="M" and step.attack.label:lower():find("%f[%a]ranged%f[%A]") then
                        uniform=false
                    end
                end
                local profile
                if melee and npc.reach and npc.reach>0 then
                    profile={id="attack",type="melee",min=npc.minimum,max=npc.reach}
                elseif first.range=="R" then profile=ranged(line,first) end
                local ref={key=DB.getPath(row).."/"..k,line=line,label=choice.label,steps=choice.steps,
                    full=full,melee=melee,profile=profile}
                npc.entries[#npc.entries+1]=ref
                if profile and uniform and ((full and melee) or (not full and #choice.steps==1)) then
                    if melee then npc.melee=true end
                    npc.attacks[#npc.attacks+1]=ref
                end
            end
        end
    end
end

function read(id)
    local node=DB.findNode(id)
    assert(canAct(node),"NPC unavailable or unable to act")
    local a,why=PF1MapGeometry.getActor(id)
    assert(a and a.map and a.token,why or "Missing token or map")
    local speed=field(node,"speed"):lower():match("^%s*(%d+)%s*ft") or field(node,"speed"):match("^%s*(%d+)%s*$")
    local npc={id=id,name=DB.getValue(node,"name",""),source=identity(node),native=ActorManager.resolveActor(node),
        map=a.map,x=a.x,y=a.y,size=a.size,token=a.token,faction=a.faction,reach=a.effective,minimum=a.minimum,
        speed=tonumber(speed),health=ActorHealthManager.getHealthStatus(node),caster=caster(node),entries={},attacks={}}
    entries(npc,node)
    return npc
end
