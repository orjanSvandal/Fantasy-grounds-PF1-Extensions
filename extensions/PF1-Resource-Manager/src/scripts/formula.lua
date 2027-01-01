-- A small numeric grammar. Names with spaces or punctuation go in brackets.
local function checked(n)
    if type(n) ~= "number" or n ~= n or math.abs(n) > 1000000000 then
        error("Expected a finite number within +/- 1000000000", 0)
    end
    return n
end

function evaluate(input, lookup, dice)
    if type(input) == "number" then return checked(input) end
    assert(type(input) == "string" and #input <= 300, "Invalid or oversized formula")
    local pos, count, expression = 1, 0
    local function take(pattern)
        local _, spaces = input:find("^%s*", pos)
        pos = spaces + 1
        local a, b = input:find("^"..pattern, pos)
        if a then
            pos = b + 1
            return input:sub(a, b)
        end
    end
    local function atom()
        count = count + 1
        assert(count <= 48, "Formula too complex")
        if take("%-") then return -atom() end
        if take("%+") then return atom() end
        if take("%(") then
            local n = expression()
            assert(take("%)"), "Missing )")
            return n
        end
        local roll = take("%d*[dD]%d+")
        if roll then
            assert(dice, "Dice not allowed here")
            local a,b = roll:match("(%d*)[dD](%d+)")
            local number,sides = tonumber(a) or 1, tonumber(b)
            assert(number >= 1 and number <= 100 and sides >= 1 and sides <= 1000, "Invalid dice")
            return dice(number,sides)
        end
        local n = take("%d+%.?%d*") or take("%.%d+")
        if n then return checked(tonumber(n)) end
        local ref = take("%[[^%[%]]+%]")
        if ref then return checked(lookup(ref:sub(2,-2))) end
        local name = assert(take("[%a_][%w_]*"), "Expected number or statistic at "..pos):lower()
        if not take("%(") then return checked(lookup(name)) end
        local x = expression()
        if name == "min" or name == "max" then
            assert(take(","), "Expected two arguments")
            x = math[name](x, expression())
        elseif name == "round" then x = math.floor(x + 0.5)
        elseif name == "floor" or name == "ceil" then x = math[name](x)
        else error("Unknown function "..name, 0) end
        assert(take("%)"), "Missing )")
        return x
    end
    local function product()
        local x = atom()
        while true do
            if take("%*") then x = checked(x * atom())
            elseif take("/") then
                local divisor = atom()
                assert(divisor ~= 0, "Division by zero")
                x = checked(x / divisor)
            else return x end
        end
    end
    expression = function()
        local x = product()
        while true do
            if take("%+") then x = checked(x + product())
            elseif take("%-") then x = checked(x - product())
            else return x end
        end
    end
    local result = expression()
    assert(not take("."), "Unexpected text in formula")
    return checked(result)
end

function sample(value,preview,faces)
    local function dice(n,sides)
        if preview then return n end
        local total=0
        for i=1,n do
            local face=math.random(sides)
            if faces then faces[#faces+1]={type="d"..sides,result=face} end
            total=total+face
        end
        return total
    end
    local result=evaluate(value,function() error("Expected number or dice") end,dice)
    assert(result>=1 and math.floor(result)==result,"Expected positive whole number")
    return result
end
function rounds(interval,preview)
    local multiplier=({round=1,minute=10,hour=600,day=14400})[interval.unit or "round"]
    return sample(interval.amount,preview)*assert(multiplier,"Unknown interval unit")
end
