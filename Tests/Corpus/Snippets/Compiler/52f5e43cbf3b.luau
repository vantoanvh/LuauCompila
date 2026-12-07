
local function test(a, b)
    local c = a
    local d = b
    return function() return c + d end
end
