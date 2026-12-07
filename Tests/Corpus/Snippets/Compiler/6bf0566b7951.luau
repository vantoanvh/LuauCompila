
local test = false

local function foo(a)
    if test then
        for i = 1,10 do
            print(table.unpack(table.create(100, i)))
        end
    end
    return a + 42
end

local x = foo(1)
return x
