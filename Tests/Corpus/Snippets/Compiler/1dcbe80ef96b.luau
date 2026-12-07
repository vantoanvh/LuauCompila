
local x = ...
local function test(a)
    while a < 0 do
        a += 1
    end
    -- remark: loop unroll succeeded (iterations 10, cost 10, profit 2.00x)
    for i=10,1,-1 do
        a += 1
    end
    -- remark: allocation: table hash 0
    for i in pairs({}) do
        a += 1
        if a % 2 == 0 then continue end
    end
    repeat
        a += 1
        if a % 2 == 0 then break end
    until a > 10
    return a
end
-- remark: inlining failed: too expensive (cost 76, profit 1.03x)
local a = test(x)
-- remark: inlining failed: too expensive (cost 73, profit 1.08x)
local b = test(2)
