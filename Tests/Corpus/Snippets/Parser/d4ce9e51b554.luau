
export class Player
    public health: number

    function setHealth(self, health: number)
        self.health = health
        return self
    end

    function getHealth(self): number
        return self.health
    end
end

return Player {health = 100}
    