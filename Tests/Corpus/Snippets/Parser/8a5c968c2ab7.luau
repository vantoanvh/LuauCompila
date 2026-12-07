
        local class Student
            public name: string

            function getname(self): string
                return self.name:upper()
            end

            public year: number

            function getyear(self): number
                assert(self.year >= 1900 and self.year < 2100)
                return self.year
            end
        end
    