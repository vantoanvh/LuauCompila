
local a, b = ...
local s, value = pcall(rawequal, a, b)
return s, value
