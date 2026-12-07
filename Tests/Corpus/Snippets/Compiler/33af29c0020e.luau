
local val = ...

local function foo()
    return function() return val end
end

val = 5
