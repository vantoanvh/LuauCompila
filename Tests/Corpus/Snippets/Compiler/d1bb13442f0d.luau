
local a = 5
local m = function() a = 42 end

local function id(x)
    m()
    return x
end

a = id(a)
return a
