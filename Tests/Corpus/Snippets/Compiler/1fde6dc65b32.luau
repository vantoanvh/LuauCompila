
local function copy(v)
    return {v[1]}
end

local x = {42}
x = copy(x)
return x
