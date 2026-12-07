
local function h(x) return x end
local function f(n)
    print(n)
    local r = 0
    for i = 1, 2 do
        if i == 1 then r += h(n) else r += h(123) end
    end
    return r
end
local function g(n) return f(n) end
