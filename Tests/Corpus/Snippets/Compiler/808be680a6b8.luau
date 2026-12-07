
local classes = {}
for i = 1, 3 do
    local class Point
        function index()
            return i
        end
    end
    classes[i] = Point
end
return classes
