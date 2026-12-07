
local a, b, c = ...

local function helper(x, y)
    return x * y
end

local h = helper(a, b)

local function utility(x, y)
    return x / y
end

local l = utility(c, a)

local n = h / l

return n + 1
        