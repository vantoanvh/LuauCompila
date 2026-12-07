
local function foo()
    local s = 0
    -- remark: loop unroll failed: too many iterations (100)
    for i = 1, 4 * 25 do s += i end
    return s
end

-- remark: inlining failed: too expensive (cost 127, profit 1.02x)
return foo()
