
        class Point
            private _x: number
            function makeGetter(self)
                return function()
                    return self._x
                end
            end
        end
    