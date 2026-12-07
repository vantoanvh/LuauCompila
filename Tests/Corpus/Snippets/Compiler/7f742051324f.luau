
local open class A
    public x: number
end

local open class B extends A
    public y: number
end

local class C extends B
    public z: number
end

print(C)
    