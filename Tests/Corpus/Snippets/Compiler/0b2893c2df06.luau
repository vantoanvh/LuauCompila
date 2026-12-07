
local value = true

local function foo()
    return value
end

-- remark: inlining succeeded (cost 0, profit 3.00x, depth 0)
return foo()
