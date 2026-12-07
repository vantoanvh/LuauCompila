
local x, y = ...
x = if x then x else y
x = if x then y else x
