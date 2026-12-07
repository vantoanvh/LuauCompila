
local x, y, z = ...
local function test(a, b, c, comp)
    return comp(a, b) and comp(b, c)
end

local function greater(a, b)
    return a > b
end

test(x, y, z, greater)
