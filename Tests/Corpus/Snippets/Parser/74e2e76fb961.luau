
        local t = {}
        function f() return t end
        t.x, (f)
        ().y = 5, 6
    