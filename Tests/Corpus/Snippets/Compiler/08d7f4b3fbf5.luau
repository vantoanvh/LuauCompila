
local class C
    private _x

    public function f(self, c)
        repeat
            if c then continue end
        until (function() return self._x end)()
    end
end
return C
