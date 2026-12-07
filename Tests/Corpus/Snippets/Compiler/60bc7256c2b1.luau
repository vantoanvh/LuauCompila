
        class StaticNamecall
            private _x

            private function _receiver(receiver)
                return receiver
            end

            function __init(self, x)
                self._x = x
            end

            function staticReceiver(self)
                return StaticNamecall:_receiver()
            end
        end
    