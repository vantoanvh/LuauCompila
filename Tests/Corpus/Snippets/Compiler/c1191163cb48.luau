
local function f(n)
    local r = 0
    for i = 1, 2 do
        -- iteration count should not get stuck to 123, preventing inlining
        for j = 1, if i == 1 then n else 123 do
            r += j
        end
    end
    return r
end
local function g(n) return f(n) end
