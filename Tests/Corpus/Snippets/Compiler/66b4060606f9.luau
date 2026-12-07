
const class Point
    public x: number
    function origin()
        return Point { x = 0 }
    end
end
local function getPoint()
    return Point
end
return Point, getPoint
