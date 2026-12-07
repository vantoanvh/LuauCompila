
        class Point
            private _x: number
            function get(self)
                local t = { _f = function() return 42 end }
                return t._f()
            end
        end
    