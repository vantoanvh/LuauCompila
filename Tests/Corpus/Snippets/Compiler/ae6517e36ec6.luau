
            local captured
            if local x = getValue() then
                captured = function() return x end
            end
            return captured
        