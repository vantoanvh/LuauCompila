
local k = ...
local t = {
    [k] = function() return 2 end,
    f = function(x) return x + 1 end
}
return t.f(100)
