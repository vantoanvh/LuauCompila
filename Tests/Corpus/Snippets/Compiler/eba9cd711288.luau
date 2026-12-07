
        class Vec
            private _x
            private _y

            private function _scaled(self, k)
                return Vec(self._x * k, self._y * k)
            end

            function __init(self, x, y)
                self._x = x
                self._y = y
            end

            function double(self)
                return self:_scaled(2)
            end
        end
    