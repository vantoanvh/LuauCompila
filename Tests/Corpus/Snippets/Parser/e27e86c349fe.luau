
        declare extern type Foo with
            read ReadOnlyMember: string
            write WriteOnlyMember: number
            ReadWriteMember: vector
            wRITE BadAttributeMember: buffer
        end
    