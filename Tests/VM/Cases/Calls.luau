--!optimize 2
--!strict

--[[
	Call protocol cases: argument and result adjustment, tail calls, method calls, protected calls, and error values.

	Design Notes
		Error positions are normalized away inside messages, so line behavior is checked with uncaught errors.
]]

const Types = require("../Types")

const ParameterNames: { string } = {}
const ArgumentValues: { string } = {}
const ReturnValues: { string } = {}
const ManyArgumentValues: { string } = {}

for Index = 1, 100 do
	table.insert(ParameterNames, `p{Index}`)
	table.insert(ArgumentValues, `{Index}`)
	table.insert(ReturnValues, `{Index * 2}`)
end

for Index = 1, 240 do
	table.insert(ManyArgumentValues, `{Index}`)
end

const ManyParametersSource = `local function f({table.concat(ParameterNames, ", ")}) return p1 + p50 + p100 end return f({table.concat(ArgumentValues, ", ")}), f(1), pcall(f)`
const ManyArgumentsSource = `local function count(...) return select("#", ...), (select(100, ...)) end return count({table.concat(ArgumentValues, ", ")})`
const ManyReturnsSource = `local function f() return {table.concat(ReturnValues, ", ")} end local a, b, c = f() local t = \{f()\} return a, b, c, #t, t[100], select("#", f()), (select(-1, f()))`

const Cases: { Types.Case } = {
	{
		Name = "calls/fixed-args-and-results",
		Source = [=[
			local function f(a, b)
				return a + b, a - b
			end
			local sum, difference = f(10, 3)
			return sum, difference
		]=],
	},
	{
		Name = "calls/missing-arguments-are-nil",
		Source = [=[
			local function f(a, b, c)
				return a, b, c
			end
			return f(1)
		]=],
	},
	{
		Name = "calls/extra-arguments-ignored",
		Source = [=[
			local function f(a)
				return a
			end
			return f(1, 2, 3, 4, 5)
		]=],
	},
	{
		Name = "calls/results-padded-with-nil",
		Source = [=[
			local function f()
				return 1, 2
			end
			local a, b, c, d = f()
			return a, b, c, d
		]=],
	},
	{
		Name = "calls/results-truncated",
		Source = [=[
			local function f()
				return 1, 2, 3
			end
			local a, b = f()
			local c = f()
			return a, b, c
		]=],
	},
	{
		Name = "calls/no-results-as-nil",
		Source = [=[
			local function f() end
			local a = f()
			local b, c = f()
			return a, b, c, select("#", f())
		]=],
	},
	{
		Name = "calls/multret-as-last-argument",
		Source = [=[
			local function produce()
				return 1, 2, 3
			end
			local function count(...)
				return select("#", ...)
			end
			return count(produce()), count(produce(), produce()), count(0, produce()), count(produce(), 0)
		]=],
	},
	{
		Name = "calls/parenthesized-call-truncates",
		Source = [=[
			local function produce()
				return 1, 2, 3
			end
			local function count(...)
				return select("#", ...)
			end
			return count((produce())), count(((produce()))), select("#", (produce()))
		]=],
	},
	{
		Name = "calls/multret-in-return",
		Source = [=[
			local function produce()
				return 1, 2, 3
			end
			local function outer()
				return 0, produce()
			end
			local function outerTruncated()
				return 0, (produce())
			end
			return select("#", outer()), select("#", outerTruncated()), outer()
		]=],
	},
	{
		Name = "calls/many-parameters",
		Source = ManyParametersSource,
	},
	{
		Name = "calls/many-arguments",
		Source = ManyArgumentsSource,
	},
	{
		Name = "calls/many-return-values",
		Source = ManyReturnsSource,
	},
	{
		Name = "calls/many-returns-through-unpack",
		Source = [=[
			local t = {}
			for i = 1, 200 do
				t[i] = i
			end
			local function pass(...)
				return ...
			end
			return select("#", pass(table.unpack(t))), (select(200, pass(table.unpack(t)))), select("#", table.unpack(t, 1, 150))
		]=],
	},
	{
		Name = "calls/argument-evaluation-order",
		Source = [=[
			local log = {}
			local function note(value)
				log[#log + 1] = value
				return value
			end
			local function f(a, b, c)
				return a + b + c
			end
			local result = f(note(1), note(2), note(3))
			return result, table.concat(log, ",")
		]=],
	},
	{
		Name = "calls/callee-evaluated-before-arguments",
		Source = [=[
			local log = {}
			local function getFunction()
				log[#log + 1] = "callee"
				return function(...)
					return select("#", ...)
				end
			end
			local function argument()
				log[#log + 1] = "arg"
				return 1
			end
			return getFunction()(argument(), argument()), table.concat(log, ",")
		]=],
	},
	{
		Name = "calls/function-returning-function",
		Source = [=[
			local function f()
				return function(x)
					return function(y)
						return x + y
					end
				end
			end
			return f()(1)(2)
		]=],
	},
	{
		Name = "calls/modify-parameters",
		Source = [=[
			local function f(a, b)
				a = a + 1
				b = b or "default"
				return a, b
			end
			local x = 5
			local first, second = f(x)
			return x, first, second
		]=],
	},
	{
		Name = "calls/tail-call-basic",
		Source = [=[
			local function inner(a, b)
				return a * b
			end
			local function outer(a)
				return inner(a, 2)
			end
			return outer(21)
		]=],
	},
	{
		Name = "calls/tail-call-mutual-recursion",
		Source = [=[
			local ping, pong
			function ping(n)
				if n == 0 then
					return "ping"
				end
				return pong(n - 1)
			end
			function pong(n)
				if n == 0 then
					return "pong"
				end
				return ping(n - 1)
			end
			return ping(5001), pong(5001)
		]=],
	},
	{
		Name = "calls/tail-call-multret",
		Source = [=[
			local function produce(...)
				return ...
			end
			local function relay(...)
				return produce(...)
			end
			return select("#", relay()), select("#", relay(nil)), select("#", relay(1, nil, nil)), relay(1, 2, 3)
		]=],
	},
	{
		Name = "calls/tail-call-to-builtin",
		Source = [=[
			local function viaSelect(...)
				return select(2, ...)
			end
			local function viaUnpack(t)
				return table.unpack(t)
			end
			local function viaTostring(x)
				return tostring(x)
			end
			return viaSelect("a", "b", "c"), viaUnpack({ 1, 2, 3 }), viaTostring(12)
		]=],
	},
	{
		Name = "calls/tail-call-non-function-error",
		Source = [=[
			local value = 5
			local function f()
				return value()
			end
			return pcall(f)
		]=],
	},
	{
		Name = "calls/tail-call-method",
		Source = [=[
			local object = { n = 3 }
			function object:double()
				return self.n * 2
			end
			local function f(o)
				return o:double()
			end
			return f(object), f({ n = 10, double = object.double })
		]=],
	},
	{
		Name = "calls/recursion-depth-150",
		Source = [=[
			local function depth(n)
				if n == 0 then
					return 0
				end
				return 1 + depth(n - 1)
			end
			return depth(150)
		]=],
	},
	{
		Name = "calls/recursion-depth-1000",
		Source = [=[
			local function depth(n)
				if n == 0 then
					return 0
				end
				return 1 + depth(n - 1)
			end
			return depth(1000)
		]=],
	},
	{
		Name = "calls/recursion-multiple-results",
		Source = [=[
			local function pair(n)
				if n == 0 then
					return 0, 1
				end
				local a, b = pair(n - 1)
				return b, a + b
			end
			return pair(20)
		]=],
	},
	{
		Name = "calls/ackermann-small",
		Source = [=[
			local function ack(m, n)
				if m == 0 then
					return n + 1
				elseif n == 0 then
					return ack(m - 1, 1)
				end
				return ack(m - 1, ack(m, n - 1))
			end
			return ack(2, 3), ack(3, 3)
		]=],
	},
	{
		Name = "calls/deep-call-chain",
		Source = [=[
			local function f1(x) return x + 1 end
			local function f2(x) return f1(x) + 1 end
			local function f3(x) return f2(x) + 1 end
			local function f4(x) return f3(x) + 1 end
			local function f5(x) return f4(x) + 1 end
			local function f6(x) return f5(x) + 1 end
			local function f7(x) return f6(x) + 1 end
			local function f8(x) return f7(x) + 1 end
			local function f9(x) return f8(x) + 1 end
			local function f10(x) return f9(x) + 1 end
			return f10(0), f10(100)
		]=],
	},
	{
		Name = "calls/namecall-table-method",
		Source = [=[
			local account = { balance = 100 }
			function account:deposit(amount)
				self.balance += amount
				return self
			end
			function account:get()
				return self.balance
			end
			return account:deposit(50):deposit(25):get()
		]=],
	},
	{
		Name = "calls/namecall-with-dot-vs-colon",
		Source = [=[
			local object = { name = "obj" }
			function object:describe(suffix)
				return self.name .. (suffix or "")
			end
			return object:describe("!"), object.describe(object, "?"), object.describe({ name = "other" })
		]=],
	},
	{
		Name = "calls/namecall-string-methods",
		Source = [=[
			local s = "Hello World"
			return s:upper(), s:lower(), s:len(), s:sub(1, 5), s:rep(2, "-"), ("%d-%s"):format(5, "x"), s:byte(1), s:find("World")
		]=],
	},
	{
		Name = "calls/namecall-string-literal",
		Source = [=[
			return ("abc"):upper(), ("x"):rep(3), #("abc"):rep(2)
		]=],
	},
	{
		Name = "calls/namecall-on-number-error",
		Source = [=[
			local n = 5
			return pcall(function()
				return n:foo()
			end)
		]=],
	},
	{
		Name = "calls/namecall-on-nil-error",
		Source = [=[
			local x = nil
			return pcall(function()
				return x:method()
			end)
		]=],
	},
	{
		Name = "calls/namecall-missing-method-error",
		Source = [=[
			local t = {}
			return pcall(function()
				return t:nomethod(1)
			end)
		]=],
	},
	{
		Name = "calls/namecall-missing-string-method-error",
		Source = [=[
			local s = "abc"
			return pcall(function()
				return s:nomethod()
			end)
		]=],
	},
	{
		Name = "calls/namecall-non-function-field-error",
		Source = [=[
			local t = { field = 5 }
			return pcall(function()
				return t:field()
			end)
		]=],
	},
	{
		Name = "calls/namecall-chained-multret",
		Source = [=[
			local object = {}
			function object:values()
				return 1, 2, 3
			end
			function object:self()
				return self
			end
			return object:self():self():values()
		]=],
	},
	{
		Name = "calls/namecall-with-varargs",
		Arguments = { "a", "b" },
		Source = [=[
			local object = {}
			function object:join(...)
				return table.concat({ ... }, "+")
			end
			return object:join(...), object:join(1, ...), object:join()
		]=],
	},
	{
		Name = "calls/functions-in-table-fields",
		Source = [=[
			local library = {
				add = function(a, b)
					return a + b
				end,
				nested = {
					mul = function(a, b)
						return a * b
					end,
				},
			}
			library.sub = function(a, b)
				return a - b
			end
			return library.add(1, 2), library.nested.mul(3, 4), library.sub(5, 3), library["add"](10, 20)
		]=],
	},
	{
		Name = "calls/function-as-argument-callbacks",
		Source = [=[
			local function apply(f, ...)
				return f(...)
			end
			local function map(t, f)
				local out = {}
				for i, v in ipairs(t) do
					out[i] = f(v, i)
				end
				return out
			end
			local doubled = map({ 1, 2, 3 }, function(v)
				return v * 2
			end)
			return apply(math.max, 3, 9, 4), apply(string.rep, "ab", 2), table.concat(doubled, ","), apply(apply, apply, select, 2, "x", "y")
		]=],
	},
	{
		Name = "calls/call-non-function-values",
		Source = [=[
			local function try(value)
				return pcall(function()
					return value()
				end)
			end
			local a, b = try(nil)
			local c, d = try(5)
			local e, f = try("str")
			local g, h = try({})
			local i, j = try(true)
			return a, b, c, d, e, f, g, h, i, j
		]=],
	},
	{
		Name = "calls/call-nil-field-and-global",
		Source = [=[
			local t = {}
			local a, b = pcall(function()
				t.missing()
			end)
			local c, d = pcall(function()
				undefinedFunction()
			end)
			local e, f = pcall(function()
				t.a.b()
			end)
			return a, b, c, d, e, f
		]=],
	},
	{
		Name = "calls/pcall-success-and-failure-results",
		Source = [=[
			local function ok(...)
				return ...
			end
			local function fail()
				error("failed", 0)
			end
			return pcall(ok, 1, 2, 3), pcall(fail)
		]=],
	},
	{
		Name = "calls/pcall-result-counts",
		Source = [=[
			return select("#", pcall(function() end)), select("#", pcall(function() return nil end)), select("#", pcall(error)), select("#", pcall(error, nil)), select("#", pcall(error, "x", 0))
		]=],
	},
	{
		Name = "calls/pcall-non-function",
		Source = [=[
			local a, b = pcall(nil)
			local c, d = pcall(5)
			local e, f = pcall({})
			local g, h = pcall()
			return a, b, c, d, e, f, g, h
		]=],
	},
	{
		Name = "calls/pcall-builtin-functions",
		Source = [=[
			local a, b = pcall(tostring, 12)
			local c, d = pcall(math.floor, "x")
			local e, f = pcall(string.rep)
			local g, h = pcall(setmetatable, 1, 2)
			return a, b, c, d, e, f, g, h
		]=],
	},
	{
		Name = "calls/pcall-nested",
		Source = [=[
			local a, b, c = pcall(pcall, error, "inner", 0)
			local d, e = pcall(pcall)
			local f, g, h = pcall(pcall, function()
				return "x", "y"
			end)
			return a, b, c, d, e, f, g, h
		]=],
	},
	{
		Name = "calls/pcall-in-tail-position",
		Source = [=[
			local function f(x)
				return pcall(function()
					if x then
						error("tail failure", 0)
					end
					return "fine"
				end)
			end
			return f(false), f(true)
		]=],
	},
	{
		Name = "calls/error-with-string-levels",
		Source = [=[
			local function level0()
				error("zero", 0)
			end
			local function level1()
				error("one", 1)
			end
			local function level2()
				error("two", 2)
			end
			local function default()
				error("default")
			end
			local a, b = pcall(level0)
			local c, d = pcall(level1)
			local e, f = pcall(level2)
			local g, h = pcall(default)
			return a, b, c, d, e, f, g, h
		]=],
	},
	{
		Name = "calls/error-level-two-from-nested-call",
		Source = [=[
			local function check(value)
				if type(value) ~= "number" then
					error("expected number", 2)
				end
				return value
			end
			local function user()
				return check("text")
			end
			return pcall(user)
		]=],
	},
	{
		Name = "calls/error-non-string-values",
		Source = [=[
			local tableError = { code = 7 }
			local function throw(value)
				error(value)
			end
			local a, b = pcall(throw, tableError)
			local c, d = pcall(throw, nil)
			local e, f = pcall(throw, 42)
			local g, h = pcall(throw, true)
			local i, j = pcall(throw, 1.5)
			local k, l = pcall(throw, throw)
			return a, b == tableError, b.code, c, d, e, f, g, h, i, j, k, l == throw
		]=],
	},
	{
		Name = "calls/error-no-arguments",
		Source = [=[
			local a, b = pcall(error)
			local c, d = pcall(function()
				error()
			end)
			return a, b, c, d
		]=],
	},
	{
		Name = "calls/error-number-with-level-not-prefixed",
		Source = [=[
			local a, b = pcall(error, 5, 1)
			local c, d = pcall(error, "text", 1)
			local e, f = pcall(error, "text", 2)
			return a, b, c, d, e, f
		]=],
	},
	{
		Name = "calls/error-rethrow-preserves-value",
		Source = [=[
			local original = { reason = "kept" }
			local ok, err = pcall(function()
				local innerOk, innerErr = pcall(error, original)
				error(innerErr)
			end)
			local ok2, err2 = pcall(function()
				local innerOk, innerErr = pcall(error, "message", 0)
				error(innerErr, 0)
			end)
			return ok, err == original, ok2, err2
		]=],
	},
	{
		Name = "calls/error-in-nested-pcall-handled-inside",
		Source = [=[
			local log = {}
			local ok, value = pcall(function()
				local innerOk, innerErr = pcall(function()
					error("inner", 0)
				end)
				log[#log + 1] = tostring(innerOk) .. ":" .. tostring(innerErr)
				return "outer fine"
			end)
			return ok, value, table.concat(log)
		]=],
	},
	{
		Name = "calls/xpcall-handler-receives-message",
		Source = [=[
			local ok, result = xpcall(function()
				error("boom", 0)
			end, function(message)
				return "handled: " .. message
			end)
			return ok, result
		]=],
	},
	{
		Name = "calls/xpcall-success-passes-arguments-and-results",
		Source = [=[
			return xpcall(function(a, b)
				return a + b, a * b
			end, function(message)
				return "never"
			end, 3, 4)
		]=],
	},
	{
		Name = "calls/xpcall-handler-sees-error-value",
		Source = [=[
			local payload = { code = 5 }
			local seen
			local ok, result = xpcall(function()
				error(payload)
			end, function(value)
				seen = value
				return value.code + 1
			end)
			return ok, result, seen == payload
		]=],
	},
	{
		Name = "calls/xpcall-handler-runtime-error-message",
		Source = [=[
			local ok, result = xpcall(function()
				local t = nil
				return t.field
			end, function(message)
				return message
			end)
			return ok, result
		]=],
	},
	{
		Name = "calls/xpcall-handler-multiple-returns-truncated",
		Source = [=[
			return xpcall(function()
				error("x", 0)
			end, function()
				return 1, 2, 3
			end)
		]=],
	},
	{
		Name = "calls/xpcall-handler-itself-errors",
		Source = [=[
			local ok, result = xpcall(function()
				error("first", 0)
			end, function()
				error("second", 0)
			end)
			return ok, type(result)
		]=],
	},
	{
		Name = "calls/xpcall-invalid-handler",
		Source = [=[
			local a, b = pcall(xpcall, function() end)
			local c, d = pcall(xpcall, function() end, 5)
			return a, b, c, d
		]=],
	},
	{
		Name = "calls/xpcall-nested-in-pcall-and-handler-calls",
		Source = [=[
			local log = {}
			local ok, err = pcall(function()
				xpcall(function()
					error("one", 0)
				end, function(message)
					log[#log + 1] = message
					error("two", 0)
				end)
				error("three", 0)
			end)
			return ok, err, table.concat(log, ",")
		]=],
	},
	{
		Name = "calls/assert-forms",
		Source = [=[
			local a, b, c = assert(1, 2, 3)
			local d, e = pcall(assert, false)
			local f, g = pcall(assert, nil, "custom message")
			local h, i = pcall(assert, false, 42)
			local tableMessage = {}
			local j, k = pcall(assert, false, tableMessage)
			local l, m = pcall(assert)
			return a, b, c, d, e, f, g, h, i, j, k == tableMessage, l, m, select("#", assert(true))
		]=],
	},
	{
		Name = "calls/select-count-and-index",
		Source = [=[
			return select("#"), select("#", nil), select("#", nil, nil), select(2, "a", "b", "c"), select(3, "a", "b", "c"), select(4, "a", "b", "c")
		]=],
	},
	{
		Name = "calls/select-negative-and-errors",
		Source = [=[
			local a, b = pcall(select, 0, 1)
			local c, d = pcall(select, -5, 1, 2)
			local e, f = pcall(select, "x", 1)
			return select(-1, "a", "b", "c"), select(-2, "a", "b", "c"), a, b, c, d, e, f
		]=],
	},
	{
		Name = "calls/unpack-ranges-in-calls",
		Source = [=[
			local t = { 1, 2, 3, 4, 5 }
			local function sum(...)
				local total = 0
				for i = 1, select("#", ...) do
					total += (select(i, ...))
				end
				return total
			end
			return sum(table.unpack(t)), sum(table.unpack(t, 2)), sum(table.unpack(t, 2, 3)), sum(table.unpack(t, 4, 3))
		]=],
	},
	{
		Name = "calls/builtin-calls-with-fewer-arguments",
		Source = [=[
			local a, b = pcall(math.abs)
			local c, d = pcall(string.upper)
			local e, f = pcall(tostring)
			local g, h = pcall(tonumber)
			local i, j = pcall(type)
			local k, l = pcall(rawequal, 1)
			return a, b, c, d, e, f, g, h, i, j, k, l
		]=],
	},
	{
		Name = "calls/tostring-tonumber-calls",
		Source = [=[
			return tostring(nil), tostring(true), tostring(12), tostring(1.5), tostring("s"), tonumber("10"), tonumber("0x10"), tonumber("z", 36), tonumber("  5  "), tonumber("5x"), tonumber(nil), tonumber("101", 2)
		]=],
	},
	{
		Name = "calls/default-parameter-idiom",
		Source = [=[
			local function f(a, b)
				a = a or 10
				b = b == nil and 20 or b
				return a, b
			end
			local x1, y1 = f()
			local x2, y2 = f(1, false)
			local x3, y3 = f(false, nil)
			return x1, y1, x2, y2, x3, y3
		]=],
	},
	{
		Name = "calls/function-with-no-return-in-expression",
		Source = [=[
			local function noop() end
			local t = { noop(), noop() }
			local s = tostring(noop())
			return #t, s, type(noop()) == "nil" or "typed"
		]=],
	},
	{
		Name = "calls/call-statement-results-discarded",
		Source = [=[
			local count = 0
			local function f()
				count += 1
				return count, count
			end
			f()
			f()
			f()
			return count
		]=],
	},
	{
		Name = "calls/call-with-nil-arguments-count",
		Source = [=[
			local function count(...)
				return select("#", ...)
			end
			return count(nil), count(nil, nil), count(1, nil), count(nil, 1), count(table.unpack({}, 1, 3))
		]=],
	},
	{
		Name = "calls/stack-overflow-is-catchable",
		Source = [=[
			local function recurse(n)
				return 1 + recurse(n + 1)
			end
			local ok, err = pcall(recurse, 1)
			return ok, type(err)
		]=],
	},
	{
		Name = "calls/call-error-line-uncaught",
		Source = [=[
			local function thrower()
				error("thrown from function")
			end

			local function caller()
				thrower()
			end

			caller()
		]=],
	},
	{
		Name = "calls/call-nil-line-uncaught",
		Source = [=[
			local t = {}

			local function f()
				return 1
			end

			f()
			t.missing(1, 2)
		]=],
	},
	{
		Name = "calls/register-logic-and-division-forms",
		Source = [=[
			local a, b, zero = 6, 3, 0
			local c = a and b
			local d = a or b
			local e = zero and a
			local f = nil and a
			local g = a and 5
			local h = f or 7
			local i = a or 5
			local j = f and 5
			local k = a / b
			local l = b / a
			local m = a / zero
			return c, d, e, f, g, h, i, j, k, l, m
		]=],
	},
	{
		Name = "calls/namecall-multret-and-vararg-arguments",
		Arguments = { "a", "b" },
		Source = [=[
			local object = {}
			function object:collect(...)
				return select("#", ...), ...
			end
			local function pair()
				return 1, 2
			end
			return object:collect(pair()), object:collect(pair(), pair()), object:collect(...), object:collect(0, ...), object:collect((pair()))
		]=],
	},
	{
		Name = "calls/namecall-on-deep-receiver-chains",
		Source = [=[
			local root = { a = { b = { c = { value = 5, get = function(self, extra)
				return self.value + (extra or 0)
			end } } } }
			local function path()
				return root.a.b.c
			end
			return root.a.b.c:get(), root.a.b.c:get(10), path():get(1), root["a"]["b"].c:get(2)
		]=],
	},
	{
		Name = "calls/many-arguments-near-register-limit",
		Source = `local function count(...) return select("#", ...), (select(-1, ...)) end return count({table.concat(ManyArgumentValues, ", ")})`,
	},
	{
		Name = "calls/return-hundreds-of-values",
		Source = `local function produce() return {table.concat(ManyArgumentValues, ", ")} end local t = \{ produce() \} return #t, t[1], t[240], select("#", produce()), (select(200, produce()))`,
	},
	{
		Name = "calls/unpack-thousands-through-vararg-function",
		Source = [=[
			local t = table.create(5000, 1)
			for i = 1, 5000 do
				t[i] = i
			end
			local function count(...)
				return select("#", ...), (select(-1, ...)), (select(2500, ...))
			end
			local function forward(...)
				return count(...)
			end
			return forward(table.unpack(t)), forward(table.unpack(t, 1, 4000)), #{ table.unpack(t, 1, 3000) }
		]=],
	},
	{
		Name = "calls/pcall-nesting-depth",
		Source = [=[
			local function nest(depth)
				if depth == 0 then
					return "bottom"
				end
				local ok, value = pcall(nest, depth - 1)
				if ok then
					return value
				end
				return "failed"
			end
			return nest(10), nest(50), nest(150)
		]=],
	},
	{
		Name = "calls/pcall-nesting-beyond-c-stack-limit",
		Source = [=[
			local function nest(depth)
				if depth == 0 then
					return "bottom"
				end
				local ok, value = pcall(nest, depth - 1)
				if ok then
					return value
				end
				return "failed"
			end
			local result = nest(400)
			return result == "bottom" or result == "failed"
		]=],
	},
	{
		Name = "calls/deep-non-tail-recursion-5000",
		Source = [=[
			local function depth(n)
				if n == 0 then
					return 0
				end
				return 1 + depth(n - 1)
			end
			return depth(5000)
		]=],
	},
	{
		Name = "calls/stack-overflow-then-recover",
		Source = [=[
			local function recurse(n)
				return 1 + recurse(n + 1)
			end
			local ok1 = pcall(recurse, 1)
			local function fine(n)
				if n == 0 then
					return "recovered"
				end
				return fine(n - 1)
			end
			return ok1, fine(100), pcall(recurse, 1) == false
		]=],
	},
	{
		Name = "calls/call-through-pcall-with-method-and-varargs",
		Source = [=[
			local object = { value = 3 }
			function object:add(...)
				local total = self.value
				for _, v in { ... } do
					total += v
				end
				return total
			end
			return pcall(object.add, object, 1, 2), pcall(object.add), select("#", pcall(object.add, object))
		]=],
	},
	{
		Name = "calls/call-result-used-as-table-key-and-index",
		Source = [=[
			local function key()
				return "k"
			end
			local function index()
				return 2
			end
			local t = { [key()] = "v", [index()] = "two" }
			t[key() .. "2"] = "v2"
			t[index() + 1] = "three"
			return t.k, t[2], t.k2, t[3], t[index()], t[key()]
		]=],
	},
	{
		Name = "calls/function-values-compared-and-stored",
		Source = [=[
			local function f() end
			local g = f
			local t = { f, g, print }
			return f == g, t[1] == t[2], f == math.abs, math.abs == math.abs, tostring == tostring, rawequal(f, g)
		]=],
	},
	{
		Name = "calls/early-return-in-nested-blocks",
		Source = [=[
			local function classify(n)
				if n < 0 then
					return "negative"
				else
					for i = 1, 3 do
						if i == n then
							return "small " .. i
						end
					end
					while true do
						do
							return "large"
						end
					end
				end
			end
			return classify(-1), classify(2), classify(10)
		]=],
	},
	{
		Name = "calls/returning-nothing-versus-nil",
		Source = [=[
			local function nothing() end
			local function explicitNil()
				return nil
			end
			local function explicitNothing()
				return
			end
			return select("#", nothing()), select("#", explicitNil()), select("#", explicitNothing()), select("#", (nothing())), #{ nothing() }, #{ explicitNil() }
		]=],
	},
}

return Cases
