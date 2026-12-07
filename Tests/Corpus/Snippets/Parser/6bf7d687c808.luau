
        declare extern type Foo with
            -- method's first parameter must be 'self'
            function method(foo: number)
            function method2(self)
        end
        