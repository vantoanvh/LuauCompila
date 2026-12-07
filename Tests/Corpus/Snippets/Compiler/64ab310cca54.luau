
        local class Point
            public x: number
            public y: number
            function __init(self, x, y)
                self.x = x
                self.y = y
            end
        end
        return { Point = Point }
    