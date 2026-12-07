
        declare function foo(...: string): ...string
        declare extern type Foo with
            function a(self, ...: string): ...string
        end
    