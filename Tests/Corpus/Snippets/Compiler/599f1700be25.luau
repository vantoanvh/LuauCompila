
local s = "123456789"

return
    string.sub(s, 2, 4),
    string.sub(s, 7),
    string.sub(s, 7, 6),
    string.sub(s, 7, 7),
    string.sub(s, 0, 0),
    string.sub(s, -10, 10),
    string.sub(s, 1, 9),
    string.sub(s, -10, -20),
    string.sub(s, -1),
    string.sub(s, -4),
    string.sub(s, -6, -4)
