--!optimize 2
--!strict

--[[
	Global access cases: GETGLOBAL, SETGLOBAL, GETIMPORT at several depths, and replacement or shadowing of library names.

	Design Notes
		The test environment is a plain table, so chunk-defined globals are visible only within one run.
]]

const Types = require("../Types")

const GlobalAssignments: { string } = {}

for Index = 1, 300 do
	table.insert(GlobalAssignments, `g{Index} = {Index}`)
end

const ConstantPadding: { string } = {}

for Index = 1, 1100 do
	table.insert(ConstantPadding, `pad.k = {Index}.25`)
end

const PaddingText = table.concat(ConstantPadding, "\n")

const ManyGlobalsSource = `{table.concat(GlobalAssignments, "\n")} return g1, g100, g256, g257, g300, g301, g1 + g300`

const Cases: { Types.Case } = {
	{
		Name = "globals/set-and-get",
		Source = [=[
			number = 5
			text = "hello"
			flag = false
			record = { a = 1 }
			return number, text, flag, record.a
		]=],
	},
	{
		Name = "globals/undefined-reads-nil",
		Source = [=[
			return undefinedOne, undefinedTwo, type(undefinedThree), rawequal(missing, nil)
		]=],
	},
	{
		Name = "globals/assign-nil-removes",
		Source = [=[
			value = 10
			local before = value
			value = nil
			return before, value, type(value)
		]=],
	},
	{
		Name = "globals/false-versus-nil",
		Source = [=[
			a = false
			b = nil
			return a, b, a == false, b == nil, a == b, a == nil
		]=],
	},
	{
		Name = "globals/function-definition-and-call",
		Source = [=[
			function Add(a, b)
				return a + b
			end
			local alias = Add
			return Add(1, 2), alias(3, 4), type(Add)
		]=],
	},
	{
		Name = "globals/recursive-global-function",
		Source = [=[
			function fib(n)
				if n < 2 then
					return n
				end
				return fib(n - 1) + fib(n - 2)
			end
			return fib(12)
		]=],
	},
	{
		Name = "globals/call-before-definition-errors",
		Source = [=[
			local ok, err = pcall(function()
				return Later()
			end)
			function Later()
				return "defined"
			end
			return ok, err, Later()
		]=],
	},
	{
		Name = "globals/redefinition-visible-to-callers",
		Source = [=[
			function version()
				return 1
			end
			local function caller()
				return version()
			end
			local first = caller()
			function version()
				return 2
			end
			return first, caller()
		]=],
	},
	{
		Name = "globals/global-visible-across-closures",
		Source = [=[
			counter = 0
			local function increment()
				counter += 1
			end
			local function read()
				return counter
			end
			increment()
			increment()
			counter += 10
			return read(), counter
		]=],
	},
	{
		Name = "globals/compound-assignment-on-nil-errors",
		Source = [=[
			return pcall(function()
				missingCounter += 1
			end)
		]=],
	},
	{
		Name = "globals/or-default-idiom",
		Source = [=[
			count = (count or 0) + 1
			count = (count or 0) + 1
			name = name or "default"
			return count, name
		]=],
	},
	{
		Name = "globals/multiple-assignment-and-swap",
		Source = [=[
			a, b, c = 1, 2
			x, y = 10, 20
			x, y = y, x
			return a, b, c, x, y
		]=],
	},
	{
		Name = "globals/global-table-fields",
		Source = [=[
			config = {}
			config.depth = 3
			config.nested = { name = "n" }
			config.nested.name ..= "!"
			return config.depth, config.nested.name, config.missing
		]=],
	},
	{
		Name = "globals/nested-global-function-definitions",
		Source = [=[
			app = { util = { math = {} } }
			function app.util.math.double(x)
				return x * 2
			end
			function app.util:self()
				return self == app.util
			end
			return app.util.math.double(21), app.util:self()
		]=],
	},
	{
		Name = "globals/many-global-names",
		Source = ManyGlobalsSource,
	},
	{
		Name = "globals/local-shadows-global",
		Source = [=[
			name = "global"
			local name = "local"
			local inner = (function()
				return name
			end)()
			return name, inner
		]=],
	},
	{
		Name = "globals/local-initialized-from-same-named-global",
		Source = [=[
			value = 5
			local value = value + 1
			return value
		]=],
	},
	{
		Name = "globals/scope-end-reveals-global",
		Source = [=[
			shadowed = "global"
			do
				local shadowed = "local"
			end
			return shadowed
		]=],
	},
	{
		Name = "globals/builtin-function-shadowed-by-local",
		Source = [=[
			local type = function()
				return "shadow"
			end
			local select = function()
				return "selected"
			end
			return type(1), select(1, 2), typeof(1)
		]=],
	},
	{
		Name = "globals/builtin-function-replaced-by-assignment",
		Source = [=[
			local original = tostring
			tostring = function(value)
				return "custom"
			end
			local replaced = tostring(5)
			tostring = original
			return replaced, tostring(5)
		]=],
	},
	{
		Name = "globals/replace-type-after-use",
		Source = [=[
			local before = type(1)
			type = function()
				return "fake"
			end
			return before, type(1), typeof(1)
		]=],
	},
	{
		Name = "globals/replace-select-and-rawget",
		Source = [=[
			local a = select("#", 1, 2)
			select = function()
				return "S"
			end
			rawget = function(t, k)
				return "R"
			end
			return a, select("#", 1), rawget({ 1 }, 1)
		]=],
	},
	{
		Name = "globals/replace-pcall-and-error",
		Source = [=[
			local realPcall, realError = pcall, error
			error = function(message)
				return "swallowed " .. tostring(message)
			end
			local result = error("x")
			pcall = function(f)
				return "fake pcall", f()
			end
			local a, b = pcall(function()
				return "inner"
			end)
			error = realError
			pcall = realPcall
			return result, a, b, pcall(error, "real", 0)
		]=],
	},
	{
		Name = "globals/overwrite-library-table",
		Source = [=[
			math = { floor = function(x) return "floored" end, pi = 3 }
			return math.floor(2.5), math.pi, math.huge, math.max
		]=],
	},
	{
		Name = "globals/overwrite-library-table-with-nil-then-index-error",
		Source = [=[
			string = nil
			return pcall(function()
				return string.format("%d", 1)
			end)
		]=],
	},
	{
		Name = "globals/set-library-field",
		Source = [=[
			math.double = function(x)
				return x * 2
			end
			string.shout = function(s)
				return s:upper() .. "!"
			end
			return math.double(4), string.shout("hey"), ("abc"):shout()
		]=],
	},
	{
		Name = "globals/replace-library-function-field",
		Source = [=[
			local original = math.abs
			math.abs = function(x)
				return "patched"
			end
			local patched = math.abs(-1)
			math.abs = original
			return patched, math.abs(-1)
		]=],
	},
	{
		Name = "globals/replace-fastcall-library-field-at-runtime",
		Source = [=[
			local floor, max, byte = math.floor, math.max, string.byte
			math.floor = function()
				return "f"
			end
			math.max = function()
				return "m"
			end
			string.byte = function()
				return "b"
			end
			local a, b, c = math.floor(1.5), math.max(1, 2), string.byte("a")
			math.floor, math.max, string.byte = floor, max, byte
			return a, b, c, math.floor(1.5), math.max(1, 2), string.byte("a")
		]=],
	},
	{
		Name = "globals/import-depth-one",
		Source = [=[
			return type(math), type(string), type(table), type(bit32), typeof(vector), type(coroutine), type(buffer), type(utf8)
		]=],
	},
	{
		Name = "globals/import-depth-two",
		Source = [=[
			return math.pi, math.huge, string.format("%d", 5), bit32.band(12, 10), utf8.charpattern, type(table.unpack), type(coroutine.running), math.tau
		]=],
	},
	{
		Name = "globals/import-depth-three",
		Source = [=[
			return vector.zero.x, vector.one.y, vector.create(1, 2, 3).z, math.nothing
		]=],
	},
	{
		Name = "globals/import-depth-three-missing-error",
		Source = [=[
			return pcall(function()
				return math.nothing.field
			end)
		]=],
	},
	{
		Name = "globals/import-missing-library-field-call",
		Source = [=[
			return pcall(function()
				return string.nothing("x")
			end)
		]=],
	},
	{
		Name = "globals/import-undefined-library",
		Source = [=[
			return pcall(function()
				return notALibrary.field
			end)
		]=],
	},
	{
		Name = "globals/import-vs-assigned-global-same-name",
		Source = [=[
			local first = math.pi
			math.pi = 3
			local second = math.pi
			math.pi = first
			return first == second, second, math.pi == first
		]=],
	},
	{
		Name = "globals/import-after-library-field-removed",
		Source = [=[
			local saved = string.rep
			string.rep = nil
			local ok, err = pcall(function()
				return string.rep("x", 2)
			end)
			string.rep = saved
			return ok, err, string.rep("x", 2)
		]=],
	},
	{
		Name = "globals/undefined-print-call-error",
		Source = [=[
			return pcall(function()
				print("hello")
			end)
		]=],
	},
	{
		Name = "globals/undefined-library-value-types",
		Source = [=[
			return type(print), type(os), type(io), type(_G), type(_VERSION), type(getfenv), type(require), type(loadstring), type(collectgarbage)
		]=],
	},
	{
		Name = "globals/chunk-global-not-leaking-between-statements-order",
		Source = [=[
			local function reader()
				return late
			end
			local before = reader()
			late = "set"
			return before, reader()
		]=],
	},
	{
		Name = "globals/global-in-nested-closures",
		Source = [=[
			depth = 0
			local function level1()
				depth += 1
				return function()
					depth += 10
					return function()
						depth += 100
						return depth
					end
				end
			end
			return level1()()(), depth
		]=],
	},
	{
		Name = "globals/global-loop-variable-accumulation",
		Source = [=[
			total = 0
			for i = 1, 10 do
				total += i
			end
			product = 1
			local i = 1
			while i <= 5 do
				product *= i
				i += 1
			end
			return total, product
		]=],
	},
	{
		Name = "globals/global-as-table-key-and-value",
		Source = [=[
			key = "k"
			value = { 1, 2, 3 }
			local t = { [key] = value }
			t[key][2] = 20
			return t.k[2], value[2], t[key] == value
		]=],
	},
	{
		Name = "globals/global-tables-and-methods",
		Source = [=[
			Account = { balance = 0 }
			function Account:deposit(amount)
				self.balance += amount
				return self.balance
			end
			Account:deposit(10)
			Account:deposit(5)
			return Account.balance, Account.deposit(Account, 1)
		]=],
	},
	{
		Name = "globals/global-function-with-varargs",
		Source = [=[
			function gather(...)
				return select("#", ...), ...
			end
			return gather(1, nil, 3)
		]=],
	},
	{
		Name = "globals/global-assignment-error-line-uncaught",
		Source = [=[
			value = 1
			other = nil

			result = value + other
		]=],
	},
	{
		Name = "globals/global-call-nil-line-uncaught",
		Source = [=[
			ready = true

			if ready then
				undefinedFunction(1)
			end
		]=],
	},
	{
		Name = "globals/imports-after-more-than-1023-constants",
		Source = `local pad = \{\} {PaddingText} return math.pi, string.rep("ab", 2), bit32.band(12, 10), math.huge, type(pad.k), vector.zero, pad.k`,
	},
	{
		Name = "globals/global-assignment-after-more-than-1023-constants",
		Source = `local pad = \{\} {PaddingText} late = pad.k + 1 other = "text" return late, other, math.max(1, 2)`,
	},
	{
		Name = "globals/global-error-line-uncaught-after-many-constants",
		Source = `local pad = \{\} {PaddingText}\nlocal missing = nil\nreturn missing.field`,
	},
}

return Cases
