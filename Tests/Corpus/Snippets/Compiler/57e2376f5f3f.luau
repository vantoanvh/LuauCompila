
local x = ...
local function f()
    do
        local t = math.random()
        return t
    end
end
local y = f()
return y ~= x
