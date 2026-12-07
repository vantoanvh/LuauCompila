
local function outer(x)
    local function evil()
        x = 42
        return -100
    end

    local function id(v) return v end
    local function add(a, b) return a + b end

    return add(id(x), evil())
end
