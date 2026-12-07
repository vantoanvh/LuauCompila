
local t = {
    f = function(x) return x + 1 end,
    ["f"] = function() return 2 end
}
return t.f(100)
