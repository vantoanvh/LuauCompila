
local function id(x) return x end
local t = { x = 1 }
local u = { [t] = true }
id(u)
return t.x
