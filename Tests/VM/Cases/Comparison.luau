--!optimize 2
--!strict

--[[
	Comparison cases: equality and ordering jump opcodes, constant-compare forms, NaN, mixed types, metamethods, errors, and long jumps.

	Design Notes
		Sweeps run every comparison in value, condition, negated-condition, if-expression, loop, and and/or forms so each jump flavour is emitted.
		Each sweep records pcall results so comparison errors become comparable values.
]]

const Types = require("../Types")

const EqualityOperators = { "==", "~=" }
const OrderOperators = { "<", "<=", ">", ">=" }
const AllOperators = { "==", "~=", "<", "<=", ">", ">=" }

const Prologue = [[
local T1, T2 = {}, {}
local F1 = function() end
local F2 = function() end
]]

const NumberValues = "0, -0, 1, -1, 2, 0.5, -0.5, 3, 3.5, 255, 2^53, 1e308, -1e308, 1e-300, 1/0, -1/0, 0/0, 3.0000000000000004"
const StringValues = [["", "a", "b", "A", "ab", "a\0", "a\0b", "a\0c", "10", "9", "3", "é", "z", "abc"]]
const MixedValues = [[nil, false, true, 0, -0, 1, 3, 3.5, 0.5, -1, 1/0, 0/0, "", "a", "3", "nil", "abc", T1, T2, F1, F2]]

const NumberConstants = { "0", "-0", "1", "-1", "3", "3.5", "0.5", "1e999", "1e308", "3.0000000000000004" }
const StringConstants = { `""`, `"a"`, `"3"`, `"nil"`, `"abc"`, `"a\\0"` }
const EqualityConstants = { "nil", "true", "false", "0", "-0", "1", "3", "3.5", "0.5", "-1", "1e999", `""`, `"a"`, `"3"`, `"nil"`, `"abc"` }

const RegisterTemplate = [[
$Prologue
local Values = table.pack($Values)
local Functions = {
$Functions
}
local Out = {}
for _, Fn in Functions do
	for i = 1, Values.n do
		for j = 1, Values.n do
			local ok, r = pcall(Fn, Values[i], Values[j])
			Out[#Out + 1] = ok
			Out[#Out + 1] = r
		end
	end
end
return Out
]]

const ConstantTemplate = [[
$Prologue
local Values = table.pack($Values)
local Functions = {
$Functions
}
local Out = {}
for _, Fn in Functions do
	for i = 1, Values.n do
		local ok, r = pcall(Fn, Values[i])
		Out[#Out + 1] = ok
		Out[#Out + 1] = r
	end
end
return Out
]]

const function Fill(Template: string, Map: { [string]: string }): string
	return (string.gsub(Template, "%$(%w+)", Map))
end

const function Forms(Expression: string, Parameters: string): { string }
	return {
		`function({Parameters}) return {Expression} end`,
		`function({Parameters}) if {Expression} then return true end return false end`,
		`function({Parameters}) if not ({Expression}) then return true end return false end`,
		`function({Parameters}) return if {Expression} then 1 else 2 end`,
		`function({Parameters}) while {Expression} do return "loop" end return "skip" end`,
		`function({Parameters}) return {Expression} and "yes" or "no" end`,
		`function({Parameters}) repeat if {Expression} then break end return "no" until true return "yes" end`,
		`function({Parameters}) local r = {Expression} return not r end`,
		`function({Parameters}) if {Expression} then return 1 elseif not ({Expression}) then return 2 end return 3 end`,
	}
end

const function RegisterFunctions(Operators: { string }): string
	const Lines: { string } = {}

	for _, Operator in Operators do
		for _, Line in Forms(`a {Operator} b`, "a, b") do
			table.insert(Lines, `{Line},`)
		end
	end

	return table.concat(Lines, "\n")
end

const function ConstantFunctions(Operators: { string }, Constants: { string }): string
	const Lines: { string } = {}

	for _, Operator in Operators do
		for _, Constant in Constants do
			for _, Line in Forms(`v {Operator} {Constant}`, "v") do
				table.insert(Lines, `{Line},`)
			end

			for _, Line in Forms(`{Constant} {Operator} v`, "v") do
				table.insert(Lines, `{Line},`)
			end
		end
	end

	return table.concat(Lines, "\n")
end

const function LongBody(Count: number, Statement: string): string
	const Lines: { string } = {}

	for Index = 1, Count do
		table.insert(Lines, Statement)
	end

	return table.concat(Lines, "\n")
end

const LongJumpBody = LongBody(34000, "x += 1")
const LongJumpMixedBody = LongBody(34000, "x = x + 1 - 1 + 1")

const LongIfTemplate = [[
local a, b = ...
local x = 0
if a < b then
$Body
end
if a > b then
$Body
end
if a == b then
$Body
end
if a ~= b and a <= b then
$Body
end
return x
]]

const LongIfElseTemplate = [[
local a, b = ...
local x = 0
if a >= b then
$Mixed
elseif a == 1 then
$Body
else
$Mixed
end
if a then
$Body
end
if not a then
$Body
end
if a == nil then
$Body
end
if a == 1 then
$Body
end
return x
]]

const LongLoopTemplate = [[
local n = ...
local x = 0
local i = 0
while i < n do
	i += 1
$Body
end
repeat
	i -= 1
$Body
until i <= 1
for k = 1, 2 do
$Body
	if k == 1 then
		continue
	end
	x += 1000000
end
return x, i
]]

const Cases: { Types.Case } = {
	{
		Name = "comparison/truthiness",
		Source = [[
			local T1 = {}
			local Values = table.pack(nil, false, true, 0, -0, 1, -1, 0/0, "", "a", "false", "nil", T1, print, type, 1/0)
			local Functions = {
				function(v) if v then return 1 end return 2 end,
				function(v) if not v then return 1 end return 2 end,
				function(v) while v do return 1 end return 2 end,
				function(v) while not v do return 1 end return 2 end,
				function(v) repeat if v then return 1 end until true return 2 end,
				function(v) return v and 1 or 2 end,
				function(v) return not v and 1 or 2 end,
				function(v) return if v then 1 else 2 end,
				function(v) return not v end,
				function(v) return not not v end,
				function(v) local r = v if r then return 1 end return 2 end,
				function(v) if v ~= nil then return 1 end return 2 end,
				function(v) if v == nil then return 1 end return 2 end,
				function(v) if v == false then return 1 end return 2 end,
				function(v) if v ~= false then return 1 end return 2 end,
				function(v) if v == true then return 1 end return 2 end,
				function(v) if v ~= true then return 1 end return 2 end,
				function(v) if v and v then return 1 end return 2 end,
				function(v) if v or v then return 1 end return 2 end,
				function(v) if not v and not v then return 1 end return 2 end,
			}
			local Out = {}
			for _, Fn in Functions do
				for i = 1, Values.n do
					Out[#Out + 1] = Fn(Values[i])
				end
			end
			return Out
		]],
	},
	{
		Name = "comparison/chained-results",
		Arguments = { 1, 2, 3, 2 },
		Source = [[
			local a, b, c, d = ...
			return (a < b) == (c > d), (a < b) == (b < c), a == b == false, a ~= b == true, (a < b) == (c < d), not (a < b) == (c < d), (a < b) ~= (c < d), (a <= b) == (c >= d), a == a == true, a == a == a, (a == b) == (c == d),
				a < b and b < c, a < b and b > c, a > b or c > d, a > b or c < d, a < b and c < d or a > b, (a < b) and "x" or "y", a == b and "x" or "y", a ~= b and "x" or "y",
				a + 1 == b, a + b == c, a * b < c + d, a - b < 0, -a < -b, -a > -b, a // 2 == 0, a % 2 == 1, a ^ 2 == a, #"abc" == c, #"abc" > b
		]],
	},
	{
		Name = "comparison/condition-chains",
		Arguments = { 1, 5, 3 },
		Source = [[
			local a, b, c = ...
			local Out = {}
			if a < b and b > c then Out[1] = "first" end
			if a > b or b > c then Out[2] = "second" end
			if not (a < b) or c < b then Out[3] = "third" end
			if a < b and (b < c or c < b) then Out[4] = "fourth" end
			if a == 1 and b == 5 and c == 3 then Out[5] = "fifth" end
			if a == 2 or b == 6 or c == 3 then Out[6] = "sixth" end
			if (a < b) == (b > c) then Out[7] = "seventh" end
			if a < b then
				if b < c then
					Out[8] = "inner-true"
				elseif b == c then
					Out[8] = "inner-eq"
				else
					Out[8] = "inner-false"
				end
			elseif a == b then
				Out[8] = "equal"
			else
				Out[8] = "outer-false"
			end
			if not (a == 1 and b == 2) then Out[9] = "ninth" end
			if not (a == 1 or b == 2) then Out[10] = "tenth" end
			if a ~= 1 or b ~= 5 then Out[11] = "eleventh" else Out[11] = "twelfth" end
			if a <= 1 and a >= 1 and a ~= 2 then Out[12] = "range" end
			if (a < b and b < c) or (a < c and c < b) then Out[13] = "sorted" end
			local n = 0
			if a < b then n += 1 end
			if a <= b then n += 1 end
			if a > b then n += 1 end
			if a >= b then n += 1 end
			if a == b then n += 1 end
			if a ~= b then n += 1 end
			Out[14] = n
			return Out
		]],
	},
	{
		Name = "comparison/loop-conditions",
		Source = [[
			local Out = {}
			local i = 0
			while i < 5 do
				i += 1
			end
			Out[1] = i
			while i >= 0 do
				i -= 2
			end
			Out[2] = i
			repeat
				i += 3
			until i > 10
			Out[3] = i
			repeat
				i -= 1
			until i <= 4 or i == 7
			Out[4] = i
			local n = 0
			while n ~= 6 do
				n += 2
			end
			Out[5] = n
			local x = 0.5
			while x ~= 4 and x < 100 do
				x *= 2
			end
			Out[6] = x
			local s = ""
			while #s < 5 do
				s ..= "ab"
			end
			Out[7] = s
			local j = 10
			while j > 0 do
				j -= 3
				if j == 4 then
					break
				end
			end
			Out[8] = j
			local count = 0
			for k = 1, 20 do
				if k % 3 == 0 then
					continue
				end
				if k > 15 then
					break
				end
				count += k
			end
			Out[9] = count
			local f = 0
			while true do
				f += 1
				if f >= 4 then
					break
				end
			end
			Out[10] = f
			return Out
		]],
	},
	{
		Name = "comparison/meta-eq",
		Source = [[
			local Log = {}
			local function Mt(Name, Result)
				return {__eq = function(a, b)
					Log[#Log + 1] = Name .. ":" .. a.Id .. b.Id
					return Result
				end}
			end
			local A = setmetatable({Id = "A"}, Mt("A", true))
			local B = setmetatable({Id = "B"}, Mt("B", false))
			local C = setmetatable({Id = "C"}, Mt("C", 1))
			local D = setmetatable({Id = "D"}, Mt("D", nil))
			local E = setmetatable({Id = "E"}, Mt("E", "text"))
			local Plain = {Id = "P"}
			local Plain2 = {Id = "Q"}
			local Out = {}
			Out[1] = A == B
			Out[2] = B == A
			Out[3] = A == A
			Out[4] = A ~= B
			Out[5] = A == Plain
			Out[6] = Plain == A
			Out[7] = Plain == Plain2
			Out[8] = C == C
			Out[9] = A == 1
			Out[10] = 1 == A
			Out[11] = A == "s"
			Out[12] = A == nil
			Out[13] = nil == A
			Out[14] = A == true
			Out[15] = A ~= nil
			Out[16] = rawequal(A, A)
			Out[17] = rawequal(A, B)
			Out[18] = D == E
			Out[19] = E == D
			Out[20] = E ~= D
			Out[21] = Log
			return Out
		]],
	},
	{
		Name = "comparison/meta-eq-shared-metatable-rules",
		Source = [[
			local Log = {}
			local Shared = function(a, b)
				Log[#Log + 1] = "shared"
				return true
			end
			local Other = function(a, b)
				Log[#Log + 1] = "other"
				return true
			end
			local SameMt = {__eq = Shared}
			local X = setmetatable({}, SameMt)
			local Y = setmetatable({}, SameMt)
			local Z = setmetatable({}, {__eq = Shared})
			local W = setmetatable({}, {__eq = Other})
			local V = setmetatable({}, {})
			local U = {}
			local Out = {}
			Out[1] = X == Y
			Out[2] = X == Z
			Out[3] = Z == X
			Out[4] = X == W
			Out[5] = W == X
			Out[6] = X == V
			Out[7] = V == X
			Out[8] = X == U
			Out[9] = U == X
			Out[10] = W == W
			Out[11] = X ~= Y
			Out[12] = X ~= W
			if X == Y then
				Out[13] = "jump-eq"
			end
			if X ~= W then
				Out[14] = "jump-ne"
			end
			Out[15] = Log
			return Out
		]],
	},
	{
		Name = "comparison/meta-eq-userdata",
		Source = [[
			local Log = {}
			local Proxy = newproxy(true)
			local Mt = getmetatable(Proxy)
			Mt.__eq = function(a, b)
				Log[#Log + 1] = "eq"
				return true
			end
			local Other = newproxy(true)
			getmetatable(Other).__eq = Mt.__eq
			local Third = newproxy(true)
			getmetatable(Third).__eq = function() return false end
			local Bare = newproxy()
			local Out = {}
			Out[1] = Proxy == Proxy
			Out[2] = Proxy == Other
			Out[3] = Proxy == Third
			Out[4] = Proxy == Bare
			Out[5] = Bare == Bare
			Out[6] = Bare == newproxy()
			Out[7] = Proxy == 1
			Out[8] = Proxy ~= Other
			Out[9] = Log
			return Out
		]],
	},
	{
		Name = "comparison/meta-eq-errors-and-calls",
		Source = [[
			local Raising = {__eq = function() error("eq failure") end}
			local A = setmetatable({}, Raising)
			local B = setmetatable({}, Raising)
			local Out = {}
			Out[1] = select(2, pcall(function() return A == B end))
			Out[2] = select(2, pcall(function() if A ~= B then return 1 end end))
			Out[3] = select(2, pcall(function() return A == A end))
			Out[4] = rawequal(A, B)
			local Count = 0
			local Counting = {__eq = function() Count += 1 return Count % 2 == 1 end}
			local C = setmetatable({}, Counting)
			local D = setmetatable({}, Counting)
			Out[5] = {C == D, C == D, C == D, C ~= D, C ~= D}
			Out[6] = Count
			local Multi = {__eq = function() return false, true end}
			local E = setmetatable({}, Multi)
			local F = setmetatable({}, Multi)
			Out[7] = E == F
			Out[8] = {pcall(function() return E == F, E == F end)}
			local T = {}
			T[A] = 1
			T[B] = 2
			Out[9] = {T[A], T[B]}
			return Out
		]],
	},
	{
		Name = "comparison/meta-lt-le-arguments",
		Source = [[
			local Log = {}
			local Mt = {}
			Mt.__lt = function(a, b)
				Log[#Log + 1] = `lt {type(a) == "table" and a.Id or a} {type(b) == "table" and b.Id or b}`
				return true
			end
			Mt.__le = function(a, b)
				Log[#Log + 1] = `le {type(a) == "table" and a.Id or a} {type(b) == "table" and b.Id or b}`
				return false
			end
			local A = setmetatable({Id = "A"}, Mt)
			local B = setmetatable({Id = "B"}, Mt)
			local Out = {}
			Out[1] = A < B
			Out[2] = A > B
			Out[3] = A <= B
			Out[4] = A >= B
			Out[5] = not (A < B)
			Out[6] = not (A <= B)
			if A < B then Out[7] = "lt-jump" end
			if A <= B then Out[8] = "le-jump" else Out[8] = "le-else" end
			if A > B then Out[9] = "gt-jump" end
			if A >= B then Out[10] = "ge-jump" else Out[10] = "ge-else" end
			if not (A > B) then Out[11] = "ngt" end
			Out[12] = A < A
			Out[13] = A <= A
			Out[14] = Log
			return Out
		]],
	},
	{
		Name = "comparison/meta-lt-le-results",
		Source = [[
			local function Make(Value)
				local Mt = {
					__lt = function() return Value end,
					__le = function() return Value end,
				}
				return function()
					return setmetatable({}, Mt)
				end
			end
			local Results = {true, false, nil, 0, 1, "", "x", {}, print}
			local Out = {}
			for i = 1, 9 do
				local New = Make(Results[i])
				local A, B = New(), New()
				Out[#Out + 1] = A < B
				Out[#Out + 1] = A <= B
				Out[#Out + 1] = A > B
				Out[#Out + 1] = A >= B
				Out[#Out + 1] = not (A < B)
			end
			local Multi = setmetatable({}, {__lt = function() return false, true end, __le = function() return nil, true end})
			Out[#Out + 1] = Multi < Multi
			Out[#Out + 1] = Multi <= Multi
			return Out
		]],
	},
	{
		Name = "comparison/meta-lt-le-type-rules",
		Source = [[
			local Log = {}
			local Shared = function(a, b)
				Log[#Log + 1] = "shared"
				return true
			end
			local X = setmetatable({}, {__lt = Shared, __le = Shared})
			local Y = setmetatable({}, {__lt = Shared, __le = Shared})
			local W = setmetatable({}, {__lt = function() Log[#Log + 1] = "other" return true end})
			local V = setmetatable({}, {})
			local N = {}
			local Out = {}
			local function Try(Fn)
				local ok, r = pcall(Fn)
				Out[#Out + 1] = ok
				Out[#Out + 1] = r
			end
			Try(function() return X < Y end)
			Try(function() return X <= Y end)
			Try(function() return X < W end)
			Try(function() return W < X end)
			Try(function() return X < V end)
			Try(function() return V < X end)
			Try(function() return X < N end)
			Try(function() return N < X end)
			Try(function() return X < 1 end)
			Try(function() return 1 < X end)
			Try(function() return X <= "s" end)
			Try(function() return "s" <= X end)
			Try(function() return X < nil end)
			Try(function() return X > true end)
			Try(function() return V < V end)
			Try(function() return N <= N end)
			Try(function() return W <= W end)
			Out[#Out + 1] = Log
			return Out
		]],
	},
	{
		Name = "comparison/meta-lt-without-le",
		Source = [[
			local OnlyLt = setmetatable({}, {__lt = function() return true end})
			local OnlyLe = setmetatable({}, {__le = function() return true end})
			local Out = {}
			Out[1] = select(2, pcall(function() return OnlyLt <= OnlyLt end))
			Out[2] = select(2, pcall(function() return OnlyLe < OnlyLe end))
			Out[3] = OnlyLt < OnlyLt
			Out[4] = OnlyLe <= OnlyLe
			Out[5] = select(2, pcall(function() return OnlyLt >= OnlyLt end))
			Out[6] = select(2, pcall(function() return OnlyLe > OnlyLe end))
			return Out
		]],
	},
	{
		Name = "comparison/meta-ordering-sort",
		Source = [[
			local Mt = {__lt = function(a, b) return a.Value < b.Value end, __le = function(a, b) return a.Value <= b.Value end}
			local Items = {}
			for i, v in {5, 3, 9, 1, 7, 2, 8, 4, 6, 0} do
				Items[i] = setmetatable({Value = v}, Mt)
			end
			table.sort(Items)
			local Out = {}
			for i, Item in Items do
				Out[i] = Item.Value
			end
			table.sort(Items, function(a, b) return a > b end)
			for i, Item in Items do
				Out[#Out + 1] = Item.Value
			end
			local Plain = {5, 2, 8, 1, 9, 3}
			table.sort(Plain)
			Out[#Out + 1] = Plain
			local Names = {"pear", "apple", "fig", "Banana", "cherry", "date", ""}
			table.sort(Names)
			Out[#Out + 1] = Names
			Out[#Out + 1] = select(2, pcall(table.sort, {3, "a", 1}))
			Out[#Out + 1] = select(2, pcall(table.sort, {{}, {}}))
			return Out
		]],
	},
	{
		Name = "comparison/error-messages",
		Source = [[
			local Values = {nil, true, false, 5, "5", {}, type, coroutine.create(type), buffer.create(1), vector.create(1, 2, 3), newproxy(), 0/0}
			local Ops = {
				function(a, b) return a < b end,
				function(a, b) return a <= b end,
				function(a, b) return a > b end,
				function(a, b) return a >= b end,
				function(a, b) if a < b then return 1 end return 2 end,
				function(a, b) if not (a <= b) then return 1 end return 2 end,
				function(a) return a < 1 end,
				function(a) return 1 <= a end,
				function(a) return a > "x" end,
				function(a) return "x" >= a end,
			}
			local Out = {}
			for _, Op in Ops do
				for i = 1, 12 do
					for j = 1, 12 do
						local ok, r = pcall(Op, Values[i], Values[j])
						Out[#Out + 1] = ok
						Out[#Out + 1] = r
					end
				end
			end
			return Out
		]],
	},
	{
		Name = "comparison/error-uncaught-lt",
		Arguments = { 1, "2" },
		Source = [[
			local a, b = ...
			local x = 1
			if x > 0 then
				return a < b
			end
		]],
	},
	{
		Name = "comparison/error-uncaught-le-jump",
		Arguments = { {}, {} },
		Source = [[
			local a, b = ...

			if a <= b then
				return "yes"
			end
			return "no"
		]],
	},
	{
		Name = "comparison/error-uncaught-nil-compare",
		Arguments = { nil, 5 },
		Source = [[
			local a, b = ...
			local function Check()
				return b > a
			end
			return Check()
		]],
	},
	{
		Name = "comparison/error-uncaught-boolean",
		Arguments = { true, false },
		Source = [[
			local a, b = ...
			local t = {}
			t[1] = a >= b
			return t
		]],
	},
	{
		Name = "comparison/error-uncaught-k-forms",
		Arguments = { "x" },
		Source = [[
			local a = ...
			local ok = a == "x"
			local ok2 = a ~= nil
			local ok3 = a == 3
			return ok, ok2, ok3, a < 3
		]],
	},
	{
		Name = "comparison/function-identity",
		DefaultCompileOnly = true,
		Source = [[
			local Out = {}
			local function Plain() return 1 end
			local Same = Plain
			Out[1] = Plain == Same
			Out[2] = Plain == function() return 1 end
			local Pair = {}
			for i = 1, 2 do
				Pair[i] = function() return 1 end
			end
			Out[3] = Pair[1] == Pair[2]
			local Captured = {}
			for i = 1, 2 do
				Captured[i] = function() return i end
			end
			Out[4] = Captured[1] == Captured[2]
			local function Make()
				return function() return 1 end
			end
			Out[5] = Make() == Make()
			local function MakeUp(x)
				return function() return x end
			end
			Out[6] = MakeUp(1) == MakeUp(1)
			Out[7] = type == type
			Out[8] = math.floor == math.floor
			Out[9] = rawequal(Make(), Make())
			local Fn = Make()
			Out[10] = Fn == Fn
			local Keys = {}
			Keys[Make()] = 1
			Keys[Make()] = 2
			local Count = 0
			for _ in Keys do
				Count += 1
			end
			Out[11] = Count
			return Out
		]],
	},
	{
		Name = "comparison/userdata-and-vectors",
		Source = [[
			local Out = {}
			local V1, V2 = vector.create(1, 2, 3), vector.create(1, 2, 3)
			local V3 = vector.create(1, 2, 4)
			local Co = coroutine.create(type)
			local Co2 = coroutine.create(type)
			local B1, B2 = buffer.create(4), buffer.create(4)
			local P1, P2 = newproxy(), newproxy()
			Out[1] = V1 == V2
			Out[2] = V1 ~= V3
			Out[3] = V1 == V3
			Out[4] = V1 == 1
			Out[5] = Co == Co
			Out[6] = Co == Co2
			Out[7] = B1 == B1
			Out[8] = B1 == B2
			Out[9] = P1 == P1
			Out[10] = P1 == P2
			Out[11] = V1 == vector.create(1, 2, 3)
			Out[12] = vector.create(0/0, 0, 0) == vector.create(0/0, 0, 0)
			Out[13] = vector.create(0, 0, 0) == vector.create(-0, -0, -0)
			Out[14] = rawequal(V1, V2)
			local T = {[V1] = "found"}
			Out[15] = T[V2]
			Out[16] = T[V3]
			Out[17] = select(2, pcall(function() return V1 < V2 end))
			Out[18] = select(2, pcall(function() return B1 < B2 end))
			Out[19] = select(2, pcall(function() return Co <= Co end))
			Out[20] = select(2, pcall(function() return P1 < P2 end))
			return Out
		]],
	},
	{
		Name = "comparison/cross-type-equality",
		Source = [[
			local Values = table.pack(nil, false, true, 0, -0, 1, "0", "1", "", "false", "nil", {}, type, 1/0, 0/0)
			local Out = {}
			for i = 1, Values.n do
				for j = 1, Values.n do
					Out[#Out + 1] = Values[i] == Values[j]
					Out[#Out + 1] = Values[i] ~= Values[j]
					Out[#Out + 1] = rawequal(Values[i], Values[j])
				end
			end
			return Out
		]],
	},
	{
		Name = "comparison/string-ordering",
		Source = [[
			local Strings = {"", "a", "b", "A", "B", "ab", "abc", "abd", "a\0", "a\0b", "a\0c", "\0", "\0\0", "10", "9", "1", "z", "Z", "é", "\255", "\127", " ", "a ", "aa", "ba"}
			local Out = {}
			for _, a in Strings do
				for _, b in Strings do
					Out[#Out + 1] = (a < b and 1 or 0) + (a <= b and 2 or 0) + (a > b and 4 or 0) + (a >= b and 8 or 0) + (a == b and 16 or 0) + (a ~= b and 32 or 0)
				end
			end
			return Out
		]],
	},
	{
		Name = "comparison/string-equality-interning",
		Arguments = { "ab", "c" },
		Source = [[
			local a, b = ...
			local Long = string.rep("x", 100)
			local Long2 = string.rep("x", 50) .. string.rep("x", 50)
			local Out = {}
			Out[1] = a .. b == "abc"
			Out[2] = "abc" == a .. b
			Out[3] = a .. b ~= "abc"
			Out[4] = Long == Long2
			Out[5] = Long ~= Long2
			Out[6] = Long == "x" .. string.rep("x", 99)
			Out[7] = (a .. b):upper() == "ABC"
			Out[8] = ("%d"):format(5) == "5"
			Out[9] = tostring(12) == "12"
			Out[10] = 12 == "12"
			Out[11] = tostring(1.5) == "1.5"
			Out[12] = string.sub("hello", 2, 3) == "el"
			Out[13] = string.char(97, 98) == a
			Out[14] = "a\0b" == "a\0b"
			Out[15] = "a\0b" == "a\0c"
			Out[16] = #"a\0b" == 3
			Out[17] = ("x"):rep(0) == ""
			return Out
		]],
	},
	{
		Name = "comparison/numeric-boundaries",
		Arguments = { 9007199254740992, 1, 0.1, 0.2, 0.3 },
		Source = [[
			local big, one, a, b, c = ...
			return big + one == big, big + 2 > big, a + b == c, a + b > c, a + b <= c, a + b ~= c, 1e308 * 10 == 1e308 * 100, -1e308 * 10 < -1e308, 0 == -0, 0 < -0, 0 <= -0, 5e-324 > 0, 5e-324 / 2 == 0, 2 ^ 53 == 2 ^ 53 + 1, 2 ^ 53 + 2 > 2 ^ 53, 1 / 3 == 0.3333333333333333, 100 * 1.1 == 110, 0.5 + 0.5 == 1,
				math.huge > 1e308, -math.huge < -1e308, math.huge == math.huge, math.huge >= math.huge, math.huge - math.huge == math.huge - math.huge
		]],
	},
	{
		Name = "comparison/jump-forms-in-loops",
		Source = [[
			local Out = {}
			local Values = {3, 1, 4, 1, 5, 9, 2, 6, 5, 3, 5}
			local Max, Min, Count = Values[1], Values[1], 0
			for i, v in Values do
				if v > Max then Max = v end
				if v < Min then Min = v end
				if v == 5 then Count += 1 end
				if v ~= 1 and v >= 4 then Out[#Out + 1] = i end
			end
			Out[#Out + 1] = Max
			Out[#Out + 1] = Min
			Out[#Out + 1] = Count
			local Sorted = true
			for i = 2, #Values do
				if Values[i - 1] > Values[i] then
					Sorted = false
					break
				end
			end
			Out[#Out + 1] = Sorted
			local Found
			for i, v in Values do
				if v == 9 then
					Found = i
					break
				end
			end
			Out[#Out + 1] = Found
			local Missing
			for i, v in Values do
				if v == 100 then
					Missing = i
				end
			end
			Out[#Out + 1] = Missing
			return Out
		]],
	},
	{
		Name = "comparison/compare-results-as-values",
		Arguments = { 3, 5 },
		Source = [[
			local a, b = ...
			local t = {a < b, a <= b, a > b, a >= b, a == b, a ~= b, not (a < b), not (a == b), a == a, a < a, a <= a}
			local r = a < b
			local s = not r
			local u = (a == b) == (b == a)
			local function Pick(x, y) return x > y end
			local Out = {t, r, s, u, Pick(a, b), Pick(b, a), Pick(a, a), {Pick(a, b)}, select("#", a < b), select("#", a == b)}
			Out[#Out + 1] = tostring(a < b) .. tostring(a > b)
			Out[#Out + 1] = type(a < b)
			Out[#Out + 1] = (a < b) == true
			Out[#Out + 1] = (a < b) ~= false
			return Out
		]],
	},
}

table.insert(Cases, { Name = "comparison/jump-long-if", Source = Fill(LongIfTemplate, { Body = LongJumpBody, Mixed = LongJumpMixedBody }), Arguments = { 1, 2 } })
table.insert(Cases, { Name = "comparison/jump-long-if-else", Source = Fill(LongIfElseTemplate, { Body = LongJumpBody, Mixed = LongJumpMixedBody }), Arguments = { 1, 2 } })
table.insert(Cases, { Name = "comparison/jump-long-loops", Source = Fill(LongLoopTemplate, { Body = LongJumpBody, Mixed = LongJumpMixedBody }), Arguments = { 3 } })

for _, Operator in AllOperators do
	const Name = if Operator == "==" then "eq" elseif Operator == "~=" then "ne" elseif Operator == "<" then "lt" elseif Operator == "<=" then "le" elseif Operator == ">" then "gt" else "ge"

	table.insert(Cases, {
		Name = `comparison/{Name}-numbers-rr`,
		Source = Fill(RegisterTemplate, { Prologue = Prologue, Values = NumberValues, Functions = RegisterFunctions({ Operator }) }),
	})
	table.insert(Cases, {
		Name = `comparison/{Name}-strings-rr`,
		Source = Fill(RegisterTemplate, { Prologue = Prologue, Values = StringValues, Functions = RegisterFunctions({ Operator }) }),
	})
	table.insert(Cases, {
		Name = `comparison/{Name}-mixed-rr`,
		Source = Fill(RegisterTemplate, { Prologue = Prologue, Values = MixedValues, Functions = RegisterFunctions({ Operator }) }),
	})
	table.insert(Cases, {
		Name = `comparison/{Name}-number-constants`,
		Source = Fill(ConstantTemplate, { Prologue = Prologue, Values = `{NumberValues}, "3", nil, true, T1`, Functions = ConstantFunctions({ Operator }, NumberConstants) }),
	})
	table.insert(Cases, {
		Name = `comparison/{Name}-string-constants`,
		Source = Fill(ConstantTemplate, { Prologue = Prologue, Values = `{StringValues}, 3, nil, true, T1`, Functions = ConstantFunctions({ Operator }, StringConstants) }),
	})
end

table.insert(Cases, {
	Name = "comparison/eq-k-nil-bool",
	Source = Fill(ConstantTemplate, { Prologue = Prologue, Values = MixedValues, Functions = ConstantFunctions(EqualityOperators, { "nil", "true", "false" }) }),
})
table.insert(Cases, {
	Name = "comparison/eq-k-all-constants",
	Source = Fill(ConstantTemplate, { Prologue = Prologue, Values = MixedValues, Functions = ConstantFunctions(EqualityOperators, EqualityConstants) }),
})
table.insert(Cases, {
	Name = "comparison/order-k-mixed-values",
	Source = Fill(ConstantTemplate, { Prologue = Prologue, Values = MixedValues, Functions = ConstantFunctions(OrderOperators, { "3", `"a"`, "nil", "0" }) }),
})

return Cases
