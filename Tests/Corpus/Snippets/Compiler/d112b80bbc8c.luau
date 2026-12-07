
local function copy(v)
    local alias = v
    return {alias[1]}
end

local x = {42}
x = copy(x)
return x
