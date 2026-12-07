
local function id(x) return x end
local t = {
    f = function(x) return x + 1 end
}
id(t)
return t.f(1)
