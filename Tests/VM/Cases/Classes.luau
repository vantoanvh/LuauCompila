--!optimize 2
--!strict

--[[
	Experimental user-defined class cases: construction, inheritance, metamethods, private members, member errors, the class
	library and re-executed declarations. Compiled with classes on and compared against the stock command line with its class
	flags on.

	Design Notes
		Cases never return classes or objects, and never probe type, typeof, getmetatable, raw access or the full tostring text of
		them: the engines represent both as userdata, so those results differ from stock Luau by design.
		A chunk with exports cannot return values, and its export table holds the class, so the export case reports through error.
		At -O2 the compiler may inline a function that declares a class, which gives every inlined copy its own class constant, so
		cases that run one declaration several times only run with the default compile options.
]]

const Types = require("../Types")

const Cases = {
	{
		Name = "classes/construct-shape",
		Classes = true,
		Source = [=[
			class Point
				public x
				public y
				function sum(self) return self.x + self.y end
			end
			local n = 5
			local a = Point { x = 1, y = 2 }
			local b = Point { x = n, y = n * 2 }
			local c = Point { x = "s" }
			return a:sum(), b:sum(), b.x, c.x, c.y, a.sum == Point.sum
		]=],
	},
	{
		Name = "classes/construct-results",
		Classes = true,
		Source = [=[
			class Box
				public v
			end
			local function count(...) return select("#", ...) end
			local first, second = Box { v = 1 }
			local packed = { Box { v = 2 }, Box { v = 3 } }
			return count(Box { v = 1 }), first.v, second, #packed, packed[1].v, packed[2].v, (Box { v = 4 }).v
		]=],
	},
	{
		Name = "classes/construct-mismatch",
		Classes = true,
		Source = [=[
			class Point
				public x
				public y
			end
			local extra = Point { x = 1, y = 2, z = 3 }
			local partial = Point { x = 7 }
			local nested = Point { x = Point { x = 1, y = 1 }, y = nil }
			local props = { x = 10, y = 20 }
			local fromTable = Point(props)
			return extra.x, extra.y, partial.x, partial.y, nested.x.y, nested.y, fromTable.x, fromTable.y
		]=],
	},
	{
		Name = "classes/construct-props-index",
		Classes = true,
		Source = [=[
			class Pair
				public left
				public right
			end
			local log = {}
			local props = setmetatable({}, { __index = function(_, key)
				table.insert(log, key)
				return key .. "!"
			end })
			local p = Pair(props)
			return p.left, p.right, table.concat(log, ",")
		]=],
	},
	{
		Name = "classes/construct-non-class-callee",
		Classes = true,
		Source = [=[
			local function f(t) return t.a, t.b, t.c end
			local g = setmetatable({}, { __call = function(_, t) return t.a * 2 end })
			local x = 3
			local a, b, c = f { a = 1, b = x }
			return a, b, c, g { a = 21 }, select("#", f { a = 1 })
		]=],
	},
	{
		Name = "classes/construct-not-callable",
		Classes = true,
		Source = [=[
			local notAClass = 5
			return notAClass { a = 1 }
		]=],
	},
	{
		Name = "classes/user-init",
		Classes = true,
		Source = [=[
			class Counter
				public count
				public step
				function __init(self, start, step)
					self.count = start
					self.step = step or 1
				end
				function bump(self)
					self.count += self.step
					return self
				end
			end
			local c = Counter(10, 5)
			c:bump():bump()
			local d = Counter { count = 1 }
			return c.count, c.step, d.step, type(d.count)
		]=],
	},
	{
		Name = "classes/default-init-errors",
		Classes = true,
		Source = [=[
			class Point
				public x
			end
			class Other
				public x
			end
			local p = Point { x = 1 }
			local results = {}
			for _, attempt in {
				function() return Point() end,
				function() return Point(1, 2) end,
				function() return Point.__init(1, {}) end,
				function() return Point.__init(Point, {}) end,
				function() return Point.__init(Other { x = 1 }, {}) end,
				function() return Point(nil) end,
				function() Point.__init(p, { x = 9 }) return p.x end,
			} do
				table.insert(results, select(2, pcall(attempt)))
			end
			return table.unpack(results)
		]=],
	},
	{
		Name = "classes/private-field-constructor-required",
		Classes = true,
		Source = [=[
			class Secret
				private _value
				function get(self) return self._value end
			end
			open class Parent
				public a
				function __init(self, a) self.a = a end
			end
			class Child extends Parent
				public b
			end
			return select(2, pcall(function() return Secret { } end)), select(2, pcall(function() return Child { a = 1, b = 2 } end))
		]=],
	},
	{
		Name = "classes/inheritance",
		Classes = true,
		Source = [=[
			open class Animal
				public name
				function __init(self, name) self.name = name end
				function speak(self) return self.name .. " makes " .. self:sound() end
				function sound(self) return "noise" end
				function kind() return "animal" end
			end
			open class Dog extends Animal
				public tricks
				function __init(self, name, tricks)
					Animal.__init(self, name)
					self.tricks = tricks
				end
				function sound(self) return "woof" end
			end
			class Puppy extends Dog
				function sound(self) return "yip, " .. Dog.sound(self) end
			end
			local d = Dog("rex", 3)
			local p = Puppy("bit", 1)
			return d:speak(), p:speak(), Dog.kind(), Puppy.kind(), d.tricks, p.name, Dog.speak == Animal.speak,
				Puppy.sound == Dog.sound, class.isinstance(p, Animal), class.isinstance(d, Puppy)
		]=],
	},
	{
		Name = "classes/inheritance-default-init",
		Classes = true,
		Source = [=[
			open class Base
				public a
			end
			class Derived extends Base
				public b
				function total(self) return self.a + self.b end
			end
			local d = Derived { a = 1, b = 2 }
			local e = Derived({ a = 3, b = 4 })
			return d:total(), e:total(), class.classof(d) == Derived, class.isinstance(e, Base)
		]=],
	},
	{
		Name = "classes/inheritance-errors",
		Classes = true,
		Source = [=[
			class Closed
				public a
			end
			open class Base
				public a
				function f(self) return 1 end
			end
			local results = {}
			table.insert(results, select(2, pcall(function()
				class Child extends Closed end
			end)))
			table.insert(results, select(2, pcall(function()
				class Child extends Base
					public a
				end
			end)))
			table.insert(results, select(2, pcall(function()
				class Child extends Base
					function a(self) return 2 end
				end
			end)))
			table.insert(results, select(2, pcall(function()
				local notAClass = {}
				class Child extends notAClass end
			end)))
			table.insert(results, select(2, pcall(function()
				class Child extends Base
					function f(self) return 2 end
				end
				return Child { a = 1 }:f()
			end)))
			return table.unpack(results)
		]=],
	},
	{
		Name = "classes/metamethods-arithmetic",
		Classes = true,
		Source = [=[
			class V
				public x
				function __add(a, b) return V { x = a.x + b.x } end
				function __sub(a, b) return V { x = a.x - b.x } end
				function __mul(a, b) return V { x = a.x * (if type(b) == "number" then b else b.x) } end
				function __div(a, b) return V { x = a.x / b.x } end
				function __idiv(a, b) return V { x = a.x // b.x } end
				function __mod(a, b) return V { x = a.x % b.x } end
				function __pow(a, b) return V { x = a.x ^ b.x } end
				function __unm(a) return V { x = -a.x } end
				function __concat(a, b) return "V" .. a.x .. "|" .. b end
				function __len(a) return a.x * 10 end
			end
			local a, b = V { x = 7 }, V { x = 2 }
			return (a + b).x, (a - b).x, (a * b).x, (a * 3).x, (a / b).x, (a // b).x, (a % b).x, (a ^ b).x, (-a).x, a .. "!", #a
		]=],
	},
	{
		Name = "classes/metamethods-compare-call-iter",
		Classes = true,
		Source = [=[
			class N
				public v
				function __eq(a, b) return a.v == b.v end
				function __lt(a, b) return a.v < b.v end
				function __le(a, b) return a.v <= b.v end
				function __call(self, k) return self.v * k end
				function __tostring(self) return "N(" .. self.v .. ")" end
				function __iter(self)
					local i = 0
					return function()
						i += 1
						if i <= self.v then return i, i * i end
						return nil
					end
				end
			end
			local a, b, c = N { v = 1 }, N { v = 2 }, N { v = 1 }
			local squares = {}
			for i, sq in b do squares[i] = sq end
			return a == c, a ~= b, a == a, a < b, b <= a, a <= c, a(5), tostring(b), squares[1], squares[2], rawequal(a, c)
		]=],
	},
	{
		Name = "classes/metamethods-inherited",
		Classes = true,
		Source = [=[
			open class Base
				public v
				function __eq(a, b) return a.v == b.v end
				function __tostring(self) return "base " .. self.v end
			end
			class Derived extends Base
				function __tostring(self) return "derived " .. self.v end
			end
			local b, d = Base { v = 1 }, Derived { v = 1 }
			return b == d, tostring(b), tostring(d), d == Derived { v = 1 }, d == Derived { v = 2 }
		]=],
	},
	{
		Name = "classes/comparison-override-error",
		Classes = true,
		Source = [=[
			open class Base
				public v
				function __lt(a, b) return a.v < b.v end
			end
			local ok, message = pcall(function()
				class Derived extends Base
					function __lt(a, b) return a.v > b.v end
				end
			end)
			local ok2, message2 = pcall(function()
				class Derived extends Base
					function __add(a, b) return 1 end
				end
				return Derived { v = 1 } + Derived { v = 2 }
			end)
			return ok, message, ok2, message2
		]=],
	},
	{
		Name = "classes/tostring-prefix",
		Classes = true,
		Source = [=[
			class Plain
				public v
			end
			local text = tostring(Plain { v = 1 })
			return string.sub(text, 1, 8), string.sub(tostring(Plain), 1, 7), #text > 10
		]=],
	},
	{
		Name = "classes/private-members",
		Classes = true,
		Source = [=[
			class Account
				public owner
				private _balance
				private _log
				function __init(self, owner, balance)
					self.owner = owner
					self._balance = balance
					self._log = {}
				end
				private function _record(self, entry)
					table.insert(self._log, entry)
					return #self._log
				end
				function deposit(self, amount)
					self._balance += amount
					return self:_record("deposit " .. amount)
				end
				function balance(self) return self._balance end
				function history(self) return table.concat(self._log, ";") end
				function counter(self)
					return function(step)
						self._balance += step
						return self._balance
					end
				end
				function viaClass(self) return Account._record(self, "direct") end
			end
			local a = Account("ann", 10)
			local count = a:deposit(5)
			local bump = a:counter()
			bump(1)
			bump(2)
			return a.owner, a:balance(), count, a:viaClass(), a:history()
		]=],
	},
	{
		Name = "classes/private-inherited",
		Classes = true,
		Source = [=[
			open class Base
				private _secret
				function __init(self, s) self._secret = s end
				function secret(self) return self._secret end
			end
			class Derived extends Base
				private _extra
				function __init(self, s, e)
					Base.__init(self, s)
					self._extra = e
				end
				function both(self) return self:secret() .. "/" .. self._extra end
			end
			local d = Derived("a", "b")
			return d:both(), d:secret(), Base("z"):secret()
		]=],
	},
	{
		Name = "classes/private-errors",
		Classes = true,
		Source = [=[
			class A
				private _v
				function __init(self) self._v = 1 end
				private function _m(self) return 2 end
				function peek(self, other) return other._v end
				function poke(self, other) other._v = 3 end
				function instanceOnClass(self) return A._v end
				function method(self, other) return other._m end
			end
			class B
				public x
			end
			local a = A()
			local results = {}
			for _, attempt in {
				function() return a:peek({}) end,
				function() return a:peek(B { x = 1 }) end,
				function() return a:peek(5) end,
				function() return a:poke({}) end,
				function() return a:poke(B { x = 1 }) end,
				function() return a:poke(A) end,
				function() return a:instanceOnClass() end,
				function() return a:method(B) end,
				function() return a:method(A) end,
				function() return a:peek(a) end,
			} do
				local ok, value = pcall(attempt)
				table.insert(results, if ok then type(value) else value)
			end
			return table.unpack(results)
		]=],
	},
	{
		Name = "classes/member-errors",
		Classes = true,
		Source = [=[
			class Point
				public x
				function len(self) return 1 end
			end
			local p = Point { x = 1 }
			local results = {}
			for _, attempt in {
				function() return p.missing end,
				function() p.missing = 1 end,
				function() p.len = 1 end,
				function() return p[1] end,
				function() return p[true] end,
				function() return Point.x end,
				function() return Point.missing end,
				function() Point.x = 1 end,
				function() Point.len = 1 end,
				function() Point[1] = 1 end,
				function() return p:missing() end,
				function() return p:x() end,
				function() return Point:missing() end,
				function() p[string.rep("k", 70)] = 1 end,
				function() local k = string.rep("k", 70) Point[k] = 1 end,
			} do
				table.insert(results, select(2, pcall(attempt)))
			end
			return table.unpack(results)
		]=],
	},
	{
		Name = "classes/fields-and-statics",
		Classes = true,
		Source = [=[
			class Thing
				public a
				public b
				function static() return "static" end
				function getA(self) return self.a end
			end
			local t = Thing { a = 1 }
			t.b = "set"
			t.a = nil
			local key = "b"
			return t.a, t.b, t[key], t.static(), Thing.static(), t.getA == Thing.getA, t:getA()
		]=],
	},
	{
		Name = "classes/class-library",
		Classes = true,
		Source = [=[
			open class Base
				public v
			end
			class Derived extends Base
			end
			class Other
			end
			local b, d = Base { v = 1 }, Derived { v = 2 }
			local results = {
				class.isinstance(d, Base), class.isinstance(d, Derived), class.isinstance(b, Derived), class.isinstance(b, Other),
				class.isinstance(Base, Base), class.isinstance({}, Base), class.isinstance(nil, Base),
				class.classof(b) == Base, class.classof(d) == Derived, class.classof(Base), class.classof({}), class.classof(nil),
			}
			for _, attempt in {
				function() return class.isinstance() end,
				function() return class.isinstance(b) end,
				function() return class.isinstance(b, {}) end,
				function() return class.isinstance(b, b) end,
				function() return class.classof() end,
			} do
				table.insert(results, select(2, pcall(attempt)))
			end
			return table.unpack(results)
		]=],
	},
	{
		Name = "classes/export",
		Classes = true,
		Source = [=[
			export class Exported
				public v
				function get(self) return self.v end
			end
			local e = Exported { v = 4 }
			error(`{e:get()} {Exported.get(e)}`, 0)
		]=],
	},
	{
		Name = "classes/redeclared",
		Classes = true,
		DefaultCompileOnly = true,
		Source = [=[
			local function declare(tag)
				class Shared
					public v
					function tag() return tag end
				end
				return Shared
			end
			open class Base
				public v
			end
			local function declareChild(tag)
				class Child extends Base
					function tag() return tag end
				end
				return Child
			end
			local first = declare("first")
			local object = first { v = 1 }
			local second = declare("second")
			local childA, childB = declareChild("a"), declareChild("b")
			return first == second, first.tag(), object.tag(), childA == childB, childA.tag(), childB.tag(),
				class.isinstance(childA { v = 1 }, childB)
		]=],
	},
	{
		Name = "classes/redeclared-comparison",
		Classes = true,
		DefaultCompileOnly = true,
		Source = [=[
			local function declare()
				class Ordered
					public v
					function __lt(a, b) return a.v < b.v end
				end
				return Ordered
			end
			local first = declare()
			local ok, message = pcall(declare)
			return first { v = 1 } < first { v = 2 }, ok, message
		]=],
	},
	{
		Name = "classes/class-in-loop-and-closure",
		Classes = true,
		Source = [=[
			class Acc
				public total
				function add(self, n) self.total += n return self end
			end
			local made = {}
			for i = 1, 5 do
				made[i] = Acc { total = i }
			end
			local sum = 0
			for _, a in made do
				sum += a:add(10).total
			end
			local function make(n) return function() return Acc { total = n } end end
			return sum, make(3)().total
		]=],
	},
} :: { Types.Case }

return Cases
