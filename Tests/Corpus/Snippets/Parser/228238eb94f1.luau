
        do
            local class A end
        end

        while true do
            const class B end
            break
        end

        repeat
            class C end
        until true

        for i = 1, 2 do
            local open class D end
        end

        for _, v in {} do
            class E end
        end

        if math.random() > 0.5 then
            local class F end
        elseif math.random() > 0.5 then
            const class G end
        else
            class H end
        end

        local f = function()
            local class I end
            return I
        end

        local class Outer
            function method(self)
                local class Inner end
                class Global end
                return Inner
            end
        end
    