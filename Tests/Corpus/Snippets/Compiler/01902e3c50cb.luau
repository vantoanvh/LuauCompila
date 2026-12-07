
local function outer(x)
    if x then
        return
    else
        local y
        local _ = function() y = 1 end
        return
    end
end
