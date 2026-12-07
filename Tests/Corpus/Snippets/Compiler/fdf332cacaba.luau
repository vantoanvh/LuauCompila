
function test(x)
    local a, b, c = x + 1, x + 2, x + 3
    local r = (function()
        for i in 0, a do
            for j in 0, b do
                if i + j >= c then return 42 end
            end
        end
        return 67
    end)()
    return r + 5
end
