
local function foo(a)
    if a == 1 then
        return 42
    elseif a == 2 then
        return -1
    else
        for i = 1,10 do
            print(table.unpack(table.create(100, i)))
        end
    end
end

local x = foo(1)
local y = foo(2)
return x, y
