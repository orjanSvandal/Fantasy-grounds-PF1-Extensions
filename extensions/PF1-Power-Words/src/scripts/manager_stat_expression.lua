-- Small numeric grammar for effect labels. It evaluates only numbers, named
-- values, arithmetic and dice. No Lua or Fantasy Grounds commands are run.
local tComparisons = {
    ["<"] = function(a, b) return a < b end,
    ["<="] = function(a, b) return a <= b end,
    [">"] = function(a, b) return a > b end,
    [">="] = function(a, b) return a >= b end,
    ["="] = function(a, b) return a == b end,
    ["=="] = function(a, b) return a == b end,
    ["!="] = function(a, b) return a ~= b end,
    ["~="] = function(a, b) return a ~= b end,
}

function trim(text)
    return (text:match("^%s*(.-)%s*$"))
end

local function unwrapMath(text)
    local inner = text:match("^%s*{_(.-)_}%s*$")
    -- Two separately wrapped operands have their own closing delimiters.
    if inner and not inner:find("_}", 1, true) then return inner end
    return text
end

function rollKey(text)
    return (unwrapMath(text):upper():gsub("%s+", ""))
end

local function bounded(number)
    if type(number) ~= "number" or number ~= number or math.abs(number) > 1000000000 then
        error("Result is out of range", 0)
    end
    return number
end

local function compute(text, resolve, roll)
    if #text > 256 then error("Expression is too long", 0) end
    local position = 1
    local function consume(pattern)
        local rest = text:sub(position)
        local token = rest:match("^%s*(" .. pattern .. ")")
        if token then
            position = position + #(rest:match("^%s*")) + #token
            return token
        end
    end

    local sum
    local function atom()
        if consume("%+") then return atom() end
        if consume("%-") then return -atom() end
        if consume("%(") then
            local result = sum()
            if not consume("%)") then error("Expected )", 0) end
            return result
        end
        local dice = consume("%d*[dD]%d+")
        if dice then
            if not roll then error("Dice are only available in durations, roll variables and values", 0) end
            local count, sides = dice:match("^(%d*)[dD](%d+)$")
            count, sides = tonumber(count) or 1, tonumber(sides)
            if count < 1 or count > 100 or sides < 1 or sides > 10000 then error("Dice are out of range", 0) end
            local total = 0
            for _ = 1, count do total = total + roll(sides) end
            return total
        end
        local number = consume("%d+%.?%d*") or consume("%.%d+")
        if number then return bounded(tonumber(number)) end
        local bracket = consume("%[[+%-]?[%a_][%w_%.]*%]")
            or consume("%[[+%-]?[%a_][%w_%.]*:[^%[%];]+%]")
        local name = bracket and bracket:sub(2, -2) or consume("[%a_][%w_%.]*")
        if name then
            local sign, stat = name:match("^([+%-]?)(.+)$")
            -- State v1 projection keys are case-sensitive. Keep the original
            -- spelling alongside the usual case-insensitive Power Words tag.
            local value = resolve(stat:upper(), bracket ~= nil, stat)
            if value == nil then error("Missing value for " .. name:upper(), 0) end
            if sign == "-" then return -bounded(value) end
            return bounded(value)
        end
        error("Expected a statistic, number or parenthesis", 0)
    end

    local function product()
        local value = atom()
        while true do
            local operator = consume("//") or consume("[*/]")
            if not operator then return value end
            local other = atom()
            if operator == "*" then
                value = bounded(value * other)
            else
                if other == 0 then error("Cannot divide by zero", 0) end
                value = bounded(value / other)
                if operator == "//" then value = math.floor(value) end
            end
        end
    end

    sum = function()
        local value = product()
        while true do
            local operator = consume("[+%-]")
            if not operator then return value end
            local other = product()
            if operator == "+" then value = bounded(value + other) else value = bounded(value - other) end
        end
    end

    local result = sum()
    if text:sub(position):find("%S") then error("Unexpected text in expression", 0) end
    return result
end

function number(text, resolve, roll)
    local ok, value = pcall(compute, unwrapMath(text), resolve, roll)
    if ok then return value end
    return nil, value
end

function condition(text, resolve)
    local left, operator, right = unwrapMath(text):match("^(.-)%s*([<>!=~]=?)%s*(.-)$")
    local compare = tComparisons[operator]
    if not compare then return nil, "Expected a comparison such as 4 >= [T.HD]" end
    local a, err = number(left, resolve)
    if a == nil then return nil, err end
    local b
    b, err = number(right, resolve)
    if b == nil then return nil, err end
    return compare(a, b)
end
