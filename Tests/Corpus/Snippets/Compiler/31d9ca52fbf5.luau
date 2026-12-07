
        class Account
            public owner: string
            private _balance: number
            public id: number
            private _pin: number
            function peek(self)
                return self.owner, self._balance, self.id, self._pin
            end
        end
    