--!optimize 2
--!strict

--[[
	Arithmetic cases: every binary operand form, unary operators, number edge values, string coercion, metamethods, errors, and numeric library builtins.

	Design Notes
		Sweep sources are generated from templates so each operator is exercised with register and constant operands on either side.
		Sweeps record pcall results so errors become comparable values instead of aborting the case.
]]

const Types = require("../Types")

type Operator = { Name: string, Symbol: string, Event: string }

const Operators: { Operator } = {
	{ Name = "add", Symbol = "+", Event = "__add" },
	{ Name = "sub", Symbol = "-", Event = "__sub" },
	{ Name = "mul", Symbol = "*", Event = "__mul" },
	{ Name = "div", Symbol = "/", Event = "__div" },
	{ Name = "mod", Symbol = "%", Event = "__mod" },
	{ Name = "pow", Symbol = "^", Event = "__pow" },
	{ Name = "idiv", Symbol = "//", Event = "__idiv" },
}

const NumberValues = "0, -0, 1, -1, 2, -3, 0.5, -0.5, 1.1, 0.3, 7, -7, 5.5, 255, 2^31, 2^53, 1e308, -1e308, 1e-300, math.huge, -math.huge, 0/0"
const CoerceValues = [["10", " 5 ", "0x10", "1e2", "-3", "5.5", "", "abc", "0x", "1e", "inf", "nan", "  ", "1 2", "0b11", "+5", "5\n", "0xFFFFFFFFFFFFFFFFF", 2, 0.5, -1, 0, true, {}]]
const Constants = { "0", "-0", "1", "-1", "2", "3", "0.25", "-2.5", "100", "255", "1e308", "1e-300", "2^53", "1e999" }

const RegisterTemplate = [[
local Values = {$Values}
local Out = {}
local function Op(a, b)
	return a $Symbol b
end
for _, a in Values do
	for _, b in Values do
		local ok, r = pcall(Op, a, b)
		Out[#Out + 1] = ok
		Out[#Out + 1] = r
	end
end
return Out
]]

const ConstantTemplate = [[
local Values = {$Values}
local Functions = {
$Functions
}
local Out = {}
for _, Fn in Functions do
	for _, v in Values do
		local ok, r = pcall(Fn, v)
		Out[#Out + 1] = ok
		Out[#Out + 1] = r
	end
end
return Out
]]

const MetaTemplate = [[
local function Name(x)
	if type(x) == "table" then
		return x.Id
	end
	return x
end
local Left = setmetatable({Id = "L"}, {$Event = function(a, b) return {Name(a), Name(b), "left"} end})
local Right = setmetatable({Id = "R"}, {$Event = function(a, b) return {Name(a), Name(b), "right"} end})
local Bare = {Id = "B"}
local Out = {}
Out[1] = Left $Symbol Right
Out[2] = Left $Symbol 5
Out[3] = 5 $Symbol Left
Out[4] = Bare $Symbol Left
Out[5] = Left $Symbol Bare
Out[6] = Left $Symbol "s"
Out[7] = "7" $Symbol Right
Out[8] = Right $Symbol 2.5
Out[9] = 1e300 $Symbol Right
Out[10] = Left $Symbol Left
Out[11] = select(2, pcall(function() return Bare $Symbol Bare end))
Out[12] = select(2, pcall(function() return Bare $Symbol 1 end))
Out[13] = select(2, pcall(function() return 1 $Symbol Bare end))
Out[14] = select(2, pcall(function() return nil $Symbol Left end))
local Multi = setmetatable({}, {$Event = function() return 1, 2, 3 end})
Out[15] = {Multi $Symbol 1}
Out[16] = {(Multi $Symbol 1)}
local Falsy = setmetatable({}, {$Event = function() return nil end})
Out[17] = Falsy $Symbol 1
local Raising = setmetatable({}, {$Event = function(a, b) error("raised") end})
Out[18] = select(2, pcall(function() return Raising $Symbol 1 end))
local Chain = setmetatable({}, {$Event = function(a, b) return Left end})
Out[19] = Chain $Symbol 1 $Symbol 2
local Value = 3
Value = Value $Symbol Left
Out[20] = Value
return Out
]]

const LibraryTemplate = [[
local Values = {$Values}
local Small = {0, 1, -1, 5, 31, 32, 2^32 + 1, "3", 0/0}
local Tiny = {0, 1, 4, 31, 0xFFFF0000}
local Alias = $Lib.$Name
local Out = {}
local Direct0 = function() return $Lib.$Name() end
local Direct1 = function(a) return $Lib.$Name(a) end
local Direct2 = function(a, b) return $Lib.$Name(a, b) end
local Direct2K = function(a) return $Lib.$Name(a, 3) end
local Direct2KB = function(a) return $Lib.$Name(a, 32) end
local Direct2KF = function(a) return $Lib.$Name(a, 0.5) end
local Direct3 = function(a, b, c) return $Lib.$Name(a, b, c) end
local Direct3K = function(a, b) return $Lib.$Name(a, b, 8) end
local Direct4 = function(a, b, c, d) return $Lib.$Name(a, b, c, d) end
local Via1 = function(a) return Alias(a) end
local Via2 = function(a, b) return Alias(a, b) end
local Via3 = function(a, b, c) return Alias(a, b, c) end
Out[#Out + 1] = table.pack(pcall(Direct0))
for _, a in Values do
	Out[#Out + 1] = table.pack(pcall(Direct1, a))
	Out[#Out + 1] = table.pack(pcall(Direct2K, a))
	Out[#Out + 1] = table.pack(pcall(Direct2KB, a))
	Out[#Out + 1] = table.pack(pcall(Direct2KF, a))
	Out[#Out + 1] = table.pack(pcall(Via1, a))
	for _, b in Values do
		Out[#Out + 1] = table.pack(pcall(Direct2, a, b))
		Out[#Out + 1] = table.pack(pcall(Via2, a, b))
	end
end
for _, a in Small do
	for _, b in Small do
		Out[#Out + 1] = table.pack(pcall(Direct3K, a, b))
		for _, c in Small do
			Out[#Out + 1] = table.pack(pcall(Direct3, a, b, c))
			Out[#Out + 1] = table.pack(pcall(Via3, a, b, c))
		end
	end
end
for _, a in Tiny do
	for _, b in Tiny do
		for _, c in Tiny do
			for _, d in Tiny do
				Out[#Out + 1] = table.pack(pcall(Direct4, a, b, c, d))
			end
		end
	end
end
return Out
]]

const BitValues = [[0, 1, -1, 2^31, 2^32, 2^32 + 5, -2^31, 0xFFFFFFFF, 0x80000000, 255, 1.5, -1.5, 31, 32, 33, -33, 2^53, math.huge, 0/0, "7", "0xff"]]
const MathValues = [[0, -0, 1, -1, 0.5, -0.5, 2.5, -2.5, 3.5, 4, 100, 1e308, -1e308, 2^53, math.huge, -math.huge, 0/0, "4", "0x10", "x", true]]

const BitNames = { "band", "bor", "bxor", "bnot", "btest", "lshift", "rshift", "arshift", "lrotate", "rrotate", "extract", "replace", "countlz", "countrz", "byteswap" }
const MathNames = {
	"abs", "ceil", "floor", "sqrt", "sign", "round", "exp", "log", "log10", "sin", "cos", "tan", "asin", "acos", "atan", "atan2",
	"sinh", "cosh", "tanh", "deg", "rad", "isnan", "isinf", "isfinite", "fmod", "pow", "ldexp", "frexp", "modf", "min", "max", "clamp", "lerp", "map", "noise",
}

const function Fill(Template: string, Map: { [string]: string }): string
	return (string.gsub(Template, "%$(%w+)", Map))
end

const function ConstantFunctions(Symbol: string, Left: boolean): string
	const Lines: { string } = {}

	for _, Constant in Constants do
		table.insert(Lines, if Left then `function(v) return {Constant} {Symbol} v end,` else `function(v) return v {Symbol} {Constant} end,`)
	end

	return table.concat(Lines, "\n")
end

const LoadKxLines: { string } = { "local x = 0" }

for Index = 1, 33000 do
	table.insert(LoadKxLines, `x = {Index}.5`)
end

table.insert(LoadKxLines, "local y = x + 2.25")
table.insert(LoadKxLines, "local z = x * 3.75")
table.insert(LoadKxLines, "local w = 98765.125 - x")
table.insert(LoadKxLines, "return x, y, z, w, x == 33000.5, x // 7.5, 33001.5 > x, x % 100.5, x ^ 0.5, 40000.5 < x, -x")

const ManyConstantLines: { string } = { "local a = ...", "local Out = {}" }

for Index = 1, 300 do
	table.insert(ManyConstantLines, `Out[{Index}] = a + {Index}.25 - {Index}.5 * a / {Index}.75`)
end

table.insert(ManyConstantLines, "return Out")

const ManyLocalLines: { string } = {}

for Index = 1, 150 do
	table.insert(ManyLocalLines, `local v{Index} = {Index} * 0.5`)
end

table.insert(ManyLocalLines, "return v1 + v150, v2 * v149, v3 - v148, v4 / v147, v5 % v146, v6 ^ 0.5, v7 // v145, v75 + v76 + v77 + v78 + v79 + v80, v100 * v101 - v102, v150 + v149 * v148 - v147 / v146")

const Cases: { Types.Case } = {
	{
		Name = "arithmetic/precedence",
		Arguments = { 2, 3, 4 },
		Source = [[
			local a, b, c = ...
			return a + b * c, (a + b) * c, a ^ b ^ c, -a ^ b, a - b - c, a / b / c, a % b * c, a * b % c, a // b * c, -a + b, a ^ -b,
				#"abc" + a, -#"ab", a + b .. c, a .. b + c, a < b == true, not a == b, a ^ 2 ^ -1, -a ^ -b, 2 ^ a ^ b - 1,
				a * -b, a - -b, a - - -b, -(-a), a // b % c, a % -b, -a % b, (a - b) // c, a * b // c * b
		]],
	},
	{
		Name = "arithmetic/precedence-negative",
		Arguments = { -2, 3, -4 },
		Source = [[
			local a, b, c = ...
			return a + b * c, (a + b) * c, a ^ b, -a ^ b, a - b - c, a / b / c, a % b, b % a, c % b, a // b, b // a, c // b, a % c, -a // b
		]],
	},
	{
		Name = "arithmetic/compound-assign",
		Arguments = { 7, 3 },
		Source = [[
			local a, b = ...
			local r = {}
			local x = a
			x += b
			r[1] = x
			x -= b
			r[2] = x
			x *= b
			r[3] = x
			x /= b
			r[4] = x
			x %= b
			r[5] = x
			x ^= b
			r[6] = x
			x //= b
			r[7] = x
			x += 1
			r[8] = x
			x -= 1
			r[9] = x
			x *= 2
			r[10] = x
			x /= 4
			r[11] = x
			x %= 2
			r[12] = x
			x ^= 3
			r[13] = x
			x //= 2
			r[14] = x
			local t = {a = 1, 10, 20}
			t.a += b
			t[1] -= b
			t[2] *= t.a
			t[#t + 1] = 5
			t[3] //= 2
			r[15] = t
			local s = "5"
			s += 1
			r[16] = s
			local str = "a"
			str ..= "b"
			str ..= 1
			str ..= 2.5
			r[17] = str
			return r
		]],
	},
	{
		Name = "arithmetic/compound-assign-index-once",
		Source = [[
			local Count = 0
			local t = {5, 6}
			local function Index()
				Count += 1
				return Count
			end
			t[Index()] += 10
			t[Index()] *= 2
			return t, Count
		]],
	},
	{
		Name = "arithmetic/constant-folding",
		Source = [[
			local x = 10
			local y = 2.5
			return 1 + 2, 1 - 2, 3 * 4, 1 / 4, 7 % 3, -7 % 3, 7 % -3, 2 ^ 10, 7 // 2, -7 // 2, 1 / 0, -1 / 0, 0 / 0 ~= 0 / 0, 5 // 0, -5 // 0, 5 % 0 ~= 5 % 0,
				x * 2, x - y, x // y, x % y, x ^ 0.5, -x, -y, 2 ^ 0.5 * 2 ^ 0.5, 1e308 * 10, -1e308 * 10, 0 * -1, 1 / (0 * -1), 3 - -3, #"abc" * 2
		]],
	},
	{
		Name = "arithmetic/constant-folding-locals",
		Source = [[
			local a = 3
			local b = a * 2
			local c = b + a
			local d = c // 2
			local e = -d
			local f = e % 4
			local function Inner()
				return a + b + c + d + e + f
			end
			return a, b, c, d, e, f, Inner(), a < b, a == 3, b ~= 6
		]],
	},
	{
		Name = "arithmetic/number-literals",
		Source = [[
			return 0xFF, 0XaB, 0b1010, 0B11, 1_000_000, 0xFF_FF, 1e3, 1E3, 1e-3, 1e+3, .5, 5., 3.e2, 0x7fffffffffffffff, 0xFFFFFFFFFFFFFFFF, 1e400, -1e400, 1e-400,
				0b1111111111111111111111111111111111111111111111111111111111111111, 123456789012345678, 9007199254740993, 0.1, 100, 1e15, 1e16, 5e-324, 2.2250738585072014e-308, 1.7976931348623157e308
		]],
	},
	{
		Name = "arithmetic/tostring-numbers",
		Arguments = { 0.1, 0.2, 3, 7 },
		Source = [[
			local a, b, c, d = ...
			return tostring(a + b), tostring(c / d), tostring(1 / c), tostring(2 ^ 53), tostring(2 ^ 63), tostring(1e15), tostring(1e16), tostring(-(a - a)), tostring(1e100), tostring(5e-324),
				tostring(c * 1e21), tostring(255 / 256), tostring(c / 0), tostring(-c / 0), tostring(c / 0 - c / 0), tostring(123456789012), tostring(0.1 + 0.7), tostring(1e300 * 1e10),
				tostring(100 / 3), tostring(2 ^ 24), tostring(-2 ^ 31), tostring(12345678901234567890), tostring(0.30000000000000004), tostring(1 - 1e-16), tostring(3.14159265358979)
		]],
	},
	{
		Name = "arithmetic/tonumber-edges",
		Source = [[
			local Inputs = {"10", " 12 ", "0x1F", "0X1f", "1e2", "1E-2", ".5", "5.", "-5", "+5", "--5", "0b101", "1_0", "", " ", "abc", "0x", "1e", "1e+", "inf", "nan", "-inf", "infinity", "1 2", "0x1.8", "1.5e1", "9223372036854775807", "0xFFFFFFFFFFFFFFFF", "1e999", "\t7\n", "7\0", "٣"}
			local Out = {}
			for _, Input in Inputs do
				Out[#Out + 1] = tonumber(Input)
			end
			for _, Base in {2, 8, 10, 16, 36} do
				for _, Input in {"0", "7", "10", "ff", "FF", "zz", "-11", " 11 ", "1.5", "", "8", "g", "9223372036854775807"} do
					Out[#Out + 1] = tonumber(Input, Base)
				end
			end
			Out[#Out + 1] = tonumber(nil)
			Out[#Out + 1] = tonumber(true)
			Out[#Out + 1] = tonumber({})
			Out[#Out + 1] = tonumber(5)
			Out[#Out + 1] = tonumber(0/0) ~= tonumber(0/0)
			Out[#Out + 1] = select("#", tonumber("x"))
			Out[#Out + 1] = pcall(tonumber)
			Out[#Out + 1] = select(2, pcall(tonumber, "10", 1))
			Out[#Out + 1] = select(2, pcall(tonumber, "10", 37))
			Out[#Out + 1] = select(2, pcall(tonumber, 10, 10))
			return Out
		]],
	},
	{
		Name = "arithmetic/negative-zero",
		Arguments = { 0, 1, -1 },
		Source = [[
			local z, one, minus = ...
			local nz = -z
			return nz, 1 / nz, 1 / z, nz == z, z * minus, 1 / (z * minus), nz + 0, nz - 0, 0 - z, 0 - nz, -nz, nz * nz, 1 / (nz * nz), nz ^ 3, 1 / nz ^ 3, nz % 5, -nz % 5, nz // 1, 1 / (nz // 1),
				tostring(nz), tostring(-0), -0 == 0, 1 / -0, math.abs(nz), math.max(nz, z), math.min(z, nz), nz < z, nz > z, math.sign(nz), string.format("%g", nz), (-0.0) .. "", math.floor(nz), math.ceil(-0.5), 1 / math.ceil(-0.5)
		]],
	},
	{
		Name = "arithmetic/nan-behaviour",
		Arguments = { 1, 2 },
		Source = [[
			local a, b = ...
			local nan = a - a
			nan = nan / (b - b)
			local Out = {nan ~= nan, nan == nan, nan < nan, nan <= nan, nan > a, nan >= a, a < nan, a <= nan, nan + a, a - nan, nan * 0, nan // a, nan % a, a % nan, nan ^ 0, a ^ nan, 1 ^ nan, nan ^ nan, -nan, math.max(nan, a), math.max(a, nan), math.min(nan, a), math.min(a, nan)}
			local t = {}
			Out[#Out + 1] = t[nan]
			Out[#Out + 1] = pcall(function() t[nan] = 1 end)
			Out[#Out + 1] = select(2, pcall(function() t[nan] = 1 end))
			Out[#Out + 1] = select(2, pcall(rawset, t, nan, 1))
			Out[#Out + 1] = rawequal(nan, nan)
			Out[#Out + 1] = tostring(nan) == tostring(nan)
			Out[#Out + 1] = math.floor(2.5)
			return Out
		]],
	},
	{
		Name = "arithmetic/int-float-boundaries",
		Arguments = { 9007199254740992, 1, 0.5 },
		Source = [[
			local big, one, half = ...
			return big + one, big + one + one, big + 2, big * 2, big - one, 3 == 3.0, (big + one) == big, 0.1 + 0.2 == 0.3, 0.1 + 0.2, (0.1 + 0.2) * 10, 1e15 + half, 1e16 + one, 7 // half, 7 % half, 2 ^ 53 == 2 ^ 53 + 1, 2 ^ 64, 2 ^ 63 - 1,
				1 / 3 * 3 == 1, 4.35 * 100, 1.1 * 1.1, 3 * 1.1, 100 * 1.1, 0.7 + 0.1, 0.1 * 3, 1e308 + 1e308, -1e308 - 1e308, 5e-324 / 2, 5e-324 * 0.5 == 0
		]],
	},
	{
		Name = "arithmetic/modulo-sign-matrix",
		Arguments = { 5, -5, 3, -3, 2.5, -2.5 },
		Source = [[
			local Values = {...}
			local Out = {}
			for _, a in Values do
				for _, b in Values do
					Out[#Out + 1] = a % b
					Out[#Out + 1] = a // b
					Out[#Out + 1] = math.fmod(a, b)
				end
			end
			return Out
		]],
	},
	{
		Name = "arithmetic/modulo-inf-zero",
		Arguments = { 5, -5, 0, 1 },
		Source = [[
			local five, minusfive, zero, one = ...
			local inf = one / zero
			return five % inf, minusfive % inf, five % -inf, minusfive % -inf, inf % five, -inf % five, five % zero, zero % five, zero % zero, inf % inf, five // inf, minusfive // inf, five // -inf, minusfive // -inf, five // zero, minusfive // zero, zero // zero, inf // five, inf // inf,
				five % 0, five // 0, minusfive // 0, five % inf
		]],
	},
	{
		Name = "arithmetic/pow-edges",
		Arguments = { 0, -8, 2, 3, 0.5 },
		Source = [[
			local zero, minus8, two, three, half = ...
			local inf = 1 / zero
			return zero ^ zero, minus8 ^ (1 / three), minus8 ^ three, minus8 ^ two, two ^ -1074, two ^ -1075, two ^ 1023, two ^ 1024, zero ^ -1, zero ^ -two, inf ^ zero, -inf ^ two, -inf ^ three, 1 ^ inf, 1 ^ -inf, (-1) ^ inf, two ^ half, three ^ 2, three ^ 0.5, minus8 ^ 2, minus8 ^ 0.5, 10 ^ 308, 10 ^ 309, 10 ^ -323, 10 ^ -324,
				2 ^ three ^ two, (2 ^ three) ^ two, zero ^ half, -zero ^ half, (-zero) ^ -three, three ^ -two
		]],
	},
	{
		Name = "arithmetic/pow-k-special-exponents",
		DefaultCompileOnly = true,
		Source = [[
			local Values = {0, -0, 1, -1, 2, -2, 0.5, 1.1, 1.0000001, 3.3, 7.7, 10, -10, 1e100, 1e-100, 1e103, 123456.789, 0.1, 2^52 + 0.5, math.huge, -math.huge, 0/0}
			local Out = {}
			for _, v in Values do
				Out[#Out + 1] = v ^ 0.5
				Out[#Out + 1] = v ^ 2
				Out[#Out + 1] = v ^ 3
				Out[#Out + 1] = v ^ 4
				Out[#Out + 1] = v ^ 1
				Out[#Out + 1] = v ^ 0
				Out[#Out + 1] = v ^ -1
				Out[#Out + 1] = v ^ -0.5
				Out[#Out + 1] = v ^ 2.0000001
				Out[#Out + 1] = v ^ 3.0000001
			end
			return Out
		]],
	},
	{
		Name = "arithmetic/pow-register-exponents",
		Source = [[
			local Values = {0, -0, 1, -1, 2, -2, 0.5, 1.1, 3.3, 7.7, 10, -10, 1e100, 123456.789, 0.1, math.huge, -math.huge, 0/0}
			local Exponents = {0.5, 2, 3, 4, 1, 0, -1, -0.5, 2.5, 1/3, 10, -2, math.huge, -math.huge, 0/0}
			local Out = {}
			for _, v in Values do
				for _, e in Exponents do
					Out[#Out + 1] = v ^ e
				end
			end
			return Out
		]],
	},
	{
		Name = "arithmetic/idiv-edges",
		Arguments = { 7, -7, 2, -2, 0.5, 0 },
		Source = [[
			local a, b, c, d, e, z = ...
			return a // c, a // d, b // c, b // d, a // e, b // e, a // z, b // z, z // z, z // c, -z // c, a // 3, b // 3, a // -3, b // -3, a // 0.5, 7.9 // 2, -7.9 // 2, 1e308 // 1e-300, 1e-300 // 1e308, 2 ^ 53 // 3, a // (1 / z), b // (1 / z), a // (-1 / z), b // (-1 / z), 5.5 // 1, -5.5 // 1, 0 // -1, 1 // 0.1, 1 // 0.3
		]],
	},
	{
		Name = "arithmetic/div-edges",
		Arguments = { 1, -1, 0, 3 },
		Source = [[
			local one, minus, zero, three = ...
			return one / zero, minus / zero, zero / zero ~= zero / zero, one / three, minus / three, one / -zero, zero / one, zero / minus, 1 / 0, -1 / 0, one / 3, 3 / one, 10 / 4, -10 / 4, 1e308 / 1e-10, 1e-308 / 1e10, 5 / 0.1, 0.3 / 0.1, 1 / 1e308 / 1e308, 7 / -one
		]],
	},
	{
		Name = "arithmetic/mul-sub-add-edges",
		Arguments = { 1e308, 2, 0, 5e-324 },
		Source = [[
			local big, two, zero, tiny = ...
			local inf = big * two
			return inf, -inf, inf - inf ~= inf - inf, inf + inf, inf * zero ~= inf * zero, inf * two, big + big, -big - big, tiny * tiny, tiny / two, tiny + tiny, tiny - tiny, tiny * two, big * 1e-308, big - big, 0.1 * 3, 0.1 + 0.2 + 0.3, 0.3 + 0.2 + 0.1, 1e16 + 1 - 1e16, 1e16 - 1e16 + 1, two * 0.5 * 0.5,
				big * 1.0000000000000002, 9007199254740993 + 0, -9007199254740993 - 0
		]],
	},
	{
		Name = "arithmetic/string-coercion-results",
		Arguments = { "10", "2", " 3 ", "0x10", "1e1", "5.5" },
		Source = [[
			local a, b, c, d, e, f = ...
			return a + b, a - b, a * b, a / b, a % b, a ^ b, a // b, c + 1, 1 + c, c * c, d + 0, 0 + d, e * 1, f // 1, f % 1, -a, -c, -d, -e, -f, a + 1, 1 - a, 2 * a, 3 / a, 2 ^ a, 5 % a, 5 // a, a + 0.5, 0.5 * b, type(a + 0), typeof(a * 1), (a + b) .. "!", a .. b + 1
		]],
	},
	{
		Name = "arithmetic/unary-minus-values",
		Source = [[
			local Values = {0, -0, 1, -1, 0.5, 1e308, math.huge, -math.huge, 0/0, "5", "0x10", " 3 ", "1e1", "-2", "abc", "", true, false, nil, {}, type, 2^53}
			local Out = {}
			for _, v in Values do
				local ok, r = pcall(function() return -v end)
				Out[#Out + 1] = ok
				Out[#Out + 1] = r
				local ok2, r2 = pcall(function() return - -v end)
				Out[#Out + 1] = ok2
				Out[#Out + 1] = r2
			end
			return Out
		]],
	},
	{
		Name = "arithmetic/unary-minus-meta",
		Source = [[
			local Log = {}
			local Obj = setmetatable({Id = "obj"}, {
				__unm = function(a, b)
					Log[#Log + 1] = {a.Id, b.Id, rawequal(a, b)}
					return "negated"
				end,
			})
			local Out = {-Obj, -Obj}
			Out[3] = Log
			Out[4] = select(2, pcall(function() return -setmetatable({}, {}) end))
			Out[5] = select(2, pcall(function() return -{} end))
			local Many = setmetatable({}, {__unm = function() return 1, 2, 3 end})
			Out[6] = {-Many}
			Out[7] = select(2, pcall(function() return -setmetatable({}, {__unm = function() error("unm failure") end}) end))
			return Out
		]],
	},
	{
		Name = "arithmetic/length-values",
		Source = [[
			local Values = {"", "abc", "a\0b", "\u{20AC}", "héllo", string.rep("x", 1000), "line1\nline2"}
			local Out = {}
			for _, v in Values do
				Out[#Out + 1] = #v
			end
			local t = {1, 2, 3}
			Out[#Out + 1] = #t
			t[#t + 1] = 4
			Out[#Out + 1] = #t
			t[#t] = nil
			Out[#Out + 1] = #t
			Out[#Out + 1] = #{}
			Out[#Out + 1] = #{n = 1}
			Out[#Out + 1] = #{1, 2, 3, nil}
			Out[#Out + 1] = #{[1] = 1, [2] = 2}
			Out[#Out + 1] = #{...}
			Out[#Out + 1] = #{(function() return 1, 2, 3 end)()}
			Out[#Out + 1] = #{(function() return 1, 2, 3 end)(), 10}
			Out[#Out + 1] = #t + #t * 2
			Out[#Out + 1] = -#t
			Out[#Out + 1] = #"abc" + #"de"
			Out[#Out + 1] = #tostring(12345)
			return Out
		]],
		Arguments = { 1, 2, 3, 4, 5 },
	},
	{
		Name = "arithmetic/length-holes",
		Source = [[
			local a = {1, 2, nil, 4}
			local b = {nil, nil, 3}
			local c = {1, nil, 3}
			local d = {n = 0, 1, nil}
			local e = {nil}
			local f = {1, 2, 3, nil, 5, nil}
			return #a, #b, #c, #d, #e, #f
		]],
	},
	{
		Name = "arithmetic/length-meta",
		Source = [[
			local Log = {}
			local Obj = setmetatable({1, 2, 3}, {
				__len = function(self, extra)
					Log[#Log + 1] = {rawequal(self, extra), extra}
					return 42
				end,
			})
			local Out = {#Obj, rawlen(Obj), #Obj + 1, -#Obj, #Obj * #Obj}
			Out[6] = Log
			Out[7] = select(2, pcall(function() return #setmetatable({}, {__len = function() return "str" end}) end))
			Out[8] = select(2, pcall(function() return #setmetatable({}, {__len = function() return nil end}) end))
			Out[9] = #setmetatable({}, {__len = function() return 1, 2 end})
			Out[10] = {#setmetatable({}, {__len = function() return 1, 2 end})}
			Out[11] = select(2, pcall(function() return #setmetatable({}, {__len = function() error("len failure") end}) end))
			Out[12] = select(2, pcall(function() return #setmetatable({1, 2}, {__len = false}) end))
			Out[13] = rawlen("abcd")
			Out[14] = rawlen({1, 2})
			Out[15] = select(2, pcall(rawlen, 5))
			Out[16] = #setmetatable({}, {__len = function() return 0/0 end}) ~= 0/0
			Out[17] = #setmetatable({}, {__len = function() return 2.5 end})
			Out[18] = #setmetatable({}, {__len = function() return -1 end})
			Out[19] = #setmetatable({}, {__len = function() return "5" end})
			return Out
		]],
	},
	{
		Name = "arithmetic/length-errors",
		Source = [[
			local Values = {nil, true, 5, type, {}, "s", coroutine.create(type), buffer.create(4), vector.create(1, 2, 3), newproxy(), newproxy(true)}
			local Out = {}
			for i = 1, 11 do
				local v = Values[i]
				local ok, r = pcall(function() return #v end)
				Out[#Out + 1] = ok
				Out[#Out + 1] = r
			end
			return Out
		]],
	},
	{
		Name = "arithmetic/error-messages",
		Source = [[
			local Values = {nil, true, false, {}, type, function() end, coroutine.create(type), buffer.create(1), newproxy(), "abc", "5", 5, vector.create(1, 2, 3)}
			local Ops = {
				function(a, b) return a + b end,
				function(a, b) return a - b end,
				function(a, b) return a * b end,
				function(a, b) return a / b end,
				function(a, b) return a % b end,
				function(a, b) return a ^ b end,
				function(a, b) return a // b end,
				function(a) return a + 1 end,
				function(a) return 1 + a end,
				function(a) return a - 1 end,
				function(a) return 1 - a end,
				function(a) return a * 2 end,
				function(a) return a / 2 end,
				function(a) return 2 / a end,
				function(a) return a % 2 end,
				function(a) return a ^ 2 end,
				function(a) return a // 2 end,
				function(a) return -a end,
			}
			local Out = {}
			for _, Op in Ops do
				for i = 1, 13 do
					local ok, r = pcall(Op, Values[i], 5)
					Out[#Out + 1] = ok
					Out[#Out + 1] = r
				end
			end
			return Out
		]],
	},
	{
		Name = "arithmetic/error-uncaught-add",
		Arguments = { 1, nil },
		Source = [[
			local a, b = ...
			local x = 1
			local y = 2
			local z = a +
				b
			return z
		]],
	},
	{
		Name = "arithmetic/error-uncaught-addk",
		Arguments = { "text" },
		Source = [[
			local a = ...
			local x = 1


			return x, a + 1
		]],
	},
	{
		Name = "arithmetic/error-uncaught-subrk",
		Arguments = { {} },
		Source = [[
			local a = ...
			local function Inner()
				return 10 - a
			end
			local r = Inner()
			return r
		]],
	},
	{
		Name = "arithmetic/error-uncaught-divrk",
		Arguments = { true },
		Source = [[
			local a = ...

			local x = 3 / a
			return x
		]],
	},
	{
		Name = "arithmetic/error-uncaught-idivk",
		Arguments = { nil },
		Source = [[
			local a = ...
			local x = {}
			x.y = 1
			x.z = a // 3
			return x
		]],
	},
	{
		Name = "arithmetic/error-uncaught-mod",
		Arguments = { "abc", 3 },
		Source = [[
			local a, b = ...
			for i = 1, 3 do
				if i == 3 then
					return b % a
				end
			end
		]],
	},
	{
		Name = "arithmetic/error-uncaught-pow",
		Arguments = { print },
		Source = [[
			local a = ...
			local function Outer()
				local function Inner()
					return 2 ^ a
				end
				return Inner()
			end
			return Outer()
		]],
	},
	{
		Name = "arithmetic/error-uncaught-unm",
		Arguments = { {} },
		Source = [[
			local a = ...
			local b = 2
			return b, -a
		]],
	},
	{
		Name = "arithmetic/error-uncaught-len",
		Arguments = { 5 },
		Source = [[
			local a = ...
			local b = 2

			return b, #a
		]],
	},
	{
		Name = "arithmetic/error-uncaught-compound",
		Arguments = { nil },
		Source = [[
			local a = ...
			local t = {x = a}
			t.x += 1
			return t
		]],
	},
	{
		Name = "arithmetic/error-field-and-upvalue",
		Source = [[
			local Upvalue = nil
			local t = {Field = "x"}
			local Out = {}
			Out[1] = select(2, pcall(function() return Upvalue + 1 end))
			Out[2] = select(2, pcall(function() return t.Field + 1 end))
			Out[3] = select(2, pcall(function() return t.Missing * 2 end))
			Out[4] = select(2, pcall(function() return t.Missing.Deeper + 1 end))
			Out[5] = select(2, pcall(function() return Upvalue.x end))
			Out[6] = select(2, pcall(function() return 1 + t end))
			Out[7] = select(2, pcall(function() return t + t end))
			Out[8] = select(2, pcall(function() return #Upvalue end))
			Out[9] = select(2, pcall(function() return -t end))
			Out[10] = select(2, pcall(function() return math.floor(t) end))
			return Out
		]],
	},
	{
		Name = "arithmetic/numeric-for-loops",
		Source = [[
			local Out = {}
			local function Run(start, stop, step)
				local r = {}
				for i = start, stop, step do
					r[#r + 1] = i
					if #r > 30 then
						break
					end
				end
				return r
			end
			Out[1] = Run(1, 5, 1)
			Out[2] = Run(5, 1, -1)
			Out[3] = Run(1, 2, 0.25)
			Out[4] = Run(0, 1, 0.1)
			Out[5] = Run(1, 0, 1)
			Out[6] = Run(-1, 1, 0.5)
			Out[7] = Run(10, 1, -3)
			Out[8] = Run(1, 10, 4)
			Out[9] = Run(math.huge, math.huge, 1)
			Out[10] = Run(1, math.huge, 1e308)
			Out[11] = Run(0/0, 5, 1)
			Out[12] = Run(1, 0/0, 1)
			Out[13] = Run("1", "3", "1")
			Out[14] = select(2, pcall(Run, 1, 5, 0))
			Out[15] = select(2, pcall(Run, "x", 5, 1))
			Out[16] = select(2, pcall(Run, 1, {}, 1))
			Out[17] = select(2, pcall(Run, 1, 5, nil))
			Out[18] = Run(2^53, 2^53 + 2, 1)
			Out[19] = Run(-0, 2, 1)
			Out[20] = Run(1, 3, 1.5)
			return Out
		]],
	},
	{
		Name = "arithmetic/fibonacci-iterative",
		Source = [[
			local a, b = 0, 1
			local Out = {}
			for i = 1, 90 do
				a, b = b, a + b
				Out[i] = a
			end
			return Out
		]],
	},
	{
		Name = "arithmetic/gcd-collatz",
		Source = [[
			local function Gcd(a, b)
				while b ~= 0 do
					a, b = b, a % b
				end
				return a
			end
			local function Collatz(n)
				local steps = 0
				while n ~= 1 do
					if n % 2 == 0 then
						n //= 2
					else
						n = 3 * n + 1
					end
					steps += 1
				end
				return steps
			end
			local Out = {Gcd(48, 18), Gcd(17, 5), Gcd(1071, 462), Gcd(0, 5), Gcd(2^40, 2^20 * 3)}
			for n = 1, 40 do
				Out[#Out + 1] = Collatz(n)
			end
			Out[#Out + 1] = Collatz(27)
			return Out
		]],
	},
	{
		Name = "arithmetic/float-accumulation",
		Source = [[
			local Sum = 0
			for i = 1, 1000 do
				Sum += 0.1
			end
			local Product = 1
			for i = 1, 50 do
				Product *= 1.1
			end
			local Harmonic = 0
			for i = 1, 200 do
				Harmonic += 1 / i
			end
			local Alternating = 0
			for i = 0, 99 do
				Alternating += (-1) ^ i / (2 * i + 1)
			end
			return Sum, Product, Harmonic, Alternating * 4, Sum == 100, math.abs(Sum - 100) < 1e-9
		]],
	},
	{
		Name = "arithmetic/newton-sqrt",
		Source = [[
			local function Sqrt(x)
				local g = x / 2
				for i = 1, 40 do
					g = (g + x / g) / 2
				end
				return g
			end
			local Out = {}
			for _, v in {2, 3, 10, 144, 1e10, 0.25, 1e-6} do
				Out[#Out + 1] = Sqrt(v)
				Out[#Out + 1] = Sqrt(v) - math.sqrt(v)
			end
			return Out
		]],
	},
	{
		Name = "arithmetic/digit-sums",
		Source = [[
			local function DigitSum(n)
				local s = 0
				while n > 0 do
					s += n % 10
					n //= 10
				end
				return s
			end
			local function Reverse(n)
				local r = 0
				while n > 0 do
					r = r * 10 + n % 10
					n //= 10
				end
				return r
			end
			local Out = {}
			for _, v in {0, 7, 10, 12345, 99999, 2^31, 2^40 + 1, 123456789012} do
				Out[#Out + 1] = DigitSum(v)
				Out[#Out + 1] = Reverse(v)
			end
			return Out
		]],
	},
	{
		Name = "arithmetic/sieve",
		Source = [[
			local Limit = 500
			local Composite = {}
			local Primes = {}
			for i = 2, Limit do
				if not Composite[i] then
					Primes[#Primes + 1] = i
					for j = i * i, Limit, i do
						Composite[j] = true
					end
				end
			end
			return #Primes, Primes[#Primes], Primes[25]
		]],
	},
	{
		Name = "arithmetic/matrix-multiply",
		Source = [[
			local function Multiply(a, b, n)
				local c = {}
				for i = 1, n do
					c[i] = {}
					for j = 1, n do
						local s = 0
						for k = 1, n do
							s += a[i][k] * b[k][j]
						end
						c[i][j] = s
					end
				end
				return c
			end
			local n = 6
			local a, b = {}, {}
			for i = 1, n do
				a[i], b[i] = {}, {}
				for j = 1, n do
					a[i][j] = i + j / 2
					b[i][j] = (i - j) ^ 2 - 0.5
				end
			end
			return Multiply(a, b, n)
		]],
	},
	{
		Name = "arithmetic/horner-polynomial",
		Source = [[
			local Coefficients = {3, -2, 0.5, 7, -1e-3, 1e3}
			local function Evaluate(x)
				local r = 0
				for _, c in Coefficients do
					r = r * x + c
				end
				return r
			end
			local Out = {}
			for _, x in {0, 1, -1, 0.5, 2, 10, -10, 1e3, 1e-3} do
				Out[#Out + 1] = Evaluate(x)
			end
			return Out
		]],
	},
	{
		Name = "arithmetic/mixed-operand-registers",
		Arguments = { 3, 4 },
		Source = [[
			local a, b = ...
			local t = {x = 5, y = 6, 7}
			local function F() return 8 end
			local u = 9
			return a + t.x, t.x + a, t[1] * b, F() - a, a - F(), b ^ t.y, F() // b, F() % a, u / a, a / u, t.x + t.y * t[1] - F() / b, (a + b) * (t.x - u), a + b + t.x + t.y + t[1] + F() + u, -t.x, -F(), -u, -(a + b), a ^ 2 + b ^ 2, b - a - 1, 1 - a - b
		]],
	},
	{
		Name = "arithmetic/upvalue-operands",
		Source = [[
			local a, b = 6, 4
			local function Compute()
				return a + b, a - b, a * b, a / b, a % b, a ^ b, a // b, a + 1, 1 - a, 2 / b, a // 4, a % 4, -a, a ^ 0.5
			end
			local First = {Compute()}
			a, b = -7, 2.5
			return First, {Compute()}
		]],
	},
	{
		Name = "arithmetic/mixed-meta-and-number-assign",
		Source = [[
			local Mt = {}
			Mt.__add = function(a, b)
				local av = type(a) == "table" and a.v or a
				local bv = type(b) == "table" and b.v or b
				return setmetatable({v = av + bv}, Mt)
			end
			Mt.__mul = function(a, b)
				local av = type(a) == "table" and a.v or a
				local bv = type(b) == "table" and b.v or b
				return setmetatable({v = av * bv}, Mt)
			end
			local x = setmetatable({v = 2}, Mt)
			local y = x + 3
			y += 4
			y *= 2
			local z = 10 + y * x
			return x.v, y.v, z.v, getmetatable(z) == Mt
		]],
	},
	{
		Name = "arithmetic/metamethod-order-and-self",
		Source = [[
			local Log = {}
			local function Make(Name)
				return setmetatable({Name = Name}, {
					__add = function(a, b)
						Log[#Log + 1] = `add {type(a) == "table" and a.Name or a} {type(b) == "table" and b.Name or b}`
						return 1
					end,
					__sub = function(a, b)
						Log[#Log + 1] = `sub {type(a) == "table" and a.Name or a} {type(b) == "table" and b.Name or b}`
						return 2
					end,
					__div = function(a, b)
						Log[#Log + 1] = `div {type(a) == "table" and a.Name or a} {type(b) == "table" and b.Name or b}`
						return 3
					end,
				})
			end
			local A, B = Make("A"), Make("B")
			local r = {A + B, B + A, A + 1, 1 + A, A - B, B - A, A - 2, 2 - A, A / B, 3 / A, A / 3, (A + B) + (B + A)}
			r[#r + 1] = Log
			return r
		]],
	},
	{
		Name = "arithmetic/metamethod-evaluation-order",
		Source = [[
			local Log = {}
			local Mt = {
				__add = function(a, b)
					Log[#Log + 1] = "add"
					return 1
				end,
				__mul = function(a, b)
					Log[#Log + 1] = "mul"
					return 2
				end,
			}
			local function Operand(Name)
				Log[#Log + 1] = Name
				return setmetatable({}, Mt)
			end
			local r = Operand("a") + Operand("b") * Operand("c") + Operand("d")
			return r, Log
		]],
	},
	{
		Name = "arithmetic/string-numbers-arith-on-concat",
		Arguments = { 5, "5" },
		Source = [[
			local n, s = ...
			return n + s, n .. s, s .. n, n == s, n + s == 10, tostring(n) == s, s + 0 == n, #s, #(n .. ""), -s, s * s, s - n, "3" * "4", "3" ^ "2", "10" // "3", "10" % "3", "7" / "2", 10 .. 20, (10 .. 20) + 1
		]],
	},
}

table.insert(Cases, {
	Name = "arithmetic/loadkx-constants",
	Source = table.concat(LoadKxLines, "\n"),
})
table.insert(Cases, {
	Name = "arithmetic/many-constants-k-forms",
	Source = table.concat(ManyConstantLines, "\n"),
	Arguments = { 3 },
})
table.insert(Cases, {
	Name = "arithmetic/many-locals-registers",
	Source = table.concat(ManyLocalLines, "\n"),
})

for _, Operator in Operators do
	const Symbol = Operator.Symbol

	table.insert(Cases, {
		Name = `arithmetic/{Operator.Name}-rr-sweep`,
		Source = Fill(RegisterTemplate, { Values = NumberValues, Symbol = Symbol }),
	})
	table.insert(Cases, {
		Name = `arithmetic/{Operator.Name}-k-sweep`,
		DefaultCompileOnly = Operator.Name == "pow",
		Source = Fill(ConstantTemplate, { Values = NumberValues, Functions = ConstantFunctions(Symbol, false) }),
	})
	table.insert(Cases, {
		Name = `arithmetic/{Operator.Name}-kl-sweep`,
		DefaultCompileOnly = Operator.Name == "pow",
		Source = Fill(ConstantTemplate, { Values = NumberValues, Functions = ConstantFunctions(Symbol, true) }),
	})
	table.insert(Cases, {
		Name = `arithmetic/{Operator.Name}-coerce-rr`,
		Source = Fill(RegisterTemplate, { Values = CoerceValues, Symbol = Symbol }),
	})
	table.insert(Cases, {
		Name = `arithmetic/{Operator.Name}-coerce-k`,
		DefaultCompileOnly = Operator.Name == "pow",
		Source = Fill(ConstantTemplate, { Values = CoerceValues, Functions = ConstantFunctions(Symbol, false) }),
	})
	table.insert(Cases, {
		Name = `arithmetic/{Operator.Name}-coerce-kl`,
		DefaultCompileOnly = Operator.Name == "pow",
		Source = Fill(ConstantTemplate, { Values = CoerceValues, Functions = ConstantFunctions(Symbol, true) }),
	})
	table.insert(Cases, {
		Name = `arithmetic/{Operator.Name}-metamethod`,
		Source = Fill(MetaTemplate, { Symbol = Symbol, Event = Operator.Event }),
	})
end

for _, Name in BitNames do
	table.insert(Cases, {
		Name = `arithmetic/bit32-{Name}`,
		Source = Fill(LibraryTemplate, { Lib = "bit32", Name = Name, Values = BitValues }),
	})
end

for _, Name in MathNames do
	table.insert(Cases, {
		Name = `arithmetic/math-{Name}`,
		Source = Fill(LibraryTemplate, { Lib = "math", Name = Name, Values = MathValues }),
	})
end

return Cases
