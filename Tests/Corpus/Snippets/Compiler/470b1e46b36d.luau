
local function foo(a)
    local s = 0
    for i = 1,a do
        s += i
    end
    return s
end

local x = foo(3)
local y = foo(100)
return x, y
