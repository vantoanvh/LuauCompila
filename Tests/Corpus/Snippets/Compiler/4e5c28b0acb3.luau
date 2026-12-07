
local function foo(a)
    return function() return a end
end

local x x = 42
local y = foo(x)
return y
