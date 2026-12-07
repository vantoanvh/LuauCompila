
local b = buffer.create(128)
local x, y, z, w, u, v = ...

local function writeMany(buf, offset, x, y, z, w, u, v)
    -- remark: builtin buffer.writef32/3
    buffer.writef32(buf, offset, x)
    -- remark: builtin buffer.writef32/3
    buffer.writef32(buf, offset + 4, y)
    -- remark: builtin buffer.writef32/3
    buffer.writef32(buf, offset + 8, z)
    -- remark: builtin buffer.writef32/3
    buffer.writef32(buf, offset + 12, w)
    -- remark: builtin buffer.writef32/3
    buffer.writef32(buf, offset + 16, u)
    -- remark: builtin buffer.writef32/3
    buffer.writef32(buf, offset + 20, v)
end

-- remark: inlining succeeded (cost 12, profit 1.66x, depth 0)
writeMany(b, 0, x, y, z, w, u, v)
return b
