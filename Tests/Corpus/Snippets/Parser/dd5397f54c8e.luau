
local function invoker(f)
    return f(1)
end

invoker(@checked function(x) return (x + 2) end)
