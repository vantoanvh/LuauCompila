
local function foo(a)
    if a then return 42 end
end

local a, b = foo(false)
return a, b
