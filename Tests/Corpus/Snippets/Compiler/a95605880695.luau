
local function inline(f)
    repeat
        continue
    until f
end

local function test(...)
    inline(true)
end

test()
