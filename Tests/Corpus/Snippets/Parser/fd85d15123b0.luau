
export local version = "1.0.0"
export const TAU = math.pi * 2
export local settings: Settings = getSettings()
export local a, b, c = 1, 2, 3
export local d

export function add(a: number, b: number): number
    return a + b
end

export local f, g
function f()
    return g()
end

function g()
    return 42
end

local function ret(): (string, number, boolean)
    return "heh", 42, false
end
export local x, y, z = ret()
    