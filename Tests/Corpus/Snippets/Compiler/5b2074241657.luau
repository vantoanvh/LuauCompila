
local function test(g, f)
    holder = function() return f end
    f = (function() return g(f) end)()
    return f
end
