
local function foo(a)
    return a
end

local b = ...

function bar()
    local x = foo(b)
    return x
end
