
local function caller(f)
    f(1)
end

local function callback(n)
    print(n + 5)
end

caller(callback)
