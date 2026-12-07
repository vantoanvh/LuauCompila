
local callee
local function invoke()
    return callee()
end

local function test()
    local f
    callee = function() f = nil end
    f = invoke()
    return f
end
