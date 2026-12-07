
local function inner(a)
    local x = a + 1
    local y = a * 2
    return y + 1
end

local function outer(a)
    return inner(a)
end
