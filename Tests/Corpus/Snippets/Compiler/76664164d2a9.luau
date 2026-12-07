
local function foo(a)
    a = 42
    return a
end

local x = ...
local y = foo(x :: number)
return y
