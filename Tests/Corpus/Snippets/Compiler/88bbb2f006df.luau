
local x, y, z, debug = ...
local function test(a, b, c, comp)
    if debug then comp = function(a, b) return a >= b end end

    return comp(a, b) and comp(b, c)
end

test(x, y, z, function(a, b) return a > b end)
