
local open class Animal
    public species: string

    function live(self)
        return "I am alive"
    end
end

local class Cat extends Animal
    public breed: string

    function describe(self)
        return self.breed
    end
end

print(Cat)
    