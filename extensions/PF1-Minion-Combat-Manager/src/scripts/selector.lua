-- Input is in planner order. One eligible representative per tactical group.
local function setting(key)
    if OptionsManager and OptionsManager.getOption then return OptionsManager.getOption("MCM_RANDOM"..key) end
end

function settings()
    return {enabled=setting("")=="on",count=tonumber((setting("_X"))) or 3,
        below=tonumber((setting("_Y"))) or 15,prefer=setting("_PREFER")=="on",
        maneuver=tonumber((setting("_Z"))) or 25}
end

function onInit()
    if not Session.IsHost or not OptionsManager or not OptionsManager.registerOptionData then return end
    local function register(key,label,default,max,inc)
        local data={labels="Off|On",values="off|on",default=tostring(default)}
        if max then
            local values={}
            for i=inc==1 and 1 or 0,max,inc do values[#values+1]=tostring(i) end
            data.labels=table.concat(values,"|")
            data.values=data.labels
        end
        OptionsManager.registerOptionData({sKey="MCM_RANDOM"..key,sGroup="Minion Combat Manager - Randomized Tactical Selection",
            sLabel=label,bLocal=false,sType="option_entry_cycler",tCustom=data})
    end
    register("","Enable randomized tactical selection","off")
    register("_X","Maximum ranked choices",3,20,1)
    register("_Y","Maximum score drop (%)",15,100,5)
    register("_PREFER","Prefer combat maneuvers","off")
    register("_Z","Maximum maneuver score drop (%)",25,100,5)
end

function eligible(a)
    return a.valid~=false and a.executable~=false and not a.disabled and not a.provokingShot and
        not (a.special and a.special.disabled) and type(a.score)=="number" and a.score==a.score
end

function choose(ranked,cfg,draw)
    local normal,preferred={},{}
    local best
    local limit=math.max(1,cfg.count or 3)
    for _,a in ipairs(ranked) do
        if eligible(a) then
            best=best or a
            if not cfg.enabled then return best,"disabled",normal,preferred end
            local gap=best.score-a.score
            local function qualifies(value) return gap<=math.abs(best.score)*value/100 end
            if #normal<limit and qualifies(cfg.below or 15) then normal[#normal+1]=a end
            if cfg.prefer and #preferred<limit and a.special and a.special.kind~="Feint"
                and qualifies(cfg.maneuver or 25) then preferred[#preferred+1]=a end
        end
    end
    local pool=#preferred>0 and preferred or normal
    if #pool==0 then return nil,"no eligible option",normal,preferred end
    local why=#preferred>0 and "preferred" or cfg.prefer and "no qualifying maneuver" or "ordinary"
    return pool[#pool==1 and 1 or (draw or math.random)(#pool)],why,normal,preferred
end

function recommend(plan,ranked)
    local cfg=settings()
    local best=ranked[1]
    -- Preserve the utility planner's existing deliberate end-turn cutoff.
    if not best or plan.template.rule==0 and best.score<0 then
        MCMTurn.log(plan.owner,"Selection",best and "End turn, best="..best.score or "No eligible group")
        return
    end
    local selected,why,normal,preferred=choose(ranked,cfg)
    if MCMTurn.debugEnabled() then
        local function list(items)
            local ids={}
            for _,a in ipairs(items) do ids[#ids+1]=a.serial.."@"..a.score end
            return table.concat(ids,",")
        end
        MCMTurn.log(plan.owner,"Selection",why.." best="..best.score.." pool="..list(normal)..
            " preferred="..list(preferred).." selected="..selected.serial)
    end
    if cfg.enabled then plan.recommendation=selected end
    return selected
end
