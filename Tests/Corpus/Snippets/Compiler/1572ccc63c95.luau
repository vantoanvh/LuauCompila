
local result
for i = 1, 2 do
    result = if i == 1 then 123 else {}
end
assert(type(result) == "table")
