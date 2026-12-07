
        function add(x, y) return x + y end
        local f = add
        (f :: any)['x'] = 2
    