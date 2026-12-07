
local x, y, z = ...
local function test(a, b, c, d, op)
    return op(a, b) * op(c, d)
end

local min = math.min

local r1 = test(x, y, 2, 4, math.max)
local r2 = test(x, y, 2, 4, min)
local r3 = test(x, y, 2, 4, z)

return r1, r2, r3
