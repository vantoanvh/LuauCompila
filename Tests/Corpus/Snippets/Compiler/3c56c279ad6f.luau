
local x, y, z = ...
local function id(v) return v end
local function pick(a, b) return a + b end
local r = pick(id(x), id(y))
return r
