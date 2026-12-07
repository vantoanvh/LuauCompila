
local function foo(x)
    return function(y) return x + y end
end

local x = foo(1)(2)
return x
