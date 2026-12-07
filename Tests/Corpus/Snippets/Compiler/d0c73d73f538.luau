
local x, y, z = ...
local function test(a, b, c, comp)
    return comp(a, b) and comp(b, c)
end

test(x, y, z, function(a, b) return a > b end)
