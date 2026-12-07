
local function foo()
    return 42
end

local x = foo()
getfenv()
return x
