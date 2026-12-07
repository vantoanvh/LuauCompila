
local x = ...
function evil() x = 42; return -100 end
local function id(v) return v end
return math.max(id(x), (evil()))
