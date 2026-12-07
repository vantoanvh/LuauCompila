
local function foo(a)
    local s = 0
    for i = 1,5 do
        if a == 1 then
            s += i
        elseif a == 2 then
            s -= i
        else
            print(table.unpack(table.create(100, i)))
        end
    end
    return s
end

local x = foo(1)
local y = foo(2)
return x, y
