
local function foo()
    local function bar()
        return function() return bar() end
    end
end
