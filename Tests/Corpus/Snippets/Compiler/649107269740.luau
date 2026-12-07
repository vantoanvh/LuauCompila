
local function make(n)
    local class Counter
        public count: number
        function reset(self)
            self.count = n
        end
    end
    return Counter
end
return make
