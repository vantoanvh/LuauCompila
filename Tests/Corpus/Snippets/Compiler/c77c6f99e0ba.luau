
local sum = 0
for i=1, select('#', ...) do
    sum += select(i, ...)
end
return sum
