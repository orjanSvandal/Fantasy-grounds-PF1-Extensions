local config,selection,control
local function open(name)
    assert(Session.IsHost)
    return assert(Interface.openWindow("mcm_"..name,""),"Cannot open "..name)
end

function closeConfig()
    if config then config.window.close(); config=nil end
end

function configure(node,warn,initial)
    closeConfig()
    local w=open("config")
    config={window=w,id=DB.getPath(node),warn=warn,initial=initial}
    local mode=MCMTurn.mode(node)
    w.heading.setValue(DB.getValue(node,"name","").."   /   "..(mode~="" and mode or "Unconfigured"))
    w.remember.setValue(DB.getValue(node,"mcm.mode","")~="" and 1 or 0)
    w.warning.setValue(warn and "This NPC has spellcasting abilities. Automatic spellcasting is not currently supported."
        or (initial and "Choose control for this turn." or "Changes take effect next turn. Current automation will stop."))
end

function save(choice)
    local c=config
    if not c then return end
    local remember,group=c.window.remember.getValue()==1,c.window.group.getValue()==1
    closeConfig()
    MCMTurn.apply(c.id,choice,remember,group,c.warn and choice~="",c.initial)
end

local function name(id)
    local node=id and DB.findNode(id)
    return node and DB.getValue(node,"name",id) or "-"
end

function describe(a)
    if a.kind=="end" then return "End turn" end
    local text=""
    if a.movement=="step" then text="5 ft step and full attack "
    elseif a.path then text=(a.movement=="double" and "Double move " or "Move ")..a.cost.." ft " end
    if a.attack then
        if a.movement~="step" then
            text=text..(a.path and "and attack " or (a.attack.full and "Full attack " or "Attack "))
        end
        text=text..name(a.target).." with "..a.attack.label
    else text=text.."towards "..name(a.target) end
    if a.unknownRisk then text=text.." | Incomplete threats" end
    if a.movementRisk and next(a.movementRisk) then text=text.." | Unsafe - movement AoO" end
    if a.attackRisk and next(a.attackRisk) then text=text.." | Attack AoO" end
    if a.cover and a.cover.kind~="none" then text=text.." | Cover "..a.cover.kind end
    if a.penalty and a.penalty<0 then text=text.." | Range "..a.penalty end
    return text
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
    local a=s.e.plan.actions[s.offset+i]
    local g=PF1MapGeometry
    if not a or not a.path or not g or not g.previewPath then return end
    local ok,release,why=pcall(g.previewPath,a.actor,a.path,a.snapshot,a.movement)
    if ok and release then s.hovered,s.release=i,release
    else MCMTurn.log(s.e,"Preview unavailable",why or release) end
end

function page(delta)
    local s=selection
    clearPreview(s)
    local actions=s.e.plan.actions
    s.offset=math.max(0,math.min(s.offset+delta*6,math.floor((#actions-1)/6)*6))
    s.window.heading.setValue(s.e.npc.name.."   /   Actions   "..(s.offset/6+1).." of "..math.ceil(#actions/6))
    for i=1,6 do
        local button=s.window["choice"..i]
        local a=actions[s.offset+i]
        button.setVisible(a~=nil)
        if a then
            button.setStateText(0,describe(a))
            button.setTooltipText(describe(a))
        end
    end
end

function select(e)
    selection={window=open("select"),e=e,offset=0}
    page(0)
end

function pick(i)
    local s=selection
    if not s then return end
    clearPreview(s)
    selection=nil
    s.window.close()
    MCMRun.choose(s.e.id,i and s.offset+i)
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
    if kind=="config" then config=nil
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
