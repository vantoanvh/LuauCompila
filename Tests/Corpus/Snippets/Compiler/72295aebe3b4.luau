
local function make()
    local t = { x = 1 }
    local function get() return t.x end
    return t, get
end
return make()
