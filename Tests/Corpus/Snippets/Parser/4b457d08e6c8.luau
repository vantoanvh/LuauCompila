
        declare extern type Foo with
            [string]: number
            -- can only have one indexer
            [number]: number
        end
        