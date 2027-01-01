-- Original examples written for this extension. No third-party rules text or data.
local entries={
    {key="rm:rustthorn",name="Rustthorn Oil",kind="poison",method="injury",baseDC=13,checks=4,
        cure={successes=1},effects={failure={{kind="abilityDamage",ability="CON",amount=1}}}},
    {key="rm:glassfang",name="Glassfang Venom",kind="poison",method="injury",baseDC=17,checks=6,
        cure={successes=2,consecutive=true},effects={failure={{kind="abilityDamage",ability="STR",amount="1d4"}}}},
    {key="rm:marsh",name="Marsh Chills",kind="disease",method="injury",baseDC=12,
        onset={amount="1d3",unit="day"},frequency={amount=1,unit="day"},cure={successes=2,consecutive=true},
        effects={failure={{kind="abilityDamage",ability="DEX",amount="1d3"},{kind="abilityDamage",ability="CON",amount="1d3"}}}},
    {key="rm:dusk",name="Dusk Pollen",kind="poison",method="inhaled",baseDC=14,checks=2,
        cure={successes=1},effects={initial={{kind="abilityDamage",ability="CON",amount=1}},
            secondary={{kind="condition",name="Unconscious",duration={amount="1d3",unit="hour"}}}}},
    {key="rm:ash",name="Ash Vow",kind="curse",save="will",baseDC=15,frequency={amount=1,unit="day"},
        effects={initial={{kind="abilityDrain",ability="STR",amount=1}},
            secondary={{kind="abilityPenalty",ability="STR",amount=2,duration={amount=1,unit="hour"}}}}}
}

-- The book is host-only, immutable and independent of the campaign ledger.
-- Each reference points at one interned mechanical body. Copy only on return.
local byKey,ordered,byName
local function normalize(text)
    return (text:lower():gsub("[^%w]+"," "):gsub("^ ",""):gsub(" $",""))
end
local function indexRow(ref,profile,origin)
    local manual=origin=="standard" and ref.manual or nil
    local automatic=manual and "manual" or "automated"
    local label=ref.name
    if origin=="standard" and ref.variant then
        local level=ref.key:match("%-level%-(%d+)$")
        local suffix=level and "level "..level or ref.key:match("%-ue$") and "UE"
            or ref.name=="Serpent Emperor Poison" and ref.aliases
            or ref.source:match("^[^|,]+")
        label=label.." ("..suffix..")"
    end
    local summary={key=ref.key,name=ref.name,kind=ref.kind,method=ref.method,origin=origin,
        label=label,manual=manual,baseDC=profile and profile.baseDC,variant=ref.variant}
    local index=normalize(table.concat({ref.name,ref.kind,ref.method or "",origin,automatic,
        origin=="standard" and ref.variant and "variant" or "",origin=="standard" and ref.aliases or "",
        origin=="standard" and ref.source or "",ref.key}," "))
    return {ref=ref,profile=profile,index=index,summary=summary}
end
local function less(a,b)
    local x,y=a.ref.name:lower(),b.ref.name:lower()
    if x==y then return a.ref.key<b.ref.key end
    return x<y
end
local function alias(name,row)
    local key=normalize(name)
    byName[key]=byName[key] or {}
    byName[key][row.ref.key]=row
end
local function init()
    if byKey then return end
    byKey,ordered,byName={},{},{}
    local function add(row)
        byKey[row.ref.key]=row
        ordered[#ordered+1]=row
    end
    for _,example in RMStore.ordered(entries) do
        example.save=example.save or "fortitude"
        add(indexRow(example,example,"example"))
    end
    if DataCommon.isPFRPG() then
        local bodies,refs=RMStandard.loadData()
        for _,ref in RMStore.ordered(refs) do
            local body=bodies[ref.body]
            ref.body=nil
            local p
            if not ref.manual then
                p={key=ref.key,name=ref.name,kind=ref.kind,method=ref.method}
                for k,v in pairs(body) do p[k]=v end
            else
                ref.partial=body
            end
            local row=indexRow(ref,p,"standard")
            if ref.creatures then
                row.creatures={}
                for _,source in RMStore.ordered(ref.creatures) do
                    local name=normalize(source.name):gsub(" "..ref.kind.."$","")
                    row.creatures[name]=source
                end
            end
            add(row)
            if p then
                alias(ref.name,row)
                for name in (ref.aliases or ""):gmatch("[^|]+") do
                    alias(name:gsub("=%d+$",""),row)
                end
            end
        end
    end
    table.sort(ordered,less)
end
function contains(key)
    init()
    return byKey[key]~=nil
end
function get(key)
    init()
    local row=byKey[key]
    if row then return RMStore.copy(row.profile) end
end
function reference(key,custom)
    init()
    local row=custom[key] and indexRow(custom[key],custom[key],"custom") or byKey[key]
    if not row then return {ok=false,reason="Unknown definition"} end
    return {ok=true,origin=row.summary.origin,reference=RMStore.copy(row.ref),definition=RMStore.copy(row.profile)}
end
function list()
    init()
    local result={}
    for key,row in pairs(byKey) do
        if row.profile then result[key]=RMStore.copy(row.profile) end
    end
    return result
end
-- Only these three fields are suitable for the Action Links chooser.
function choices(custom)
    init()
    local result={}
    for key,row in pairs(byKey) do
        if row.profile and not custom[key] then
            result[key]={name=row.summary.label,kind=row.ref.kind,method=row.ref.method}
        end
    end
    for key,p in pairs(custom) do result[key]={name=p.name,kind=p.kind,method=p.method} end
    return result
end
function search(query,offset,limit,custom)
    init()
    local tokens,results={},{}
    for token in normalize(query or ""):gmatch("%S+") do tokens[#tokens+1]=token end
    local words={}
    local qualifiers={standard=true,manual=true,automated=true,variant=true,poison=true,disease=true,
        contact=true,injury=true,ingested=true,inhaled=true}
    for i=1,#tokens do
        if not qualifiers[tokens[i]] then words[#words+1]=tokens[i] end
    end
    local creature=table.concat(words," ")
    local function consider(row)
        for i=1,#tokens do
            local token=tokens[i]
            local r=row.summary
            if token=="custom" or token=="standard" or token=="example" then
                if token~=r.origin then return end
            elseif token=="poison" or token=="disease" then
                if token~=r.kind then return end
            elseif token=="manual" or token=="automated" then
                if token~=(r.manual and "manual" or "automated") then return end
            elseif token=="variant" then
                if not r.variant then return end
            elseif not row.index:find(token,1,true) then return end
        end
        results[#results+1]=row
    end
    for i=1,#ordered do
        local row=ordered[i]
        if not custom[row.ref.key] then consider(row) end
    end
    if next(custom) then
        local extra={}
        for _,p in pairs(custom) do extra[#extra+1]=indexRow(p,p,"custom") end
        table.sort(extra,less)
        for i=1,#extra do consider(extra[i]) end
    end
    local page={}
    offset=math.max(0,math.floor(offset or 0))
    limit=math.max(1,math.min(100,math.floor(limit or 30)))
    for i=offset+1,math.min(#results,offset+limit) do
        local row=results[i]
        local item=RMStore.copy(row.summary)
        if row.creatures then item.creature=RMStore.copy(row.creatures[creature]) end
        page[#page+1]=item
    end
    return {ok=true,total=#results,offset=offset,rows=page}
end

-- A DC override is safe only when the named delivery, schedule, cure and
-- ordered consequences agree. Never match on a shared stat line alone.
local function mechanics(profile)
    local p=RMStore.copy(profile)
    p.name,p.key,p.baseDC,p.revision=nil,nil,nil,nil
    p.save=p.save or "fortitude"
    p.frequency=p.frequency or {amount=1}
    p.frequency.unit=p.frequency.unit or "round"
    if p.onset then p.onset.unit=p.onset.unit or "round" end
    if p.cure and (p.cure.successes==1 or not p.cure.consecutive) then p.cure.consecutive=nil end
    return RMStore.fingerprint(p)
end
function match(profile,custom)
    init()
    local dc=profile.baseDC
    assert(type(dc)=="number" and dc>=1 and dc<=1e9 and dc%1==0,"Invalid DC")
    local candidates=byName[normalize(profile.name)]
    if candidates then
        local signature,found=mechanics(profile)
        for key,row in pairs(candidates) do
            if not custom[key] and mechanics(row.profile)==signature then
                if found then return {ok=false,reason="Ambiguous profile"} end
                found=key
            end
        end
        if found then return {ok=true,key=found,overrides={baseDC=dc}} end
    end
    return {ok=false,reason="No equivalent standard profile"}
end
