
local function foo(a)
    a = a or 42
    return function() return a end
end

local y = foo()
return y
