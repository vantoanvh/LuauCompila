
local function foo(a)
    return function() return a end
end

local x = ...
local y = foo(x)
return y
