
local function foo(val)
    local function bar()
        return val
    end

    return function() return bar() end
end
