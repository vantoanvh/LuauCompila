
local function foo(a, b, c, d)
    return if a > 10 then a + b else magic({a, b, c}, {d})
end

local x = foo(20, 1, 2, 3, 4, 5)
return x
