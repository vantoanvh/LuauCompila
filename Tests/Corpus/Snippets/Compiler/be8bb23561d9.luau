
local function foo(a)
    a = a or 5
    return a
end

local x = foo(42)
return x
