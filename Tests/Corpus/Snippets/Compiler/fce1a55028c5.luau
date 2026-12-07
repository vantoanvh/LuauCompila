
local x, y = ...
local class Point
    public x
    public y
end

local a = Point{x = 1}
local b = Point{x = 2, y = 3}
local c = Point{x = 3, y = x}
local d = Point{x = x * y, y = x - y}
return a, b, c, d
