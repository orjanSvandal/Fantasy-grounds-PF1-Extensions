-- Like Geo teleport, use the owner-writable PC field for requests. OOB
-- messages have no authenticated sender and only deliver private results.
local field, reply, option = "pf1wd_request", "pf1wd.result", "PF1WD_APPROVAL"
local pending, seen, reviewing = {}, {}, {}
local serial = 0
local setup, geometry, create

-- Only choices supported by the spell can change its host-side formulas.
local function resolve(action, q)
    local name, cl, fields, preset = setup(action)
    local ring = q.form == "Circle"
    if q.form ~= fields.form and not (fields.form == "Shapable" and (ring or q.form == "Straight"))
        and not (ring and preset.radius) then return end
    if q.thin ~= 0 and q.thin ~= 1 then return end
    if q.thin ~= fields.thin and not preset.canHalve then return end
    if type(q.height) ~= "number" or not (q.height > 0 and q.height < 100000) then return end
    if ring and preset.ringHeight and fields.form ~= "Circle" then
        fields.height = preset.ringHeight
    elseif fields.lengthMode == "Area budget" and not (ring and fields.radiusMode == "Formula") then
        fields.height = { base = q.height, rate = 0, every = 1, minimum = 0 }
    end
    fields.form, fields.thin = q.form, q.thin
    local p = PF1WallDrawProfiles.placementProfile(preset, cl, fields)
    if not p or p.count > 4096 or math.abs(p.height-q.height) > 0.00001 then return end
    return p, name
end

local function signature(p)
    return table.concat({p.form, p.style, p.sight, p.size, p.height, string.format("%.9g",p.length),
        p.hp, p.hardness, p.breakDC, p.thickness, tostring(p.sharedHP), tostring(p.manualDamage)}, "|")
end

function send(action, choices, profile, layout, completed)
    if Session.IsHost then return end
    local path = DB.getPath(action)
    local key = path:match("^(charsheet%.[^.]+)%.")
    local sheet = key and DB.findNode(key)
    if not sheet or not DB.isOwner(sheet) then return nil, "Use your own character sheet." end
    if pending[key] then return nil, "A wall is already awaiting the GM." end
    serial = serial + 1
    local q = { id = tostring(math.random(1000000000)) .. "-" .. serial, action = path,
        points = layout.points, grid = layout.grid, scale = layout.scale, map = layout.map,
        form = profile.form, height = profile.height, thin = choices.thin, signature = signature(profile) }
    local p = resolve(action, q)
    if not p or signature(p) ~= q.signature then return nil, "Use the spell's saved wall settings and permitted shapes." end
    local raw = Utility.encodeJSON(q)
    if #q.points > 512 or #raw > 65536 then return nil, "Too many wall points." end
    pending[key] = { id = q.id, completed = completed }
    local ok, result = pcall(DB.setValue, sheet, field, "string", raw)
    if not ok or result == false then
        pending[key] = nil
        return nil, "Could not submit the wall."
    end
    return "pending"
end

local function validate(sheet, owner, q)
    if not sheet or DB.getOwner(sheet) ~= owner or type(q.action) ~= "string" or
        q.action:sub(1,#DB.getPath(sheet)+1) ~= DB.getPath(sheet).."." then return end
    local action = DB.findNode(q.action)
    if not q.action:match("%.actions%.[^.]+$") or not action or DB.getPath(action) ~= q.action or DB.getValue(action,"type","") ~= "cast" then return end
    local profile, name = resolve(action, q)
    if not profile or signature(profile) ~= q.signature then return end
    local layout, reason = PF1SpellTargeting.validatePlayerWall(action, sheet, q, profile, geometry(profile))
    if not layout then return nil, reason end
    return { layout = layout, profile = profile, name = name }
end

local function receive(node)
    local sheet = DB.getParent(node)
    local raw = DB.getValue(sheet, field, "")
    if type(raw) ~= "string" or raw == "" then return end
    DB.setValue(sheet, field, "string", "")
    local owner, key = DB.getOwner(sheet), DB.getPath(sheet)
    if not owner or owner == "" or #raw > 65536 then return end
    local ok, q = pcall(Utility.decodeJSON, raw)
    if not ok or type(q) ~= "table" or type(q.id) ~= "string" or not q.id:match("^%d+%-%d+$") then return end
    local id = key .. "/" .. q.id
    if seen[id] then return end
    seen[id] = true
    local function respond(success, message)
        Comm.deliverOOBMessage({ type = reply, sheet = key, id = q.id,
            result = success and "ok" or "no", message = message or "Wall placement unavailable." }, owner)
    end
    if reviewing[key] then return respond(false, "A wall is already awaiting review.") end
    local function commit(job)
        local ran, created, message = pcall(create, job.layout, job.profile, job.name)
        respond(ran and created, ran and message or nil)
    end
    local valid, job, reason = pcall(validate, sheet, owner, q)
    if not valid or not job then return respond(false, reason) end
    if OptionsManager.getOption(option) ~= "on" then return commit(job) end
    local function decide(result)
        if not reviewing[key] or reviewing[key].id ~= id then return end
        reviewing[key] = nil
        if result ~= "ok" then return respond(false, "The GM declined the wall.") end
        local checked, fresh, problem = pcall(validate, DB.findNode(key), owner, q)
        if not checked or not fresh or fresh.name ~= job.name then return respond(false, problem) end
        local before, after = job.layout.caster, fresh.layout.caster
        if before.x ~= after.x or before.y ~= after.y or before.z ~= after.z then
            return respond(false, "Caster moved during review. Place the wall again.")
        end
        commit(fresh)
    end
    reviewing[key] = { id = id, owner = owner }
    local p = job.profile
    local source, route = job.layout.caster, {}
    for i, point in ipairs(q.points) do
        route[i] = string.format("%d. Right %g, down %g, up %g ft", i,
            (point.x-source.x)/q.scale, (point.y-source.y)/q.scale, (point.z-source.z)/q.scale)
    end
    local text = string.format("%s requests %s (%s) for %s\r%s\r%d panels, %g ft high%s\r%s relative to caster\r%s",
        owner, job.name, p.form, DB.getValue(sheet, "name", owner), q.map, #job.layout.blocks, p.height,
        p.radius and string.format(", radius %g ft",p.radius) or "", p.radius and "Center" or "Corners",
        table.concat(route, "\r"))
    if not DialogManager or not pcall(DialogManager.openDialog, "dialog_okcancel", {sTitle="Review player wall", sText=text, fnCallback=decide}) then decide("cancel") end
end

function install(readSetup, wallGeometry, createWall)
    setup, geometry, create = readSetup, wallGeometry, createWall
    OptionsManager.registerOption2(option, false, "option_header_game", "option_label_pf1wd_approval",
        "option_entry_cycler", { labels="option_val_on", values="on", baselabel="option_val_off", baseval="off", default="off" })
    if Session.IsHost then
        DB.addHandler("charsheet.*."..field, "onUpdate", receive)
        User.addEventHandler("onLogin", function(user, connected)
            if not connected then
                for key, review in pairs(reviewing) do
                    if review.owner == user then reviewing[key] = nil end
                end
            end
        end)
    else
        OOBManager.registerOOBMsgHandler(reply, function(msg)
            local entry = pending[msg.sheet]
            if not entry or entry.id ~= msg.id then return end
            pending[msg.sheet] = nil
            entry.completed(msg.result == "ok", msg.message)
        end)
    end
end
