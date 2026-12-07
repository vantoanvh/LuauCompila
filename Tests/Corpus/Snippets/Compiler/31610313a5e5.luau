
local function foo()
    local t = {}
    t[1] = 42
    return function() return t end
end
