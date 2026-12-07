
function foo(e, f, x, y, z)
    local a = 1 + x
    for i=1,3 do
        print(i)
    end
    for k,v in pairs() do
        print(k, v)
    end
    do
        local b = 2 + y
        print(b)
    end
    do
        local c = 2 + z
        print(b) -- doesn't use 'c'
    end
    local function inner()
        return inner, a
    end
    return a
end
