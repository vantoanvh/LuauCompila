
local t = {
    f = function(x) return x + 1 end
}
local g = t.f
return g(100)
