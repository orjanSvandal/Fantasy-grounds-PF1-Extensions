-- The picker is shared. Only the host resolves event actors and runs queries.
function hasPowerWords()
    if not PF1StatEffects then return false end
    return PF1StatEffects.API_VERSION==1
        and type(PF1StatEffects.evaluateCondition)=="function"
end

local function powerWords(c,actors,e,r)
    if not hasPowerWords() then return nil,"Power Words API v1 unavailable" end
    local text=(c.value or ""):lower()
    if text:find('_mount',1,true) or text:find('_rider',1,true) then TRSpace.addRoles(actors,r,e) end
    return PF1StatEffects.evaluateCondition(c.value,actors)
end

-- CoreRPG treats an unknown negated predicate (or a missing IFT actor)
-- as a match. Validate every branch before allowing native short-circuiting.
local function validateAtom(atom,actor,other)
    local q=EffectQueryManager
    local tag,arg=q.checkConditionParse(atom)
    local fn=q.getConditionalCheck(tag)
    if not fn or arg=="" then return "Unknown or incomplete native predicate: "..atom end
    local common=ActorCommonManager
    local parse
    if fn==common.isCreatureTypeDnD then parse=common.internalGetCreatureTypeDnDParam
    elseif fn==common.isCreatureSizeDnD then parse=common.internalIsCreatureSizeDnDParam
    elseif fn==common.isCreatureAlignmentDnD then parse=common.internalGetCreatureAlignmentDnDParam end
    if fn==q.onConditionCheck or fn==q.onStatusCheck then
        if not SetManager.contains(q.getConditionalCheckDescriptors(tag) or {},arg:lower()) then
            return "Unknown native descriptor: "..arg
        end
    elseif parse then
        for _,part in TRSpace.ordered(StringManager.splitByPattern(arg,",",true,true)) do
            if not next(parse(part) or {}) then return "Unknown native parameter: "..part end
        end
    elseif fn==q.onFactionCheck then
        local rel=arg:lower()
        if not other and (rel=="self" or rel=="notself" or rel=="ally" or rel=="enemy") then
            return "Missing opposing actor for "..atom
        end
    elseif fn==q.onRangeCheck then
        local parts=StringManager.splitByPattern(arg,",",true)
        if not (parts[1] or ""):match("^[<>]?=?%d+$") then return "Invalid native range: "..arg end
        if #parts==1 then
            if not other or not ActorManager.getDistanceBetween(actor,other) then
                return "Native range needs an opposing actor and measurable distance"
            end
        elseif not ActorManager.getToken(actor) then
            return "Native range needs an actor token"
        end
    elseif fn==q.onNameCheck and not ActorManager.getCTNode(actor) then
        return "Native name test needs a Combat Tracker entry"
    end
end

local function native(c,actors,e,r)
    local who=c.who or "owner"
    local actor,other
    if who=="owner" then
        actor,other=actors.OWNER,actors.SOURCE
        if not other or ActorManager.isEqual(actor,other) then other=actors.TARGET end
    elseif who=="source" then actor,other=actors.SOURCE,actors.TARGET
    elseif who=="target" then actor,other=actors.TARGET,actors.SOURCE
    elseif TRSpace.roleBase(who) then
        local path,reason=TRSpace.resolveRole(who,r,e)
        if not path then return nil,reason end
        actor,other=ActorManager.resolveActor(path),actors[TRSpace.roleBase(who):upper()]
    else return nil,"Invalid native subject" end
    if not actor then return nil,"Missing "..who.." actor" end
    if not EffectQueryManager or not EffectQueryManager.checkConditionalProcess then
        return nil,"Native conditional queries unavailable"
    end

    -- The native query needs a real node for its exclusion list. The owner
    -- record cannot alias an effect, so no effect is created or excluded.
    local data={node=ActorManager.getCreatureNode(actors.OWNER)}
    local check={rActor=actor,rTarget=other,bIgnoreExpire=true,tEffectsIgnore={},
        tActionTags=e.metadata and e.metadata.tActionTags}
    local clauses=EffectManager.parseEffect(c.value)
    if #clauses==0 then return nil,"Empty native condition" end
    local pass=true
    for _,text in TRSpace.ordered(clauses) do
        if not text:match("^@?%w+:") then text="IF: "..text end
        local kind,body=text:match("^(IFT?):%s*(.*)$")
        if not kind or body=="" or DiceManager.isDiceString(body:match("^([%.%w%+%-]+)")) then
            return nil,"Expected IF or IFT with predicates only: "..text
        end
        local tested,opponent=actor,other
        if kind=="IFT" then
            if not other then return nil,"Missing opposing actor for IFT" end
            tested,opponent=other,actor
        end
        local comp=EffectManager.parseEffectCompSimple(text)
        if #comp.remainder==0 then return nil,"Empty native predicate" end
        for _,phrase in TRSpace.ordered(StringManager.splitByPattern(table.concat(comp.remainder," OR "),"%s+OR%s+",true,true)) do
            for _,atom in TRSpace.ordered(StringManager.splitByPattern(phrase,"%s+AND%s+",true,true)) do
                local err=validateAtom(atom,tested,opponent)
                if err then return nil,err end
            end
        end
        check.tCondData=nil
        EffectQueryManager.checkConditionalProcess(comp,data,check)
        local result=check.tCondData and check.tCondData[1]
        if not result or type(result.bCurrent)~="boolean" then return nil,"No native result for "..text end
        if not result.bCurrent then pass=false end
    end
    return pass
end

local function evaluate(fn,c,r,e)
    if not Session.IsHost then return nil,"Host evaluation required" end
    if type(c.value)~="string" or not c.value:find("%S") then return nil,"Enter a condition" end
    local function resolve(path)
        if path and path~="" then return ActorManager.resolveActor(path) end
    end
    local actors={OWNER=resolve(r.owner),SOURCE=resolve(e.source),TARGET=resolve(e.target)}
    if not actors.OWNER then return nil,"Missing owner actor" end
    if e.source and not actors.SOURCE then return nil,"Missing source actor" end
    if e.target and not actors.TARGET then return nil,"Missing target actor" end
    return fn(c,actors,e,r)
end

local function guarded(fn)
    return function(c,r,e)
        local ok,pass,why=pcall(evaluate,fn,c,r,e)
        if not ok then return nil,tostring(pass) end
        if type(pass)~="boolean" then return nil,why or "No condition result" end
        return pass
    end
end

function register(api)
    api.registerCondition("native",{label="Native Condition",test=guarded(native),reportErrors=true})
    api.registerCondition("powerwords",{label="Power Words Condition",test=guarded(powerWords),
        available=hasPowerWords,reportErrors=true})
end
