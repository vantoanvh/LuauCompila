
        const a = 42
        const a = 43

        do
            const a = 44
            do
                local a = 44.1
                do
                    const a = 44.2
                end
                a = 44.3
            end
        end

        function f()
            const a = 45
            local a = 46
            return function(x) a = x end
        end
    