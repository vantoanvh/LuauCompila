
        class Point
            function each(self)
                return function() return self._x end
            end
        end
    