
local val = ...

local function foo()
    local function bar()
        return val
    end

    return function() return bar() end
end
