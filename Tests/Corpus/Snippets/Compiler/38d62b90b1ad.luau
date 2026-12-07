
local t = {}

for i=1,24 do
    for j=1,0 do
        j = ...
        for k=1,8 do
            t[k] = i * j * k
        end
    end
end

return t
