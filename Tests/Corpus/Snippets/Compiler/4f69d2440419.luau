
        class Point
            private _x: number
            function makeSetter(self)
                return function(v)
                    self._x = v
                end
            end
        end
    