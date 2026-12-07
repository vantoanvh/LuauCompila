
type Foo1 = number
type Foo2 = { number }
type Foo3 = Part
type Foo4 = Foo1
type Foo5<X> = X

function myfunc(f1: Foo1, f2: Foo2, f3: Foo3, f4: Foo4, f5: Foo5<number>)
end

function myfuncerr(f1: Foo1<string>, f2: Foo5)
end

