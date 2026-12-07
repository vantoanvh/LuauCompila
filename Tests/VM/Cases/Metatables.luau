--!optimize 2
--!strict

--[[
	Metatable cases: __index and __newindex dispatch, operator metamethods, comparison, __call, __len, __tostring, __metatable, and OOP patterns.
]]

const Types = require("../Types")

const Cases: { Types.Case } = {
	{
		Name = "metatables/index-table",
		Source = [=[
			local defaults = { color = "red", size = 5 }
			local t = setmetatable({ size = 10 }, { __index = defaults })
			return t.color, t.size, t.missing, rawget(t, "color"), defaults.size
		]=],
	},
	{
		Name = "metatables/index-function",
		Source = [=[
			local log = {}
			local t = setmetatable({ present = 1 }, {
				__index = function(self, key)
					log[#log + 1] = tostring(key)
					return "computed " .. tostring(key)
				end,
			})
			return t.present, t.absent, t[1], t[true], table.concat(log, ",")
		]=],
	},
	{
		Name = "metatables/index-chain",
		Source = [=[
			local a = { fromA = "a" }
			local b = setmetatable({ fromB = "b" }, { __index = a })
			local c = setmetatable({ fromC = "c" }, { __index = b })
			local d = setmetatable({}, { __index = c })
			return d.fromA, d.fromB, d.fromC, d.fromD, rawget(d, "fromA")
		]=],
	},
	{
		Name = "metatables/index-chain-mixed-function-and-table",
		Source = [=[
			local base = setmetatable({}, {
				__index = function(_, key)
					return "base:" .. key
				end,
			})
			local derived = setmetatable({ own = 1 }, { __index = base })
			return derived.own, derived.inherited, derived.other
		]=],
	},
	{
		Name = "metatables/index-existing-field-wins",
		Source = [=[
			local called = 0
			local t = setmetatable({ x = 1, y = false }, {
				__index = function()
					called += 1
					return "fallback"
				end,
			})
			return t.x, t.y, t.z, called
		]=],
	},
	{
		Name = "metatables/index-loop-error",
		Source = [=[
			local a, b = {}, {}
			setmetatable(a, { __index = b })
			setmetatable(b, { __index = a })
			return pcall(function()
				return a.missing
			end)
		]=],
	},
	{
		Name = "metatables/index-with-non-table-non-function",
		Source = [=[
			local t = setmetatable({}, { __index = "a string" })
			local u = setmetatable({}, { __index = 5 })
			return pcall(function()
				return t.len, t.missing
			end), pcall(function()
				return u.x
			end)
		]=],
	},
	{
		Name = "metatables/index-key-forms",
		Source = [=[
			local seen = {}
			local t = setmetatable({}, {
				__index = function(_, key)
					seen[#seen + 1] = type(key) .. ":" .. tostring(key)
					return key
				end,
			})
			local k = "dynamic"
			local a, b, c, d, e = t.name, t[1], t[300], t[k], t[1.5]
			return a, b, c, d, e, table.concat(seen, ",")
		]=],
	},
	{
		Name = "metatables/index-memoize-with-rawset",
		Source = [=[
			local computations = 0
			local cache = setmetatable({}, {
				__index = function(self, key)
					computations += 1
					local value = key * key
					rawset(self, key, value)
					return value
				end,
			})
			return cache[4], cache[4], cache[5], cache[4], computations
		]=],
	},
	{
		Name = "metatables/index-default-values-and-autovivification",
		Source = [=[
			local counts = setmetatable({}, {
				__index = function()
					return 0
				end,
			})
			for _, word in { "a", "b", "a", "a" } do
				counts[word] += 1
			end
			local tree = setmetatable({}, {
				__index = function(self, key)
					local child = setmetatable({}, getmetatable(self))
					rawset(self, key, child)
					return child
				end,
			})
			tree.a.b.c = 5
			return counts.a, counts.b, counts.c, tree.a.b.c, rawget(tree, "a") ~= nil
		]=],
	},
	{
		Name = "metatables/index-yields-inside-coroutine",
		Source = [=[
			local t = setmetatable({}, {
				__index = function(_, key)
					local value = coroutine.yield("need " .. key)
					return value
				end,
			})
			local thread = coroutine.create(function()
				return t.name .. "!"
			end)
			local _, first = coroutine.resume(thread)
			local _, second = coroutine.resume(thread, "answer")
			return first, second, coroutine.status(thread)
		]=],
	},
	{
		Name = "metatables/newindex-function",
		Source = [=[
			local log = {}
			local t = setmetatable({ existing = 1 }, {
				__newindex = function(self, key, value)
					log[#log + 1] = tostring(key) .. "=" .. tostring(value)
					rawset(self, key, value)
				end,
			})
			t.existing = 2
			t.fresh = 3
			t.fresh = 4
			t[1] = "n"
			return t.existing, t.fresh, t[1], table.concat(log, ",")
		]=],
	},
	{
		Name = "metatables/newindex-table-redirect",
		Source = [=[
			local storage = {}
			local t = setmetatable({}, { __newindex = storage })
			t.x = 1
			t[1] = "a"
			return rawget(t, "x"), storage.x, storage[1], t.x
		]=],
	},
	{
		Name = "metatables/newindex-chain",
		Source = [=[
			local last = {}
			local middle = setmetatable({}, { __newindex = last })
			local first = setmetatable({}, { __newindex = middle })
			first.key = "value"
			return rawget(first, "key"), rawget(middle, "key"), last.key
		]=],
	},
	{
		Name = "metatables/newindex-only-for-absent-keys",
		Source = [=[
			local count = 0
			local t = setmetatable({ a = 1 }, {
				__newindex = function(self, key, value)
					count += 1
					rawset(self, key, value)
				end,
			})
			t.a = 2
			t.b = 3
			t.b = 4
			t.b = nil
			t.b = 5
			return count, t.a, t.b
		]=],
	},
	{
		Name = "metatables/newindex-read-only-table",
		Source = [=[
			local function readOnly(source)
				return setmetatable({}, {
					__index = source,
					__newindex = function(_, key)
						error("attempt to modify read-only field " .. tostring(key), 0)
					end,
				})
			end
			local config = readOnly({ mode = "fast" })
			local ok, err = pcall(function()
				config.mode = "slow"
			end)
			return config.mode, ok, err
		]=],
	},
	{
		Name = "metatables/compound-assignment-uses-both-metamethods",
		Source = [=[
			local backing = { x = 10 }
			local log = {}
			local t = setmetatable({}, {
				__index = function(_, key)
					log[#log + 1] = "get " .. key
					return backing[key]
				end,
				__newindex = function(_, key, value)
					log[#log + 1] = "set " .. key
					backing[key] = value
				end,
			})
			t.x += 5
			t.x *= 2
			return backing.x, table.concat(log, ",")
		]=],
	},
	{
		Name = "metatables/raw-access-bypasses-metamethods",
		Source = [=[
			local t = setmetatable({}, {
				__index = function()
					return "meta"
				end,
				__newindex = function()
					error("blocked", 0)
				end,
			})
			rawset(t, "k", "raw")
			return t.k, t.other, rawget(t, "other"), rawget(t, "k"), pcall(function()
				t.z = 1
			end)
		]=],
	},
	{
		Name = "metatables/call-basic",
		Source = [=[
			local callable = setmetatable({ factor = 3 }, {
				__call = function(self, a, b)
					return self.factor * a + b
				end,
			})
			return callable(2, 1), callable(0, 0), pcall(callable, 5, 5)
		]=],
	},
	{
		Name = "metatables/call-varargs-and-multiple-results",
		Source = [=[
			local callable = setmetatable({}, {
				__call = function(self, ...)
					return select("#", ...), ...
				end,
			})
			return callable(), callable(nil), callable(1, 2, 3)
		]=],
	},
	{
		Name = "metatables/call-as-method",
		Source = [=[
			local object = {
				handler = setmetatable({}, {
					__call = function(self, caller, value)
						return caller == object, value
					end,
				}),
			}
			return object:handler(7), object.handler(object, 8)
		]=],
	},
	{
		Name = "metatables/call-tail-and-stored",
		Source = [=[
			local callable = setmetatable({}, {
				__call = function(self, n)
					return n + 1
				end,
			})
			local function viaTail(n)
				return callable(n)
			end
			local registry = { callable }
			return viaTail(1), registry[1](10), (callable(callable(0)))
		]=],
	},
	{
		Name = "metatables/call-non-callable-metatable",
		Source = [=[
			local t = setmetatable({}, { __call = 5 })
			return pcall(function()
				return t()
			end)
		]=],
	},
	{
		Name = "metatables/len-metamethod",
		Source = [=[
			local t = setmetatable({ 1, 2, 3 }, {
				__len = function(self)
					return 42
				end,
			})
			local u = setmetatable({}, {
				__len = function()
					return "text", "ignored"
				end,
			})
			return #t, #u, rawlen(t), #{ 1, 2 }
		]=],
	},
	{
		Name = "metatables/unm-metamethod",
		Source = [=[
			local t = setmetatable({ value = 5 }, {
				__unm = function(self)
					return { value = -self.value }
				end,
			})
			local negated = -t
			local u = setmetatable({}, {
				__unm = function(self, other)
					return self == other, rawequal(self, other)
				end,
			})
			return negated.value, -u
		]=],
	},
	{
		Name = "metatables/arithmetic-metamethods-both-operand-orders",
		Source = [=[
			local mt = {}
			local function new(value)
				return setmetatable({ value = value }, mt)
			end
			local function describe(x)
				return type(x) == "table" and "obj" .. x.value or tostring(x)
			end
			mt.__add = function(a, b)
				return "add(" .. describe(a) .. "," .. describe(b) .. ")"
			end
			mt.__sub = function(a, b)
				return "sub(" .. describe(a) .. "," .. describe(b) .. ")"
			end
			mt.__mul = function(a, b)
				return "mul(" .. describe(a) .. "," .. describe(b) .. ")"
			end
			mt.__div = function(a, b)
				return "div(" .. describe(a) .. "," .. describe(b) .. ")"
			end
			mt.__mod = function(a, b)
				return "mod(" .. describe(a) .. "," .. describe(b) .. ")"
			end
			mt.__pow = function(a, b)
				return "pow(" .. describe(a) .. "," .. describe(b) .. ")"
			end
			mt.__idiv = function(a, b)
				return "idiv(" .. describe(a) .. "," .. describe(b) .. ")"
			end
			local o, p = new(1), new(2)
			return o + p, o + 5, 5 + o, o - 5, 5 - o, o * 5, 5 * o, o / 5, 5 / o, o % 5, 5 % o, o ^ 5, 5 ^ o, o // 5, 5 // o
		]=],
	},
	{
		Name = "metatables/arithmetic-with-constant-operands",
		Source = [=[
			local t = setmetatable({}, {
				__add = function(a, b)
					return "add"
				end,
				__sub = function(a, b)
					return "sub"
				end,
				__mul = function(a, b)
					return "mul"
				end,
				__div = function(a, b)
					return "div"
				end,
				__mod = function(a, b)
					return "mod"
				end,
				__pow = function(a, b)
					return "pow"
				end,
				__idiv = function(a, b)
					return "idiv"
				end,
			})
			return t + 1, 1 + t, t - 1, 1 - t, t * 2, 2 * t, t / 2, 2 / t, t % 3, 3 % t, t ^ 2, 2 ^ t, t // 2, 2 // t
		]=],
	},
	{
		Name = "metatables/arithmetic-left-operand-metamethod-priority",
		Source = [=[
			local left = setmetatable({}, {
				__add = function()
					return "left"
				end,
			})
			local right = setmetatable({}, {
				__add = function()
					return "right"
				end,
			})
			local plain = {}
			return left + right, right + left, left + plain, plain + left, plain + right
		]=],
	},
	{
		Name = "metatables/arithmetic-metamethod-single-result",
		Source = [=[
			local t = setmetatable({}, {
				__add = function()
					return 1, 2, 3
				end,
				__sub = function() end,
			})
			local a, b = t + 1
			local c, d = t - 1
			return a, b, c, d, select("#", t + 1), select("#", t - 1)
		]=],
	},
	{
		Name = "metatables/arithmetic-metamethod-with-string-operand",
		Source = [=[
			local t = setmetatable({}, {
				__add = function(a, b)
					return type(a) .. "+" .. type(b)
				end,
			})
			return t + "5", "5" + t, t + 5, "abc" + t
		]=],
	},
	{
		Name = "metatables/arithmetic-missing-metamethod-error",
		Source = [=[
			local t = setmetatable({}, {
				__add = function()
					return 1
				end,
			})
			local function try(f)
				local ok, err = pcall(f)
				return err
			end
			return try(function()
				return t - 1
			end), try(function()
				return t * t
			end), try(function()
				return t // 1
			end), try(function()
				return -t
			end)
		]=],
	},
	{
		Name = "metatables/arithmetic-accumulator-class",
		Source = [=[
			local Vec = {}
			Vec.__index = Vec
			Vec.__add = function(a, b)
				return setmetatable({ x = a.x + b.x, y = a.y + b.y }, Vec)
			end
			Vec.__mul = function(a, b)
				if type(a) == "number" then
					return setmetatable({ x = a * b.x, y = a * b.y }, Vec)
				elseif type(b) == "number" then
					return setmetatable({ x = a.x * b, y = a.y * b }, Vec)
				end
				return a.x * b.x + a.y * b.y
			end
			Vec.__unm = function(a)
				return setmetatable({ x = -a.x, y = -a.y }, Vec)
			end
			Vec.__eq = function(a, b)
				return a.x == b.x and a.y == b.y
			end
			Vec.__tostring = function(a)
				return "(" .. a.x .. "," .. a.y .. ")"
			end
			local function new(x, y)
				return setmetatable({ x = x, y = y }, Vec)
			end
			local a, b = new(1, 2), new(3, 4)
			return tostring(a + b), tostring(2 * a), tostring(a * 3), a * b, tostring(-a), a == new(1, 2), a == b, a ~= b
		]=],
	},
	{
		Name = "metatables/concat-metamethod",
		Source = [=[
			local mt = {
				__concat = function(a, b)
					local left = type(a) == "table" and a.name or tostring(a)
					local right = type(b) == "table" and b.name or tostring(b)
					return left .. "&" .. right
				end,
			}
			local a = setmetatable({ name = "A" }, mt)
			local b = setmetatable({ name = "B" }, mt)
			return a .. b, a .. "s", "s" .. a, a .. 1, 1 .. a
		]=],
	},
	{
		Name = "metatables/concat-chain-right-associativity",
		Source = [=[
			local order = {}
			local mt = {
				__concat = function(a, b)
					order[#order + 1] = tostring(type(a) == "table" and a.id or a) .. "," .. tostring(type(b) == "table" and b.id or b)
					return setmetatable({ id = "r" .. #order }, getmetatable(type(a) == "table" and a or b))
				end,
			}
			local a = setmetatable({ id = "a" }, mt)
			local b = setmetatable({ id = "b" }, mt)
			local c = setmetatable({ id = "c" }, mt)
			local result = a .. b .. c
			return result.id, table.concat(order, ";")
		]=],
	},
	{
		Name = "metatables/concat-mixed-strings-and-metamethod",
		Source = [=[
			local t = setmetatable({}, {
				__concat = function(a, b)
					return "M"
				end,
			})
			return "a" .. "b" .. t, t .. "a" .. "b", "a" .. t .. "b"
		]=],
	},
	{
		Name = "metatables/eq-metamethod",
		Source = [=[
			local calls = 0
			local mt = {
				__eq = function(a, b)
					calls += 1
					return a.id == b.id
				end,
			}
			local a = setmetatable({ id = 1 }, mt)
			local b = setmetatable({ id = 1 }, mt)
			local c = setmetatable({ id = 2 }, mt)
			return a == b, a == c, a ~= b, a ~= c, a == a, calls
		]=],
	},
	{
		Name = "metatables/eq-result-coerced-to-boolean",
		Source = [=[
			local mt = {
				__eq = function()
					return "truthy"
				end,
			}
			local a, b = setmetatable({}, mt), setmetatable({}, mt)
			local nilMt = {
				__eq = function() end,
			}
			local c, d = setmetatable({}, nilMt), setmetatable({}, nilMt)
			return a == b, a ~= b, c == d, c ~= d
		]=],
	},
	{
		Name = "metatables/eq-not-called-for-different-types-or-primitives",
		Source = [=[
			local calls = 0
			local t = setmetatable({}, {
				__eq = function()
					calls += 1
					return true
				end,
			})
			return t == 1, t == "s", t == nil, 1 == t, t == {}, calls
		]=],
	},
	{
		Name = "metatables/eq-only-one-operand-has-metamethod",
		Source = [=[
			local mt = {
				__eq = function()
					return true
				end,
			}
			local with = setmetatable({}, mt)
			local without = {}
			return with == without, without == with, rawequal(with, without)
		]=],
	},
	{
		Name = "metatables/lt-le-metamethods",
		Source = [=[
			local mt = {}
			mt.__lt = function(a, b)
				return a.n < b.n
			end
			mt.__le = function(a, b)
				return a.n <= b.n
			end
			local function new(n)
				return setmetatable({ n = n }, mt)
			end
			local a, b = new(1), new(2)
			return a < b, b < a, a <= b, b <= a, a > b, b > a, a >= b, b >= a, a <= new(1), a < new(1)
		]=],
	},
	{
		Name = "metatables/le-without-lt-fallback",
		Source = [=[
			local onlyLt = setmetatable({}, {
				__lt = function()
					return true
				end,
			})
			local other = setmetatable({}, getmetatable(onlyLt))
			return pcall(function()
				return onlyLt <= other
			end)
		]=],
	},
	{
		Name = "metatables/lt-with-mixed-types-errors",
		Source = [=[
			local t = setmetatable({}, {
				__lt = function()
					return true
				end,
			})
			local function try(f)
				local ok, err = pcall(f)
				return ok, err
			end
			local a, b = try(function()
				return t < 5
			end)
			local c, d = try(function()
				return 5 < t
			end)
			local e, f = try(function()
				return t < "s"
			end)
			return a, b, c, d, e, f
		]=],
	},
	{
		Name = "metatables/lt-result-coerced-to-boolean",
		Source = [=[
			local t = setmetatable({}, {
				__lt = function()
					return 1
				end,
				__le = function() end,
			})
			local u = setmetatable({}, getmetatable(t))
			return t < u, t <= u, t > u, t >= u
		]=],
	},
	{
		Name = "metatables/sort-with-lt-metamethod",
		Source = [=[
			local mt = {
				__lt = function(a, b)
					return a.n < b.n
				end,
			}
			local items = {}
			for _, n in { 5, 2, 9, 1, 7, 3 } do
				items[#items + 1] = setmetatable({ n = n }, mt)
			end
			table.sort(items)
			local out = {}
			for i, item in items do
				out[i] = item.n
			end
			return table.concat(out, ",")
		]=],
	},
	{
		Name = "metatables/tostring-metamethod",
		Source = [=[
			local t = setmetatable({}, {
				__tostring = function()
					return "custom!"
				end,
			})
			return tostring(t), tostring(setmetatable({}, { __tostring = function() return "" end })), ("%s"):format(t), type(t)
		]=],
	},
	{
		Name = "metatables/tostring-non-string-result-error",
		Source = [=[
			local t = setmetatable({}, {
				__tostring = function()
					return 42
				end,
			})
			return pcall(tostring, t)
		]=],
	},
	{
		Name = "metatables/metatable-field-protects",
		Source = [=[
			local t = setmetatable({}, { __metatable = "locked" })
			local ok, err = pcall(setmetatable, t, {})
			local ok2, err2 = pcall(setmetatable, t, nil)
			return getmetatable(t), ok, err, ok2, err2
		]=],
	},
	{
		Name = "metatables/metatable-field-false-and-table-values",
		Source = [=[
			local protectedTable = {}
			local a = setmetatable({}, { __metatable = protectedTable })
			local b = setmetatable({}, { __metatable = false })
			local c = setmetatable({}, { __metatable = 5 })
			return getmetatable(a) == protectedTable, getmetatable(b), getmetatable(c), pcall(setmetatable, b, {})
		]=],
	},
	{
		Name = "metatables/getmetatable-and-setmetatable-basics",
		Source = [=[
			local mt = {}
			local t = {}
			local returned = setmetatable(t, mt)
			local before = getmetatable(t) == mt
			setmetatable(t, nil)
			return returned == t, before, getmetatable(t), getmetatable({}), getmetatable(1), getmetatable(nil), getmetatable(true)
		]=],
	},
	{
		Name = "metatables/string-metatable",
		Source = [=[
			local mt = getmetatable("")
			return type(mt), mt.__index == string, ("x").len == string.len, pcall(setmetatable, "x", {}), pcall(function()
				return ("x").nothing.deeper
			end)
		]=],
	},
	{
		Name = "metatables/setmetatable-argument-errors",
		Source = [=[
			local a, b = pcall(setmetatable, 1, {})
			local c, d = pcall(setmetatable, {}, 1)
			local e, f = pcall(setmetatable, {})
			local g, h = pcall(setmetatable)
			local i, j = pcall(getmetatable)
			return a, b, c, d, e, f, g, h, i, j
		]=],
	},
	{
		Name = "metatables/shared-metatable-between-objects",
		Source = [=[
			local shared = { __index = { kind = "shared" } }
			local a, b = setmetatable({}, shared), setmetatable({}, shared)
			shared.__index.kind = "changed"
			return a.kind, b.kind, getmetatable(a) == getmetatable(b)
		]=],
	},
	{
		Name = "metatables/metamethod-added-after-setmetatable",
		Source = [=[
			local mt = {}
			local t = setmetatable({}, mt)
			local before = pcall(function()
				return t + 1
			end)
			mt.__add = function()
				return "now"
			end
			mt.__index = function()
				return "dynamic"
			end
			return before, t + 1, t.anything
		]=],
	},
	{
		Name = "metatables/metamethod-removed-at-runtime",
		Source = [=[
			local mt = {
				__index = function()
					return "present"
				end,
			}
			local t = setmetatable({}, mt)
			local first = t.x
			mt.__index = nil
			return first, t.x
		]=],
	},
	{
		Name = "metatables/oop-class-and-instances",
		Source = [=[
			local Animal = {}
			Animal.__index = Animal
			function Animal.new(name, sound)
				return setmetatable({ name = name, sound = sound }, Animal)
			end
			function Animal:speak()
				return self.name .. " says " .. self.sound
			end
			function Animal:rename(name)
				self.name = name
				return self
			end
			local dog = Animal.new("Rex", "woof")
			local cat = Animal.new("Tom", "meow")
			return dog:speak(), cat:speak(), dog:rename("Max"):speak(), cat.name
		]=],
	},
	{
		Name = "metatables/oop-inheritance-and-super-calls",
		Source = [=[
			local Base = {}
			Base.__index = Base
			function Base.new(value)
				return setmetatable({ value = value }, Base)
			end
			function Base:describe()
				return "Base(" .. self.value .. ")"
			end
			function Base:double()
				return self.value * 2
			end

			local Derived = setmetatable({}, { __index = Base })
			Derived.__index = Derived
			function Derived.new(value, extra)
				local self = Base.new(value)
				self.extra = extra
				return setmetatable(self, Derived)
			end
			function Derived:describe()
				return "Derived[" .. Base.describe(self) .. "," .. self.extra .. "]"
			end

			local MoreDerived = setmetatable({}, { __index = Derived })
			MoreDerived.__index = MoreDerived
			function MoreDerived.new(value)
				return setmetatable(Derived.new(value, "more"), MoreDerived)
			end
			function MoreDerived:double()
				return Derived.double(self) + 1
			end

			local b, d, m = Base.new(1), Derived.new(2, "x"), MoreDerived.new(3)
			return b:describe(), d:describe(), m:describe(), b:double(), d:double(), m:double(), getmetatable(m) == MoreDerived
		]=],
	},
	{
		Name = "metatables/oop-tostring-and-eq-on-class",
		Source = [=[
			local Point = {}
			Point.__index = Point
			Point.__tostring = function(p)
				return "Point(" .. p.x .. ", " .. p.y .. ")"
			end
			Point.__eq = function(a, b)
				return a.x == b.x and a.y == b.y
			end
			Point.__lt = function(a, b)
				return a.x < b.x
			end
			Point.__le = function(a, b)
				return a.x <= b.x
			end
			Point.__len = function()
				return 2
			end
			Point.__call = function(self, dx)
				return setmetatable({ x = self.x + dx, y = self.y }, Point)
			end
			local p, q = setmetatable({ x = 1, y = 2 }, Point), setmetatable({ x = 1, y = 2 }, Point)
			return tostring(p), p == q, p < q, p <= q, #p, tostring(p(5)), tostring(p(1)(1))
		]=],
	},
	{
		Name = "metatables/namecall-through-index-function",
		Source = [=[
			local object = setmetatable({}, {
				__index = function(_, name)
					return function(self, ...)
						return name, select("#", ...)
					end
				end,
			})
			return object:anything(1, 2), object:other(), object.direct(object, 1)
		]=],
	},
	{
		Name = "metatables/namecall-method-from-inherited-table",
		Source = [=[
			local parent = { greet = function(self)
				return "hello from " .. self.name
			end }
			local child = setmetatable({ name = "child" }, { __index = parent })
			local grandchild = setmetatable({ name = "grandchild" }, { __index = child })
			return child:greet(), grandchild:greet(), pcall(function()
				return grandchild:missing()
			end)
		]=],
	},
	{
		Name = "metatables/proxy-newproxy-basic",
		Source = [=[
			local proxy = newproxy(true)
			local mt = getmetatable(proxy)
			mt.__index = function(_, key)
				return "proxy:" .. key
			end
			mt.__len = function()
				return 7
			end
			mt.__tostring = function()
				return "PROXY"
			end
			mt.__call = function(self, a)
				return a * 2
			end
			mt.__add = function()
				return "added"
			end
			return typeof(proxy), type(proxy), proxy.field, #proxy, tostring(proxy), proxy(21), proxy + 1
		]=],
	},
	{
		Name = "metatables/proxy-newproxy-newindex-and-eq",
		Source = [=[
			local store = {}
			local proxy = newproxy(true)
			local mt = getmetatable(proxy)
			mt.__newindex = function(_, key, value)
				store[key] = value
			end
			mt.__eq = function()
				return true
			end
			proxy.a = 1
			proxy.b = 2
			local other = newproxy(true)
			getmetatable(other).__eq = function()
				return true
			end
			return store.a, store.b, proxy == other, proxy == proxy, rawequal(proxy, other), pcall(function()
				return proxy.read
			end)
		]=],
	},
	{
		Name = "metatables/proxy-without-metatable-errors",
		Source = [=[
			local proxy = newproxy()
			local function try(f)
				local ok, err = pcall(f)
				return err
			end
			return typeof(proxy), getmetatable(proxy), try(function()
				return proxy.x
			end), try(function()
				proxy.x = 1
			end), try(function()
				return proxy + 1
			end), try(function()
				return #proxy
			end), try(function()
				return proxy()
			end)
		]=],
	},
	{
		Name = "metatables/access-counting-proxy",
		Source = [=[
			local reads, writes = 0, 0
			local function track(target)
				return setmetatable({}, {
					__index = function(_, key)
						reads += 1
						return target[key]
					end,
					__newindex = function(_, key, value)
						writes += 1
						target[key] = value
					end,
					__len = function()
						return #target
					end,
				})
			end
			local data = { 1, 2, 3 }
			local proxy = track(data)
			proxy[1] = proxy[1] + proxy[2]
			proxy[4] = #proxy
			return data[1], data[4], reads, writes
		]=],
	},
	{
		Name = "metatables/table-library-with-metatables",
		Source = [=[
			local t = setmetatable({ 1, 2, 3 }, {
				__index = function(_, i)
					return nil
				end,
				__len = function()
					return 2
				end,
			})
			return #t, table.concat(t, ","), select("#", table.unpack(t)), rawlen(t)
		]=],
	},
	{
		Name = "metatables/index-metamethod-error-message-from-nil-field",
		Source = [=[
			local t = setmetatable({}, { __index = {} })
			return pcall(function()
				return t.a.b
			end)
		]=],
	},
	{
		Name = "metatables/metatable-self-reference",
		Source = [=[
			local t = {}
			t.__index = t
			t.value = "self"
			setmetatable(t, t)
			return t.value, t.missing, getmetatable(t) == t
		]=],
	},
	{
		Name = "metatables/metamethod-arguments-identity",
		Source = [=[
			local seenSelf, seenKey, seenValue
			local t = setmetatable({}, {
				__index = function(self, key)
					seenSelf, seenKey = self, key
					return 1
				end,
				__newindex = function(self, key, value)
					seenSelf, seenKey, seenValue = self, key, value
				end,
			})
			local _ = t.read
			local readSelf, readKey = seenSelf, seenKey
			t.write = "v"
			return readSelf == t, readKey, seenSelf == t, seenKey, seenValue
		]=],
	},
	{
		Name = "metatables/metamethod-with-vectors-and-numbers-mixed",
		Source = [=[
			local mt = {
				__mul = function(a, b)
					return (type(a) == "number" and a or a.n) * (type(b) == "number" and b or b.n)
				end,
				__div = function(a, b)
					return "div"
				end,
			}
			local x = setmetatable({ n = 3 }, mt)
			return x * 4, 4 * x, x * x, x / 2, 2.5 * x
		]=],
	},
	{
		Name = "metatables/uncaught-metamethod-error-line",
		Source = [=[
			local t = setmetatable({}, {
				__add = function(a, b)
					return a.missing + b
				end,
			})

			local result = t + 1
			return result
		]=],
	},
	{
		Name = "metatables/index-chain-depth-limit",
		Source = [=[
			local function chain(depth)
				local t = { value = "found" }
				for _ = 1, depth do
					t = setmetatable({}, { __index = t })
				end
				return t
			end
			local function try(depth)
				local ok, value = pcall(function()
					return chain(depth).value
				end)
				return tostring(ok) .. " " .. tostring(value)
			end
			return try(1), try(50), try(98), try(99), try(100), try(101), try(150)
		]=],
	},
	{
		Name = "metatables/newindex-chain-depth-limit",
		Source = [=[
			local function chain(depth)
				local base = {}
				local t = base
				for _ = 1, depth do
					t = setmetatable({}, { __newindex = t })
				end
				return t, base
			end
			local function try(depth)
				local t, base = chain(depth)
				local ok, err = pcall(function()
					t.key = "set"
				end)
				return tostring(ok) .. " " .. tostring(base.key)
			end
			return try(1), try(50), try(98), try(99), try(100), try(101), try(150)
		]=],
	},
	{
		Name = "metatables/metamethods-on-getmetatable-replacement",
		Source = [=[
			local t = setmetatable({}, { __index = { a = 1 } })
			local first = t.a
			setmetatable(t, { __index = { a = 2 } })
			local second = t.a
			setmetatable(t, nil)
			return first, second, t.a
		]=],
	},
	{
		Name = "metatables/index-integer-keys-through-metamethods",
		Source = [=[
			local backing = { 10, 20, 30 }
			local t = setmetatable({}, {
				__index = backing,
				__newindex = backing,
				__len = function()
					return #backing
				end,
			})
			t[4] = 40
			t[1] = 11
			return t[1], t[2], t[4], #t, rawget(t, 1), backing[4], backing[1]
		]=],
	},
	{
		Name = "metatables/constant-key-forms-through-metamethods",
		Source = [=[
			local log = {}
			local t = setmetatable({}, {
				__index = function(_, key)
					log[#log + 1] = "get:" .. tostring(key)
					return key
				end,
				__newindex = function(_, key, value)
					log[#log + 1] = "set:" .. tostring(key) .. "=" .. tostring(value)
				end,
			})
			local _ = t.alpha, t[1], t[256], t[257], t[0], t[-1], t[1.5], t["beta"], t[true]
			t.alpha = 1
			t[1] = 2
			t[256] = 3
			t[257] = 4
			t[true] = 5
			t[2.5] = 6
			return table.concat(log, ",")
		]=],
	},
	{
		Name = "metatables/arithmetic-metamethod-on-both-with-different-metatables",
		Source = [=[
			local a = setmetatable({}, { __add = function() return "a.add" end, __lt = function() return true end })
			local b = setmetatable({}, { __add = function() return "b.add" end, __lt = function() return false end })
			return a + b, b + a, a < b, b < a, pcall(function()
				return a == b
			end)
		]=],
	},
	{
		Name = "metatables/comparison-metamethods-called-with-operands-swapped-for-greater",
		Source = [=[
			local log = {}
			local mt = {
				__lt = function(a, b)
					log[#log + 1] = "lt " .. a.id .. b.id
					return a.id < b.id
				end,
				__le = function(a, b)
					log[#log + 1] = "le " .. a.id .. b.id
					return a.id <= b.id
				end,
			}
			local a, b = setmetatable({ id = 1 }, mt), setmetatable({ id = 2 }, mt)
			local r1, r2, r3, r4 = a > b, a >= b, b > a, b >= a
			return r1, r2, r3, r4, table.concat(log, ",")
		]=],
	},
	{
		Name = "metatables/eq-metamethod-in-conditionals-and-table-keys",
		Source = [=[
			local mt = {
				__eq = function(a, b)
					return a.id == b.id
				end,
			}
			local a = setmetatable({ id = 1 }, mt)
			local b = setmetatable({ id = 1 }, mt)
			local t = { [a] = "a" }
			local result = {}
			if a == b then
				result[#result + 1] = "equal"
			end
			if a ~= b then
				result[#result + 1] = "different"
			end
			result[#result + 1] = tostring(t[b])
			result[#result + 1] = tostring(table.find({ a }, b))
			return table.concat(result, ",")
		]=],
	},
	{
		Name = "metatables/len-metamethod-with-table-library-and-loops",
		Source = [=[
			local t = setmetatable({}, {
				__len = function()
					return 3
				end,
				__index = function(_, i)
					return i * 11
				end,
			})
			local out = {}
			for i = 1, #t do
				out[i] = t[i]
			end
			return table.concat(out, ","), #t
		]=],
	},
	{
		Name = "metatables/tostring-through-concat-and-format",
		Source = [=[
			local t = setmetatable({}, {
				__tostring = function()
					return "OBJ"
				end,
			})
			return tostring(t) .. "!", string.format("%s|%s", t, tostring(t)), pcall(function()
				return "x" .. t
			end)
		]=],
	},
	{
		Name = "metatables/call-metamethod-chain-through-callable-callable",
		Source = [=[
			local inner = setmetatable({}, {
				__call = function(self, a)
					return "inner " .. tostring(a)
				end,
			})
			local outer = setmetatable({}, { __call = inner })
			return pcall(function()
				return outer(1)
			end)
		]=],
	},
	{
		Name = "metatables/index-on-vector-and-buffer-values",
		Source = [=[
			local v = vector.create(1, 2, 3)
			return v.x, v.y, v.z, pcall(function()
				return v.w
			end), pcall(function()
				return v.nothing
			end), pcall(function()
				return buffer.create(1).x
			end)
		]=],
	},
	{
		Name = "metatables/class-with-static-counter-and-private-state",
		Source = [=[
			local Counter = {}
			Counter.__index = Counter
			Counter.instances = 0
			function Counter.new()
				Counter.instances += 1
				local state = { count = 0 }
				return setmetatable({}, {
					__index = function(_, key)
						if key == "count" then
							return state.count
						end
						return Counter[key]
					end,
					__newindex = function(_, key, value)
						error("immutable: " .. key, 0)
					end,
				}), state
			end
			function Counter:describe()
				return "counter"
			end
			local a, stateA = Counter.new()
			local b = Counter.new()
			stateA.count = 5
			return a.count, b.count, a:describe(), Counter.instances, pcall(function()
				a.count = 1
			end)
		]=],
	},
	{
		Name = "metatables/multiple-inheritance-via-index-function",
		Source = [=[
			local function createClass(...)
				local parents = { ... }
				local class = {}
				setmetatable(class, {
					__index = function(_, key)
						for _, parent in parents do
							local value = parent[key]
							if value ~= nil then
								return value
							end
						end
						return nil
					end,
				})
				class.__index = class
				return class
			end
			local Named = { getName = function(self) return self.name end }
			local Aged = { getAge = function(self) return self.age end }
			local Person = createClass(Named, Aged)
			local p = setmetatable({ name = "Ann", age = 30 }, Person)
			return p:getName(), p:getAge(), p.missing
		]=],
	},
}

return Cases
