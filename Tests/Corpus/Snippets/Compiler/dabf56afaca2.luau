
local a, b = ...
local s, value = xpcall(rawequal, function(err) return err .. '!' end, a, b)
return s, value
