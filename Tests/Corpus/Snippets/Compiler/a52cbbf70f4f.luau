
local function test()
    local f
    f = function() f = nil end
    f = (function() return f() end)()
    return f
end
