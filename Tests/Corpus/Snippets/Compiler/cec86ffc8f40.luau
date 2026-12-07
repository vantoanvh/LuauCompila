
local class Outer
    public function oMeth()
        local class Inner
            private _x
            function iMeth(self)
                return self._x
            end
        end
    end
end
