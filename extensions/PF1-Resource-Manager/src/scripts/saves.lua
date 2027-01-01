function tags(p)
    local result={p.kind}
    for _,s in RMStore.ordered(p.tags or {}) do result[#result+1]=StringManager.simplify(s) end
    return result
end

function submit(w)
    local victim=ActorManager.resolveActor(w.target.ct)
    local origin=w.source and ActorManager.resolveActor(w.source.ct)
    local p=w.profile
    local descriptors=tags(p)
    if w.exposure and not w.immediate then
        local comps=EffectManager.getCompsDataByTag(victim,"IMMUNE",
            {rTarget=origin,tActionTags=descriptors,tFilter=descriptors,bFilterAllDesc=true})
        for _,comp in RMStore.ordered(comps) do
            for _,text in RMStore.ordered(comp.remainder or {}) do
                if StringManager.simplify(text)==p.kind then
                    return RMAffliction.resolve(w.request,"immune")
                end
            end
        end
    end
    local roll=ActionSave.getRoll(victim,p.save)
    roll.bSecret=p.secret or false
    roll.nTarget,roll.bVsSave=w.dc,true
    roll.sSource=w.source and w.source.ct or ""
    roll.sPF1RMRequest=w.request
    roll.tActionTags=descriptors
    roll.sSaveDesc=ActionCore.encodeActionText({label=p.name.." "..w.request},"action_savevs_tag")
    roll.sDesc=roll.sDesc.." ["..p.name.."]"
    ActionsManager.actionDirect(victim,"save",{roll},{{origin or victim}})
end

function resolved(victim,origin,roll)
    if not Session.IsHost or not roll or not roll.sPF1RMRequest then return end
    local w=RMStore.extra().pending
    if not w or w.items or w.request~=roll.sPF1RMRequest or w.review then return end
    if ActorManager.getCreatureNodeName(victim)~=w.target.owner then return end
    local result=({success="success",critsuccess="success",failure="failure",critfailure="failure"})[roll.sResult]
    RMAffliction.resolve(w.request,result or "unknown",roll.sResult)
end
function onInit()
    if Session.IsHost then GameManager.addEventFunction("onSavePostResolve",resolved) end
end
