
local m = require("module")

class Cat extends m.Animal
    public meowMult: number
end

class Dog extends m["Animal"]
    public barkMult: number
end
    