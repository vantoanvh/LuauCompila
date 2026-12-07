
        class PlayerStats
            public name: string
            public health: number
            public level: number

            function __init(self, name: string)
                self.name = name
                self.health = 100
                self.level = 1
            end

            -- Method
            function heal(self, amount: number)
                self.health = math.min(100, self.health + amount)
                print(self.name .. " healed to " .. self.health)
            end

            -- Metamethod for printing
            function __tostring(self)
                return self.name .. " (Level " .. self.level .. ") - Health: " .. self.health
            end
        end

        local player = PlayerStats("John Doe")
        print(player.name)
        player:heal(20)
        print(player.name)
    