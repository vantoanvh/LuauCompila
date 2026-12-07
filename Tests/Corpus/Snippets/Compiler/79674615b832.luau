
local function test(a, b, c, comp)
    return comp(a, b) and comp(b, c)
end

local function greater(a, b)
    return a > b
end

local function bar(x, y, z)
    return test(x, y, z, greater)
end

greater = function(a, b) return a < b end
