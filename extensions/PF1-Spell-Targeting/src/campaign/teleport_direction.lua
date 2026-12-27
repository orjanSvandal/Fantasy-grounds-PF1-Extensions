local limit, submit, updating
local dial, track

local function number(field)
    local value = tonumber((field.getValue():gsub(",", ".")))
    if value and math.abs(value) < math.huge then return value end
end

local function canvas(control)
    local w, h = control.getSize()
    return { input = control, widgets = {}, widgetCount = 0, camera = { w = w, h = h } }
end

function update()
    if not submit or updating then return end
    local angle, feet = number(degrees), number(distance)
    local graphics = PF1SpellTargetGraphics
    dial.widgetCount, track.widgetCount = 0, 0
    graphics.bitmap(dial, "pf1at_range_ring", 90, 90, 144, 144, "#FF839DB0")
    for i = 0, 31 do
        local a = i * math.pi / 16
        local length = i % 4 == 0 and 12 or 5
        graphics.line(dial, 90 + 70*math.cos(a), 90 + 70*math.sin(a),
            90 + (70-length)*math.cos(a), 90 + (70-length)*math.sin(a), "#FF839DB0", 2)
    end
    if angle then
        local a = math.rad(angle % 360)
        local x, y = 90 + 55*math.sin(a), 90 - 55*math.cos(a)
        graphics.line(dial, 90, 90, x, y, "#FFDA9941", 4)
        graphics.bitmap(dial, "pf1at_solid", x, y, 8, 8, "#FFDA9941")
    end
    local maximum = limit or math.max(100, feet or 0)
    graphics.line(track, 8, 12, 292, 12, "#FF839DB0", 4)
    if feet then
        local fraction = maximum > 0 and math.min(1, math.max(0, feet/maximum)) or 0
        graphics.bitmap(track, "pf1at_solid", 8 + fraction*284, 12, 10, 20, "#FFDA9941")
    end
    graphics.endFrame(track)
    graphics.endFrame(dial)
    hint.setValue(limit and string.format("Travel 0 – %g ft", limit) or "Unlimited range")
end

function load(maximum, callback, vector)
    limit, submit = maximum, callback
    dial, track = canvas(compass), canvas(slider)
    updating = true
    degrees.setValue(tostring(vector and vector.direction or 0))
    distance.setValue(tostring(vector and vector.distance or 0))
    updating = false
    update()
end

function point(x, y)
    if x == 90 and y == 90 then return end
    degrees.setValue(string.format("%.2f", math.deg(math.atan2(x - 90, 90 - y)) % 360))
end

function slide(x)
    local maximum = limit or math.max(100, number(distance) or 0)
    distance.setValue(tostring(math.min(maximum, math.max(0, math.floor((x-8)/284*maximum + 0.5)))))
end

function confirm()
    local angle, feet = number(degrees), number(distance)
    if not angle or not feet or feet < 0 or (limit and feet > limit) then
        return hint.setValue("Check direction and distance.")
    end
    if submit({ direction = angle % 360, distance = feet }) then close()
    else hint.setValue("Check placement range from caster.") end
end
