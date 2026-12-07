
local a = ...

local function id(x) return x end

local b = id(id(id(id(a))))
return b
