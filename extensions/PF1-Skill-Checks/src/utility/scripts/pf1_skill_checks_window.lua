-- This window holds transient input for standalone checks. PF1SkillChecks owns
-- the roll lifecycle and resolves the defense.
local rRoller
local rExplicitTarget

local function displayTarget()
    local rTarget = rExplicitTarget or PF1SkillChecks.currentTarget(rRoller)
    if rTarget then return ActorManager.getDisplayName(rTarget) end
    return "Use the roller's selected target"
end

function onInit()
    useCurrentActor()
    if not PF1FG.supportsCheckStat("cmd") then
        checktype.setValue(1)
        checktype.setVisible(false)
    end
    updateMode()
end

function useCurrentActor()
    rRoller = PF1SkillChecks.mainActor()
    rExplicitTarget = nil
    roller.setValue(PF1SkillChecks.rollerLabel(rRoller))
    target.setValue(displayTarget())
    status.setValue("")
end

function useSelectedTarget()
    rExplicitTarget = nil
    target.setValue(displayTarget())
    status.setValue("")
end

-- Changing the roller drops any previous explicit target so a GM's manual
-- selection cannot carry over to the wrong actor.
function pickRoller(draginfo)
    local rActor = PF1SkillChecks.dropActor(draginfo)
    if not rActor then return false end
    rRoller, rExplicitTarget = rActor, nil
    roller.setValue(PF1SkillChecks.rollerLabel(rRoller))
    target.setValue(displayTarget())
    status.setValue("")
    return true
end

-- Manual target shortcuts are a GM convenience. Players follow the targeting
-- set for their own Combat Tracker actor.
function pickTarget(draginfo)
    if not Session.IsHost then return false end
    local rActor = PF1SkillChecks.dropActor(draginfo)
    if not rActor then return false end
    rExplicitTarget = rActor
    target.setValue(displayTarget())
    status.setValue("")
    return true
end

-- Extract just the skill name from a native skill drag. If the ruleset label
-- decoder is unavailable, read the text following the leading action tag.
function pickSkill(control, draginfo)
    if not draginfo or not draginfo.isType("skill") then return false end
    local sDesc = draginfo.getDescription() or ""
    local sLabel = ActionCore and ActionCore.decodeLabelText and ActionCore.decodeLabelText(sDesc, "action_skill_tag")
    if not sLabel or sLabel == "" then sLabel = sDesc:match("^%[[^%]]+%]%s+([^%[]+)") end
    if not sLabel or sLabel == "" then return false end
    control.setValue((sLabel:gsub("%s+$", "")))
    return true
end

-- CMD offset and opposing skill are mutually exclusive inputs. The selected mode
-- is passed to the standalone controller, which validates the relevant field.
function updateMode()
    if not (checktype and skilldefence and skilldefencelabel and cmdadjustment and cmdadjustmentlabel) then return end
    local bOpposed = checktype.getValue() == 1
    skilldefence.setVisible(bOpposed)
    skilldefencelabel.setVisible(bOpposed)
    cmdadjustment.setVisible(not bOpposed)
    cmdadjustmentlabel.setVisible(not bOpposed)
end

-- Resolve a target at click time, using the explicit GM target when present.
-- The handler returns immediately after launching the asynchronous roll.
function rollCheck()
    local rTarget, sError = rExplicitTarget, nil
    if not rTarget then rTarget, sError = PF1SkillChecks.currentTarget(rRoller) end
    if not rTarget then status.setValue(sError); return end

    target.setValue(ActorManager.getDisplayName(rTarget))
    local mode = checktype.getValue() == 1 and "opposed" or "cmd"
    local ok, err = PF1SkillChecks.begin(rRoller, rTarget, skill.getValue(), mode, skilldefence.getValue(), cmdadjustment.getValue())
    if ok then status.setValue("See chat for the roll and result.") else status.setValue(err or "Could not roll the check.") end
end
