
local class Outer
    private _x

    public function classMaker(inst)
        local class Inner
            private _y

            public function doStuff(self)
                return self._y + inst._x
            end
        end
        return Inner
    end
end
