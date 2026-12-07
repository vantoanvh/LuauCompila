
local a = ...

local function inc(x)
    local capx = function() return x end
    x = x + 1
    return x
end

a = inc(a)
return a
