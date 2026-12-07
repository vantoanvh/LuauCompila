
local function id(x) return x end

local function accum(n: number)
  local s = 0
  for i = 1,n do s += i end
  return s
end

local b = id(accum(4))
return b
