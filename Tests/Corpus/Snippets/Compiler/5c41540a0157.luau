
local x, y, z = ...
repeat
    if x then
    else
        continue -- does not close anything
    end

    local b = y
    function _(...)
        function b()
        end
    end

    if b then
    else
        continue -- has to close b
    end
until z()
