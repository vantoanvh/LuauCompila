
local function f(x)
    return (function(x)
        return math.sin(x) + math.sin(x) + math.sin(x) + math.sin(x) +
               math.sin(x) + math.sin(x) + math.sin(x) + math.sin(x) +
               math.sin(x) + math.sin(x) + math.sin(x) + math.sin(x) +
               math.sin(x) + math.sin(x) + math.sin(x) + math.sin(x) +
               math.sin(x) + math.sin(x) + math.sin(x) + math.sin(x) +
               math.sin(x) + math.sin(x) + math.sin(x) + math.sin(x) +
               math.sin(x) + math.sin(x) + math.sin(x) + math.sin(x)
    end)(x)
end

local a = f(x) + 5
return a
