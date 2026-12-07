
local function foo()
    local s = 0
    for i = 1, 4 * 25 do s += i end
    return s
end

return foo()
