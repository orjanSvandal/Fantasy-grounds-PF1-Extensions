-- Translate sheet records into action links. The ruleset still builds the
-- rolls, parses NPC attacks, and calculates their damage clauses.

local sLinkField = "pf1ad_damage_link"
local sAfterField = "pf1ad_after_damage"
local sSaveSuccessField = "pf1ad_link_on_save_success"
local tRollFields = { hit = "pf1ad_roll_hit", after = "pf1ad_roll_after" }
local tLegacySaves = { fortitude = true, reflex = true, will = true, headshot = true }
local tSpellLists = { "spellset", "weaponspellset", "itemspellset", "otherspellset" }
local nChainLimit = 20

-- Some Unity script environments omit ipairs.
local function nextItem(list, index)
    index = index + 1
    if list[index] ~= nil then return index, list[index] end
end

function ordered(list)
    return nextItem, list, 0
end

local ipairs = ipairs or ordered

local function children(node, sName)
    if not node then return {} end
    if DB.getChildList then
        if sName then return DB.getChildList(node, sName) end
        return DB.getChildList(node)
    end
    local result = {}
    for _, child in pairs(DB.getChildren(node, sName)) do result[#result + 1] = child end
    table.sort(result, function(a, b) return DB.getPath(a) < DB.getPath(b) end)
    return result
end

function copy(value)
    if type(value) ~= "table" then return value end
    local result = {}
    for key, child in pairs(value) do result[key] = copy(child) end
    return result
end

function actorKey(actor)
    if not actor then return "" end
    if ActorManager.getCTNodeName then
        local path = ActorManager.getCTNodeName(actor)
        if path and path ~= "" then return path end
    end
    local node = ActorManager.getCTNode(actor)
    return node and DB.getPath(node) or ""
end

function sourceKey(actor)
    local path = actorKey(actor)
    if path ~= "" then return path end
    local node = actor and ActorManager.getCreatureNode(actor)
    return node and DB.getPath(node) or ""
end

local function sheetPath(path)
    path = path or ""
    return path:match("^(charsheet%.[^%.]+)%.") or path:match("^(npc%.[^%.]+)%.")
        or path:match("^(combattracker%.list%.[^%.]+)%.")
end

local function isWeapon(path)
    local base = sheetPath(path)
    return base and path:sub(#base + 2):match("^weaponlist%.[^%.]+$") ~= nil
end

local function isSpellAction(path)
    local base = sheetPath(path)
    return base and path:sub(#base + 2):match("^[^%.]+%.[^%.]+%.levels%.[^%.]+%.spells%.[^%.]+%.actions%.[^%.]+$") ~= nil
end

local function nameOf(node, bWeapon)
    if bWeapon then return DB.getValue(node, "name", "Weapon") end
    return DB.getValue(node, "...name", "Spell or ability")
end

function recordKind(node)
    local path = node and DB.getPath(node)
    if path and (path:match("^npc%.[^.]+$") or path:match("^combattracker%.list%.[^.]+$")) then return "npc" end
    if isWeapon(path) then return "weapon" end
    if isSpellAction(path) then
        local kind = DB.getValue(node, "type", "")
        if kind == "cast" or kind == "damage" or kind=="effect" then return kind end
    end
end

function attackPhase(path)
    local kind = type(path) == "string" and recordKind(DB.findNode(path))
    if kind == "cast" then return "cast" end
    if kind == "weapon" then return "attack" end
end

local function actorOwnsPath(actor, path)
    if not actor then return false end
    local base = sheetPath(path)
    if not base then return false end
    local creature = ActorManager.getCreatureNode(actor)
    local ct = ActorManager.getCTNode(actor)
    if (creature and DB.getPath(creature) == base) or (ct and DB.getPath(ct) == base) then return true end
    if ct then
        local _, linked = DB.getValue(ct, "link", "", "")
        return linked == base
    end
    return false
end

local function spellEntries(sheet)
    local spells = {}
    for _, list in ipairs(tSpellLists) do
        for _, group in ipairs(children(sheet, list)) do
            for _, level in ipairs(children(group, "levels")) do
                for _, spell in ipairs(children(level, "spells")) do spells[#spells + 1] = spell end
            end
        end
    end
    return spells
end

-- Enumerate only native Action Link owners for identity validation.
function visitLinkSources(sheet,visit)
    visit(sheet)
    for _,weapon in ipairs(children(sheet,"weaponlist")) do visit(weapon) end
    for _,spell in ipairs(spellEntries(sheet)) do
        for _,action in ipairs(children(spell,"actions")) do visit(action) end
    end
end

local function actionChoices(owner, path, stage, recordType)
    local sheet = DB.findNode(owner)
    if not sheet then return end
    local sourceActions = path:match("^(.*%.actions)%.[^.]+$")
    local sameSpellCount = 0
    local choices = {}
    local function add(actionPath, label, prefix, kind, level)
        local value = (prefix or "") .. actionPath:sub(#owner + 2)
        local sameSpell = sourceActions ~= nil and actionPath:match("^(.*%.actions)%.[^.]+$") == sourceActions
        if sameSpell then sameSpellCount = sameSpellCount + 1 end
        choices[#choices + 1] = { value = value, label = label, kind = kind, level = level, sameSpell = sameSpell }
    end
    for _, weapon in ipairs(children(sheet, "weaponlist")) do
        local entryPath = DB.getPath(weapon)
        local label = nameOf(weapon, true)
        if entryPath ~= path then add(entryPath, "Weapon damage — " .. label, nil, "weapon") end
        if entryPath ~= path or stage == "after" then add(entryPath, "Weapon attack — " .. label, "attack:", "weapon") end
    end
    -- The shared spell/ability controls can be used by several action lists.
    for _, spell in ipairs(spellEntries(sheet)) do
        local level = tonumber(DB.getPath(spell):match("%.levels%.level(%d+)%.spells%."))
        local indices = { cast = 0, damage = 0, effect=0 }
        for _, action in ipairs(children(spell, "actions")) do
            local kind = DB.getValue(action, "type", "")
            if indices[kind] then indices[kind] = indices[kind] + 1 end
            local actionPath = DB.getPath(action)
            if indices[kind] and actionPath ~= path then
                local label = DB.getValue(action, "label", "")
                if kind == "damage" and label == "" and SpellManager and SpellManager.getActionDamageText then
                    local ok, text = pcall(SpellManager.getActionDamageText, action)
                    if ok and type(text) == "string" then label = text end
                end
                local suffix = label ~= "" and (" — " .. label) or ""
                add(actionPath, string.format("%s — %s %d%s", DB.getValue(spell, "name", "Ability"),
                    kind == "cast" and "Cast" or kind=="effect" and "Effect" or "Damage", indices[kind], suffix), kind~="damage" and (kind..":") or "",
                    "spell", level)
            end
        end
    end
    table.sort(choices, function(a, b)
        if a.sameSpell ~= b.sameSpell then return a.sameSpell end
        if a.label == b.label then return a.value < b.value end
        return a.label:lower() < b.label:lower()
    end)
    table.insert(choices, sameSpellCount + 1, { value = "off", label = "None" })
    if stage == "hit" and recordType == "weapon" then
        table.insert(choices, 1, { value = "", label = "This weapon's own damage", kind = "weapon" })
    end
    return choices, sameSpellCount
end

-- Same relative values as the link editor, without excluding a source row.
function listActions(actor)
    local node = ActorManager.getCreatureNode(actor)
    if not node then return {} end
    local owner = DB.getPath(node)
    local rows = actionChoices(owner, owner .. ".external", "hit", "external")
    if rows then table.remove(rows, 1) end -- editor-only None row
    return rows or {}
end

function linkOnSaveSuccess(node)
    return DB.getValue(node, sSaveSuccessField, 0) == 1
end

function linkChoices(node)
    local kind = recordKind(node)
    if kind=="npc" then
        local root=DB.getPath(node)
        local choices=actionChoices(root,root..".external","hit","external")
        table.insert(choices,1,{label="This attack's damage",value=""})
        return choices,"",DB.getValue(node,"name","NPC")
    end
    if kind ~= "weapon" and kind ~= "cast" and kind~="effect" then return end
    local path = DB.getPath(node)
    local choices, sameSpellCount = actionChoices(sheetPath(path), path, "hit", kind)
    table.insert(choices, sameSpellCount + (kind == "weapon" and 3 or 2), { value = "roll", label = "Roll & Link" })
    local current = DB.getValue(node, sLinkField, "")
    if kind ~= "weapon" and current == "" then current = "off" end
    return choices, current, nameOf(node, kind == "weapon")
end

local function validChoice(choices, value)
    for _, choice in ipairs(choices or {}) do if choice.value == value then return true end end
    return false
end

function rollChoices(node, stage)
    local kind, path = recordKind(node), DB.getPath(node)
    local choices, sameSpellCount = actionChoices(sheetPath(path) or path, path, stage, kind)
    table.insert(choices, sameSpellCount + 2, { value = "draw", label = "Roll again" })
    return choices
end

local function validateRollChoices(node, stage, rows)
    local allowed = {}
    for _, choice in ipairs(rollChoices(node, stage)) do allowed[choice.value] = true end
    for i, row in ipairs(rows) do
        if not allowed[row.link] then return nil, "Choose an available follow-up for row " .. i .. "." end
    end
    return true
end

function makeRollConfiguration(node, stage, dice, rows)
    if not node or not recordKind(node) or not tRollFields[stage] then return end
    local valid, reason = validateRollChoices(node, stage, rows)
    if not valid then return nil, reason end
    return PF1AutoDamageRoll.encode(dice, rows)
end

function rollConfiguration(node, stage, draft)
    return PF1AutoDamageRoll.decode(draft or DB.getValue(node, tRollFields[stage], ""))
end

local function decodeRoute(path, link)
    if type(link) ~= "string" or link == "off" or (link == "" and not isWeapon(path)) then return end
    local kind, relative = link:match("^(%a+):(.+)$")
    kind, relative = kind or "damage", relative or link
    if not sheetPath(path) or not relative:match("^[%w_.%-]*$") or relative:find("..",1,true) then return end
    local dest = link == "" and path or sheetPath(path) .. "." .. relative
    local node = DB.findNode(dest)
    local recordType = recordKind(node)
    if (kind == "damage" and (recordType == "weapon" or recordType == "damage"))
        or (kind == "attack" and recordType == "weapon") or (kind == "cast" and recordType == "cast") or (kind=="effect" and recordType=="effect") then
        return { kind = kind, path = dest, label = nameOf(node, recordType == "weapon") }
    end
end

function rollResult(route, link)
    return decodeRoute(sheetPath(route.path) and route.path or route.path..".external", link)
end

local function outgoing(node, path, phase, edits)
    if not node then return end
    local stage = phase == "damage" and "after" or "hit"
    local value = edits and edits.path == path and edits[stage]
    if not value then
        value = stage == "after" and DB.getValue(node, sAfterField, "off") or DB.getValue(node, sLinkField, "")
    end
    if value == "roll" then
        local draft = edits and edits.path == path and edits.rolls and edits.rolls[stage]
        local config = rollConfiguration(node, stage, draft)
        if config then
            return { kind = "roll", path = path, stage = stage, config = config, label = nameOf(node, isWeapon(path)) }
        end
    elseif stage ~= "after" or (value ~= "" and not tLegacySaves[value]) then
        return decodeRoute(path, value)
    end
end

function chainKind(route)
    return route.kind == "roll" and ("roll" .. route.stage) or route.kind
end

-- Inspect every possible outcome of a random link. A shared destination is
-- allowed across sibling branches. A node on the current path marks a cycle.
function loopAction(route, edits)
    local visiting, checked = {}, {}
    local function visit(step)
        if not step or not step.path then return end
        local key = chainKind(step) .. ":" .. step.path
        if visiting[key] then return step.label or "the same action" end
        if checked[key] then return end
        visiting[key] = true
        if step.kind == "roll" then
            for _, row in ipairs(step.config.rows) do
                local loop = visit(rollResult(step, row.link))
                if loop then return loop end
            end
        else
            local loop = visit(outgoing(DB.findNode(step.path), step.path, step.kind, edits))
            if loop then return loop end
        end
        visiting[key], checked[key] = nil, true
    end
    return visit(route)
end

function linkedDamageRecord(node, value)
    if not node or not value or value == "" then return end
    local route = decodeRoute(DB.getPath(node), value)
    if route and route.kind == "damage" then return DB.findNode(route.path) end
end

-- Resolve live record paths, so saved links use the weapon and spell settings
-- in effect when their rolls start. Relative links survive character imports.
function characterRoute(actor, path)
    local node = path and DB.findNode(path)
    if not node or not actorOwnsPath(actor, path) then return end
    local kind = recordKind(node)
    if kind ~= "weapon" and kind ~= "cast" and kind~="effect" then return end
    local list=PF1AutoDamageLinks and PF1AutoDamageLinks.route(node,"hit")
    if list then return list end
    local route = outgoing(node, path, kind)
    if route and kind == "cast" then route.onSaveSuccess = linkOnSaveSuccess(node) end
    return route
end

local function positiveInt(value, limit)
    return math.min(limit, math.max(0, math.floor(tonumber(value) or 0)))
end

function afterDamageChoices(node)
    local kind = recordKind(node)
    if kind=="npc" then
        local root=DB.getPath(node)
        local choices=actionChoices(root,root..".external","after","external")
        return choices,"off",DB.getValue(node,"name","NPC")
    end
    if kind ~= "weapon" and kind ~= "damage" then return end
    local path = DB.getPath(node)
    local choices, sameSpellCount = actionChoices(sheetPath(path), path, "after", kind)
    table.insert(choices, sameSpellCount + 2, { value = "roll", label = "Roll & Link" })
    local value = DB.getValue(node, sAfterField, "off")
    return choices, (validChoice(choices, value) and value or "off"), nameOf(node, kind == "weapon"), {
        percent = value == "headshot" and 50 or positiveInt(DB.getValue(node, "pf1ad_after_percent", 0), 100),
        legacySave = tLegacySaves[value],
    }
end

function saveConfiguration(node, hit, after, settings)
    if not node or DB.isReadOnly(node) then return false end
    if hit ~= nil and not validChoice(linkChoices(node), hit) then return false end
    if after ~= nil and not validChoice(afterDamageChoices(node), after) then return false end
    local path = DB.getPath(node)
    local rolls = settings and settings.rolls or {}
    local edits = { path = path, hit = hit, after = after, rolls = rolls }
    for stage, value in pairs({ hit = hit, after = after }) do
        if value == "roll" then
            local config = rollConfiguration(node, stage, rolls[stage])
            if not config then return false, "Use Edit Results to configure the dice and ranges." end
            local valid, reason = validateRollChoices(node, stage, config.rows)
            if not valid then return false, reason end
        end
    end
    if (hit ~= nil and loopAction(outgoing(node, path, "attack", edits), edits))
        or (after ~= nil and loopAction(outgoing(node, path, "damage", edits), edits)) then
        return false, "These links would form a loop. Choose a different action."
    end
    for stage, value in pairs({ hit = hit, after = after }) do
        if value == "roll" and rolls[stage] then DB.setValue(node, tRollFields[stage], "string", rolls[stage]) end
    end
    if hit ~= nil then
        if PF1AutoDamageLinks then PF1AutoDamageLinks.clear(node,"hit") end
        DB.setValue(node, sLinkField, "string", hit)
        if settings and settings.onSaveSuccess ~= nil and recordKind(node) == "cast" then
            DB.setValue(node, sSaveSuccessField, "number", settings.onSaveSuccess and 1 or 0)
        end
    end
    if after ~= nil then
        if PF1AutoDamageLinks then PF1AutoDamageLinks.clear(node,"after") end
        DB.setValue(node, sAfterField, "string", after)
        if settings and settings.percent ~= nil then
            DB.setValue(node, "pf1ad_after_percent", "number", positiveInt(settings.percent, 100))
        end
    end
    return true
end

function saveLink(node, value)
    return saveConfiguration(node, value)
end

function saveAfterDamage(node, value, settings)
    return saveConfiguration(node, nil, value, settings)
end

function afterDamageRoute(actor, path)
    local node = path and DB.findNode(path)
    if not node or not actorOwnsPath(actor, path) then return end
    local kind = recordKind(node)
    if kind ~= "weapon" and kind ~= "damage" then return end
    local list=PF1AutoDamageLinks and PF1AutoDamageLinks.route(node,"after")
    if list then return list end
    local route = outgoing(node, path, "damage")
    if route then
        route.percent = positiveInt(DB.getValue(node, "pf1ad_after_percent", 0), 100)
        return route
    end
end

function addToChain(chain, kind, path, allowExisting)
    chain = chain or ""
    if not path then return chain end
    if not kind or not path:match("^[%w%.%-%_]+$") then return nil, "invalid" end
    local step = kind .. ":" .. path
    if #chain > 4096 or #step > 4096 then return nil, "limit" end
    if ("," .. chain .. ","):find("," .. step .. ",", 1, true) then
        if allowExisting then return chain end
        return nil, "loop"
    end
    local _, separators = chain:gsub(",", "")
    if chain ~= "" and (separators + 1 >= nChainLimit or #chain + #step + 1 > 4096) then return nil, "limit" end
    return chain == "" and step or chain .. "," .. step
end

function damageManager()
    -- Current d20 rulesets share a builder. The older rulesets exposed it
    -- under ActionDamage, which may be absent in current campaigns.
    if ActionDamageD20 and type(ActionDamageD20.getRoll) == "function" then return ActionDamageD20 end
    if ActionDamage and type(ActionDamage.getRoll) == "function" then return ActionDamage end
end

function attackManager()
    if ActionAttack and type(ActionAttack.getRoll) == "function" then return ActionAttack end
    if ActionAttackD20 and type(ActionAttackD20.getRoll) == "function" then return ActionAttackD20 end
end

-- A repeated weapon record is explicit evidence. For a different record
-- require matching mode and native physical weapon damage. Never use names.
local function weaponExtra(ticket,row,damage)
    local opening=ticket.attackOpening
    if not opening or opening.sType~="attack" or damage.bSpell or damage.bOngoing then return false end
    local mode=opening.sRange or opening.sPF1ADRange
    if mode~=damage.range then return false end
    local kind=(damage.clauses[1].dmgtype or ""):lower()
    if kind:find("precision") or kind:find("poison") or kind:find("critical") then return false end
    if row.weapon then return true end
    for word in kind:gmatch("%a+") do
        if word=="piercing" or word=="bludgeoning" or word=="slashing" then return true end
    end
    return false
end

local function extraAction(actor,ticket,row,action,combined)
    if weaponExtra(ticket,row,action) then
        local index=PF1AutoDamagePlayer.adjustDamage({source=actor,target=ticket.target,offense=ticket.offense,
            row=row,combined=combined,summary=ticket.summary,step=ticket.step},action)
        return index
    end
    -- A separate rider may still receive the actor's known native feat
    -- effect. Neutralize only that represented amount.
    if not combined and ticket.offense then
        local mode=ticket.offense.attack.mode
        local facts=PF1AutoDamageMechanics.snapshot(actor,ticket.target,{mode=mode,tags=action.tActionTags})
        local item=facts and facts.represented and facts.represented[mode=="melee" and "powerAttack" or "deadlyAim"]
        if item and not item.ambiguous and item.damage then
            local base=action.clauses[1]
            base.modifier=(base.modifier or 0)-item.damage
        end
    end
end

function damageRoll(actor, route, ticket)
    local manager = damageManager()
    if not manager then return end
    if route.damage then return manager.getRoll(actor, copy(route.damage)) end
    local node = DB.findNode(route.path)
    if not node then return end
    if isWeapon(route.path) then
        local _, damage = CharManager.getWeaponDamageRollStructures(node)
        if not damage or not damage.clauses or #damage.clauses == 0 then return end
        if ticket and (ticket.offense or ticket.row or ticket.step) then
            damage=copy(damage)
            local row=ticket.row
            local base
            if row and row.combined then ticket.summary={} end
            if row and row.extra then
                base=extraAction(actor,ticket,row,damage,false)
                ticket.openingRoll=base and ticket.attackOpening or nil
            else
                base=PF1AutoDamagePlayer.adjustDamage(ticket,damage)
            end
            if base then ticket.weaponBases={base} end
            for _,link in ordered(row and row.combined or {}) do
                local node=assert(DB.findNode(link.route.path),"Missing extra weapon")
                local _,native=CharManager.getWeaponDamageRollStructures(node)
                assert(native and native.clauses and native.clauses[1],"Missing extra damage")
                local action=copy(native)
                local index=extraAction(actor,ticket,link,action,true)
                if index then table.insert(ticket.weaponBases,#damage.clauses+index) end
                PF1AutoDamageMechanics.appendDamage(damage,action,link.critical)
                for _,text in ordered(action.tAddText or {}) do
                    damage.tAddText=damage.tAddText or {}
                    table.insert(damage.tAddText,text)
                end
            end
            if ticket.summary and ticket.summary.label then
                damage.tAddText=damage.tAddText or {}
                table.insert(damage.tAddText,PF1AutoDamagePlayer.note(ticket.summary.label,ticket.summary.amount))
            end
        end
        return manager.getRoll(actor, damage)
    end
    if not SpellManager then return end
    local damage = SpellManager.getSpellAction(actor, node)
    if not damage or damage.type ~= "damage" or not damage.clauses or #damage.clauses == 0 then return end
    -- Some ruleset versions and tagging extensions decorate the damage from its
    -- cast action. Use that helper where exposed, with the correct source actor.
    if SpellManager.decorateActionWithCastMetadata then
        for _, action in ipairs(children(DB.getChild(node, ".."))) do
            if DB.getValue(action, "type", "") == "cast" then
                local cast = SpellManager.getSpellAction(actor, action)
                if cast then SpellManager.decorateActionWithCastMetadata(damage, cast) end
                break
            end
        end
    end
    if ticket and ticket.row then
        damage=copy(damage)
        local base=damage.clauses[tonumber(ticket.row.settings.base) or 1]
        base.modifier=(base.modifier or 0)+ticket.row.modifier
    end
    local roll = manager.getRoll(actor, damage)
    if roll and damage.bSpellDamage and manager == ActionDamage then roll.sType = "spdamage" end
    return roll
end

local function parse(actor, line)
    if not CombatManager2 or not CombatManager2.parseAttackLine or line == "" then return end
    local ok, attacks, damages, combos = pcall(CombatManager2.parseAttackLine, actor, line)
    if ok and type(attacks) == "table" and type(damages) == "table" then
        return attacks, damages, combos
    end
end

local function npcLines(actor)
    local ct = ActorManager.getCTNode(actor)
    local record = ActorManager.getCreatureNode(actor)
    if ct then
        local _, link = DB.getValue(ct, "link", "", "")
        record = link and link ~= "" and DB.findNode(link) or record
    end
    local lines = {}
    local seen = {}
    local function add(line)
        if line ~= "" and not seen[line] then
            seen[line] = true
            lines[#lines + 1] = line
        end
    end
    local ctLines = {}
    local rows = children(ct, "attacks")
    table.sort(rows, function(a, b) return DB.getPath(a) < DB.getPath(b) end)
    for _, row in ipairs(rows) do
        local line = DB.getValue(row, "value", "")
        if line ~= "" then ctLines[#ctLines + 1] = line end
        add(line)
    end
    local normal = record and DB.getValue(record, "atk", "") or ""
    local full = record and DB.getValue(record, "fullatk", "") or ""
    if #ctLines == 0 then
        add(normal)
        add(full)
    end
    -- CT attack lines are editable and take precedence over the original NPC.
    -- Stock inserts Attack first and Full Attack second, omitting an empty row.
    return lines, ctLines[2] or ctLines[1] or (full ~= "" and full or normal)
end

local function modifiers(attack)
    local result = {}
    for value in tostring(attack.modifier or 0):gmatch("[+-]?%d+") do
        result[#result + 1] = tonumber(value)
    end
    return result
end

local function labelKey(label)
    return (label or ""):lower():gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s+", " ")
end

local function isSpellRoll(roll)
    local desc = roll.sDesc or ""
    return roll.sType == "spdamage" or roll.spell == true or roll.bSpell == true or roll.sSpellPath
        or desc:find("[SPELL]", 1, true) or desc:find("[TAGS: spell", 1, true)
end

local function readAttackRoll(roll)
    local desc = roll.sDesc or ""
    local heading, suffix = desc:match("^%s*(%[ATTACK[^%]]*%])%s*(.*)$")
    if not heading and (type(roll.sLabel) ~= "string" or roll.sLabel == "") then return end
    local decoded = { sDesc = desc, sLabel = roll.sLabel, sRange = roll.sRange or roll.range }
    if ActionAttackCore and ActionAttackCore.decodeRollData then pcall(ActionAttackCore.decodeRollData, decoded) end
    local label = decoded.sLabel
    if type(label) ~= "string" or labelKey(label) == "" then label = roll.sLabel end
    if type(label) ~= "string" or label == "" then label = (suffix or ""):gsub("%s*%[.*$", "") end
    if labelKey(label) == "" then return end
    local range = decoded.sRange
    if range ~= "M" and range ~= "R" then range = (heading or ""):match("%(([MR])%)") end
    return { label = label, modifier = tonumber(roll.nMod), range = range,
        touch = roll.bTouch == true or desc:find("[TOUCH]", 1, true) ~= nil,
        order = tonumber((heading or ""):match("#(%d+)")) }
end

-- 3.5E/PFRPG CharManager builds the metadata. The sheet control adds
-- calcAttackBonus(order) before calling ActionAttack. A host replay cannot
-- depend on that window being open. Keep effect/target work in modAttack.
function weaponAttack(node, order)
    if not node or not CharManager or not CharManager.getWeaponAttackRollStructures then return end
    order = order or 1
    local actor, attack = CharManager.getWeaponAttackRollStructures(node, order)
    if not actor or not attack then return end
    attack.order = order
    if attack.stat then
        local sheet = ActorManager.getCreatureNode(actor)
        if not sheet or not ActorManager35E or not ActorManager35E.getAbilityBonus then return end
        local group = attack.cm and "grapple" or (attack.range == "R" and "ranged" or "melee")
        local prefix = "attackbonus." .. group .. "."
        attack.modifier = DB.getValue(sheet, "attackbonus.base", 0)
            + ActorManager35E.getAbilityBonus(actor, attack.stat)
            + DB.getValue(sheet, prefix .. "size", 0)
            + DB.getValue(sheet, prefix .. "misc", 0)
            + DB.getValue(sheet, prefix .. "temporary", 0)
            + DB.getValue(node, "bonus", 0)
            + DB.getValue(node, "attack" .. order .. "modifier", 0) - 5 * (order - 1)
    end
    return attack
end

function weaponRecordForRoll(actor, roll, modified)
    if isSpellRoll(roll) or (roll.sDesc or ""):find("[ACTION]", 1, true) then return end
    local attack = readAttackRoll(roll)
    if not attack or not CharManager or not CharManager.getWeaponAttackRollStructures then return end
    local sheet = ActorManager.getCreatureNode(actor)
    if not sheet then return end
    -- Use the pre-roll bonus when it is available. If a result only retains
    -- the modified bonus, recover the path from a unique weapon identity.
    -- Ambiguous records always require the marker from the original builder.
    local found
    for _, weapon in ipairs(children(sheet, "weaponlist")) do
        local ok, candidate = pcall(weaponAttack, weapon, attack.order or 1)
        if ok and candidate and labelKey(candidate.label) == labelKey(attack.label)
            and (not attack.range or candidate.range == attack.range)
            and (candidate.touch == true) == attack.touch
            and (modified or tonumber(candidate.modifier) == attack.modifier) then
            if found then return end
            found = DB.getPath(weapon)
        end
    end
    return found
end

-- Native events can carry a label and a per-spell action number instead of
-- the sheet path. Count every candidate, including rows with no link.
local function matchSpellAction(sheet, kind, label, order, accept)
    local match
    for _, spell in ipairs(spellEntries(sheet)) do
        local nameMatches = labelKey(DB.getValue(spell, "name", "")) == label
        local rows = children(spell, "actions")
        for _, action in ipairs(rows) do
            if DB.getValue(action, "type", "") == kind
                and (nameMatches or labelKey(DB.getValue(action, "label", "")) == label)
                and (not accept or accept(action)) then
                local index = 1
                if order then
                    local rowOrder = DB.getValue(action, "order", 0)
                    for _, other in ipairs(rows) do
                        if DB.getValue(other, "type", "") == kind and DB.getValue(other, "order", 0) < rowOrder then
                            index = index + 1
                        end
                    end
                end
                if not order or order == index then
                    if match then return nil, true end
                    match = DB.getPath(action)
                end
            end
        end
    end
    return match, false
end

function spellRecordForAttack(actor, roll)
    if not isSpellRoll(roll) or not SpellManager or not SpellManager.getSpellAction then return end
    local attack = readAttackRoll(roll)
    if not attack then return end
    return matchSpellAction(ActorManager.getCreatureNode(actor), "cast", labelKey(attack.label), attack.order, function(node)
        local row = SpellManager.getSpellAction(actor, node, "atk")
        return row and row.range and not row.cm and (not attack.range or row.range == attack.range)
            and (row.touch == true) == attack.touch
    end)
end

function damageLabel(roll)
    if type(roll.sLabel) == "string" and roll.sLabel ~= "" then return labelKey(roll.sLabel) end
    local desc = roll.sDesc or roll.sDamage or ""
    if ActionDamageCore and ActionDamageCore.decodeLabelText then
        local label = ActionDamageCore.decodeLabelText(desc)
        if type(label) == "string" and label ~= "" then return labelKey(label) end
    end
    return labelKey(desc:match("%[DAMAGE[^%]]*%]%s*([^%[]+)"))
end

function damageRecordForRoll(actor, roll)
    if not actor or roll.bOngoing then return end
    local label = damageLabel(roll)
    if label == "" then return end
    local sheet = ActorManager.getCreatureNode(actor)
    local weapon
    if not isSpellRoll(roll) then
        for _, row in ipairs(children(sheet, "weaponlist")) do
            if labelKey(DB.getValue(row, "name", "")) == label then
                if weapon then return end
                weapon = DB.getPath(row)
            end
        end
    end
    if roll.bWeapon == true then return weapon end
    local heading = (roll.sDesc or ""):match("%[DAMAGE[^%]]*%]") or ""
    local order = tonumber(heading:match("#(%d+)"))
    local spell, ambiguous = matchSpellAction(sheet, "damage", label, order)
    if not ambiguous and not (spell and weapon) then return spell or weapon end
end

local function sameDamage(a, b)
    if a.range ~= b.range or #a.clauses ~= #b.clauses then return false end
    for index, clause in ipairs(a.clauses) do
        local other = b.clauses[index]
        if clause.modifier ~= other.modifier or clause.stat ~= other.stat or clause.mult ~= other.mult
            or clause.statmult ~= other.statmult or clause.dmgtype ~= other.dmgtype
            or table.concat(clause.dice or {}, ",") ~= table.concat(other.dice or {}, ",") then
            return false
        end
    end
    return a.statmult == b.statmult
end

local function isSameAttack(candidate, attack, ignoreBonus)
    if labelKey(candidate.label) ~= labelKey(attack.label) or (attack.range and candidate.range ~= attack.range)
        or (candidate.touch == true) ~= (attack.touch == true) then return false end
    if ignoreBonus then return true end
    for _, modifier in ipairs(modifiers(candidate)) do
        if modifier == (tonumber(attack.modifier) or 0) then return true end
    end
    return false
end

-- Native CT controls expand a slash list before getRoll. Preserve the
-- first bonus of this component (not the first weapon in the routine).
function npcComponent(attack, damage)
    local first = attack.pf1adFirst or modifiers(attack)[1]
    if not first then return end
    local single = copy(attack)
    single.pf1adDamage = nil
    single.modifier, single.order, single.count = first, 1, 1
    return { attack = single, damage = damage, label = single.label }
end

-- A label match used by legacy damage links is insufficient for replay.
function directWeapon(actor, roll, path, component, range)
    if not actor or roll.sType ~= "damage" or isSpellRoll(roll) or roll.bOngoing then return end
    local weapon
    if path then
        if component or not isWeapon(path) or not actorOwnsPath(actor, path) then return end
        weapon = DB.findNode(path)
        if not weapon or DB.getValue(weapon, "type", 0) == 2 then return end
    elseif not component or ActorManager.isPC(actor) then return end
    if not range or range == "" then
        if component then range = component.attack.range
        else
            local kind = DB.getValue(weapon, "type", -1)
            range = kind == 0 and "M" or kind == 1 and "R" or nil
        end
    end
    if component and component.attack.range ~= range then return end
    local mode = range == "M" and "melee" or range == "R" and "ranged" or nil
    local cause = { weaponPath = path, attackType = mode,
        attackLabel = weapon and DB.getValue(weapon, "name", "") or component.label,
        properties = weapon and DB.getValue(weapon, "properties", "") or nil }
    return cause, mode and range
end

function npcRoute(actor, attack, ignoreBonus)
    if attack.pf1adDamage then
        if attack.pf1adDamage.clauses and #attack.pf1adDamage.clauses > 0 then
            return { damage = attack.pf1adDamage, component = npcComponent(attack, attack.pf1adDamage) }
        end
        return
    end
    if not attack.label then return end
    local lines = npcLines(actor)
    local found, component, ambiguous
    for _, line in ipairs(lines) do
        local attacks, damages = parse(actor, line)
        for index, candidate in ipairs(attacks or {}) do
            local damage = damages[index]
            if damage and damage.clauses and #damage.clauses > 0 and isSameAttack(candidate, attack, ignoreBonus) then
                -- If the UI discarded the parser's exact identity, accept only
                -- candidates that agree on all damage clauses and critical data.
                if found and not sameDamage(found, damage) then return end
                if found then ambiguous = true end
                found = damage
                component = npcComponent(candidate, damage)
            end
        end
    end
    -- A post-modification label match can still supply damage, but cannot
    -- establish which unmodified component the actor actually fired.
    if found then
        if ambiguous or ignoreBonus then component = nil end
        return { damage = found, component = component }
    end
end

function npcRouteForRoll(actor, roll, modified)
    -- A drop can identify the exact stat-block attack from its bonus. Once it
    -- has rolled, modifiers may have changed that bonus. At that point the
    -- remaining attack properties must identify one consistent damage profile.
    if isSpellRoll(roll) or (roll.sDesc or ""):find("[ACTION]", 1, true) then return end
    local attack = readAttackRoll(roll)
    if not attack or (not modified and not attack.modifier) then return end
    local route = npcRoute(actor, attack, modified)
    if route then return route, attack.label end
end

function attackLines(actor) return npcLines(actor) end

function fullAttackChoices(actor)
    local _, line = npcLines(actor)
    return npcChoices(actor, line)
end

function npcChoices(actor, line)
    local attacks, damages, combos = parse(actor, line)
    if not attacks or not combos then return {} end
    local choices = {}
    -- The parser groups mutually exclusive 'or' routines. Expand counts and BAB
    -- iteratives within each routine without combining its alternatives.
    for _, combo in ipairs(combos) do
        local steps, labels = {}, {}
        for _, index in ipairs(combo) do
            local attack, damage = attacks[index], damages[index]
            if attack then
                local bonuses = modifiers(attack)
                local count = math.max(1, tonumber(attack.count) or 1)
                labels[#labels + 1] = (count > 1 and (count .. " × ") or "") .. attack.label
                for repetition = 1, count do
                    for iterative, bonus in ipairs(bonuses) do
                        local step = copy(attack)
                        step.order = #bonuses > 1 and iterative or repetition
                        step.modifier, step.pf1adFirst = bonus, bonuses[1]
                        step.count = 1
                        steps[#steps + 1] = { attack = step, damage = damage, label = attack.label }
                    end
                end
            end
        end
        if #steps > 0 then choices[#choices + 1] = { steps = steps, label = table.concat(labels, ", ") } end
    end
    return choices
end
