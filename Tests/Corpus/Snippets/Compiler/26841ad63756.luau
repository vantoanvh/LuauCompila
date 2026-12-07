
local function fact(n)
    return if n <= 1 then 1 else fact(n-1)*n
end

return fact
