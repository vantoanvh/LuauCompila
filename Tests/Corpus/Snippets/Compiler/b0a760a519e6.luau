
local t = {["a"] = 5, ["a\0"] = 2}
return t.a - t["a\0"]
