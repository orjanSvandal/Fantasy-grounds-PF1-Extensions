-- Host-side HP, Hit Dice and ability checks for ordinary effect labels. Numeric
-- tests happen once before an effect is applied. The saved effect contains
-- the native label, duration and targeting fields used by other extensions.
-- HOTFIX 2.2.1: resolve the fallback only when iteration is requested.
local ipairs = ipairs or function(list)
    return PF1StatCompat.ordered(list)
end
local bInstalled, bStatusRegistered
local sLastApplication, sApplicationHooks
local tAbilities = { STR = "strength", DEX = "dexterity", CON = "constitution",
    INT = "intelligence", WIS = "wisdom", CHA = "charisma" }
local tStatTags = { APPLYIF = true, STATDUR = true, ROLLVAR = true, ONCAST = true }
local sMath = "{_(.-)_}"

local function value(node, field, default)
    return node and DB.getValue(node, field, default) or default
end

local function nodePath(node)
    return node and DB.getPath(node) or ""
end

function actorPath(actor)
    return actor and nodePath(ActorManager.getCTNode(actor)) or ""
end

function sourcePath(actor)
    if not actor then return "" end
    local path = actorPath(actor)
    return path ~= "" and path or nodePath(ActorManager.getCreatureNode(actor))
end

function ctActor(path)
    if type(path) ~= "string" or not path:match("^combattracker%.list%.[%w_%-]+$") then return end
    local node = DB.findNode(path)
    if node then return ActorManager.resolveActor(node) end
end

function sourceActor(path)
    local actor = ctActor(path)
    if actor then return actor end
    if type(path) ~= "string"
        or not (path:match("^charsheet%.[%w_%-]+$") or path:match("^npc%.[%w_%-]+$")) then return end
    local node = DB.findNode(path)
    if node then return ActorManager.resolveActor(node) end
end

local function isPFRPG()
    if DataCommon and type(DataCommon.isPFRPG) == "function" then return DataCommon.isPFRPG() end
    return Session.RulesetName ~= "3.5E"
end

local function getHealth(actor, strict)
    local creature = ActorManager.getCreatureNode(actor)
    local ct = ActorManager.getCTNode(actor)
    local node, field, tempField = ct, "wounds", "hptemp"
    local maximum = ActorManager.isPC(actor) and value(creature, "hp.total", 0) or 0
    if maximum > 0 then
        -- Native damage can update the PC sheet before the CT cross-links.
        node, field, tempField = creature, "hp.wounds", "hp.temporary"
    else
        maximum = value(ct, "hp", 0)
    end
    if maximum <= 0 then return end
    -- Preserve effect defaults while distinguishing absent fields in queries.
    local default
    if not strict then default = 0 end
    local wounds = tonumber(value(node, field, default))
    local temporary = tonumber(value(node, tempField, default))
    return { maximum = maximum, current = wounds and maximum - math.max(wounds, 0),
        temporary = temporary and math.max(temporary, 0),
        node = node, field = field }
end

local function parseHitDice(raw)
    local number = tonumber(raw)
    if number and number > 0 and number == math.floor(number) then return number end
    local text = tostring(raw or ""):lower()
    local total = 0
    for count, sides in text:gmatch("(%d*)%s*d%s*(%d+)") do
        if tonumber(sides) > 0 then total = total + (tonumber(count) or 1) end
    end
    if total > 0 then return total end
    local written = tonumber(text:match("^%s*(%d+)%s*hd%f[%W]"))
    if written and written > 0 then return written end
end

local function linkedCreature(ct)
    if not ct then return end
    local _, link = DB.getValue(ct, "link", "", "")
    if link and link ~= "" then return DB.findNode(link) end
end

local function nativeScore(actor, ability)
    local manager = ActorManager35E or ActorManager2
    if manager and manager.getAbilityScore then return manager.getAbilityScore(actor, ability) end
end

local function getHitDice(actor, creature, ct, linked, pc)
    if pc then
        -- Use the same total-level accessor as the ruleset's [LVL] tag. The
        -- sheet and a Combat Tracker link also cover actors lacking that API.
        return parseHitDice(nativeScore(actor, "level")) or parseHitDice(value(creature, "level", 0))
            or parseHitDice(value(linked, "level", 0))
    end
    return parseHitDice(value(ct, "hd", "")) or parseHitDice(value(creature, "hd", ""))
        or parseHitDice(value(linked, "hd", ""))
end

local function sheetScore(node, field)
    local raw = value(node, field, nil)
    local score = tonumber(raw)
    if score and score >= 0 then return score end
    -- Imported stat blocks can represent a nonability with a dash. A missing
    -- field is unknown, even when the native accessor returns a default zero.
    if type(raw) == "string" then
        local text = PF1StatExpression.trim(raw)
        if text == "-" or text == "–" or text == "—" then return 0 end
    end
end

local function getAbility(actor, ability, creature, ct, linked, pc)
    local field = pc and ("abilities." .. ability .. ".score") or ability
    local score
    if pc then
        score = sheetScore(creature, field) or sheetScore(linked, field) or sheetScore(ct, field)
    else
        score = sheetScore(ct, field) or sheetScore(creature, field) or sheetScore(linked, field)
    end
    if score ~= nil then return score end
    score = tonumber(nativeScore(actor, ability) or nil)
    if score and score > 0 then return score end
end

local function isLiving(actor)
    return not (ActorCommonManager and ActorCommonManager.isCreatureTypeDnD
        and ActorCommonManager.isCreatureTypeDnD(actor, "construct,undead"))
end

local function getBAB(actor, node, pc)
    -- The native accessor returns zero for absent or unparseable fields.
    local raw = value(node, pc and "attackbonus.base" or "babgrp", nil)
    if not pc then raw = tostring(raw or ""):match("[+-]?%d+") end
    if tonumber(raw) then return nativeScore(actor, "bab") or tonumber(raw) end
end

local function namedStat(node, kind, parameter)
    local skill = kind == "RANKS"
    if not node or (not skill and kind ~= "CL") then return end
    local match
    for _, row in ipairs(DB.getChildList(node, skill and "skilllist" or "spellset")) do
        local label = value(row, "label", "")
        local sub = skill and value(row, "sublabel", "") or ""
        if sub ~= "" then label = label .. " (" .. sub .. ")" end
        if label:upper() == parameter then
            if match then return end -- ambiguous class or skill
            match = row
        end
    end
    return tonumber(value(match, skill and "ranks" or "cl", nil))
end

-- Keep one snapshot per role for the duration of a cast or API call.
local function snapshot(actor, strict)
    if not actor then return end
    local creature, ct = ActorManager.getCreatureNode(actor), ActorManager.getCTNode(actor)
    if strict and not (creature or ct) then return end
    local pc, linked = ActorManager.isPC(actor), linkedCreature(ct)
    local stats = {}
    local function read(stat)
        if stat == "HD" or (stat == "LVL" and pc) then
            return getHitDice(actor, creature, ct, linked, pc)
        elseif stat == "BAB" then
            return getBAB(actor, creature, pc)
        elseif tAbilities[stat] then
            return getAbility(actor, tAbilities[stat], creature, ct, linked, pc)
        elseif stat == "LIVING" then
            if strict and not (ActorCommonManager and ActorCommonManager.isCreatureTypeDnD
                and GameManager and GameManager.getRecordFieldValue
                and GameManager.getRecordFieldValue(actor, "type", ""):find("%S")) then return end
            return isLiving(actor) and 1 or 0
        elseif stat == "HP" or stat == "HPMAX" or stat == "TEMPHP" or stat == "HPEFFECTIVE" then
            local health = getHealth(actor, strict)
            if not health then return end
            stats.HP, stats.HPMAX, stats.TEMPHP = health.current, health.maximum, health.temporary
            if health.current and health.temporary then stats.HPEFFECTIVE = health.current + health.temporary end
            return stats[stat]
        end
        local kind, parameter = stat:match("^([%a_]+):%s*(.-)%s*$")
        if parameter and parameter ~= "" then return namedStat(creature or linked or ct, kind, parameter) end
    end
    return function(stat)
        if stats[stat] == nil then stats[stat] = read(stat) end
        return stats[stat]
    end
end

local function context(source, target)
    local subject = snapshot(target)
    local path = actorPath(target)
    local selfTarget = source == target or (path ~= "" and actorPath(source) == path)
    return { stats = { S = selfTarget and subject or snapshot(source), T = subject },
        variables = {}, sourceActor = source }
end

local function scopedValue(ctx, role, stat)
    local read = ctx.stats[role]
    if not read and ctx.refs then
        local ref = ctx.refs[role]
        local actor = ref and ActorManager.resolveActor(ref)
        read = actor and snapshot(actor, true)
        if not read then error("Cannot resolve actor " .. role, 0) end
        if role == "S" then ctx.sourceActor = actor end
        ctx.stats[role] = read
    end
    if read then return read(stat) end
end

local function resolveValue(ctx, name, bracketed)
    local scope, stat = name:match("^([%a_][%w_]*)%.(.+)$")
    if scope then return scopedValue(ctx, scope, stat) end
    local variable = ctx.variables[name]
    if variable then return variable.value end
    if not bracketed then return end
    if name == "LVL" then return scopedValue(ctx, "S", name) end
    local ability = tAbilities[name]
    local manager = ActorManager35E or ActorManager2
    -- Unscoped native ability tags mean modifiers. Scoped INT, STR, etc.
    -- always mean ability scores, including an NPC's recorded nonability.
    if ability and scopedValue(ctx, "S", name) ~= nil and manager and manager.getAbilityBonus then
        -- Native modifiers read the creature record directly. A visible
        -- tracker score alone cannot establish the source modifier.
        if ctx.refs then
            local field = ActorManager.isPC(ctx.sourceActor) and ("abilities." .. ability .. ".score") or ability
            if not tonumber(value(ActorManager.getCreatureNode(ctx.sourceActor), field, nil)) then return end
        end
        return manager.getAbilityBonus(ctx.sourceActor, ability)
    end
end

API_VERSION = 1
STATE_API_VERSION = 1

local function publicResolver(actors, eventId, reactionId)
    if actors == nil then actors = {} end
    if type(actors) ~= "table" then error("Expected an actor context", 0) end
    local refs = {}
    for key, ref in pairs(actors) do
        if type(key) ~= "string" or not key:match("^[%a_][%w_]*$") then error("Invalid actor name", 0) end
        local role = key:upper()
        if refs[role] ~= nil then error("Duplicate actor name " .. role, 0) end
        refs[role] = ref
    end
    if refs.S == nil then refs.S = refs.SOURCE end
    if refs.T == nil then refs.T = refs.TARGET end
    local ctx = { variables = {}, stats = {}, refs = refs }
    local history
    if eventId ~= nil or reactionId ~= nil then
        history = PF1StatHistory.bind(eventId, reactionId)
    end
    return function(name, bracketed, original)
        if history then
            local scope, key = name:match("^([%a_]+)%.(.+)$")
            if scope == "ACTION" or scope == "BEFORE" or scope == "AFTER" or scope == "PROPOSED" then
                return history(scope, key, original)
            end
        end
        return resolveValue(ctx, name, bracketed)
    end
end

local function query(evaluator, text, actors, eventId, reactionId)
    if type(text) ~= "string" then return nil, "Expected an expression string" end
    local ok, resolve = pcall(publicResolver, actors, eventId, reactionId)
    if not ok then return nil, resolve end
    -- Never supply a roll callback or enter the effect application path.
    return evaluator(text, resolve)
end

function evaluateNumber(text, actors, eventId, reactionId)
    return query(PF1StatExpression.number, text, actors, eventId, reactionId)
end

function evaluateCondition(text, actors, eventId, reactionId)
    return query(PF1StatExpression.condition, text, actors, eventId, reactionId)
end

function resolveStat(actor, stat)
    if type(stat) ~= "string" or stat:find("[%[%]]") then return nil, "Invalid statistic" end
    return evaluateNumber("[S." .. stat .. "]", { S = actor })
end

local function usesScopedValue(formula)
    return formula:upper():find("%f[%w_][ST]%.[%a_][%w_]*") ~= nil
end

local function componentTag(component)
    local tag, argument = component:match("^%s*(%a+)%s*:%s*(.*)$")
    return tag and tag:upper() or "", argument
end

local function hasDirective(label, expected)
    for component in label:gmatch("[^;]+") do
        if componentTag(component) == expected then return true end
    end
    return false
end

local function usesStats(label)
    if type(label) ~= "string" then return false end
    for component in label:gmatch("[^;]+") do
        if tStatTags[componentTag(component)] or component:upper():match("^%s*DEATHEFFECT%s*$") then return true end
    end
    for formula in label:gmatch(sMath) do
        if usesScopedValue(formula) then return true end
    end
    return false
end

local function components(label)
    if EffectManager and EffectManager.parseEffect then return EffectManager.parseEffect(label) end
    local result = {}
    for component in label:gmatch("[^;]+") do result[#result + 1] = component end
    return result
end

local function rollDefinition(definition)
    local name, formula = definition:match("^([%a_][%w_]*)%s*=%s*(.+)$")
    return name and name:upper(), formula
end

local function parseLabel(label)
    local spec = { checks = {}, rolls = {}, components = {} }
    for _, raw in ipairs(components(label)) do
        local component = PF1StatExpression.trim(raw)
        local tag, argument = componentTag(component)
        if tag == "APPLYIF" then
            spec.checks[#spec.checks + 1] = argument
        elseif tag == "ROLLVAR" then
            spec.rolls[#spec.rolls + 1] = argument
        elseif tag == "STATDUR" or tag == "ONCAST" then
            local field = tag == "STATDUR" and "duration" or "trigger"
            if spec[field] then return nil, "Duplicate " .. tag end
            spec[field] = argument
        elseif component:upper() == "DEATHEFFECT" then
            spec.death = true
        elseif component ~= "" then
            spec.components[#spec.components + 1] = component
        end
    end
    if spec.trigger then
        spec.trigger = spec.trigger:upper()
        if spec.trigger ~= "RESOLVE" and spec.trigger ~= "FAILSAVE" and spec.trigger ~= "PASSSAVE" then
            return nil, "ONCAST expects RESOLVE, FAILSAVE or PASSSAVE"
        end
    end
    return spec
end

local function isStatMath(formula, variables)
    if usesScopedValue(formula) then return true end
    for word in formula:upper():gmatch("[%a_][%w_]*") do
        if variables[word] then return true end
    end
    return false
end

local function deferStatMath(label, keep)
    if not usesStats(label) then return label end
    local variables = {}
    for component in label:gmatch("[^;]+") do
        local tag, definition = componentTag(component)
        if tag == "ROLLVAR" then
            local name = rollDefinition(definition)
            if name then variables[name] = true end
        end
    end

    return (label:gsub("[^;]+", function(component)
        if tStatTags[componentTag(component)] then return keep(component) end
        return (component:gsub(sMath, function(formula)
            if isStatMath(formula, variables) then return keep("{_" .. formula .. "_}") end
        end))
    end))
end

local function labelMask(label, other)
    -- The stock evaluator can run before targeting. Protect only the text
    -- that needs our application context. Both label fields share a mask
    -- because an evaluator may copy one into the other.
    local values, marker = {}, "PF1STATMATH"
    local complete = (type(label) == "string" and label or "") .. (type(other) == "string" and other or "")
    while complete:find(marker, 1, true) do marker = marker .. "X" end
    return function(text)
        values[#values + 1] = text
        return marker .. #values .. "Z"
    end, function(text)
        if type(text) == "string" then
            return (text:gsub(marker .. "(%d+)Z", function(index) return values[tonumber(index)] end))
        end
        return text
    end
end

local function evaluateNativeEffect(previous, actor, effect, ...)
    if type(effect) ~= "table" or not (usesStats(effect.sName) or usesStats(effect.sLabel)) then
        return previous(actor, effect, ...)
    end
    local name, label = effect.sName, effect.sLabel
    local keep, restore = labelMask(name, label)
    effect.sName, effect.sLabel = deferStatMath(name, keep), deferStatMath(label, keep)
    local function unmask(record)
        record.sName, record.sLabel = restore(record.sName), restore(record.sLabel)
    end
    return PF1StatCompat.callAndRestore(previous, function(ok, result)
        if ok then
            unmask(effect)
            if type(result) == "table" and result ~= effect then unmask(result) end
        else
            effect.sName, effect.sLabel = name, label
        end
    end, actor, effect, ...)
end

local function evaluateLegacyEffect(previous, actor, label, ...)
    if not usesStats(label) then return previous(actor, label, ...) end
    local keep, restore = labelMask(label)
    local function restoreResult(result, ...) return restore(result), ... end
    return restoreResult(previous(actor, deferStatMath(label, keep), ...))
end

local function replaceValues(label, variables, resolve)
    local err
    local function calculate(formula)
        if err then return "" end
        local number
        number, err = PF1StatExpression.number(formula, resolve, math.random)
        if not number then return "" end
        if number == math.floor(number) then return string.format("%d", number) end
        return (string.format("%.8f", number):gsub("0+$", ""):gsub("%.$", ""))
    end
    local result = label:gsub(sMath, function(formula)
        if isStatMath(formula, variables) then return calculate(formula) end
    end)
    if err then return nil, err end
    return result
end

local function evaluate(spec, ctx)
    local function resolve(name, bracketed) return resolveValue(ctx, name, bracketed) end
    for _, check in ipairs(spec.checks) do
        local matches, err = PF1StatExpression.condition(check, resolve)
        if not matches then return nil, err end
    end
    for _, definition in ipairs(spec.rolls) do
        local name, formula = rollDefinition(definition)
        if not name then return nil, "ROLLVAR expects NAME = dice or arithmetic" end
        formula = PF1StatExpression.rollKey(formula)
        local previous = ctx.variables[name]
        if previous and previous.formula ~= formula then return nil, "Conflicting ROLLVAR definition for " .. name end
        if not previous then
            local number, err = PF1StatExpression.number(formula, resolve, math.random)
            if number == nil then return nil, err end
            ctx.variables[name] = { formula = formula, value = number }
        end
    end
    local duration
    if spec.duration then
        local err
        duration, err = PF1StatExpression.number(spec.duration, resolve, math.random)
        if duration == nil then return nil, err end
        if duration < 0 then return nil, "STATDUR must be zero or greater" end
        if duration > 0 then duration = math.max(1, math.floor(duration)) end
    end
    local label, err = replaceValues(table.concat(spec.components, "; "), ctx.variables, resolve)
    if err then return nil, err end
    if label == "" and not spec.death then return nil, "The effect has no label after applying its directives" end
    return { label = label, duration = duration, death = spec.death }
end

function report(text)
    Comm.addChatMessage({ font = "systemfont", text = "HP and Hit Dice Effects — " .. text })
end

local function hasEffect(target, name, source, tags)
    local manager = EffectManager35E and EffectManager35E.hasEffect and EffectManager35E or EffectManager
    return manager and manager.hasEffect and manager.hasEffect(target, name, source, false, false, tags)
end

local function blocksDeath(source, target, tags, pf)
    if not isLiving(target) then return "Immune to death effects." end
    if hasEffect(target, "Death Ward", source, tags) then
        return pf and "Death Ward grants a save. Resolve the death effect after that save." or "Immune (Death Ward)."
    end
    if not DB.getChildList or not EffectManager or not EffectManager.parseEffect then return end
    for _, entry in ipairs(DB.getChildList(ActorManager.getCTNode(target), "effects")) do
        if DB.getValue(entry, "isactive", 0) == 1 then
            for _, component in ipairs(EffectManager.parseEffect(DB.getValue(entry, "label", ""))) do
                local tag, args = component:match("^%s*(%a+)%s*:%s*(.*)$")
                tag = tag and tag:upper()
                if pf and tag == "REGEN" and hasEffect(target, component, source, tags) then
                    return "Active regeneration prevents death."
                end
                if tag == "IMMUNE" then
                    for item in args:gmatch("[^,]+") do
                        local key = item:lower():gsub("[%s_%-]", "")
                        if (key == "death" or key == "deatheffect" or key == "deatheffects")
                            and hasEffect(target, component, source, tags) then return "Immune to death effects." end
                    end
                end
            end
        end
    end
end

local function kill(source, target, title, hidden, tags)
    local health = getHealth(target)
    if not health then return report("The recipient needs HP in the Combat Tracker.") end
    local pf = isPFRPG()
    local threshold = GameSystem and GameSystem.getDeathThreshold and tonumber(GameSystem.getDeathThreshold(target))
    if not threshold or threshold < 0 then
        threshold = pf and ActorManager35E and ActorManager35E.getAbilityScore
            and tonumber(ActorManager35E.getAbilityScore(target, "constitution")) or 10
        if not threshold or threshold <= 0 then threshold = 10 end
    end
    local outcome = blocksDeath(source, target, tags or "death", pf)
    if not outcome then
        if health.current <= -threshold then return end
        DB.setValue(health.node, health.field, "number", health.maximum + threshold)
        outcome = "Killed."
    end
    local short = { font = "systemfont", text = title .. " — " .. outcome }
    local long = { font = "systemfont", text = title .. " → " .. ActorManager.getDisplayName(target) .. " — " .. outcome }
    if ActionsManager.outputResult then ActionsManager.outputResult(hidden, source, target, long, short)
    else Comm.addChatMessage(long) end
end

local function statRows(source, path)
    if not source or type(path) ~= "string"
        or not path:match("%.spells%.[%w_%-]+%.actions%.[%w_%-]+$") then return end
    local cast = DB.findNode(path)
    if not cast or DB.getValue(cast, "type", "") ~= "cast" then return end
    local creature, ct = nodePath(ActorManager.getCreatureNode(source)), actorPath(source)
    local function owns(base) return base ~= "" and path:sub(1, #base + 1) == base .. "." end
    if not owns(creature) and not owns(ct) then return end
    local group = DB.getChild(cast, "..")
    if not group then return end
    local rows = {}
    for _, row in ipairs(DB.getChildList(group)) do
        local label = DB.getValue(row, "label", "")
        if DB.getValue(row, "type", "") == "effect" and not label:upper():match("^%s*ONCASTTOKEN%s*[:;]")
            and hasDirective(label, "ONCAST") then
            rows[#rows + 1] = row
        end
    end
    if #rows > 0 then return rows, cast end
end

function hasCastRows(source, path)
    return statRows(source, path) ~= nil
end

function findCastRecord(source, roll)
    local node = source and ActorManager.getCreatureNode(source)
    if not node then return end
    local desc = roll.sDesc or ""
    local label = roll.sLabel or desc:match("%[CAST[^%]]*%]%s*([^%[]+)")
    if type(label) ~= "string" or label == "" then return end
    label = PF1StatExpression.trim(label:lower())
    local order = tonumber((desc:match("%[CAST[^%]]*%]") or ""):match("#(%d+)"))
    local path
    for _, classList in ipairs({ "spellset", "weaponspellset", "itemspellset", "otherspellset" }) do
        for _, group in ipairs(DB.getChildList(node, classList)) do
            for _, level in ipairs(DB.getChildList(group, "levels")) do
                for _, spell in ipairs(DB.getChildList(level, "spells")) do
                    if PF1StatExpression.trim(DB.getValue(spell, "name", ""):lower()) == label then
                        for _, action in ipairs(DB.getChildList(spell, "actions")) do
                            if DB.getValue(action, "type", "") == "cast"
                                and (not order or not SpellManager or not SpellManager.getSpellActionOutputOrder
                                    or SpellManager.getSpellActionOutputOrder(action) == order) then
                                if path then return end
                                path = nodePath(action)
                            end
                        end
                    end
                end
            end
        end
    end
    return path
end

local function triggers(spec, save)
    if spec.trigger == "FAILSAVE" then return save == "fail" end
    if spec.trigger == "PASSSAVE" then return save == "pass" end
    return spec.trigger == "RESOLVE" and save ~= "pass"
end

function resolveCast(source, target, path, save, hidden)
    if not Session.IsHost then return end
    local rows, cast = statRows(source, path)
    if not rows then return end
    local ctx = context(source, target)
    local title = DB.getValue(cast, "...name", "Spell effect")
    local prepared = {}
    for _, row in ipairs(rows) do
        -- Read the directives from the sheet. The ordinary builder still
        -- resolves stat tags, durations and targeting on the effect payload.
        local spec, err = parseLabel(DB.getValue(row, "label", ""))
        if spec and triggers(spec, save) then
            local action = PF1StatCompat.getEffectAction(source, row)
            if action then
                local nativeLabel = action.sLabel or action.sName
                local native = parseLabel(nativeLabel and nativeLabel ~= "" and nativeLabel or DB.getValue(row, "label", ""))
                if native then spec.components = native.components end
                local resolved
                resolved, err = evaluate(spec, ctx)
                if resolved then prepared[#prepared + 1] = { action = PF1StatCompat.copy(action), resolved = resolved } end
            else
                err = "The native spell effect could not be built"
            end
        end
        if err then report(title .. " — " .. err .. ".") end
    end
    for _, entry in ipairs(prepared) do
        local action, resolved = entry.action, entry.resolved
        local recipient = action.sTargeting == "self" and source or target
        if resolved.death then
            kill(source, recipient, title, hidden or action.nGMOnly == 1)
        else
            action.sName, action.sLabel = resolved.label, resolved.label
            if resolved.duration then action.nDuration, action.aDice, action.sUnits = resolved.duration, {}, "" end
            if hidden then action.nGMOnly = 1 end
            local roll = PF1StatCompat.getEffectRoll(source, action)
            if roll and ActionsManager and type(ActionsManager.actionDirect) == "function" then
                if hidden then roll.bSecret, roll.bTower = true, true end
                sLastApplication = title .. " applied a triggered effect."
                ActionsManager.actionDirect(source, roll.sType, { roll }, { { recipient } })
            else
                report(title .. " — The native effect roll could not be built.")
            end
        end
    end
end

local function applicationLabel(effect)
    if type(effect) ~= "table" then return end
    if usesStats(effect.sName) then return effect.sName end
    if usesStats(effect.sLabel) then return effect.sLabel end
end

local function prepareApplication(target, effect, label)
    if not target then
        sLastApplication = "Skipped a stat effect without a Combat Tracker recipient."
        return
    end
    -- A player character's sheet is also a valid source when the caster is
    -- outside the Combat Tracker. Resolve an explicit source before falling
    -- back to the native helper or the recipient of an unsourced template.
    local path = type(effect.sSource) == "string" and effect.sSource or ""
    local sourceNode = path ~= "" and DB.findNode(path)
    local source = sourceNode and ActorManager.resolveActor(sourceNode)
        or (EffectManager.getSourceActor and EffectManager.getSourceActor(effect))
    if not source and path == "" then source = target end
    local spec, err = parseLabel(label)
    local resolved
    if spec then resolved, err = evaluate(spec, context(source, target)) end
    if err then report(err .. ".") end
    if not resolved then
        sLastApplication = err and ("Skipped a stat effect: " .. err .. ".") or "Skipped a stat effect because its test was false."
        return
    end
    sLastApplication = "Resolved a stat effect on its recipient."
    if resolved.death then
        kill(source, target, resolved.label ~= "" and resolved.label or "Death effect", effect.nGMOnly == 1)
        return
    end
    -- Clone so a reusable effect or a multi-target application keeps the
    -- original label for every subsequent recipient.
    local result = PF1StatCompat.copy(effect)
    result.sName, result.sLabel = resolved.label, resolved.label
    if resolved.duration then result.nDuration, result.sUnits = resolved.duration, "" end
    return result
end

local function notifyApplication(previous, effect, recipients, ...)
    local label = applicationLabel(effect)
    if not label then return previous(effect, recipients, ...) end
    -- The stock Effects window and targeted Effect action send combat tracker
    -- paths here. A host can check each destination before sending anything to
    -- the effect manager. Untargeted or unfamiliar payloads stay with CoreRPG.
    if type(recipients) == "string" then
        local actor = ctActor(recipients)
        if not actor then return previous(effect, recipients, ...) end
        local prepared = prepareApplication(actor, effect, label)
        if prepared then return previous(prepared, recipients, ...) end
        return
    end
    if type(recipients) ~= "table" or not next(recipients) then return previous(effect, recipients, ...) end
    local targets = {}
    for _, path in pairs(recipients) do
        local actor = ctActor(path)
        -- Check all recipients before sending the first notification. That
        -- lets a new payload format fall through without duplicate effects.
        if not actor then return previous(effect, recipients, ...) end
        targets[#targets + 1] = { path = path, actor = actor }
    end
    for _, target in ipairs(targets) do
        local prepared = prepareApplication(target.actor, effect, label)
        -- Keep the native list shape for wrappers that inspect it.
        if prepared then previous(prepared, { target.path }, ...) end
    end
end

local function addToActor(previous, actor, effect, ...)
    local label = applicationLabel(effect)
    if label then
        effect = prepareApplication(ActorManager.resolveActor(actor), effect, label)
        if not effect then return end
    end
    return previous(actor, effect, ...)
end

local function addToTracker(previous, user, identity, node, effect, ...)
    local label = applicationLabel(effect)
    if label then
        effect = prepareApplication(ActorManager.resolveActor(node), effect, label)
        if not effect then return end
    end
    return previous(user, identity, node, effect, ...)
end

local function expireRejected(node, label)
    local path = DB.getPath(node)
    -- A later onEffectAdd listener may still need the row. Deactivate it now
    -- and let the native expiration take place after this event when possible.
    DB.setValue(node, "isactive", "number", 0)
    local function expire()
        local current = DB.findNode(path)
        if not current or DB.getValue(current, "isactive", 1) ~= 0 or DB.getValue(current, "label", "") ~= label then return end
        if type(EffectManager.notifyExpire) == "function" then
            EffectManager.notifyExpire(path, 0)
        else
            DB.deleteNode(current)
        end
    end
    if not Timer or type(Timer.start) ~= "function" or not pcall(Timer.start, 0.01, expire) then expire() end
end

local function resolveReceivedEffect(actor, node)
    -- The current host event also sees stock OOB/client applications that
    -- bypass our local notifyApply. Process only unresolved labels and keep
    -- the native row's source, expiry, targeting and visibility fields.
    if not Session.IsHost or not node then return end
    local label = DB.getValue(node, "label", "")
    if not usesStats(label) then return end
    local native = EffectManager.getEffect and EffectManager.getEffect(node)
    local effect = type(native) == "table" and PF1StatCompat.copy(native) or {}
    effect.sSource = effect.sSource or DB.getValue(node, "source_name", "")
    effect.nGMOnly = effect.nGMOnly or DB.getValue(node, "isgmonly", 0)
    local recipient = actor or DB.getChild(node, "...")
    if recipient then recipient = ActorManager.resolveActor(recipient) end
    local prepared = prepareApplication(recipient, effect, label)
    if not prepared then
        expireRejected(node, label)
        return
    end
    if prepared.nDuration ~= nil and prepared.nDuration ~= DB.getValue(node, "duration", 0) then
        DB.setValue(node, "duration", "number", prepared.nDuration)
    end
    if prepared.sUnits ~= nil and prepared.sUnits ~= DB.getValue(node, "unit", "") then
        DB.setValue(node, "unit", "string", prepared.sUnits)
    end
    DB.setValue(node, "label", "string", prepared.sName)
end

local function showStatus()
    report(sApplicationHooks or "Loaded, waiting for host tabletop initialization.")
    local cast = PF1StatCast and PF1StatCast.status()
    if cast then report(cast) end
    if sLastApplication then report(sLastApplication) end
end

function onInit()
    if bStatusRegistered then return end
    Comm.registerSlashHandler("pf1statstatus", showStatus, "Show the HP and Hit Dice effect adapters and latest application")
    bStatusRegistered = true
end

function onTabletopInit()
    onInit()
    if bInstalled or not EffectManager then return end
    bInstalled = true
    PF1StatCompat.wrap(EffectManager, "onEffectEval", evaluateNativeEffect)
    PF1StatCompat.wrap(EffectManager35E, "evalEffect", evaluateLegacyEffect)
    if not Session.IsHost then return end
    local hooks = {}
    if PF1StatCompat.wrap(EffectManager, "notifyApply", notifyApplication) then
        hooks[#hooks + 1] = "targeted effect application"
    end
    if PF1StatCompat.wrap(EffectManager, "onEffectAddMain", addToActor) then
        hooks[#hooks + 1] = "actor-based application"
    end
    if PF1StatCompat.wrap(EffectManager, "addEffect", addToTracker) then
    end
    if PF1StatCompat.listen("onEffectAdd", resolveReceivedEffect) then
        hooks[#hooks + 1] = "host effect event"
    end
    sApplicationHooks = #hooks > 0 and ("Active on " .. table.concat(hooks, ", ") .. ".") or "No effect application adapter was found."
end
