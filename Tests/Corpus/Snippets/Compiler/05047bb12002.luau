
function foo(x, y, z, w)
    repeat
        local a, b = x, y
        do continue end
        local c, d = z, w
    until true
end
