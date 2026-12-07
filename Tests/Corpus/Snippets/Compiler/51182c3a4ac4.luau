
local t = { f = function(x) return x + 1 end }
t.g = print
return t.f(1)
