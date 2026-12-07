
        class C
            private function _first(self)
                return 0
            end
            private function _second(self)
                return 1
            end
            function pick(self)
                return self._first, self._second
            end
        end
    