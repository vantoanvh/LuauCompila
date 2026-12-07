
local a = ...

local function id(x)
    local snap = function() return x end
    return x
end

a = id(a)
return a
