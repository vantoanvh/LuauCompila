
local x, y, z = ...
local function choose(cond)
    local r = 0
    if cond then r = 1; return r end
    r = 2; return r
end
local b = choose(x)
return b
