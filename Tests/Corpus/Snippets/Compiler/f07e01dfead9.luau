
local b = buffer.create(128)
local x, y, z, w, u, v = ...

local function writeMany(buf, offset, x, y, z, w, u, v)
    buffer.writef32(buf, offset, x)
    buffer.writef32(buf, offset + 4, y)
    buffer.writef32(buf, offset + 8, z)
    buffer.writef32(buf, offset + 12, w)
    buffer.writef32(buf, offset + 16, u)
    buffer.writef32(buf, offset + 20, v)
end

writeMany(b, 0, x, y, z, w, u, v)
return b
