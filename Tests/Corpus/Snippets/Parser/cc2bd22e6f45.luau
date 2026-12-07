
local Foo = 1
type function tf()
    class Foo end
    return types.any
end
        