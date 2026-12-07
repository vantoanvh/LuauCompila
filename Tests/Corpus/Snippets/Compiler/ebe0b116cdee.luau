
local function foo(a)
    return a
end

local function bar(a)
    return foo(a)
end

return bar(42)
