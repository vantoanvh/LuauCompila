
        local class Point
            public x: number
            public y: number
            function print(self)
                print(`Point(x = {self.x}, y = {self.y})`)
            end
        end
        return { Point = Point }
    