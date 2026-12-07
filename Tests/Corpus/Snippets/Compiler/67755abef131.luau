
local test = false

local function foo(a)
    if not test then
        return a + 42
    end

    for i = 1,10 do
        print(table.unpack(table.create(100, i)))
    end
end

local x = foo(1)
return x
