
local function foo(a)
    return a
end

local x = ...
x = nil
local y = foo(x)
return y
