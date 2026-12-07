
local function accum(n: number)
local s = 0
for i = 1,n do s += i end
return s
end

local b = accum(3) + accum(5)
return b
