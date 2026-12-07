
local f = ...
local function id(v) return v end

local x = {42}
x = id(f(x))
return x
