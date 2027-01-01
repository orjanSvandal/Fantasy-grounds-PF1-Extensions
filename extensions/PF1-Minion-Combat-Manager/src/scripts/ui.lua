local config,selection,control,editor
local function open(name)
    assert(Session.IsHost)
    return assert(Interface.openWindow("mcm_"..name,""),"Cannot open "..name)
end

local function closeEditor()
    if editor then
        local w=editor.window
        editor=nil
        w.close()
    end
end

local function populate(control,t)
    local names=MCMTemplates.names()
    local index
    for i,name in ipairs(names) do if name==t.name then index=i end end
    -- A remembered snapshot can outlive the custom preset it came from.
    if not index then index=#names+1; names[index]=t.name end
    control.setItems(names)
    control.setDefaultIndex(index)
    control.setIndex(index)
    control.refreshDisplay()
end

-- Close the native windows, retaining only uncommitted control choices.
function detachConfig()
    local c=config
    if not c then return end
    local saved={id=c.id,warn=c.warn,initial=c.initial,template=c.template,
        remember=c.window.remember.getValue(),group=c.window.group.getValue()}
    closeConfig()
    return saved
end

function restoreConfig(saved)
    local node=DB.findNode(saved.id)
    if not MCMActor.hostile(node) or saved.initial and node~=CombatManager.getActiveCT() then return end
    configure(node,saved.warn,saved.initial,saved.template)
    config.window.remember.setValue(saved.remember)
    config.window.group.setValue(saved.group)
end

function closeConfig()
    closeEditor()
    if config then config.window.close(); config=nil end
end

function configure(node,warn,initial,template)
    closeConfig()
    local w=open("config")
    config={window=w,id=DB.getPath(node),warn=warn,initial=initial}
    if w.fresh then w.fresh.setVisible(MCMTurn.canRefresh(config.id) or false) end
    config.npc={id=config.id,intelligence=MCMActor.intelligence(node)}
    config.template=template
    config.initialTemplate=MCMTemplates.resolve(config.npc)
    populate(w.tactics,template or config.initialTemplate)
    local mode=MCMTurn.mode(node)
    w.heading.setValue(DB.getValue(node,"name","").."   /   "..(mode~="" and mode or "Unconfigured"))
    w.remember.setValue(DB.getValue(node,"mcm.mode","")~="" and 1 or 0)
    w.warning.setValue(warn and "This NPC has spellcasting abilities. Automatic spellcasting is not currently supported."
        or (initial and "Choose control for this turn." or "Changes take effect next turn. Current automation will stop."))
end

function freshTurn()
    if config then MCMTurn.refreshTurn(config.id) end
end

function pickTemplate(value)
    if not config or not value or value=="" then return end
    local selected=config.template or config.initialTemplate
    if selected.name==value then return end
    closeEditor()
    config.template=value~=config.initialTemplate.name and MCMTemplates.get(value) or nil
end

function save(choice)
    local c=config
    if not c then return end
    local remember,group=c.window.remember.getValue()==1,c.window.group.getValue()==1
    closeConfig()
    MCMTurn.apply(c.id,choice,remember,group,c.warn and choice~="",c.initial,choice~="" and c.template or nil)
end

local function name(id)
    local node=id and DB.findNode(id)
    return node and DB.getValue(node,"name",id) or "-"
end

local function automatic(a)
    local out=a.outcome
    if not out or not (out.riders or a.delivery) then return end
    local names={}
    for name in pairs(out.riders or {}) do names[#names+1]=name end
    for name in pairs(a.delivery or {}) do names[#names+1]=name end
    if #names>0 then table.sort(names); return "Hit may trigger "..table.concat(names,", ") end
end

function describe(a)
    if a.kind=="breath" then
        return (a.path and ("Move "..a.cost.." ft and ") or "").."Breath Weapon toward "..name(a.target).." ("..#a.area.." targets)"
    end
    if a.kind=="end" then return "End turn" end
    if a.kind=="stand" then return "Stand up" end
    if a.kind=="Release" then return "Release "..name(a.target).." and end turn" end
    local text=a.stand and "Stand up and " or ""
    if a.movement=="step" then text=text..(a.attack.full and "5 ft step and full attack " or "5 ft step and attack ")
    elseif a.movement=="charge" then text=(a.pounce and "Pounce " or "Charge ")..a.cost.." ft (+2 attack, -2 AC) "
    elseif a.path then text=(a.movement=="double" and "Double move " or "Move ")..a.cost.." ft " end
    if a.attack then
        if a.movement~="step" then
            text=text..(a.path and "and attack " or (a.attack.full and "Full attack " or "Attack "))
        end
        text=text..name(a.target).." with "..a.attack.label
    elseif a.kind=="away" then text=text.."away from opponents"
    else text=text.."towards "..name(a.target) end
    if a.special then
        local m=a.special
        local label=m.kind=="Blind" and "Dirty Trick (Blinded)" or m.kind
        if m.kind=="Escape" then label="Escape ("..(m.skill or "CMB")..")" end
        if m.alone then text=(a.stand and "Stand up and " or "")..(a.movement=="step" and "5 ft step and " or a.path and "Move "..a.cost.." ft and " or "")..label.." vs "..name(a.target)
        else text=label.." ("..(m.cost=="replace" and "slot "..m.slot or m.cost)..") + "..text end
        if m.follow then text=text.." | Rapid Grappler (swift)" end
        if m.provokes then text=text.." | Provokes" end
    end
    if a.attack and a.attack.rapid and not a.attack.baseKey then text=text..' | Rapid Shot (printed)' end
    if a.attack and a.attack.manyshot and not (a.special and (a.special.alone or a.special.slot==a.attack.manyshot)) then
        text=text.." | Manyshot"
    end
    if a.attack and a.attack.haste then
        text=text..(a.attack.uncertainHaste and " | Haste (check printed repeats)" or " | Haste")
    end
    if a.rage then text="Rage + "..text end
    if a.release then text="Release grapple and "..text end
    if a.opening then text="Rake + "..text end
    if a.feat and a.feat.key~="" then text=text.." | "..a.feat.key end
    local riders=automatic(a)
    if riders then text=text.." | "..riders end
    if a.unknownRisk then text=text.." | Incomplete threats" end
    if not a.checks and a.movementRisk and next(a.movementRisk) then text=text.." | Unsafe - movement AoO" end
    if a.attackRisk and next(a.attackRisk) then text=text.." | Attack AoO" end
    if a.cover and a.cover.kind~="none" then text=text.." | Cover "..a.cover.kind end
    if a.penalty and a.penalty<0 then text=text.." | Range "..a.penalty end
    if a.checks then text=text.." | Conditional Acrobatics" end
    return text
end

local function percent(x)
    return x and string.format("%.1f%%",100*x) or "?"
end

function detail(a)
    if a.kind=="end" then return "Advance without another action" end
    local parts={}
    local riders=automatic(a)
    if a.score then parts[1]=string.format("Score %.1f",a.score) end
    if a.special then
        local m=a.special
        parts[#parts+1]="Success "..percent(m.chance)
        if m.onSuccess then
            parts[#parts+1]=string.format("Damage on success %.1f / failure %.1f",m.onSuccess,m.onFailure)
        end
    end
    if a.feat and a.feat.stun then parts[#parts+1]="Declared Stunning Fist #"..(a.feat.stunSlot or 1).." (Fort negates)" end
    if riders then parts[#parts+1]=riders end
    if a.availability then parts[#parts+1]=a.availability end
    if a.area then
        for _,id in ipairs(a.area) do parts[#parts+1]=name(id) end
    end
    if a.riderValue then parts[#parts+1]=string.format("Rider utility %.1f",a.riderValue) end
    if a.standRisk then parts[#parts+1]="Stand AoO" end
    if a.provokingShot then parts[#parts+1]="Ranged AoO" end
    if a.loss and a.loss>0 then
        parts[#parts+1]="HP risk "..percent(a.loss).." / fall "..percent(a.fall)..(a.fallback and " (estimate)" or "")
    end
    local out=a.outcome
    if out then
        if out.unknown then parts[#parts+1]="Damage and defeat unknown"
        else
            parts[#parts+1]=string.format("Damage %.1f / %.1f effective   Defeat %s",out.expected,out.effective,percent(out.kill))
        end
        if out.partial then parts[#parts+1]="Incomplete" end
        local seen={}
        for _,scenario in ipairs(a.scenarios or {}) do
            local shot=scenario.shot
            if shot and not seen[shot] then
                seen[shot]=true
                parts[#parts+1]=string.format("%s %.1f ft, band %d%s%s",shot.weapon.name,shot.distance,
                    shot.band,scenario.touch and ", Touch AC" or "",shot.farShot and ", Far Shot" or "")
            end
        end
        if a.area then
            parts[#parts+1]=a.ability.shape.." "..a.ability.range.." ft, "..a.ability.save.." DC "..a.ability.dc.." (defeat for aim target)"
        else
            parts[#parts+1]="Cover "..a.cover.kind
            parts[#parts+1]=a.flank and "Flanking" or "No flank"
            parts[#parts+1]=out.sneak and "Sneak Attack" or out.ambiguous and "Precision uncertain" or "No sneak"
        end
    end
    if a.partnerExposure then parts[#parts+1]="Linked partner exposed" end
    if a.path then
        parts[#parts+1]=a.distance.." ft / cost "..a.cost
        if a.checks then
            for _,c in ipairs(a.checks) do
                parts[#parts+1]=c.name..(c.fast and " full" or " half").." DC "..tostring(c.dc or "?").." "..percent(c.chance)
            end
        elseif a.movement=="step" then parts[#parts+1]="Step - no movement AoO"
        else parts[#parts+1]=a.safe and "No eligible registered movement AoO" or "Exposed movement" end
    end
    if out and a.attackRisk then parts[#parts+1]=next(a.attackRisk) and "Attack AoO" or "No attack AoO" end
    if a.teamPoints and (a.teamPoints~=0 or a.controlPoints~=0 or a.futurePoints~=0) then
        parts[#parts+1]=string.format("Allies %+.1f / control %+.1f / next %+.1f",a.teamPoints,a.controlPoints,a.futurePoints)
    end
    return table.concat(parts,"  |  ")
end

local function clearPreview(s)
    if s and s.release then pcall(s.release) end
    if s then s.hovered,s.release=nil,nil end
end

function hover(i,inside)
    local s=selection
    if not s or (not inside and s.hovered~=i) then return end
    clearPreview(s)
    if not inside then return end
    local a=s.e.plan.actions[s.rows[s.offset+i]]
    local g=PF1MapGeometry
    if a then s.window.details.setValue(detail(a)) end
    if not a or not a.path or not g or not g.previewPath then return end
    -- Geo's preview accepts drawing styles, not charge validation options.
    -- Draw the verified points verbatim. Execution retains chargeTarget etc.
    local style=a.movement=="charge" and "normal" or a.movement
    local ok,release,why=pcall(g.previewPath,a.actor,a.path,a.snapshot,style)
    if ok and release then s.hovered,s.release=i,release
    else MCMTurn.log(s.e,"Preview unavailable",why or release) end
end

function page(delta)
    local s=selection
    clearPreview(s)
    local plan=s.e.plan
    local actions={}
    s.rows,s.expandable={},{}
    if s.window.maneuvers then
        s.window.maneuvers.setVisible(s.specialOnly or #(plan.specialGroups or {})>0)
        s.window.maneuvers.setStateText(0,s.specialOnly and "Recommendations" or "Maneuvers")
    end
    for _,group in ipairs(s.specialOnly and plan.specialGroups or plan.groups) do
        for j,index in ipairs(group.indices) do
            if j==1 or s.expanded[group.key] or plan.actions[index]==plan.recommendation then
                actions[#actions+1]=plan.actions[index]
                s.rows[#actions]=index
                if j==1 and #group.indices>1 then s.expandable[#actions]=group end
            end
        end
    end
    actions[#actions+1]=plan.actions[#plan.actions]
    s.rows[#actions]=#plan.actions
    s.offset=math.max(0,math.min(s.offset+delta*6,math.floor((#actions-1)/6)*6))
    s.window.heading.setValue(s.e.npc.name.."   /   "..s.e.plan.template.name.."   /   "..(s.offset/6+1).." of "..math.ceil(#actions/6))
    s.window.more.setVisible(s.e.plan.more or false)
    s.window.details.setValue(s.e.plan.reason and ("Search incomplete - "..s.e.plan.reason) or plan.abilityNote or "Hover to inspect movement, attacks and individual checks.")
    for i=1,6 do
        local button=s.window["choice"..i]
        local a=actions[s.offset+i]
        local toggle=s.window["expand"..i]
        local group=s.expandable[s.offset+i]
        toggle.setVisible(group~=nil)
        if group then
            toggle.setStateText(0,(s.expanded[group.key] and "-" or "+")..(#group.indices-1))
            toggle.setTooltipText("Show or hide alternatives")
        end
        button.setVisible(a~=nil)
        if a then
            button.setStateText(0,(a==plan.recommendation and "[Random pick] " or "")..describe(a))
            button.setTooltipText(describe(a).."\n"..detail(a))
            local out=a.outcome
            local stats=out and not out.unknown and string.format("%.1f dmg   %s defeat",out.expected,percent(out.kill)) or ""
            s.window["estimate"..i].setValue(stats..(out and out.partial and " *" or ""))
        else
            s.window["estimate"..i].setValue("")
        end
    end
end

function maneuvers()
    if not selection then return end
    selection.specialOnly=not selection.specialOnly
    selection.offset=0
    page(0)
end

function expand(i)
    local s=selection
    local group=s and s.expandable[s.offset+i]
    if group then
        s.expanded[group.key]=not s.expanded[group.key]
        page(0)
    end
end

function select(e)
    selection={window=open("select"),e=e,offset=0,expanded={}}
    page(0)
end

function refresh(old)
    if not selection then return end
    selection.expanded={}
    if selection.specialOnly then old=0 end
    selection.offset=math.floor(old/6)*6
    page(0)
end

function navigate(command)
    if not selection then return end
    clearPreview(selection)
    selection.specialOnly=false
    MCMRun.navigate(selection.e.id,command)
end

function more()
    if selection then MCMRun.update(selection.e.id,nil,true) end
end

function pick(i)
    local s=selection
    if not s then return end
    clearPreview(s)
    selection=nil
    s.window.close()
    MCMRun.choose(s.e.id,i and s.rows[s.offset+i])
end

function status(e)
    control=control or open("control")
    control.heading.setValue(name(e.actor).."  >  "..name(e.action and e.action.target))
    local paused=e.stage=="Paused"
    control.stage.setValue(e.pause and not paused and "Pausing after current action..." or e.stage)
    control.pause.setVisible(not e.pause)
    control.resume.setVisible(paused)
    control.abort.setVisible(paused)
end

function closed(kind)
    if kind=="editor" then editor=nil
    elseif kind=="config" then config=nil; closeEditor()
    elseif kind=="select" and selection then
        local s=selection
        clearPreview(s)
        selection=nil
        MCMRun.choose(s.e.id,nil)
    elseif kind=="control" and control then
        control=nil
        MCMRun.control("abort")
    end
end

function closeExecution()
    local s,w=selection,control
    clearPreview(s)
    selection,control=nil,nil
    if s then s.window.close() end
    if w then w.close() end
end

local function showTemplate(t)
    local w=editor.window
    editor.name=t.name
    populate(w.template,t)
    for i,f in ipairs(MCMTemplates.fields) do
        local c=w["setting"..i]
        if f[5] then c.setItems(f[5]); c.setIndex(t[f[1]]+1); c.refreshDisplay()
        else c.setValue(t[f[1]]) end
        c.setTooltipText((f[6] or f[2])..(f[5] and "" or " ("..(f[4] or 0).."-"..f[3]..")"))
    end
    w.message.setValue(t.legacy and "Converted 0.3 settings. Check style, persistence and route risk before saving." or "Weights are percentages of a reference turn. Hover a field for details.")
end

function editTemplate(value)
    if editor and value and value~="" and value~=editor.name then
        local t=MCMTemplates.get(value)
        if t then showTemplate(t) end
    end
end

function edit()
    if not config or not Session.IsHost or editor then return end
    editor={window=open("editor")}
    showTemplate(config.template or config.initialTemplate)
end

function settings(command)
    if not editor or not config or not Session.IsHost then return end
    local w,e=editor.window,config
    local function apply()
        local t={name=editor.name}
        for i,f in ipairs(MCMTemplates.fields) do
            local field=w["setting"..i]
            local value=field.getValue()
            if f[5] then
                for j,label in ipairs(f[5]) do if label==value then value=j-1; break end end
            end
            assert(value>=(f[4] or 0) and value<=f[3] and value%1==0,"Check "..f[2].." bounds")
            t[f[1]]=value
        end
        if command=="save" then
            local saved=MCMTemplates.save(w.custom.getValue(),t)
            populate(e.window.tactics,e.template or e.initialTemplate)
            showTemplate(saved)
            w.message.setValue("Saved "..saved.name..". Apply to use this template.")
            return
        elseif command=="reset" or command=="resetType" then
            MCMTemplates.remember(e.npc,nil,command=="resetType")
            t=MCMTemplates.resolve(e.npc)
        elseif command~="apply" then
            MCMTemplates.remember(e.npc,t,command=="type")
            if command=="auto" then
                closeEditor()
                closeConfig()
                MCMTurn.apply(e.id,"auto",true,false,e.warn,e.initial,t)
                return
            end
        end
        closeEditor()
        e.template=t
        populate(e.window.tactics,t)
    end
    local ok,err=pcall(apply)
    if not ok and editor then w.message.setValue(tostring(err)) end
end
