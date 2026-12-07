
local function outer(a)
    local seen = 0

    local function first(x, y)
        seen = y
        return x
    end

    a = first(a + 1, a)
    return a, seen
end
