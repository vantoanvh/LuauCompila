
local function f(o) return o end
local function g(on) print(on, f(if on then {flag=true} else nil)) end
g(false)
g(true)
