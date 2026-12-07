
        local game = { GetService=function(s) return 'hello' end }

        function a()
            game:a
        end
    