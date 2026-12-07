
local function f(short, x)
    return if short then 123 else
        math.sin(x) + math.sin(x) + math.sin(x) + math.sin(x) +
        math.sin(x) + math.sin(x) + math.sin(x) + math.sin(x) +
        math.sin(x) + math.sin(x) + math.sin(x) + math.sin(x)
end

local a = f(true, x)
local b = f(false, x)
return a, b
