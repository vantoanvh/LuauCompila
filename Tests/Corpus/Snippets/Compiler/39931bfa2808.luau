
local k = ...
local t = {
    f = function(x) return x + 1 end,
    [k] = function() return 2 end
}
return t.f(100)
