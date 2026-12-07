--!optimize 2
--!strict

--[[
	Closure creation, upvalue capture modes, upvalue closing, and closure identity.

	Design Notes
		Closure identity cases depend on stock DUPCLOSURE reusing a constant closure when captured values are rawequal.
]]

const Types = require("../Types")

const UpvalueDeclarations: { string } = {}
const UpvalueSum: { string } = {}
const UpvalueWrites: { string } = {}
const LocalDeclarations: { string } = {}

for Index = 1, 100 do
	table.insert(UpvalueDeclarations, `local u{Index} = {Index}`)
	table.insert(UpvalueSum, `u{Index}`)
	table.insert(UpvalueWrites, `u{Index} += 1`)
end

for Index = 1, 180 do
	table.insert(LocalDeclarations, `local v{Index} = {Index}`)
end

const ClosureFactories: { string } = {}

for Index = 1, 300 do
	table.insert(ClosureFactories, `functions[{Index}] = function() return {Index} + base end`)
end

const FactoryText = table.concat(ClosureFactories, "\n")

const ManyUpvalueSource = `{table.concat(UpvalueDeclarations, "\n")} local function sum() return {table.concat(UpvalueSum, " + ")} end local function bump() {table.concat(UpvalueWrites, " ")} end local before = sum() bump() bump() return before, sum(), u1, u100`

const Cases: { Types.Case } = {
	{
		Name = "closures/counter",
		Source = [=[
			local function Counter(start)
				local n = start
				return function()
					n += 1
					return n
				end
			end
			local a, b = Counter(0), Counter(100)
			a()
			a()
			b()
			return a(), b(), a()
		]=],
	},
	{
		Name = "closures/shared-upvalue-siblings",
		Source = [=[
			local function Pair()
				local value = 0
				local function get()
					return value
				end
				local function set(new)
					value = new
				end
				local function add(amount)
					value += amount
					return value
				end
				return get, set, add
			end
			local get, set, add = Pair()
			local before = get()
			set(10)
			add(5)
			return before, get(), add(1), get()
		]=],
	},
	{
		Name = "closures/upvalue-of-upvalue",
		Source = [=[
			local function Outer()
				local x = 1
				local function middle()
					local function inner()
						x += 1
						return x
					end
					return inner
				end
				return middle(), function()
					return x
				end
			end
			local inner, read = Outer()
			inner()
			inner()
			return read(), inner(), read()
		]=],
	},
	{
		Name = "closures/upvalue-of-upvalue-read-only",
		Source = [=[
			local a = 10
			local function f()
				return function()
					return function()
						return a + 1
					end
				end
			end
			return f()()()
		]=],
	},
	{
		Name = "closures/capture-by-value-immutable",
		Source = [=[
			local base = 10
			local function addBase(x)
				return x + base
			end
			return addBase(1), addBase(2)
		]=],
	},
	{
		Name = "closures/capture-by-reference-mutated",
		Source = [=[
			local value = 1
			local function read()
				return value
			end
			local first = read()
			value = 2
			local second = read()
			value += 3
			return first, second, read()
		]=],
	},
	{
		Name = "closures/write-through-closure-visible-outside",
		Source = [=[
			local value = "before"
			local function change()
				value = "after"
			end
			local seen = value
			change()
			return seen, value
		]=],
	},
	{
		Name = "closures/loop-local-fresh-per-iteration",
		Source = [=[
			local functions = {}
			for index = 1, 4 do
				local value = index * 10
				functions[index] = function()
					value += 1
					return value
				end
			end
			return functions[1](), functions[1](), functions[2](), functions[3](), functions[4]()
		]=],
	},
	{
		Name = "closures/numeric-for-variable-capture",
		Source = [=[
			local functions = {}
			for i = 1, 5 do
				functions[i] = function()
					return i
				end
			end
			local out = {}
			for i = 1, 5 do
				out[i] = functions[i]()
			end
			return table.concat(out, ",")
		]=],
	},
	{
		Name = "closures/numeric-for-variable-mutated-and-captured",
		Source = [=[
			local functions = {}
			for i = 1, 3 do
				i = i * 2
				functions[#functions + 1] = function()
					i += 1
					return i
				end
			end
			return functions[1](), functions[1](), functions[2](), functions[3]()
		]=],
	},
	{
		Name = "closures/generic-for-variable-capture",
		Source = [=[
			local functions = {}
			for key, value in pairs({ "x", "y", "z" }) do
				functions[key] = function()
					return key .. value
				end
			end
			return functions[1](), functions[2](), functions[3]()
		]=],
	},
	{
		Name = "closures/while-loop-body-local-capture",
		Source = [=[
			local functions, i = {}, 0
			while i < 3 do
				i += 1
				local current = i
				functions[i] = function()
					return current
				end
				current *= 2
			end
			return functions[1](), functions[2](), functions[3]()
		]=],
	},
	{
		Name = "closures/block-scope-closes-upvalue",
		Source = [=[
			local read, write
			do
				local hidden = 1
				read = function()
					return hidden
				end
				write = function(value)
					hidden = value
				end
			end
			local before = read()
			write(42)
			return before, read()
		]=],
	},
	{
		Name = "closures/break-closes-upvalues",
		Source = [=[
			local captured
			local out = {}
			for i = 1, 5 do
				local v = i
				captured = function()
					v += 100
					return v
				end
				if i == 3 then
					break
				end
			end
			return captured(), captured()
		]=],
	},
	{
		Name = "closures/continue-closes-upvalues",
		Source = [=[
			local functions = {}
			for i = 1, 4 do
				local v = i
				functions[i] = function()
					v += 1
					return v
				end
				if i % 2 == 0 then
					continue
				end
				v *= 10
			end
			return functions[1](), functions[2](), functions[3](), functions[4]()
		]=],
	},
	{
		Name = "closures/return-from-loop-closes-upvalues",
		Source = [=[
			local function make()
				for i = 1, 10 do
					local v = i * 3
					local function get()
						v += 1
						return v
					end
					if i == 4 then
						return get
					end
				end
			end
			local f = make()
			return f(), f()
		]=],
	},
	{
		Name = "closures/recursion-through-local-function",
		Source = [=[
			local function fact(n)
				if n <= 1 then
					return 1
				end
				return n * fact(n - 1)
			end
			return fact(1), fact(5), fact(10)
		]=],
	},
	{
		Name = "closures/recursion-through-forward-declared-local",
		Source = [=[
			local fib
			fib = function(n)
				if n < 2 then
					return n
				end
				return fib(n - 1) + fib(n - 2)
			end
			return fib(0), fib(1), fib(15)
		]=],
	},
	{
		Name = "closures/mutual-recursion",
		Source = [=[
			local isEven, isOdd
			function isEven(n)
				if n == 0 then
					return true
				end
				return isOdd(n - 1)
			end
			function isOdd(n)
				if n == 0 then
					return false
				end
				return isEven(n - 1)
			end
			return isEven(10), isOdd(10), isEven(7), isOdd(7)
		]=],
	},
	{
		Name = "closures/local-function-self-reference-identity",
		Source = [=[
			local function f()
				return f
			end
			return f() == f, f()() == f
		]=],
	},
	{
		Name = "closures/upvalue-reassigned-function",
		Source = [=[
			local function original()
				return "original"
			end
			local function caller()
				return original()
			end
			local first = caller()
			original = function()
				return "replaced"
			end
			return first, caller()
		]=],
	},
	{
		Name = "closures/many-upvalues",
		Source = ManyUpvalueSource,
	},
	{
		Name = "closures/returned-and-called-later",
		Source = [=[
			local function makeAdder(amount)
				return function(x)
					return x + amount
				end
			end
			local add5, add10 = makeAdder(5), makeAdder(10)
			return add5(1), add10(1), add5(add10(0))
		]=],
	},
	{
		Name = "closures/memoize",
		Source = [=[
			local calls = 0
			local function memoize(f)
				local cache = {}
				return function(n)
					local hit = cache[n]
					if hit == nil then
						hit = f(n)
						cache[n] = hit
					end
					return hit
				end
			end
			local square = memoize(function(n)
				calls += 1
				return n * n
			end)
			return square(4), square(4), square(5), square(4), calls
		]=],
	},
	{
		Name = "closures/memoized-fibonacci",
		Source = [=[
			local memo = {}
			local function fib(n)
				if n <= 2 then
					return 1
				end
				if memo[n] then
					return memo[n]
				end
				local result = fib(n - 1) + fib(n - 2)
				memo[n] = result
				return result
			end
			return fib(30), fib(50)
		]=],
	},
	{
		Name = "closures/generator-pattern",
		Source = [=[
			local function range(from, to)
				local current = from - 1
				return function()
					current += 1
					if current <= to then
						return current
					end
				end
			end
			local out = {}
			for value in range(3, 7) do
				out[#out + 1] = value
			end
			return table.concat(out, ",")
		]=],
	},
	{
		Name = "closures/compose-and-curry",
		Source = [=[
			local function compose(f, g)
				return function(...)
					return f(g(...))
				end
			end
			local function curry(f, a)
				return function(b)
					return f(a, b)
				end
			end
			local add = function(a, b)
				return a + b
			end
			local double = function(x)
				return x * 2
			end
			local addThenDouble = compose(double, add)
			return addThenDouble(3, 4), curry(add, 10)(5), compose(curry(add, 1), double)(5)
		]=],
	},
	{
		Name = "closures/y-combinator",
		Source = [=[
			local function Y(f)
				return (function(x)
					return x(x)
				end)(function(x)
					return f(function(...)
						return x(x)(...)
					end)
				end)
			end
			local factorial = Y(function(self)
				return function(n)
					if n == 0 then
						return 1
					end
					return n * self(n - 1)
				end
			end)
			return factorial(6)
		]=],
	},
	{
		Name = "closures/capture-parameters",
		Source = [=[
			local function bind(a, b, c)
				return function()
					a += 1
					return a + b + c
				end
			end
			local f = bind(1, 2, 3)
			return f(), f(), bind(0, 0, 0)()
		]=],
	},
	{
		Name = "closures/capture-vararg-derived",
		Arguments = { 7, 8, 9 },
		Source = [=[
			local first, second = ...
			local count = select("#", ...)
			local function summary()
				return first + second, count
			end
			return summary()
		]=],
	},
	{
		Name = "closures/capture-table-and-mutate",
		Source = [=[
			local state = { count = 0 }
			local function increment()
				state.count += 1
			end
			increment()
			increment()
			local alias = state
			state = { count = 100 }
			increment()
			return alias.count, state.count
		]=],
	},
	{
		Name = "closures/closure-in-closure-in-loop",
		Source = [=[
			local outer = {}
			for i = 1, 3 do
				local a = i
				outer[i] = function()
					local inner = {}
					for j = 1, 2 do
						local b = j
						inner[j] = function()
							a += 1
							b += 10
							return a * 100 + b
						end
					end
					return inner[1](), inner[2](), inner[1]()
				end
			end
			return outer[1](), outer[2](), outer[1]()
		]=],
	},
	{
		Name = "closures/deep-nesting-five-levels",
		Source = [=[
			local a = 1
			local function l1()
				local b = 2
				return function()
					local c = 3
					return function()
						local d = 4
						return function()
							local e = 5
							return function()
								a += 1
								b += 1
								c += 1
								d += 1
								e += 1
								return a + b + c + d + e
							end
						end
					end
				end
			end
			local f = l1()()()()
			return f(), f(), a
		]=],
	},
	{
		Name = "closures/repeat-until-captured-local",
		Source = [=[
			local functions, count = {}, 0
			repeat
				count += 1
				local value = count * 2
				functions[count] = function()
					return value
				end
			until value >= 6
			return functions[1](), functions[2](), functions[3]()
		]=],
	},
	{
		Name = "closures/constant-captured-is-folded",
		Source = [=[
			local K = 10
			local S = "const"
			local function f()
				return K * 2, S
			end
			return f()
		]=],
	},
	{
		Name = "closures/identity-no-upvalue-in-loop",
		DefaultCompileOnly = true,
		Source = [=[
			local functions = {}
			for i = 1, 3 do
				functions[i] = function()
					return 1
				end
			end
			return functions[1] == functions[2], functions[2] == functions[3], functions[1]() == functions[3]()
		]=],
	},
	{
		Name = "closures/identity-distinct-sites",
		Source = [=[
			local a = function()
				return 1
			end
			local b = function()
				return 1
			end
			return a == b, a == a
		]=],
	},
	{
		Name = "closures/identity-captured-equal-values",
		DefaultCompileOnly = true,
		Source = [=[
			local functions = {}
			for i = 1, 3 do
				local same = "equal"
				functions[i] = function()
					return same
				end
			end
			return functions[1] == functions[2], functions[1]() == functions[3]()
		]=],
	},
	{
		Name = "closures/identity-captured-different-values",
		Source = [=[
			local functions = {}
			for i = 1, 3 do
				functions[i] = function()
					return i
				end
			end
			return functions[1] == functions[2], functions[1](), functions[2](), functions[3]()
		]=],
	},
	{
		Name = "closures/identity-mutable-capture-never-shared",
		Source = [=[
			local functions = {}
			for i = 1, 2 do
				local counter = 0
				functions[i] = function()
					counter += 1
					return counter
				end
			end
			functions[1]()
			return functions[1] == functions[2], functions[1](), functions[2]()
		]=],
	},
	{
		Name = "closures/identity-reused-closure-shares-state-safely",
		Source = [=[
			local function make(value)
				return function()
					return value
				end
			end
			local a = make(1)
			local b = make(1)
			local c = make(2)
			return a == b, a == c, a(), b(), c()
		]=],
	},
	{
		Name = "closures/identity-table-capture",
		Source = [=[
			local shared = {}
			local function make(t)
				return function()
					return t
				end
			end
			local a, b, c = make(shared), make(shared), make({})
			return a == b, a == c, a() == b(), a() == c()
		]=],
	},
	{
		Name = "closures/function-as-table-key",
		Source = [=[
			local function make(n)
				return function()
					return n
				end
			end
			local f1, f2 = make(1), make(2)
			local registry = { [f1] = "one", [f2] = "two" }
			return registry[f1], registry[f2], registry[make(1)]
		]=],
	},
	{
		Name = "closures/method-style-with-self-capture",
		Source = [=[
			local object = { value = 5 }
			function object:getter()
				return function()
					self.value += 1
					return self.value
				end
			end
			local get = object:getter()
			return get(), get(), object.value
		]=],
	},
	{
		Name = "closures/closures-in-table-called-by-field",
		Source = [=[
			local function makeStack()
				local items, size = {}, 0
				return {
					push = function(value)
						size += 1
						items[size] = value
					end,
					pop = function()
						local value = items[size]
						items[size] = nil
						size -= 1
						return value
					end,
					size = function()
						return size
					end,
				}
			end
			local stack = makeStack()
			stack.push(1)
			stack.push(2)
			stack.push(3)
			local popped = stack.pop()
			return popped, stack.size(), stack.pop(), stack.pop(), stack.size()
		]=],
	},
	{
		Name = "closures/state-survives-pcall-error",
		Source = [=[
			local attempts = 0
			local function risky()
				attempts += 1
				if attempts < 3 then
					error("not yet", 0)
				end
				return "done"
			end
			local log = {}
			for _ = 1, 4 do
				local ok, value = pcall(risky)
				log[#log + 1] = tostring(ok) .. ":" .. value
			end
			return table.concat(log, ","), attempts
		]=],
	},
	{
		Name = "closures/upvalue-shared-with-coroutine",
		Source = [=[
			local total = 0
			local thread = coroutine.create(function()
				for i = 1, 3 do
					total += i
					coroutine.yield(total)
				end
			end)
			local out = {}
			for _ = 1, 3 do
				local _, value = coroutine.resume(thread)
				out[#out + 1] = value
				total *= 10
			end
			return table.concat(out, ","), total
		]=],
	},
	{
		Name = "closures/closure-created-in-coroutine-outlives-it",
		Source = [=[
			local thread = coroutine.create(function()
				local secret = "inside"
				local function reveal()
					secret = secret .. "!"
					return secret
				end
				coroutine.yield(reveal)
				return "finished"
			end)
			local _, reveal = coroutine.resume(thread)
			local first = reveal()
			local _, last = coroutine.resume(thread)
			return first, last, reveal(), coroutine.status(thread)
		]=],
	},
	{
		Name = "closures/closure-high-register-capture",
		Source = [=[
			local r1, r2, r3, r4, r5, r6, r7, r8, r9, r10 = 1, 2, 3, 4, 5, 6, 7, 8, 9, 10
			local r11, r12, r13, r14, r15, r16, r17, r18, r19, r20 = 11, 12, 13, 14, 15, 16, 17, 18, 19, 20
			local function f()
				r20 += 1
				r1 += 1
				return r1 + r20
			end
			return f(), f(), r1, r20
		]=],
	},
	{
		Name = "closures/shadowed-names-and-captures",
		Source = [=[
			local x = 1
			local function outer()
				local x = 2
				return function()
					local x = 3
					return function()
						return x
					end, x
				end
			end
			local inner, innerX = outer()()
			return x, inner(), innerX
		]=],
	},
	{
		Name = "closures/assigned-after-creation-via-multiple-assignment",
		Source = [=[
			local a, b = 1, 2
			local function swap()
				a, b = b, a
			end
			local function show()
				return a, b
			end
			swap()
			local x, y = show()
			swap()
			return x, y, show()
		]=],
	},
	{
		Name = "closures/call-through-closure-with-varargs-and-upvalue",
		Source = [=[
			local prefix = "p"
			local function wrap(f)
				return function(...)
					return prefix, f(...)
				end
			end
			local f = wrap(function(a, b)
				return a + b, select("#", a, b)
			end)
			prefix = "q"
			return f(1, 2)
		]=],
	},
	{
		Name = "closures/closure-in-conditional-expression",
		Source = [=[
			local flag = true
			local value = 5
			local f = if flag then function()
				return value
			end else function()
				return -value
			end
			flag = false
			local g = if flag then function()
				return value
			end else function()
				return -value
			end
			return f(), g()
		]=],
	},
	{
		Name = "closures/immediately-invoked",
		Source = [=[
			local x = (function(a, b)
				return a * b
			end)(6, 7)
			local y = (function(...)
				return select("#", ...)
			end)(1, nil, nil)
			return x, y
		]=],
	},
	{
		Name = "closures/typeof-and-tostring-prefix",
		Source = [=[
			local function f() end
			local closure = function() return f end
			return type(f), typeof(closure), string.sub(tostring(f), 1, 9), type(print)
		]=],
	},
	{
		Name = "closures/upvalue-error-line-uncaught",
		Source = [=[
			local data = nil
			local function reader()
				return data.value
			end
			local function wrapper()
				return reader()
			end
			return wrapper()
		]=],
	},
	{
		Name = "closures/error-unwinding-closes-upvalues",
		Source = [=[
			local functions = {}
			local ok, err = pcall(function()
				for i = 1, 3 do
					local v = i * 10
					functions[i] = function()
						v += 1
						return v
					end
					if i == 2 then
						error("stop", 0)
					end
				end
			end)
			return ok, err, #functions, functions[1](), functions[2](), functions[1](), functions[2]()
		]=],
	},
	{
		Name = "closures/error-unwinding-multiple-levels-closes-upvalues",
		Source = [=[
			local readers = {}
			local function level3()
				local c = "three"
				readers[3] = function()
					c = c .. "!"
					return c
				end
				error("deep", 0)
			end
			local function level2()
				local b = "two"
				readers[2] = function()
					b = b .. "!"
					return b
				end
				level3()
			end
			local function level1()
				local a = "one"
				readers[1] = function()
					a = a .. "!"
					return a
				end
				level2()
			end
			local ok, err = pcall(level1)
			return ok, err, readers[1](), readers[2](), readers[3](), readers[1](), readers[3]()
		]=],
	},
	{
		Name = "closures/error-in-generic-for-closes-loop-variables",
		Source = [=[
			local captured = {}
			local ok = pcall(function()
				for key, value in ipairs({ "a", "b", "c" }) do
					captured[key] = function()
						return key .. value
					end
					if key == 2 then
						error("break out", 0)
					end
				end
			end)
			return ok, #captured, captured[1](), captured[2]()
		]=],
	},
	{
		Name = "closures/error-in-while-loop-closes-body-locals",
		Source = [=[
			local captured
			local ok = pcall(function()
				local i = 0
				while true do
					i += 1
					local snapshot = i * 100
					captured = function()
						snapshot += 1
						return snapshot
					end
					if i == 4 then
						error("end", 0)
					end
				end
			end)
			return ok, captured(), captured()
		]=],
	},
	{
		Name = "closures/xpcall-handler-sees-live-upvalues",
		Source = [=[
			local state = "initial"
			local function work()
				local local_state = "inside"
				state = local_state
				error("failure", 0)
			end
			local ok, result = xpcall(work, function(message)
				state = state .. "+handler"
				return message
			end)
			return ok, result, state
		]=],
	},
	{
		Name = "closures/coroutine-dies-by-error-keeps-captured-locals",
		Source = [=[
			local reader
			local thread = coroutine.create(function()
				local secret = 10
				reader = function()
					secret += 1
					return secret
				end
				coroutine.yield()
				error("died", 0)
			end)
			coroutine.resume(thread)
			local before = reader()
			local ok, err = coroutine.resume(thread)
			return before, ok, err, reader(), reader(), coroutine.status(thread)
		]=],
	},
	{
		Name = "closures/coroutine-close-keeps-captured-locals",
		Source = [=[
			local reader, writer
			local thread = coroutine.create(function()
				local counter = 1
				reader = function()
					return counter
				end
				writer = function(value)
					counter = value
				end
				coroutine.yield()
				counter = -1
			end)
			coroutine.resume(thread)
			writer(5)
			local ok = coroutine.close(thread)
			writer(reader() * 2)
			return ok, reader(), coroutine.status(thread)
		]=],
	},
	{
		Name = "closures/upvalue-shared-between-coroutine-and-main-while-suspended",
		Source = [=[
			local shared = 0
			local function bump()
				shared += 1
				return shared
			end
			local thread = coroutine.wrap(function()
				local own = 100
				local function ownBump()
					own += 1
					return own
				end
				coroutine.yield(bump(), ownBump())
				coroutine.yield(bump(), ownBump())
			end)
			local a1, b1 = thread()
			bump()
			local a2, b2 = thread()
			return a1, b1, a2, b2, shared
		]=],
	},
	{
		Name = "closures/closure-captured-in-pcall-argument-position",
		Source = [=[
			local total = 0
			for i = 1, 3 do
				pcall(function()
					total += i
					if i == 2 then
						error("skip", 0)
					end
					total += 100
				end)
			end
			return total
		]=],
	},
	{
		Name = "closures/redefined-local-function-captures-new-binding",
		Source = [=[
			local function f()
				return 1
			end
			local g = function()
				return f()
			end
			local function f()
				return 2
			end
			return g(), f()
		]=],
	},
	{
		Name = "closures/same-name-local-in-nested-scopes-each-captured",
		Source = [=[
			local captured = {}
			local x = "outer"
			captured[1] = function()
				return x
			end
			do
				local x = "block"
				captured[2] = function()
					return x
				end
				do
					local x = "inner"
					captured[3] = function()
						return x
					end
				end
			end
			x = "outer changed"
			return captured[1](), captured[2](), captured[3]()
		]=],
	},
	{
		Name = "closures/many-locals-near-register-limit",
		Source = `{table.concat(LocalDeclarations, " ")} local function sum() return v1 + v90 + v180 end v1 = 1000 return sum(), v180, v90 + v180`,
	},
	{
		Name = "closures/three-hundred-closures-in-one-function",
		Source = `local functions = \{\} local base = 1000 {FactoryText} local sum = 0 for i = 1, 300 do sum += functions[i]() end return sum, functions[1](), functions[256](), functions[257](), functions[300]()`,
	},
	{
		Name = "closures/three-hundred-closures-capture-mutated-base",
		Source = `local functions = \{\} local base = 1000 {FactoryText} base = 5 return functions[1](), functions[150](), functions[300](), functions[1] == functions[2]`,
	},
}

return Cases
