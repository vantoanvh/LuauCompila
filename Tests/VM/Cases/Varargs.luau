--!optimize 2
--!strict

--[[
	Vararg cases: PREPVARARGS and GETVARARGS forms, adjustment rules, and varargs flowing through calls, coroutines, and tables.
]]

const Types = require("../Types")

const ManyArguments: { unknown } = {}

for Index = 1, 120 do
	table.insert(ManyArguments, Index)
end

const Cases: { Types.Case } = {
	{
		Name = "varargs/main-chunk-passthrough",
		Arguments = { 1, "two", true },
		Source = [=[
			return ...
		]=],
	},
	{
		Name = "varargs/main-chunk-none",
		Source = [=[
			return select("#", ...), ...
		]=],
	},
	{
		Name = "varargs/main-chunk-count-with-nils",
		Arguments = { nil, nil, 3 },
		Source = [=[
			return select("#", ...), (select(3, ...))
		]=],
	},
	{
		Name = "varargs/main-chunk-many-arguments",
		Arguments = ManyArguments,
		Source = [=[
			local total = 0
			for i = 1, select("#", ...) do
				total += (select(i, ...))
			end
			return select("#", ...), total, (select(-1, ...))
		]=],
	},
	{
		Name = "varargs/local-from-vararg-fixed-counts",
		Arguments = { "a", "b", "c" },
		Source = [=[
			local x = ...
			local y, z = ...
			local p, q, r, s = ...
			return x, y, z, p, q, r, s
		]=],
	},
	{
		Name = "varargs/local-from-vararg-no-arguments",
		Source = [=[
			local x = ...
			local y, z = ...
			return x, y, z
		]=],
	},
	{
		Name = "varargs/parenthesized-truncation",
		Arguments = { 1, 2, 3 },
		Source = [=[
			local function count(...)
				return select("#", ...)
			end
			return count(...), count((...)), count(..., 0), count(0, ...), (...)
		]=],
	},
	{
		Name = "varargs/function-with-fixed-and-vararg-parameters",
		Source = [=[
			local function f(a, b, ...)
				return a, b, select("#", ...), ...
			end
			return f(1, 2, 3, 4, 5)
		]=],
	},
	{
		Name = "varargs/fewer-arguments-than-fixed-parameters",
		Source = [=[
			local function f(a, b, c, ...)
				return a, b, c, select("#", ...)
			end
			return f(1)
		]=],
	},
	{
		Name = "varargs/exactly-fixed-parameters",
		Source = [=[
			local function f(a, b, ...)
				return a, b, select("#", ...)
			end
			return f(1, 2)
		]=],
	},
	{
		Name = "varargs/nil-in-middle-and-end",
		Source = [=[
			local function f(...)
				return select("#", ...), ...
			end
			return f(nil), f(1, nil), f(nil, 2), f(1, nil, 3, nil, nil)
		]=],
	},
	{
		Name = "varargs/table-constructor-forms",
		Source = [=[
			local function f(...)
				local a = { ... }
				local b = { 0, ... }
				local c = { ..., 0 }
				local d = { x = 1, ... }
				local e = { (...) }
				return #a, #b, #c, #d, #e, c[1], c[2], d.x, d[1]
			end
			return f(10, 20, 30)
		]=],
	},
	{
		Name = "varargs/pack-with-select-count",
		Source = [=[
			local function pack(...)
				return { n = select("#", ...), ... }
			end
			local p = pack(1, nil, 3, nil)
			return p.n, p[1], p[2], p[3], p[4]
		]=],
	},
	{
		Name = "varargs/pass-through-calls",
		Source = [=[
			local function inner(...)
				return select("#", ...), ...
			end
			local function middle(...)
				return inner(...)
			end
			local function outer(...)
				return middle(...)
			end
			return outer(), outer(nil), outer(1, 2, 3)
		]=],
	},
	{
		Name = "varargs/prefix-and-suffix-arguments",
		Source = [=[
			local function f(...)
				return select("#", ...), ...
			end
			local function g(...)
				return f("pre", ...), f(..., "post")
			end
			return g(1, 2)
		]=],
	},
	{
		Name = "varargs/select-forms",
		Source = [=[
			local function f(...)
				return select(1, ...), select(2, ...), select(-1, ...), select(-2, ...), select(5, ...), select("#", select(2, ...))
			end
			return f("a", "b", "c")
		]=],
	},
	{
		Name = "varargs/select-multret-tail",
		Source = [=[
			local function f(...)
				return select(2, ...)
			end
			return f(1, 2, 3, 4), select("#", f(1)), select("#", f())
		]=],
	},
	{
		Name = "varargs/select-errors",
		Source = [=[
			local function f(...)
				return pcall(select, 0, ...)
			end
			local function g(...)
				return pcall(select, -10, ...)
			end
			return f(1, 2), g(1, 2)
		]=],
	},
	{
		Name = "varargs/sum-recursive-select",
		Source = [=[
			local function sum(first, ...)
				if select("#", ...) == 0 then
					return first or 0
				end
				return first + sum(...)
			end
			return sum(), sum(5), sum(1, 2, 3, 4, 5, 6, 7, 8, 9, 10)
		]=],
	},
	{
		Name = "varargs/numeric-for-over-select-count",
		Source = [=[
			local function f(...)
				local out = {}
				for i = 1, select("#", ...) do
					out[i] = tostring((select(i, ...)))
				end
				return table.concat(out, ",")
			end
			return f(), f(nil), f(1, nil, 3)
		]=],
	},
	{
		Name = "varargs/generic-for-with-vararg-explist",
		Source = [=[
			local function iterate(...)
				local count = 0
				for value in ... do
					count += 1
				end
				return count
			end
			local function counter(limit, control)
				if control < limit then
					return control + 1
				end
			end
			return iterate(counter, 4, 0)
		]=],
	},
	{
		Name = "varargs/vararg-in-boolean-expressions",
		Source = [=[
			local function f(...)
				return ... and "truthy" or "falsy", (... or "default"), not ...
			end
			return f(), f(false), f(0)
		]=],
	},
	{
		Name = "varargs/vararg-in-arithmetic-and-comparison",
		Source = [=[
			local function f(...)
				return ... + 1, ... == 5, ... < 10, #{ ... }
			end
			return f(5, 100)
		]=],
	},
	{
		Name = "varargs/vararg-in-string-library-calls",
		Source = [=[
			local function f(...)
				return string.format("%d-%s-%d", ...), table.concat({ ... }, "/")
			end
			local function g(...)
				return math.max(...), math.min(...), select("#", ...)
			end
			return f(3, "x", 1), g(3, 9, 1)
		]=],
	},
	{
		Name = "varargs/vararg-method-calls",
		Source = [=[
			local object = {}
			function object:count(...)
				return select("#", ...)
			end
			function object:forward(...)
				return self:count(...), self.count(self, ...), self.count(...)
			end
			return object:forward(1, 2, 3)
		]=],
	},
	{
		Name = "varargs/nested-functions-have-own-varargs",
		Source = [=[
			local function outer(...)
				local captured = select("#", ...)
				local function inner(...)
					return select("#", ...), captured
				end
				return inner(1, 2, 3, 4), inner()
			end
			return outer("a")
		]=],
	},
	{
		Name = "varargs/closure-captures-vararg-derived-values",
		Source = [=[
			local function make(...)
				local values = { ... }
				local count = select("#", ...)
				return function(index)
					return values[index], count
				end
			end
			local f = make("x", "y", "z")
			return f(1), f(3), f(4)
		]=],
	},
	{
		Name = "varargs/pcall-forwards-varargs",
		Source = [=[
			local function f(...)
				return pcall(function(a, b, ...)
					return a, b, select("#", ...)
				end, ...)
			end
			return f(1, 2, 3, 4), f()
		]=],
	},
	{
		Name = "varargs/pcall-error-with-varargs-message",
		Source = [=[
			local function f(...)
				return pcall(error, ...)
			end
			return f("message", 0), f({ 1 }, 1) , f()
		]=],
	},
	{
		Name = "varargs/xpcall-forwards-varargs",
		Source = [=[
			local function f(...)
				return xpcall(function(...)
					return select("#", ...), ...
				end, tostring, ...)
			end
			return f(7, 8, 9)
		]=],
	},
	{
		Name = "varargs/coroutine-wrap-with-varargs",
		Source = [=[
			local function f(...)
				local wrapped = coroutine.wrap(function(...)
					local first = { ... }
					local second = { coroutine.yield(#first, ...) }
					return #second, ...
				end)
				return wrapped(...), wrapped("a", "b")
			end
			return f(1, 2, 3)
		]=],
	},
	{
		Name = "varargs/coroutine-resume-and-yield-values",
		Source = [=[
			local thread = coroutine.create(function(a, b)
				local c, d = coroutine.yield(a + b, "yielded")
				local e = coroutine.yield(c, d, nil)
				return "done", e
			end)
			local r1 = table.pack(coroutine.resume(thread, 1, 2))
			local r2 = table.pack(coroutine.resume(thread, "c", "d"))
			local r3 = table.pack(coroutine.resume(thread, "last"))
			local r4 = table.pack(coroutine.resume(thread))
			return r1.n, r1[2], r1[3], r2.n, r2[2], r2[3], r2[4], r3.n, r3[2], r3[3], r4.n, r4[2]
		]=],
	},
	{
		Name = "varargs/pack-unpack-roundtrip-large",
		Source = [=[
			local function roundtrip(...)
				local packed = table.pack(...)
				return table.unpack(packed, 1, packed.n)
			end
			return select("#", roundtrip()), select("#", roundtrip(nil, nil)), select("#", roundtrip(1, nil, 3, nil)), roundtrip(1, 2, 3)
		]=],
	},
	{
		Name = "varargs/forwarding-many-values",
		Source = [=[
			local function count(...)
				return select("#", ...)
			end
			local function forward(...)
				return count(...)
			end
			local t = {}
			for i = 1, 180 do
				t[i] = i
			end
			return forward(table.unpack(t)), forward(table.unpack(t, 1, 100)), forward(table.unpack(t, 1, 0))
		]=],
	},
	{
		Name = "varargs/returned-from-callbacks",
		Source = [=[
			local function apply(f, ...)
				return f(...)
			end
			local function varargsFunction(...)
				return ..., "end"
			end
			return apply(varargsFunction, 1, 2), apply(varargsFunction)
		]=],
	},
	{
		Name = "varargs/vararg-assigned-to-existing-locals",
		Source = [=[
			local function f(...)
				local a, b
				a, b = ...
				local t = {}
				t.x, t.y, t.z = ...
				return a, b, t.x, t.y, t.z
			end
			return f(1, 2)
		]=],
	},
	{
		Name = "varargs/vararg-with-tailcall-and-extra-results",
		Source = [=[
			local function produce(...)
				return ..., select("#", ...)
			end
			local function f(...)
				return produce(...)
			end
			return f(), f(1), f(1, 2)
		]=],
	},
	{
		Name = "varargs/string-arguments-through-vararg",
		Source = [=[
			local function f(...)
				local parts = {}
				for i = 1, select("#", ...) do
					parts[i] = (select(i, ...)):upper()
				end
				return table.concat(parts, "-")
			end
			return f("a", "b", "c")
		]=],
	},
	{
		Name = "varargs/vararg-error-on-nil-use",
		Source = [=[
			local function f(...)
				local value = ...
				return value.field
			end
			return pcall(f)
		]=],
	},
	{
		Name = "varargs/vararg-uncaught-error-line",
		Arguments = { 1, 2 },
		Source = [=[
			local function check(...)
				local a, b, c = ...

				return a + b + c
			end

			return check(...)
		]=],
	},
	{
		Name = "varargs/five-thousand-values-through-vararg-function",
		Source = [=[
			local t = {}
			for i = 1, 5000 do
				t[i] = i
			end
			local function f(...)
				local packed = { ... }
				return select("#", ...), #packed, packed[5000], (select(5000, ...)), (select(-1, ...))
			end
			return f(table.unpack(t))
		]=],
	},
	{
		Name = "varargs/vararg-return-and-table-pack-large",
		Source = [=[
			local t = {}
			for i = 1, 3000 do
				t[i] = i
			end
			local function pass(...)
				return ...
			end
			local packed = table.pack(pass(table.unpack(t)))
			return packed.n, packed[1], packed[3000]
		]=],
	},
	{
		Name = "varargs/vararg-in-method-call-on-string-and-table",
		Arguments = { 2, 5 },
		Source = [=[
			local s = "hello world"
			local function f(...)
				return s:sub(...), s:rep(...), ("x"):rep(...)
			end
			return f(...)
		]=],
	},
	{
		Name = "varargs/vararg-selecting-in-loops-with-nils",
		Arguments = { nil, "b", nil, "d", nil },
		Source = [=[
			local count = select("#", ...)
			local out = {}
			for i = 1, count do
				out[i] = tostring((select(i, ...)))
			end
			local packed = { n = count, ... }
			return count, table.concat(out, ","), packed.n, packed[2], packed[4]
		]=],
	},
	{
		Name = "varargs/vararg-forwarded-through-coroutine-wrap-chain",
		Source = [=[
			local function forward(...)
				return coroutine.wrap(function(...)
					return coroutine.wrap(function(...)
						return select("#", ...), ...
					end)(...)
				end)(...)
			end
			return forward(1, nil, 3, nil)
		]=],
	},
	{
		Name = "varargs/fixed-parameters-shadow-and-vararg-count",
		Source = [=[
			local function f(a, b, ...)
				local a, b = ...
				return a, b, select("#", ...)
			end
			return f(1, 2, 3, 4, 5), f(1, 2), f()
		]=],
	},
	{
		Name = "varargs/vararg-function-called-with-multret-everywhere",
		Source = [=[
			local function triple()
				return 1, 2, 3
			end
			local function count(...)
				return select("#", ...)
			end
			local function middle(...)
				return count(..., triple()), count(triple(), ...), count(triple(), triple(), ...)
			end
			return middle(), middle(nil), middle(1, 2)
		]=],
	},
}

return Cases
