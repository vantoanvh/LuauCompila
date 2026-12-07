
local function foo(a)
    return a
end

foo = foo

local x = foo(42)
return x
