
local function foo(a)
    return function() return a end
end

local y = foo(42)
return y
