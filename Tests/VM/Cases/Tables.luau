--!optimize 2
--!strict

--[[
	Table construction, indexing, and table library cases.

	Design Notes
		Large constructors and constant-index runs are generated so SETLIST batching, DUPTABLE limits, and GETTABLEN bounds are crossed.
]]

const Types = require("../Types")

const BigArray = string.rep("1,", 120)
const MediumArray = string.rep("7,", 60)
const BatchBoundary = string.rep("3,", 50)
const BatchBoundaryPlus = string.rep("3,", 51)

const WideKeys: { string } = {}
const HugeKeys: { string } = {}
const ManyConstants: { string } = {}
const IndexRun: { string } = {}
const IndexRead: { string } = {}
const NestedOpen: { string } = {}
const LongBody: { string } = {}

for Index = 1, 33 do
	table.insert(WideKeys, `k{Index} = {Index}`)
end

for Index = 1, 100 do
	table.insert(HugeKeys, `key{Index} = "v{Index}"`)
end

for Index = 1, 300 do
	table.insert(ManyConstants, `t.k{Index} = {Index}.5`)
end

for Index = 250, 262 do
	table.insert(IndexRun, `t[{Index}] = {Index}`)
	table.insert(IndexRead, `t[{Index}]`)
end

for Index = 1, 20 do
	table.insert(NestedOpen, "{ child = ")
end

for Index = 1, 33000 do
	table.insert(LongBody, `t.k = {Index}.5`)
end

const LongBodyText = table.concat(LongBody, "\n")

const Interleaved: { string } = {}
const ThousandElements: { string } = {}
const ComputedElements: { string } = {}

for Index = 1, 130 do
	table.insert(Interleaved, `{Index * 2}, k{Index} = {Index}`)
end

for Index = 1, 1000 do
	table.insert(ThousandElements, `{Index}`)
end

for Index = 1, 300 do
	table.insert(ComputedElements, `a + {Index}`)
end

const Cases: { Types.Case } = {
	{
		Name = "tables/empty-constructor",
		Source = [=[
			local t = {}
			return next(t), #t, type(t), typeof(t)
		]=],
	},
	{
		Name = "tables/array-constructor",
		Source = [=[
			local t = { 10, 20, 30 }
			return t[1], t[2], t[3], t[4], t[0], #t
		]=],
	},
	{
		Name = "tables/duptable-constant-keys",
		Source = [=[
			local t = { a = 1, b = "x", c = true, d = 2.5 }
			return t.a, t.b, t.c, t.d, t.e
		]=],
	},
	{
		Name = "tables/duptable-nil-values",
		Source = [=[
			local t = { a = nil, b = 1, c = nil }
			local count = 0
			for _ in t do
				count += 1
			end
			return t.a, t.b, t.c, count
		]=],
	},
	{
		Name = "tables/duptable-nested",
		Source = [=[
			local t = { a = { b = { c = 1, d = { e = "deep" } } }, f = { g = 2 } }
			return t.a.b.c, t.a.b.d.e, t.f.g, t.a.x
		]=],
	},
	{
		Name = "tables/duptable-fresh-per-evaluation",
		Source = [=[
			local list = {}
			for index = 1, 3 do
				list[index] = { x = index, y = { z = index } }
			end
			list[1].x = 100
			list[2].y.z = 200
			return list[1].x, list[2].x, list[3].x, list[1].y.z, list[2].y.z, list[1] == list[2]
		]=],
	},
	{
		Name = "tables/duptable-values-from-registers",
		Source = [=[
			local a, b = 5, "six"
			local t = { first = a, second = b, third = a + 1 }
			return t.first, t.second, t.third
		]=],
	},
	{
		Name = "tables/mixed-constructor",
		Source = [=[
			local t = { 1, 2, x = 3, [10] = 4, 5, y = 6 }
			return t[1], t[2], t[3], t.x, t[10], t.y, #t
		]=],
	},
	{
		Name = "tables/computed-keys",
		Source = [=[
			local key1, key2 = "dyn", 42
			local t = { [key1] = 1, [key2] = 2, [key1 .. "2"] = 3, [1 + 1] = 4 }
			return t.dyn, t[42], t.dyn2, t[2]
		]=],
	},
	{
		Name = "tables/constructor-call-multret-tail",
		Source = [=[
			local function f()
				return 1, 2, 3
			end
			return #{ f() }, #{ f(), f() }, #{ (f()) }, #{ 0, f() }, #{ f(), 0 }
		]=],
	},
	{
		Name = "tables/constructor-vararg-tail",
		Arguments = { 1, 2, 3, 4 },
		Source = [=[
			local t = { ... }
			local u = { 0, ... }
			local v = { ..., 0 }
			return #t, #u, #v, v[1], v[2]
		]=],
	},
	{
		Name = "tables/constructor-vararg-nils",
		Arguments = { nil, 2, nil },
		Source = [=[
			local t = { ... }
			return t[1], t[2], t[3], select("#", ...)
		]=],
	},
	{
		Name = "tables/constructor-nil-elements",
		Source = [=[
			local t = { nil, 2, nil, 4 }
			return t[1], t[2], t[3], t[4], select("#", table.unpack(t, 1, 4))
		]=],
	},
	{
		Name = "tables/setlist-120",
		Source = `local t = \{{BigArray}\} local sum = 0 for i = 1, 120 do sum += t[i] end return #t, sum, t[1], t[120], t[121]`,
	},
	{
		Name = "tables/setlist-batch-boundary-50",
		Source = `local t = \{{BatchBoundary}\} return #t, t[50], t[51]`,
	},
	{
		Name = "tables/setlist-batch-boundary-51",
		Source = `local t = \{{BatchBoundaryPlus}\} return #t, t[50], t[51], t[52]`,
	},
	{
		Name = "tables/setlist-large-multret-tail",
		Source = `local function f() return "a", "b", "c" end local t = \{{MediumArray}f()\} return #t, t[60], t[61], t[62], t[63], t[64]`,
	},
	{
		Name = "tables/setlist-large-vararg-tail",
		Arguments = { "x", "y", "z" },
		Source = `local t = \{{MediumArray}...\} return #t, t[60], t[61], t[63], t[64]`,
	},
	{
		Name = "tables/setlist-distinct-values",
		Source = [=[
			local a, b, c = 1, 2, 3
			local t = { a, b, c, a + b, b + c, a + c, "s", "t", true, false }
			local out = {}
			for index = 1, 10 do
				out[index] = tostring(t[index])
			end
			return table.concat(out, ",")
		]=],
	},
	{
		Name = "tables/constructor-33-keys-beyond-duptable",
		Source = `local t = \{{table.concat(WideKeys, ", ")}\} return t.k1, t.k16, t.k32, t.k33, t.k34`,
	},
	{
		Name = "tables/constructor-100-keys",
		Source = `local t = \{{table.concat(HugeKeys, ", ")}\} return t.key1, t.key50, t.key100, t.key101`,
	},
	{
		Name = "tables/numeric-keys-in-constructor",
		Source = [=[
			local t = { [1] = "a", [2] = "b", [3] = "c" }
			return t[1], t[2], t[3], #t
		]=],
	},
	{
		Name = "tables/constructor-nested-20-levels",
		Source = `local t = {table.concat(NestedOpen)}\{ leaf = 1 \}{string.rep(" }", 20)} local node = t local depth = 0 while node.child do node = node.child depth += 1 end return depth, node.leaf`,
	},
	{
		Name = "tables/float-key-normalization",
		Source = [=[
			local t = {}
			t[1.0] = "one"
			t[2] = "two"
			return t[1], t[2.0], t[10 / 5], #t, t[1.5]
		]=],
	},
	{
		Name = "tables/large-float-keys",
		Source = [=[
			local t = {}
			t[2 ^ 53] = "a"
			t[2 ^ 31] = "b"
			t[-2 ^ 31] = "c"
			t[1e300] = "d"
			return t[2 ^ 53], t[2 ^ 31], t[-2 ^ 31], t[1e300], t[9007199254740992]
		]=],
	},
	{
		Name = "tables/negative-zero-key",
		Source = [=[
			local t = {}
			t[0] = "zero"
			local negative = -0.0
			return t[negative], t[0 / -1], rawget(t, -0)
		]=],
	},
	{
		Name = "tables/nan-key-write-error",
		Source = [=[
			local t = {}
			local nan = 0 / 0
			local ok, err = pcall(function()
				t[nan] = 1
			end)
			return ok, err, t[nan], rawget(t, nan)
		]=],
	},
	{
		Name = "tables/nil-key-write-error",
		Source = [=[
			local t = {}
			local key = nil
			local ok, err = pcall(function()
				t[key] = 1
			end)
			local ok2, err2 = pcall(rawset, t, nil, 1)
			return ok, err, t[key], ok2, err2
		]=],
	},
	{
		Name = "tables/constant-index-read-write",
		Source = [=[
			local t = {}
			t[1] = "a"
			t[2] = "b"
			t[255] = "c"
			t[256] = "d"
			t[257] = "e"
			t[0] = "f"
			t[-1] = "g"
			t[1.5] = "h"
			return t[1], t[2], t[255], t[256], t[257], t[0], t[-1], t[1.5], t[3]
		]=],
	},
	{
		Name = "tables/constant-index-boundary-run",
		Source = `local t = \{\} {table.concat(IndexRun, "\n")} return {table.concat(IndexRead, ", ")}`,
	},
	{
		Name = "tables/constant-index-300",
		Source = [=[
			local t = {}
			for i = 1, 300 do
				t[i] = i
			end
			return t[1], t[100], t[255], t[256], t[257], t[300], #t
		]=],
	},
	{
		Name = "tables/constant-string-keys-300-constants",
		Source = `local t = \{\} {table.concat(ManyConstants, "\n")} return t.k1, t.k150, t.k256, t.k257, t.k300, t.k301`,
	},
	{
		Name = "tables/long-jump-over-huge-block-taken",
		Arguments = { true },
		Source = `local flag = ... local t = \{\} if flag then {LongBodyText} end return t.k, flag`,
	},
	{
		Name = "tables/long-jump-over-huge-block-skipped",
		Arguments = { false },
		Source = `local flag = ... local t = \{\} if flag then {LongBodyText} end return t.k, flag`,
	},
	{
		Name = "tables/long-backward-jump-in-huge-loop",
		Arguments = { 3 },
		Source = `local count = ... local t = \{\} local rounds = 0 while rounds < count do rounds += 1 {LongBodyText} end return t.k, rounds`,
	},
	{
		Name = "tables/huge-constant-table-loadkx",
		Source = `local t = \{\} {LongBodyText} t.last = 99999.25 local u = \{ a = 1.25, b = 32999.5 \} return t.k, t.last, u.a, u.b`,
	},
	{
		Name = "tables/dot-vs-bracket-string-key",
		Source = [=[
			local t = {}
			t.x = 1
			t["y"] = 2
			t["a b"] = 3
			t[""] = 4
			return t["x"], t.y, t["a b"], t[""], t.z
		]=],
	},
	{
		Name = "tables/key-types",
		Source = [=[
			local keyTable, keyFunction = {}, function() end
			local t = {}
			t[true] = "t"
			t[false] = "f"
			t[keyTable] = "table"
			t[keyFunction] = "function"
			t[1] = "n"
			t["1"] = "s"
			return t[true], t[false], t[keyTable], t[keyFunction], t[1], t["1"], t[{}], t[print]
		]=],
	},
	{
		Name = "tables/nested-field-write",
		Source = [=[
			local t = { a = { b = {} } }
			t.a.b.c = 1
			t.a.b["d"] = 2
			t.a["e"] = { f = 3 }
			return t.a.b.c, t.a.b.d, t.a.e.f
		]=],
	},
	{
		Name = "tables/matrix",
		Source = [=[
			local matrix = {}
			for row = 1, 4 do
				matrix[row] = {}
				for column = 1, 4 do
					matrix[row][column] = row * column
				end
			end
			local sum = 0
			for row = 1, 4 do
				for column = 1, 4 do
					sum += matrix[row][column]
				end
			end
			return sum, matrix[3][4], #matrix, #matrix[2]
		]=],
	},
	{
		Name = "tables/compound-assignment-fields",
		Source = [=[
			local t = { x = 1, [1] = 10, s = "a" }
			t.x += 5
			t[1] *= 3
			t.s ..= "b"
			local k = "x"
			t[k] -= 1
			return t.x, t[1], t.s
		]=],
	},
	{
		Name = "tables/swap-elements",
		Source = [=[
			local t = { 1, 2, 3 }
			local i, j = 1, 3
			t[i], t[j] = t[j], t[i]
			local u = { a = 1, b = 2 }
			u.a, u.b = u.b, u.a
			return t[1], t[2], t[3], u.a, u.b
		]=],
	},
	{
		Name = "tables/index-nil-field",
		Source = [=[
			local t = nil
			return pcall(function()
				return t.x
			end)
		]=],
	},
	{
		Name = "tables/index-nil-constant-number",
		Source = [=[
			local t = nil
			return pcall(function()
				return t[1]
			end)
		]=],
	},
	{
		Name = "tables/index-nil-variable-key",
		Source = [=[
			local t = nil
			local k = "name"
			return pcall(function()
				return t[k]
			end)
		]=],
	},
	{
		Name = "tables/index-nil-chained",
		Source = [=[
			local t = { a = {} }
			return pcall(function()
				return t.a.b.c
			end)
		]=],
	},
	{
		Name = "tables/index-undefined-global",
		Source = [=[
			return pcall(function()
				return undefinedGlobal.field
			end)
		]=],
	},
	{
		Name = "tables/index-number-and-boolean",
		Source = [=[
			local n, b = 5, true
			local ok1, e1 = pcall(function()
				return n.x
			end)
			local ok2, e2 = pcall(function()
				return b[1]
			end)
			local ok3, e3 = pcall(function()
				return n[b]
			end)
			return ok1, e1, ok2, e2, ok3, e3
		]=],
	},
	{
		Name = "tables/index-string-values",
		Source = [=[
			local s = "hello"
			return s.len, s.nothing, s[1], ("x").rep == string.rep
		]=],
	},
	{
		Name = "tables/write-to-non-table",
		Source = [=[
			local n, s, z = 5, "str", nil
			local ok1, e1 = pcall(function()
				n.x = 1
			end)
			local ok2, e2 = pcall(function()
				s.x = 1
			end)
			local ok3, e3 = pcall(function()
				z[1] = 1
			end)
			local ok4, e4 = pcall(function()
				z.name = 1
			end)
			return ok1, e1, ok2, e2, ok3, e3, ok4, e4
		]=],
	},
	{
		Name = "tables/length-sequence",
		Source = [=[
			local t = {}
			for i = 1, 10 do
				t[#t + 1] = i * i
			end
			local lengthFull = #t
			t[#t] = nil
			local lengthShrunk = #t
			return lengthFull, lengthShrunk, #"", #"abc", #{ 1, 2, 3 }, #{}
		]=],
	},
	{
		Name = "tables/length-errors",
		Source = [=[
			local n, b, z = 5, true, nil
			local ok1, e1 = pcall(function()
				return #n
			end)
			local ok2, e2 = pcall(function()
				return #b
			end)
			local ok3, e3 = pcall(function()
				return #z
			end)
			return ok1, e1, ok2, e2, ok3, e3
		]=],
	},
	{
		Name = "tables/append-1000",
		Source = [=[
			local t = {}
			for i = 1, 1000 do
				t[i] = i
			end
			local before = #t
			for i = 1000, 501, -1 do
				t[i] = nil
			end
			return before, #t, t[500], t[501]
		]=],
	},
	{
		Name = "tables/rawget-rawset-rawequal-rawlen",
		Source = [=[
			local t = { 1, 2, 3 }
			local ret = rawset(t, "k", "v")
			return rawget(t, "k"), rawget(t, 1), rawlen(t), rawlen("four"), rawequal(t, t), rawequal(t, {}), rawequal(1, 1.0), rawequal("a", "a"), ret == t
		]=],
	},
	{
		Name = "tables/raw-bypass-metatables",
		Source = [=[
			local backing = { hidden = 1 }
			local t = setmetatable({}, {
				__index = backing,
				__newindex = function()
					error("blocked")
				end,
				__len = function()
					return 99
				end,
				__eq = function()
					return true
				end,
			})
			rawset(t, "x", 5)
			return t.hidden, rawget(t, "hidden"), rawget(t, "x"), #t, rawlen(t), rawequal(t, setmetatable({}, getmetatable(t))), pcall(function()
				t.y = 1
			end)
		]=],
	},
	{
		Name = "tables/raw-argument-errors",
		Source = [=[
			local ok1, e1 = pcall(rawget, 1, 2)
			local ok2, e2 = pcall(rawset, "s", 1, 2)
			local ok3, e3 = pcall(rawlen, 5)
			local ok4, e4 = pcall(rawequal, 1)
			return ok1, e1, ok2, e2, ok3, e3, ok4, e4
		]=],
	},
	{
		Name = "tables/next-iteration-aggregate",
		Source = [=[
			local t = { a = 1, b = 2, c = 3 }
			local count, sum = 0, 0
			local key, value = next(t)
			while key ~= nil do
				count += 1
				sum += value
				key, value = next(t, key)
			end
			return count, sum, next({}), next({ 7 })
		]=],
	},
	{
		Name = "tables/next-invalid-key",
		Source = [=[
			return pcall(next, { 1, 2, 3 }, "missing")
		]=],
	},
	{
		Name = "tables/set-as-membership",
		Source = [=[
			local set = {}
			for _, word in { "a", "b", "a", "c", "b" } do
				set[word] = (set[word] or 0) + 1
			end
			return set.a, set.b, set.c, set.d
		]=],
	},
	{
		Name = "tables/method-definitions",
		Source = [=[
			local object = { value = 3 }
			function object.add(a, b)
				return a + b
			end
			function object:scaled(factor)
				return self.value * factor
			end
			return object.add(1, 2), object:scaled(4), object.scaled(object, 5)
		]=],
	},
	{
		Name = "tables/swap-in-place-multiple-assignment-eval-order",
		Source = [=[
			local t = { 1, 2 }
			local i = 1
			i, t[i] = i + 1, 20
			return i, t[1], t[2]
		]=],
	},
	{
		Name = "tables/insert-append-and-position",
		Source = [=[
			local t = { 1, 2, 3 }
			table.insert(t, 4)
			table.insert(t, 1, 0)
			table.insert(t, 3, 99)
			table.insert(t, #t + 1, 100)
			return table.concat(t, ","), #t, select("#", table.insert(t, 5))
		]=],
	},
	{
		Name = "tables/insert-errors",
		Source = [=[
			local ok1, e1 = pcall(table.insert, { 1, 2, 3 }, 10, "x")
			local ok2, e2 = pcall(table.insert, { 1, 2, 3 }, 0, "x")
			local ok3, e3 = pcall(table.insert, { 1, 2, 3 })
			local ok4, e4 = pcall(table.insert, { 1 }, 1, 2, 3)
			local ok5, e5 = pcall(table.insert, nil, 1)
			local ok6, e6 = pcall(table.insert, { 1 }, "a", 2)
			return ok1, e1, ok2, e2, ok3, e3, ok4, e4, ok5, e5, ok6, e6
		]=],
	},
	{
		Name = "tables/remove-forms",
		Source = [=[
			local t = { 1, 2, 3, 4, 5 }
			local last = table.remove(t)
			local first = table.remove(t, 1)
			local middle = table.remove(t, 2)
			local empty = {}
			return last, first, middle, table.concat(t, ","), table.remove(empty), table.remove(empty, 0), #empty
		]=],
	},
	{
		Name = "tables/remove-out-of-range",
		Source = [=[
			local t = { 1, 2, 3 }
			local ok1, e1 = pcall(table.remove, t, 7)
			local ok2, e2 = pcall(table.remove, t, -1)
			return ok1, e1, ok2, e2, table.remove(t, 4), table.remove(t, #t + 1), #t
		]=],
	},
	{
		Name = "tables/concat-forms",
		Source = [=[
			local t = { "a", "b", "c", 4, 5.5 }
			return table.concat(t), table.concat(t, "-"), table.concat(t, ",", 2), table.concat(t, ",", 2, 3), table.concat(t, ",", 4, 3), table.concat({}), table.concat({}, "x", 1, 0)
		]=],
	},
	{
		Name = "tables/concat-invalid-value",
		Source = [=[
			local ok1, e1 = pcall(table.concat, { "a", {}, "c" })
			local ok2, e2 = pcall(table.concat, { "a", true })
			local ok3, e3 = pcall(table.concat, { "a" }, ",", 1, 3)
			return ok1, e1, ok2, e2, ok3, e3
		]=],
	},
	{
		Name = "tables/sort-default",
		Source = [=[
			local numbers = { 5, 2, 8, 1, 9, 3, 7, 4, 6, 0 }
			table.sort(numbers)
			local words = { "pear", "apple", "fig", "banana", "cherry" }
			table.sort(words)
			return table.concat(numbers, ","), table.concat(words, ",")
		]=],
	},
	{
		Name = "tables/sort-comparator",
		Source = [=[
			local numbers = { 5, 2, 8, 1, 9, 3, 7, 4, 6, 0 }
			table.sort(numbers, function(a, b)
				return a > b
			end)
			local records = { { n = 3 }, { n = 1 }, { n = 2 } }
			table.sort(records, function(a, b)
				return a.n < b.n
			end)
			return table.concat(numbers, ","), records[1].n, records[2].n, records[3].n
		]=],
	},
	{
		Name = "tables/sort-large",
		Source = [=[
			local t = {}
			local seed = 12345
			for i = 1, 200 do
				seed = (seed * 1103515245 + 12345) % 2147483648
				t[i] = seed
			end
			table.sort(t)
			local ordered = true
			for i = 2, #t do
				if t[i - 1] > t[i] then
					ordered = false
				end
			end
			return ordered, #t, t[1], t[200]
		]=],
	},
	{
		Name = "tables/sort-mixed-types-error",
		Source = [=[
			return pcall(table.sort, { 3, "a", 1 })
		]=],
	},
	{
		Name = "tables/sort-comparator-error-propagates",
		Source = [=[
			return pcall(table.sort, { 3, 2, 1 }, function()
				error("cmp failed", 0)
			end)
		]=],
	},
	{
		Name = "tables/sort-invalid-comparator",
		Source = [=[
			local t = {}
			for i = 1, 50 do
				t[i] = i % 7
			end
			local ok, err = pcall(table.sort, t, function(a, b)
				return true
			end)
			return ok, err
		]=],
	},
	{
		Name = "tables/unpack-ranges",
		Source = [=[
			local t = { 10, 20, 30, 40, 50 }
			return table.unpack(t, 2, 4)
		]=],
	},
	{
		Name = "tables/unpack-default-and-holes",
		Source = [=[
			local t = { 1, 2, 3 }
			return select("#", table.unpack(t)), select("#", table.unpack(t, 2)), select("#", table.unpack(t, 1, 5)), select("#", table.unpack(t, 3, 2)), table.unpack(t, -1, 1)
		]=],
	},
	{
		Name = "tables/unpack-too-many",
		Source = [=[
			local ok, err = pcall(table.unpack, {}, 1, 1e7)
			local ok2, err2 = pcall(table.unpack, {}, 1, 1e8)
			return ok, err, ok2, err2
		]=],
	},
	{
		Name = "tables/unpack-in-call-and-constructor",
		Source = [=[
			local function sum(...)
				local total = 0
				for _, value in { ... } do
					total += value
				end
				return total
			end
			local t = { 1, 2, 3, 4 }
			return sum(table.unpack(t)), #{ table.unpack(t) }, #{ table.unpack(t), 0 }, (table.unpack(t))
		]=],
	},
	{
		Name = "tables/move-forms",
		Source = [=[
			local source = { 1, 2, 3, 4, 5 }
			local target = table.move(source, 2, 4, 1, {})
			local overlap = { 1, 2, 3, 4, 5 }
			table.move(overlap, 1, 3, 3)
			local backward = { 1, 2, 3, 4, 5 }
			table.move(backward, 3, 5, 1)
			return table.concat(target, ","), table.concat(overlap, ","), table.concat(backward, ","), table.move(source, 1, 0, 1) == source
		]=],
	},
	{
		Name = "tables/move-errors",
		Source = [=[
			local ok1, e1 = pcall(table.move, { 1 }, 1, math.huge, 1)
			local ok2, e2 = pcall(table.move, 1, 1, 1, 1)
			local ok3, e3 = pcall(table.move, { 1 }, 1, 1, 1, 5)
			return ok1, e1, ok2, e2, ok3, e3
		]=],
	},
	{
		Name = "tables/pack-forms",
		Source = [=[
			local a = table.pack()
			local b = table.pack(1, nil, 3, nil)
			local c = table.pack(nil)
			return a.n, b.n, b[1], b[2], b[3], b[4], c.n, c[1]
		]=],
	},
	{
		Name = "tables/pack-unpack-roundtrip",
		Source = [=[
			local packed = table.pack(1, nil, 3, nil, nil)
			return select("#", table.unpack(packed, 1, packed.n)), table.unpack(packed, 1, packed.n)
		]=],
	},
	{
		Name = "tables/create-forms",
		Source = [=[
			local a = table.create(5, 0)
			local b = table.create(0)
			local c = table.create(3)
			local d = table.create(2, "x")
			return #a, a[3], #b, c[1], #d, d[2]
		]=],
	},
	{
		Name = "tables/create-errors",
		Source = [=[
			local ok1, e1 = pcall(table.create, -1)
			local ok2, e2 = pcall(table.create, "x")
			local ok3, e3 = pcall(table.create, 2 ^ 40)
			return ok1, e1, ok2, e2, ok3, e3
		]=],
	},
	{
		Name = "tables/find-forms",
		Source = [=[
			local t = { "a", "b", "c", "b" }
			return table.find(t, "b"), table.find(t, "b", 3), table.find(t, "z"), table.find(t, "a", 2), table.find({}, 1), table.find({ 1, 2, 3 }, 2.0)
		]=],
	},
	{
		Name = "tables/clear-forms",
		Source = [=[
			local t = { 1, 2, 3, x = "y" }
			table.clear(t)
			t.z = 1
			return next(t), #t, t.x, t.z, select("#", table.clear({}))
		]=],
	},
	{
		Name = "tables/clone-forms",
		Source = [=[
			local inner = { 1 }
			local original = { a = 1, b = inner, 10, 20 }
			local copy = table.clone(original)
			copy.a = 2
			copy[1] = 11
			copy.b[1] = 99
			return original.a, copy.a, original[1], copy[1], inner[1], copy.b == inner, copy == original, #copy
		]=],
	},
	{
		Name = "tables/clone-metatable-and-frozen",
		Source = [=[
			local meta = { __index = function() return "meta" end }
			local original = setmetatable({ x = 1 }, meta)
			local copy = table.clone(original)
			local frozen = table.freeze({ 1, 2 })
			local thawed = table.clone(frozen)
			thawed[1] = 5
			return copy.missing, getmetatable(copy) == meta, table.isfrozen(frozen), table.isfrozen(thawed), thawed[1], frozen[1]
		]=],
	},
	{
		Name = "tables/freeze-write-errors",
		Source = [=[
			local t = table.freeze({ 1, 2, x = 5 })
			local key = "dynamic"
			local ok1, e1 = pcall(function()
				t.x = 6
			end)
			local ok2, e2 = pcall(function()
				t[1] = 6
			end)
			local ok3, e3 = pcall(function()
				t[key] = 6
			end)
			local ok4, e4 = pcall(function()
				t[99] = 6
			end)
			local ok5, e5 = pcall(rawset, t, "x", 1)
			local ok6, e6 = pcall(table.insert, t, 1)
			local ok7, e7 = pcall(table.remove, t)
			local ok8, e8 = pcall(table.sort, t)
			local ok9, e9 = pcall(table.clear, t)
			return ok1, e1, ok2, e2, ok3, e3, ok4, e4, ok5, e5, ok6, e6, ok7, e7, ok8, e8, ok9, e9, t.x, t[1], #t
		]=],
	},
	{
		Name = "tables/freeze-reads-and-nested",
		Source = [=[
			local inner = {}
			local t = table.freeze({ inner = inner, 1, 2, 3 })
			inner.mutable = true
			local ok, err = pcall(table.freeze, 5)
			return table.isfrozen(t), table.isfrozen(inner), inner.mutable, t[2], #t, t.inner == inner, table.freeze(t) == t, ok, err
		]=],
	},
	{
		Name = "tables/freeze-duptable",
		Source = [=[
			local t = table.freeze({ a = 1, b = 2 })
			local u = { a = 1, b = 2 }
			u.a = 10
			return pcall(function()
				t.a = 3
			end)
		]=],
	},
	{
		Name = "tables/freeze-compound-assignment",
		Source = [=[
			local t = table.freeze({ n = 1 })
			return pcall(function()
				t.n += 1
			end)
		]=],
	},
	{
		Name = "tables/getn-maxn-foreach",
		Source = [=[
			local t = { 5, 6, 7 }
			local seen = 0
			table.foreachi(t, function(index, value)
				seen += index * value
			end)
			return table.getn(t), table.maxn(t), seen
		]=],
	},
	{
		Name = "tables/string-vs-number-keys",
		Source = [=[
			local t = {}
			t[1] = "number"
			t["1"] = "string"
			return t[1], t["1"], #t, t[tonumber("1")], t[tostring(1)]
		]=],
	},
	{
		Name = "tables/computed-integer-float-keys",
		Source = [=[
			local t = {}
			for i = 1, 5 do
				t[i * 2 / 2] = i
			end
			return #t, t[1], t[5], t[3.0], t[6 / 2]
		]=],
	},
	{
		Name = "tables/identity",
		Source = [=[
			local a, b = {}, {}
			local c = a
			return a == b, a == c, a ~= b, rawequal(a, c), { 1 } == { 1 }
		]=],
	},
	{
		Name = "tables/table-with-function-values",
		Source = [=[
			local ops = {
				add = function(a, b)
					return a + b
				end,
				mul = function(a, b)
					return a * b
				end,
			}
			return ops.add(2, 3), ops.mul(2, 3), ops["add"](4, 5), type(ops.add)
		]=],
	},
	{
		Name = "tables/index-with-nil-read",
		Source = [=[
			local t = { 1 }
			local key = nil
			return t[key], rawget(t, key), t[nil]
		]=],
	},
	{
		Name = "tables/read-after-delete-in-loop",
		Source = [=[
			local t = {}
			for i = 1, 20 do
				t["k" .. i] = i
			end
			for i = 1, 20, 2 do
				t["k" .. i] = nil
			end
			local sum, count = 0, 0
			for _, value in t do
				sum += value
				count += 1
			end
			return sum, count
		]=],
	},
	{
		Name = "tables/constructor-positional-overrides-hash",
		Source = [=[
			local a = { [1] = "hash", "array" }
			local b = { "array", [1] = "hash" }
			local c = { [2] = "hash2", "first", "second" }
			local d = { x = 1, "p", y = 2, "q" }
			local e = { [3] = "three", "one", "two" }
			return a[1], b[1], c[1], c[2], d[1], d[2], d.x, d.y, e[1], e[2], e[3], #e
		]=],
	},
	{
		Name = "tables/setlist-interleaved-with-hash-over-batches",
		Source = `local t = \{ [1] = "hash", [131] = "hash131", {table.concat(Interleaved, ", ")} \} return #t, t[1], t[2], t[130], t[131], t.k1, t.k65, t.k130`,
	},
	{
		Name = "tables/setlist-thousand-elements-with-vararg-tail",
		Arguments = { "x", "y" },
		Source = `local t = \{ {table.concat(ThousandElements, ", ")}, ... \} return #t, t[1], t[255], t[256], t[257], t[1000], t[1001], t[1002], t[1003]`,
	},
	{
		Name = "tables/setlist-computed-elements-over-255",
		Arguments = { 1000 },
		Source = `local a = ... local t = \{ {table.concat(ComputedElements, ", ")} \} return #t, t[1], t[50], t[51], t[255], t[256], t[300]`,
	},
	{
		Name = "tables/setlist-multret-call-after-many-elements",
		Source = `local function tail() return "a", "b" end local t = \{ {table.concat(ThousandElements, ", ", 1, 255)}, tail() \} return #t, t[255], t[256], t[257], t[258]`,
	},
	{
		Name = "tables/rehash-heavy-growth-and-shrink",
		Source = [=[
			local t = {}
			for i = 1, 200 do
				t["key" .. i] = i
			end
			for i = 1, 200, 2 do
				t["key" .. i] = nil
			end
			for i = 1, 100 do
				t[i] = i * 2
			end
			local sum, count = 0, 0
			for _, value in t do
				sum += value
				count += 1
			end
			return sum, count, #t, t.key2, t.key1, t[100]
		]=],
	},
	{
		Name = "tables/pre-sized-tables-behave-like-empty",
		Source = [=[
			local a = table.create(10)
			local b = table.create(4, 0)
			a[1] = "x"
			a[20] = "far"
			b[5] = 5
			local count = 0
			for _ in a do
				count += 1
			end
			return a[1], a[2], a[20], b[4], b[5], count, #b
		]=],
	},
	{
		Name = "tables/table-constructed-in-loop-independent",
		Source = [=[
			local rows = {}
			for i = 1, 5 do
				rows[i] = { i, i * 2, name = "row" .. i, nested = { i } }
			end
			rows[2][1] = "changed"
			rows[3].nested[1] = "changed too"
			return rows[1][1], rows[2][1], rows[3].nested[1], rows[4].nested[1], rows[5].name, #rows
		]=],
	},
	{
		Name = "tables/index-chains-with-calls-and-method-results",
		Source = [=[
			local function make()
				return { list = { 10, 20, 30 }, get = function(self, i)
					return self.list[i]
				end }
			end
			local object = make()
			return make().list[2], object:get(3), make():get(1), #make().list, (make().list)[1], make()["list"][3]
		]=],
	},
}

return Cases
