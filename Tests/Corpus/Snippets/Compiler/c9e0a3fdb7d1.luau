
local function id(x) return x end
local t = { inner = { x = 1 } }
id(t.inner)
return t.inner.x
