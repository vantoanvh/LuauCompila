
function test()
    local print = print
    return function() print("hi") end
end
