
            local f
            for i = 1, 10 do
                if local x = foo() then
                    f = function() x *= 2 end
                    break
                end
            end
            f()
        