
local string = string

local function foo(t)
    return string.char(table.unpack(t))
end
