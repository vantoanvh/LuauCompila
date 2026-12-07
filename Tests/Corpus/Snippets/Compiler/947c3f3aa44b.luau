
local function id(x) return x end
local t = { x = 1 }
u[t] += 100
id(u)
return t.x
