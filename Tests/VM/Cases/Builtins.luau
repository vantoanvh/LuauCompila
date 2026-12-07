--!optimize 2
--!strict

--[[
	Builtin function cases: every function the compiler can turn into a FASTCALL variant, called with constant and register arguments,
	wrong argument types, and replaced or shadowed library members so the fast path must fall back to a real call.

	Design Notes
		Float results are compared with %.17g by the harness, so trigonometric and rounding output must match bit for bit.
		NaN is never printed through tostring because its sign text depends on how the value was produced.
]]

const Types = require("../Types")

const ManyMaxArguments: { string } = {}

for Index = 1, 40 do
	table.insert(ManyMaxArguments, `{(Index * 37) % 41}`)
end

const ConstantPadding: { string } = {}

for Index = 1, 300 do
	table.insert(ConstantPadding, `pad.k = {Index}.75`)
end

const PaddingText = table.concat(ConstantPadding, "\n")

const Cases: { Types.Case } = {
	{
		Name = "builtins/math-abs",
		Source = [=[
			local a, b, nan = -5, 3.5, 0 / 0
			return math.abs(a), math.abs(b), math.abs(-0.0), math.abs(-7), math.abs(-math.huge), math.abs("-5"), math.abs(nan) ~= math.abs(nan), math.abs(-2 ^ 53), math.abs(0)
		]=],
	},
	{
		Name = "builtins/math-floor-ceil",
		Source = [=[
			local values = { 1.5, -1.5, 2.5, -2.5, 0.5, -0.5, 0, -0.0, 1e300, -1e300, math.huge, -math.huge, 2 ^ 53 + 1, 7 }
			local out = {}
			for _, value in values do
				out[#out + 1] = string.format("%.17g/%.17g", math.floor(value), math.ceil(value))
			end
			return table.concat(out, " "), math.floor(2.7), math.ceil(-2.7), math.floor(-0.0), math.ceil(-0.5)
		]=],
	},
	{
		Name = "builtins/math-round-sign",
		Source = [=[
			local values = { 0.5, 1.5, 2.5, -0.5, -1.5, -2.5, 0.49999999999999994, 2.4999, 1e15 + 0.5, 0, -0.0 }
			local out = {}
			for _, value in values do
				out[#out + 1] = string.format("%.17g/%.17g", math.round(value), math.sign(value))
			end
			local nan = 0 / 0
			return table.concat(out, " "), math.sign(-3), math.sign(0), math.sign(7.5), math.sign(math.huge), math.sign(-math.huge), math.sign(nan), math.round(3), math.round(-3.7)
		]=],
	},
	{
		Name = "builtins/math-sqrt-exp-log",
		Source = [=[
			local x = 2
			local n, z = -1, 0
			return math.sqrt(x), math.sqrt(16), math.sqrt(n) ~= math.sqrt(n), math.sqrt(0), math.sqrt(math.huge), math.exp(1), math.exp(0), math.exp(-math.huge), math.exp(710), math.log(x), math.log(z), math.log(1), math.log(8, 2), math.log(100, 10), math.log(27, 3), math.log(0.5, 0.25), math.log10(1000), math.log10(x), math.log10(z)
		]=],
	},
	{
		Name = "builtins/math-trigonometry",
		Source = [=[
			local x, y = 0.5, 1.25
			return math.sin(x), math.cos(x), math.tan(x), math.asin(x), math.acos(x), math.atan(x), math.atan2(x, y), math.atan2(-1, -1), math.atan2(0, -1), math.sinh(x), math.cosh(x), math.tanh(x), math.sin(0), math.cos(0), math.sin(math.pi), math.cos(math.pi), math.asin(2) ~= math.asin(2), math.atan(1, 1), math.atan(1, 2)
		]=],
	},
	{
		Name = "builtins/math-deg-rad-pow",
		Source = [=[
			local x, y = 180, 2
			return math.deg(math.pi), math.deg(1), math.rad(x), math.rad(90), math.pow(2, 10), math.pow(x, 0.5), math.pow(-8, 1 / 3) ~= math.pow(-8, 1 / 3), math.pow(0, 0), math.pow(y, -2), math.pow(2, y)
		]=],
	},
	{
		Name = "builtins/math-min-max-register-and-constant",
		Source = [=[
			local a, b, c = 5, -3, 9.5
			return math.max(a, b), math.min(a, b), math.max(a, 7), math.min(a, 7), math.max(a, b, c), math.min(a, b, c), math.max(a), math.min(a), math.max(1, 2, 3), math.min(3, 2, 1), math.max(-0.0, 0), math.min(0, -0.0), math.max(a, math.huge), math.min(-math.huge, b)
		]=],
	},
	{
		Name = "builtins/math-min-max-nan-and-many-arguments",
		Source = `local nan = 0 / 0 local a = math.max(nan, 1) local b = math.max(1, nan) local c = math.min(nan, 1) local d = math.min(1, nan) return a ~= a, b, c ~= c, d, math.max({table.concat(ManyMaxArguments, ", ")}), math.min({table.concat(ManyMaxArguments, ", ")})`,
	},
	{
		Name = "builtins/math-min-max-errors",
		Source = [=[
			local function try(f, ...)
				local ok, err = pcall(f, ...)
				return ok and "ok" or err
			end
			return try(math.max), try(math.min), try(math.max, 1, "x"), try(math.min, {}, 1), try(math.max, 1, nil), try(math.max, "5", "10")
		]=],
	},
	{
		Name = "builtins/math-clamp-sign-lerp",
		Source = [=[
			local x, lo, hi = 15, 0, 10
			return math.clamp(x, lo, hi), math.clamp(-5, lo, hi), math.clamp(5, lo, hi), math.clamp(x, 20, 30), math.clamp(2.5, 1, 2), math.lerp(0, 10, 0.5), math.lerp(10, 20, 0), math.lerp(10, 20, 1), math.lerp(1, 2, 2), math.lerp(1, 2, -1), math.lerp(x, lo, 0.25)
		]=],
	},
	{
		Name = "builtins/math-clamp-errors",
		Source = [=[
			local function try(f, ...)
				local ok, err = pcall(f, ...)
				return ok and "ok" or err
			end
			return try(math.clamp, 1, 5, 2), try(math.clamp, 1, 2), try(math.clamp, "a", 1, 2), try(math.lerp, 1, 2), try(math.lerp, 1, "x", 3)
		]=],
	},
	{
		Name = "builtins/math-fmod-modf-frexp-ldexp",
		Source = [=[
			local a, b = 7.5, 2
			local intPart, fracPart = math.modf(a)
			local negInt, negFrac = math.modf(-a)
			local mantissa, exponent = math.frexp(48)
			return math.fmod(a, b), math.fmod(-a, b), math.fmod(a, -b), math.fmod(5, 3), math.fmod(-5, 3), math.fmod(1, math.huge), intPart, fracPart, negInt, negFrac, mantissa, exponent, math.ldexp(0.75, 6), math.ldexp(1, -1074), math.ldexp(1, 1024), select("#", math.modf(1.5)), select("#", math.frexp(8)), math.modf(math.huge), math.frexp(0)
		]=],
	},
	{
		Name = "builtins/math-fmod-errors",
		Source = [=[
			local function try(f, ...)
				local ok, err = pcall(f, ...)
				return ok and "ok" or err
			end
			local zero = 0
			local fm = math.fmod(5, zero)
			return fm ~= fm, try(math.fmod, 1), try(math.ldexp, 1), try(math.modf), try(math.frexp, "x")
		]=],
	},
	{
		Name = "builtins/math-classification",
		Source = [=[
			local nan, inf, x = 0 / 0, math.huge, 5
			return math.isnan(nan), math.isnan(x), math.isnan(inf), math.isinf(inf), math.isinf(-inf), math.isinf(x), math.isinf(nan), math.isfinite(x), math.isfinite(inf), math.isfinite(nan), math.isfinite(-0.0)
		]=],
	},
	{
		Name = "builtins/math-map-and-constants",
		Source = [=[
			return math.map(5, 0, 10, 0, 100), math.map(0, 0, 10, 20, 40), math.pi, math.huge, math.tau, math.e, math.sqrt2, math.phi, -math.huge
		]=],
	},
	{
		Name = "builtins/math-argument-type-errors",
		Source = [=[
			local function try(f, ...)
				local ok, err = pcall(f, ...)
				return ok and "ok" or err
			end
			return try(math.abs, {}), try(math.abs), try(math.floor, "x"), try(math.ceil, nil), try(math.sqrt, true), try(math.sin), try(math.round, {}), try(math.sign, "z"), try(math.deg, print), try(math.exp, {}), try(math.log, 1, {}), try(math.atan2, 1)
		]=],
	},
	{
		Name = "builtins/math-string-coercible-arguments",
		Source = [=[
			return math.floor("2.7"), math.max("3", 2), math.sqrt("16"), math.abs("-0x10"), math.clamp("5", 1, 3), math.fmod("7", "4"), pcall(math.floor, "")
		]=],
	},
	{
		Name = "builtins/math-extra-arguments-ignored",
		Source = [=[
			return math.floor(1.5, 2, 3), math.abs(-1, "x"), math.sqrt(4, nil), select("#", math.floor(1.5, 2))
		]=],
	},
	{
		Name = "builtins/math-from-varargs",
		Arguments = { -4.5, 2 },
		Source = [=[
			return math.abs(...), math.max(...), math.min(...), math.floor((...)), math.fmod(...), math.clamp(..., 0, 1)
		]=],
	},
	{
		Name = "builtins/math-result-adjustment",
		Source = [=[
			local a, b, c = math.floor(1.5)
			local t = { math.modf(2.5) }
			local u = { math.modf(2.5), 0 }
			local function tail(x)
				return math.modf(x)
			end
			return a, b, c, #t, t[1], t[2], #u, select("#", tail(1.25)), (math.frexp(8))
		]=],
	},
	{
		Name = "builtins/bit32-and-or-xor-not",
		Source = [=[
			local a, b, c = 0xF0F0, 0x0FF0, 0xFFFF0000
			return bit32.band(a, b), bit32.bor(a, b), bit32.bxor(a, b), bit32.bnot(a), bit32.band(a, b, c), bit32.bor(a, b, c), bit32.bxor(a, b, c), bit32.band(), bit32.bor(), bit32.bxor(), bit32.band(a), bit32.bor(a), bit32.bxor(a), bit32.bnot(0), bit32.bnot(0xFFFFFFFF), bit32.band(a, 0xFF), bit32.bor(a, 1), bit32.bxor(a, 0xFFFFFFFF)
		]=],
	},
	{
		Name = "builtins/bit32-argument-wrapping",
		Source = [=[
			local big, negative, fractional = 2 ^ 32 + 5, -1, 3.7
			return bit32.band(big, 0xFF), bit32.bor(negative, 0), bit32.band(negative, 0xFFFF), bit32.bnot(big), bit32.bxor(2 ^ 53, 1), bit32.band(fractional, 0xFF), bit32.bor(-0.5, 0), bit32.band(-2 ^ 31, 0xFFFFFFFF), bit32.band("12", 7), pcall(bit32.band, "x", 1)
		]=],
	},
	{
		Name = "builtins/bit32-shifts",
		Source = [=[
			local x = 0x80000001
			return bit32.lshift(x, 1), bit32.rshift(x, 1), bit32.arshift(x, 1), bit32.arshift(0x7FFFFFFF, 4), bit32.lshift(1, 31), bit32.lshift(1, 32), bit32.rshift(x, 31), bit32.rshift(x, 32), bit32.arshift(x, 31), bit32.arshift(x, 40), bit32.arshift(1, 40), bit32.lshift(x, -1), bit32.rshift(x, -1), bit32.arshift(x, -4), bit32.lshift(1, 0), bit32.rshift(x, 0), bit32.lshift(1, 5.9)
		]=],
	},
	{
		Name = "builtins/bit32-rotates",
		Source = [=[
			local x = 0x12345678
			return bit32.lrotate(x, 4), bit32.rrotate(x, 4), bit32.lrotate(x, 0), bit32.lrotate(x, 32), bit32.lrotate(x, 36), bit32.rrotate(x, -4), bit32.lrotate(x, -4), bit32.rrotate(x, 36), bit32.lrotate(0x80000000, 1), bit32.rrotate(1, 1)
		]=],
	},
	{
		Name = "builtins/bit32-btest-and-count",
		Source = [=[
			local x = 0x00F0
			return bit32.btest(x, 0x10), bit32.btest(x, 0x0F), bit32.btest(x, 0xF0, 0x30), bit32.btest(x, 0xF0, 0x0F), bit32.btest(), bit32.btest(0), bit32.countlz(x), bit32.countlz(0), bit32.countlz(0xFFFFFFFF), bit32.countlz(1), bit32.countrz(x), bit32.countrz(0), bit32.countrz(0x80000000), bit32.countrz(1)
		]=],
	},
	{
		Name = "builtins/bit32-extract-register-and-constant",
		Source = [=[
			local x, field, width = 0xDEADBEEF, 8, 8
			return bit32.extract(x, 0), bit32.extract(x, 31), bit32.extract(x, field, width), bit32.extract(x, 4, 4), bit32.extract(x, 0, 32), bit32.extract(x, 28, 4), bit32.extract(x, 0, 1), bit32.extract(x, field), bit32.extract(x, 16, 16), bit32.extract(x, field, 4)
		]=],
	},
	{
		Name = "builtins/bit32-extract-errors",
		Source = [=[
			local function try(f, ...)
				local ok, err = pcall(f, ...)
				return ok and "ok" or err
			end
			local width = 0
			return try(bit32.extract, 1, 32), try(bit32.extract, 1, 30, 4), try(bit32.extract, 1, -1), try(bit32.extract, 1, 0, 0), try(bit32.extract, 1, 0, 33), try(bit32.extract, 1, 0, width), try(bit32.extract, 1)
		]=],
	},
	{
		Name = "builtins/bit32-replace",
		Source = [=[
			local x, v, f, w = 0xFFFFFFFF, 0, 8, 8
			return bit32.replace(x, v, f, w), bit32.replace(x, 0xAB, 4, 8), bit32.replace(0, 0xFF, 24), bit32.replace(0, 1, 31), bit32.replace(0xFF, 0xFFFF, 4, 4), bit32.replace(0, 0xFFFFFFFF, 0, 32), bit32.replace(x, 0, 0, 1)
		]=],
	},
	{
		Name = "builtins/bit32-replace-errors",
		Source = [=[
			local function try(f, ...)
				local ok, err = pcall(f, ...)
				return ok and "ok" or err
			end
			return try(bit32.replace, 1, 2, 32), try(bit32.replace, 1, 2, 30, 4), try(bit32.replace, 1, 2, 0, 0), try(bit32.replace, 1, 2), try(bit32.replace, 1, 2, -1, 1)
		]=],
	},
	{
		Name = "builtins/bit32-byteswap",
		Source = [=[
			local x = 0x12345678
			return bit32.byteswap(x), bit32.byteswap(0), bit32.byteswap(0xFF), bit32.byteswap(0xFFFFFFFF), bit32.byteswap(-1), bit32.byteswap(2 ^ 32 + 1), bit32.byteswap(bit32.byteswap(x)) == x
		]=],
	},
	{
		Name = "builtins/bit32-argument-errors",
		Source = [=[
			local function try(f, ...)
				local ok, err = pcall(f, ...)
				return ok and "ok" or err
			end
			return try(bit32.band, {}), try(bit32.bnot), try(bit32.lshift, 1), try(bit32.rshift), try(bit32.arshift, nil, 1), try(bit32.lrotate, 1), try(bit32.btest, "x"), try(bit32.countlz), try(bit32.countrz, {}), try(bit32.byteswap)
		]=],
	},
	{
		Name = "builtins/bit32-from-varargs",
		Arguments = { 0xFF00, 0x0FF0, 8 },
		Source = [=[
			local a, b, c = ...
			return bit32.band(...), bit32.bor(...), bit32.bxor(...), bit32.band(a, ...), bit32.lshift(a, c), bit32.extract(a, c, c), bit32.btest(...), bit32.rshift(...)
		]=],
	},
	{
		Name = "builtins/string-byte",
		Source = [=[
			local s, i = "Hello", 2
			return string.byte(s), string.byte(s, i), string.byte(s, 1, 3), string.byte(s, -1), string.byte(s, -3, -2), string.byte(s, 10), string.byte(s, 0), string.byte("", 1), string.byte(s, 2, 1), select("#", string.byte(s, 1, -1)), select("#", string.byte(s, 10)), string.byte(s, 2.0), string.byte("\0\255")
		]=],
	},
	{
		Name = "builtins/string-char",
		Source = [=[
			local a, b = 72, 105
			return string.char(a), string.char(a, b), string.char(), string.char(0, 255), #string.char(0), string.char(104, 101, 108, 108, 111), string.char(a, 33.0)
		]=],
	},
	{
		Name = "builtins/string-char-and-byte-errors",
		Source = [=[
			local function try(f, ...)
				local ok, err = pcall(f, ...)
				return ok and "ok" or err
			end
			return try(string.char, 256), try(string.char, -1), try(string.char, "x"), try(string.char, 1.5), try(string.byte), try(string.byte, {}), try(string.byte, "a", "x"), try(string.len), try(string.len, {}), try(string.sub), try(string.sub, "a")
		]=],
	},
	{
		Name = "builtins/string-len-and-sub",
		Source = [=[
			local s, i, j = "abcdef", 2, 4
			return string.len(s), string.len(""), #s, string.sub(s, i), string.sub(s, i, j), string.sub(s, -3), string.sub(s, -3, -2), string.sub(s, 0), string.sub(s, 10), string.sub(s, 3, 2), string.sub(s, -100, 100), string.sub(s, 2.9, 4.1), string.sub(s, i, -1), string.sub(s, 1, 0), string.sub("", 1, 1), string.sub(s, 6, 6), string.sub(s, 7, 7), string.len(12345)
		]=],
	},
	{
		Name = "builtins/string-namecall-fast-paths",
		Source = [=[
			local s = "hello world"
			return s:len(), s:sub(1, 5), s:byte(1), s:byte(-1), ("x"):byte(), #s:upper(), s:sub(-5), ("a"):rep(3), s:find("o"), s:len() + s:byte(2)
		]=],
	},
	{
		Name = "builtins/type-and-typeof-all-kinds",
		Source = [=[
			local thread = coroutine.create(function() end)
			local values = { nil, true, 1, "s", {}, math.abs, thread, buffer.create(1), vector.zero, newproxy(), function() end }
			local out = {}
			for i = 1, 11 do
				out[i] = type(values[i]) .. "/" .. typeof(values[i])
			end
			return table.concat(out, " "), type(nil), typeof(nil), type(1), typeof("x"), type(vector.create(1, 2, 3))
		]=],
	},
	{
		Name = "builtins/type-and-typeof-errors",
		Source = [=[
			local function try(f, ...)
				local ok, err = pcall(f, ...)
				return ok and "ok" or err
			end
			return try(type), try(typeof), type(nil), select("#", type(nil, nil)), try(type, 1, 2)
		]=],
	},
	{
		Name = "builtins/select-forms",
		Source = [=[
			local function f(...)
				local n = select("#", ...)
				local first = select(1, ...)
				local last = select(-1, ...)
				return n, first, last, select(2, ...), (select(2, ...))
			end
			return f(10, 20, 30), f(nil), select("#", select(3, 1, 2)), select(2, "a", "b", "c")
		]=],
	},
	{
		Name = "builtins/select-index-from-register",
		Source = [=[
			local function f(...)
				local out = {}
				for i = 1, select("#", ...) do
					out[i] = tostring((select(i, ...)))
				end
				for i = -1, -select("#", ...), -1 do
					out[#out + 1] = tostring((select(i, ...)))
				end
				return table.concat(out, ",")
			end
			return f("a", "b", "c")
		]=],
	},
	{
		Name = "builtins/select-errors",
		Source = [=[
			local function try(f, ...)
				local ok, err = pcall(f, ...)
				return ok and "ok" or err
			end
			return try(select), try(select, 0), try(select, -3, 1), try(select, "x"), try(select, 1.5, "a", "b"), try(select, 2 ^ 40, "a")
		]=],
	},
	{
		Name = "builtins/raw-functions-forms",
		Source = [=[
			local t, k, v = { 10, 20, x = "y" }, "x", "z"
			local returned = rawset(t, k, v)
			local a = rawget(t, 1)
			local b = rawget(t, k)
			return returned == t, a, b, rawget(t, "none"), rawequal(t, t), rawequal(t, {}), rawequal(1, 1), rawequal("a", "a"), rawequal(1, "1"), rawequal(nil, nil), rawequal(0 / 0, 0 / 0), rawlen(t), rawlen("abc"), rawlen({}), rawequal(print, print)
		]=],
	},
	{
		Name = "builtins/raw-functions-with-metatables",
		Source = [=[
			local t = setmetatable({}, {
				__index = function()
					return "index"
				end,
				__newindex = function()
					error("newindex")
				end,
				__len = function()
					return 99
				end,
				__eq = function()
					return true
				end,
			})
			rawset(t, "a", 1)
			rawset(t, 1, "first")
			return t.zzz, rawget(t, "zzz"), rawget(t, "a"), t.a, #t, rawlen(t), rawequal(t, setmetatable({}, getmetatable(t))), t == setmetatable({}, getmetatable(t)), rawequal(t, t)
		]=],
	},
	{
		Name = "builtins/raw-functions-errors",
		Source = [=[
			local function try(f, ...)
				local ok, err = pcall(f, ...)
				return ok and "ok" or err
			end
			return try(rawget), try(rawget, {}), try(rawget, 5, 1), try(rawset, {}, 1), try(rawset, 1, 1, 1), try(rawset, {}, nil, 1), try(rawequal), try(rawequal, 1), try(rawlen), try(rawlen, 5), try(rawlen, true), try(rawset, table.freeze({}), 1, 1)
		]=],
	},
	{
		Name = "builtins/rawset-nan-key",
		Source = [=[
			local t = {}
			local nan = 0 / 0
			return pcall(rawset, t, nan, 1), rawget(t, nan)
		]=],
	},
	{
		Name = "builtins/tonumber-forms",
		Source = [=[
			local s = "42"
			return tonumber(s), tonumber("  7  "), tonumber("0x1F"), tonumber("1e2"), tonumber("1e"), tonumber(""), tonumber(" "), tonumber("5."), tonumber(".5"), tonumber("0x"), tonumber("1 2"), tonumber("-12"), tonumber("+5"), tonumber("--5"), tonumber("inf"), tonumber("nan"), tonumber(nil), tonumber(true), tonumber({}), tonumber(12), tonumber(1.5), tonumber("0b101"), tonumber("1_000"), tonumber("\t5\n")
		]=],
	},
	{
		Name = "builtins/tonumber-with-base",
		Source = [=[
			local base = 16
			return tonumber("ff", base), tonumber("FF", 16), tonumber("101", 2), tonumber("z", 36), tonumber("Z", 36), tonumber("8", 8), tonumber("7", 8), tonumber("-ff", 16), tonumber("  11  ", 2), tonumber("", 10), tonumber("1.5", 10), tonumber("10", 36), tonumber("zz", 36), tonumber("0x10", 16), tonumber("+11", 2)
		]=],
	},
	{
		Name = "builtins/tonumber-errors",
		Source = [=[
			local function try(f, ...)
				local ok, err = pcall(f, ...)
				return ok and "ok" or err
			end
			return try(tonumber), try(tonumber, "1", 1), try(tonumber, "1", 37), try(tonumber, 5, 10), try(tonumber, "1", "x"), try(tonumber, {}, 10), try(tonumber, "11", 2.5)
		]=],
	},
	{
		Name = "builtins/tostring-forms",
		Source = [=[
			local n, s, b = 12, "str", true
			return tostring(n), tostring(s), tostring(b), tostring(nil), tostring(1.5), tostring(-0.0), tostring(1e100), tostring(2 ^ 53), tostring(0.1), tostring(1 / 3), tostring(100), tostring(-1e-10), tostring(math.huge), tostring(-math.huge), tostring(123456789012), tostring(1e15), tostring(1e16), tostring(255 / 256)
		]=],
	},
	{
		Name = "builtins/tostring-object-kinds-prefix",
		Source = [=[
			local thread = coroutine.create(function() end)
			return string.sub(tostring({}), 1, 6), string.sub(tostring(math.abs), 1, 9), string.sub(tostring(thread), 1, 7), tostring(buffer.create(2)) ~= "", tostring(vector.create(1, 2, 3)), tostring(setmetatable({}, { __tostring = function() return "T" end })), pcall(tostring)
		]=],
	},
	{
		Name = "builtins/tostring-tonumber-roundtrip",
		Source = [=[
			local values = { 0, 1, -1, 0.5, 123456.789, 1e-5, 1e21, 2 ^ 40 }
			local ok = true
			for _, v in values do
				if tonumber(tostring(v)) ~= v then
					ok = false
				end
			end
			return ok, tostring(tonumber("0x7fffffff")), tostring(tonumber("1e308") * 10)
		]=],
	},
	{
		Name = "builtins/getmetatable-setmetatable-fast",
		Source = [=[
			local mt = { __index = { inherited = true } }
			local t = {}
			local returned = setmetatable(t, mt)
			local c = getmetatable(t)
			local locked = setmetatable({}, { __metatable = "no" })
			return returned == t, c == mt, t.inherited, getmetatable(locked), getmetatable("").__index == string, getmetatable(1), getmetatable({}), setmetatable(t, nil) == t, getmetatable(t), pcall(setmetatable, locked, {}), select("#", getmetatable({}))
		]=],
	},
	{
		Name = "builtins/table-insert-forms",
		Source = [=[
			local t, v = {}, "a"
			table.insert(t, v)
			table.insert(t, "b")
			table.insert(t, 1, "first")
			local at = 2
			table.insert(t, at, "second")
			table.insert(t, #t + 1, "last")
			return table.concat(t, ","), #t, select("#", table.insert(t, "x")), select("#", table.insert(t, 1, "y"))
		]=],
	},
	{
		Name = "builtins/table-insert-with-metatable-and-frozen",
		Source = [=[
			local frozen = table.freeze({ 1 })
			local function try(f, ...)
				local ok, err = pcall(f, ...)
				return ok and "ok" or err
			end
			return try(table.insert, frozen, 2), try(table.insert, nil, 1), try(table.insert, {}, 5, 1), try(table.insert, {}, 1, 1, 1), try(table.insert), try(table.insert, {}), try(table.insert, {}, "x", 1)
		]=],
	},
	{
		Name = "builtins/table-unpack-forms",
		Source = [=[
			local t, i, j = { 1, 2, 3, 4, 5 }, 2, 4
			local a, b = table.unpack(t)
			return a, b, table.unpack(t, i, j), table.unpack({}), select("#", table.unpack({ 1, nil, 3 })), select("#", table.unpack(t, 4)), table.unpack(t, 5, 6), table.unpack(t, -1, 1)
		]=],
	},
	{
		Name = "builtins/table-unpack-errors",
		Source = [=[
			local function try(f, ...)
				local ok, err = pcall(f, ...)
				return ok and "ok" or err
			end
			return try(table.unpack), try(table.unpack, 5), try(table.unpack, nil), try(table.unpack, {}, "x"), try(table.unpack, {}, 1, 1e8)
		]=],
	},
	{
		Name = "builtins/assert-fast-forms",
		Source = [=[
			local ok, message = true, "unused"
			local a, b = assert(ok, message)
			local c = assert(5)
			assert(true)
			assert(1, 2, 3)
			local results = table.pack(assert("v", "w"))
			local function try(...)
				local pcallOk, err = pcall(...)
				return pcallOk, err
			end
			return a, b, c, results.n, try(assert, false), try(assert, nil, "msg"), try(assert, false, { 1 }) == false, try(assert)
		]=],
	},
	{
		Name = "builtins/buffer-read-write-integers",
		Source = [=[
			local b = buffer.create(16)
			buffer.writeu8(b, 0, 255)
			buffer.writeu8(b, 1, 256 + 7)
			buffer.writei8(b, 2, -1)
			buffer.writei8(b, 3, 127)
			buffer.writeu16(b, 4, 65535)
			buffer.writei16(b, 6, -2)
			buffer.writeu32(b, 8, 4294967295)
			buffer.writei32(b, 12, -123456)
			return buffer.readu8(b, 0), buffer.readi8(b, 0), buffer.readu8(b, 1), buffer.readu8(b, 2), buffer.readi8(b, 2), buffer.readi8(b, 3), buffer.readu16(b, 4), buffer.readi16(b, 4), buffer.readu16(b, 6), buffer.readi16(b, 6), buffer.readu32(b, 8), buffer.readi32(b, 8), buffer.readi32(b, 12), buffer.readu32(b, 12), buffer.readu16(b, 1), buffer.readu32(b, 3)
		]=],
	},
	{
		Name = "builtins/buffer-read-write-floats",
		Source = [=[
			local b = buffer.create(32)
			buffer.writef32(b, 0, 3.14159265358979)
			buffer.writef32(b, 4, 1e40)
			buffer.writef32(b, 8, -0.0)
			buffer.writef64(b, 12, 3.14159265358979)
			buffer.writef64(b, 20, -1e300)
			local nan = 0 / 0
			buffer.writef32(b, 28, nan)
			local readNan = buffer.readf32(b, 28)
			return buffer.readf32(b, 0), buffer.readf32(b, 4), buffer.readf32(b, 8), buffer.readf64(b, 12), buffer.readf64(b, 20), readNan ~= readNan, buffer.readu32(b, 0), buffer.readf32(b, 12)
		]=],
	},
	{
		Name = "builtins/buffer-offsets-and-bounds",
		Source = [=[
			local function try(f, ...)
				local ok, err = pcall(f, ...)
				return ok and "ok" or err
			end
			local b = buffer.create(8)
			return try(buffer.readu8, b, 8), try(buffer.readu8, b, -1), try(buffer.readu16, b, 7), try(buffer.readu32, b, 5), try(buffer.readf64, b, 1), try(buffer.writeu8, b, 8, 1), try(buffer.writeu32, b, 5, 1), try(buffer.writef64, b, 1, 1), try(buffer.readu8, b, 7), try(buffer.readf64, b, 0), try(buffer.readu8, b, 1.5), try(buffer.readu8, b), try(buffer.readu8, {}, 0), try(buffer.readu8, b, "x"), try(buffer.writeu8, b, 0), try(buffer.writeu8, b, 0, "x")
		]=],
	},
	{
		Name = "builtins/buffer-fractional-and-string-offsets",
		Source = [=[
			local b = buffer.create(8)
			buffer.writeu8(b, 1.9, 5)
			buffer.writeu8(b, "2", 6)
			return buffer.readu8(b, 1), buffer.readu8(b, 2), buffer.readu8(b, 1.2), buffer.readu8(b, "1")
		]=],
	},
	{
		Name = "builtins/buffer-value-range-handling",
		Source = [=[
			local b = buffer.create(8)
			local function try(f, ...)
				local ok, err = pcall(f, ...)
				return ok and "ok" or err
			end
			buffer.writeu8(b, 0, -1)
			buffer.writei8(b, 1, 200)
			buffer.writeu16(b, 2, 70000)
			buffer.writei32(b, 4, 3000000000)
			return buffer.readu8(b, 0), buffer.readi8(b, 1), buffer.readu16(b, 2), buffer.readi32(b, 4), try(buffer.writeu8, b, 0, 2 ^ 40), try(buffer.writeu32, b, 0, 1.5), try(buffer.writei32, b, 0, 0 / 0)
		]=],
	},
	{
		Name = "builtins/buffer-create-len-string",
		Source = [=[
			local b = buffer.create(5)
			buffer.writestring(b, 0, "hello")
			local copy = buffer.fromstring("world!")
			local target = buffer.create(10)
			buffer.copy(target, 2, copy, 1, 4)
			buffer.fill(target, 0, 33, 2)
			return buffer.len(b), buffer.readstring(b, 0, 5), buffer.readstring(b, 1, 3), buffer.len(copy), buffer.tostring(copy), buffer.readstring(target, 0, 10), buffer.len(buffer.create(0)), buffer.tostring(buffer.create(2))
		]=],
	},
	{
		Name = "builtins/buffer-bits-and-errors",
		Source = [=[
			local function try(f, ...)
				local ok, err = pcall(f, ...)
				return ok and "ok" or err
			end
			local b = buffer.create(4)
			buffer.writebits(b, 3, 5, 31)
			buffer.writebits(b, 12, 4, 9)
			return buffer.readbits(b, 3, 5), buffer.readbits(b, 12, 4), buffer.readbits(b, 0, 32), buffer.readbits(b, 0, 1), try(buffer.readbits, b, 0, 33), try(buffer.readbits, b, 31, 2), try(buffer.create, -1), try(buffer.create, "x"), try(buffer.fromstring, 5), try(buffer.readstring, b, 2, 5), try(buffer.copy, b, 0, b, 0, 100), try(buffer.fill, b, 5, 0)
		]=],
	},
	{
		Name = "builtins/vector-create-and-members",
		Source = [=[
			local x, y, z = 1, 2, 3
			local v = vector.create(x, y, z)
			local w = vector.create(0.5, -1, 1e10)
			return v, w, v.x, v.y, v.z, w.z, vector.zero, vector.one, vector.create(0, 0, 0) == vector.zero, v == vector.create(1, 2, 3), typeof(v), type(v)
		]=],
	},
	{
		Name = "builtins/vector-functions-math",
		Source = [=[
			local a, b = vector.create(1, 2, 3), vector.create(4, -5, 6)
			return vector.magnitude(a), vector.dot(a, b), vector.cross(a, b), vector.normalize(vector.create(3, 0, 4)), vector.normalize(vector.zero), vector.floor(vector.create(1.7, -1.2, 0.5)), vector.ceil(vector.create(1.2, -1.7, 0.5)), vector.abs(b), vector.sign(vector.create(-3, 0, 2)), vector.angle(vector.create(1, 0, 0), vector.create(0, 1, 0))
		]=],
	},
	{
		Name = "builtins/vector-functions-min-max-clamp-lerp",
		Source = [=[
			local a, b = vector.create(1, 5, 3), vector.create(4, 2, 6)
			return vector.min(a, b), vector.max(a, b), vector.min(a, b, vector.create(0, 9, 9)), vector.max(a, b, vector.create(0, 9, 9)), vector.clamp(vector.create(5, -5, 2), vector.create(0, 0, 0), vector.create(3, 3, 3)), vector.lerp(a, b, 0.5), vector.lerp(a, b, 0), vector.lerp(a, b, 1), vector.lerp(a, b, 2)
		]=],
	},
	{
		Name = "builtins/vector-argument-errors",
		Source = [=[
			local function try(f, ...)
				local ok, err = pcall(f, ...)
				return ok and "ok" or err
			end
			local v = vector.one
			return try(vector.magnitude, 5), try(vector.dot, v), try(vector.cross, v, 1), try(vector.normalize), try(vector.floor, {}), try(vector.clamp, v, v), try(vector.min), try(vector.max, v, "x"), try(vector.lerp, v, v), try(vector.create), try(vector.create, "x", 1, 1), try(vector.angle, v, {})
		]=],
	},
	{
		Name = "builtins/vector-constructor-variants",
		Source = [=[
			local a = vector.create(1, 2, 3)
			local b = vector.create(1.5, 2.5, 3.5)
			local function try(...)
				local ok, result = pcall(vector.create, ...)
				return ok and "ok" or result
			end
			return a, b, try(1, 2), try(1, 2, 3, 4), try(1), try("1", "2", "3"), vector.create(-0.0, 0, 0)
		]=],
	},
	{
		Name = "builtins/shadowed-local-math-table",
		Source = [=[
			local math = {
				floor = function()
					return "fake floor"
				end,
				max = function(a, b)
					return "fake max"
				end,
				abs = function()
					return "fake abs"
				end,
			}
			return math.floor(1.5), math.max(1, 2), math.abs(-1), math.min
		]=],
	},
	{
		Name = "builtins/shadowed-local-single-functions",
		Source = [=[
			local type = function()
				return "fake type"
			end
			local select = function()
				return "fake select"
			end
			local tostring = function()
				return "fake tostring"
			end
			local rawget = function()
				return "fake rawget"
			end
			local assert = function()
				return "fake assert"
			end
			return type(1), select("#", 1, 2), tostring(5), rawget({ 1 }, 1), assert(false), typeof(1)
		]=],
	},
	{
		Name = "builtins/shadowed-local-bit32-and-string-tables",
		Source = [=[
			local bit32 = {
				band = function()
					return "fake band"
				end,
			}
			local string = {
				byte = function()
					return "fake byte"
				end,
				len = function()
					return "fake len"
				end,
			}
			return bit32.band(1, 2), string.byte("a"), string.len("abc"), ("abc"):len(), #"abc"
		]=],
	},
	{
		Name = "builtins/runtime-replaced-math-functions",
		Source = [=[
			math = table.clone(math)
			math.floor = function()
				return "floor!"
			end
			math.max = function(a, b)
				return "max!"
			end
			math.abs = function()
				return "abs!"
			end
			math.sqrt = function()
				return "sqrt!"
			end
			math.clamp = function()
				return "clamp!"
			end
			math.sin = function()
				return "sin!"
			end
			local x = 5
			return math.floor(x), math.max(x, 1), math.abs(x), math.sqrt(x), math.clamp(x, 1, 2), math.sin(x), math.max(x, 7), math.max(1, 2, 3), math.min(3, 1), math.pi
		]=],
	},
	{
		Name = "builtins/runtime-replaced-bit32-functions",
		Source = [=[
			bit32 = table.clone(bit32)
			local original = bit32.band
			bit32.band = function(...)
				return "band!", select("#", ...)
			end
			bit32.extract = function()
				return "extract!"
			end
			bit32.lshift = function()
				return "lshift!"
			end
			bit32.countlz = function()
				return "countlz!"
			end
			local x = 3
			local first = table.pack(bit32.band(x, 1))
			bit32.band = original
			return first[1], first[2], bit32.extract(x, 0, 1), bit32.extract(x, 0), bit32.lshift(x, 1), bit32.countlz(x), bit32.band(7, 3), bit32.bor(1, 2)
		]=],
	},
	{
		Name = "builtins/runtime-replaced-string-functions",
		Source = [=[
			string = table.clone(string)
			string.byte = function()
				return "byte!"
			end
			string.char = function()
				return "char!"
			end
			string.len = function()
				return "len!"
			end
			string.sub = function()
				return "sub!"
			end
			local s = "hello"
			return string.byte(s), string.char(65), string.len(s), string.sub(s, 1, 2), s:sub(1, 2), s:len(), #s, s:byte(1), string.upper(s)
		]=],
	},
	{
		Name = "builtins/runtime-replaced-table-and-buffer-functions",
		Source = [=[
			local calls = {}
			table = table.clone(table)
			buffer = table.clone(buffer)
			local insert = table.insert
			table.insert = function(t, v)
				calls[#calls + 1] = "insert"
			end
			table.unpack = function()
				return "unpack!"
			end
			buffer.readu8 = function()
				return "readu8!"
			end
			buffer.writeu8 = function()
				calls[#calls + 1] = "writeu8"
			end
			local t, b = {}, buffer.create(2)
			table.insert(t, 1)
			table.insert(t, 1, 2)
			local unpacked = table.unpack({ 1, 2 })
			local read = buffer.readu8(b, 0)
			buffer.writeu8(b, 0, 9)
			insert(t, "real")
			return #t, t[1], unpacked, read, table.concat(calls, ","), buffer.readu16(b, 0)
		]=],
	},
	{
		Name = "builtins/runtime-replaced-vector-functions",
		Source = [=[
			vector = table.clone(vector)
			vector.dot = function()
				return "dot!"
			end
			vector.magnitude = function()
				return "magnitude!"
			end
			vector.create = function(x, y, z)
				return "create!"
			end
			return vector.dot(vector.one, vector.one), vector.magnitude(vector.one), vector.create(1, 2, 3), vector.cross(vector.one, vector.zero)
		]=],
	},
	{
		Name = "builtins/replaced-global-functions-by-assignment",
		Source = [=[
			local realType, realSelect, realRawget = type, select, rawget
			type = function(v)
				return "T"
			end
			select = function(...)
				return "S"
			end
			rawget = function(t, k)
				return "R"
			end
			local replaced = { type(1), select(1, 2), rawget({}, 1), typeof(1) }
			type, select, rawget = realType, realSelect, realRawget
			return table.concat(replaced, ","), type(1), select("#", 1, 2), rawget({ 5 }, 1)
		]=],
	},
	{
		Name = "builtins/replaced-global-tostring-tonumber-assert",
		Source = [=[
			local realTostring, realTonumber, realAssert = tostring, tonumber, assert
			tostring = function()
				return "TS"
			end
			tonumber = function()
				return "TN"
			end
			assert = function()
				return "AS"
			end
			local replaced = { tostring(1), tonumber("1"), assert(false) }
			tostring, tonumber, assert = realTostring, realTonumber, realAssert
			return table.concat(replaced, ","), tostring(1), tonumber("1"), pcall(assert, false)
		]=],
	},
	{
		Name = "builtins/replaced-getmetatable-setmetatable-rawequal-rawlen",
		Source = [=[
			local gm, sm, re, rl = getmetatable, setmetatable, rawequal, rawlen
			getmetatable = function()
				return "GM"
			end
			setmetatable = function(t)
				return "SM"
			end
			rawequal = function()
				return "RE"
			end
			rawlen = function()
				return "RL"
			end
			local replaced = { getmetatable({}), setmetatable({}, {}), rawequal(1, 1), rawlen({}) }
			getmetatable, setmetatable, rawequal, rawlen = gm, sm, re, rl
			return table.concat(replaced, ","), rawequal(1, 1), rawlen({ 1 }), getmetatable({}), type(setmetatable({}, {}))
		]=],
	},
	{
		Name = "builtins/local-alias-of-builtin",
		Source = [=[
			local floor, max, byte, band, insert = math.floor, math.max, string.byte, bit32.band, table.insert
			local m = math
			local t = {}
			insert(t, floor(2.7))
			insert(t, max(1, 5))
			return t[1], t[2], byte("A"), band(7, 3), m.floor(1.5), m.max(3, 4)
		]=],
	},
	{
		Name = "builtins/builtin-as-callback-values",
		Source = [=[
			local function map(t, f)
				local out = {}
				for i, v in ipairs(t) do
					out[i] = f(v)
				end
				return out
			end
			local function apply(f, ...)
				return f(...)
			end
			local data = { -1.5, 2.5, -3.5 }
			return table.concat(map(data, math.abs), ","), table.concat(map(data, math.floor), ","), apply(math.max, 1, 5, 3), apply(select, "#", 1, 2, 3), apply(string.byte, "A"), apply(bit32.band, 12, 10), apply(type, nil), apply(rawequal, 1, 1), apply(tostring, 7)
		]=],
	},
	{
		Name = "builtins/builtins-under-pcall-and-xpcall",
		Source = [=[
			local a, b = pcall(math.floor, 2.5)
			local c, d = pcall(math.floor)
			local e, f = xpcall(string.rep, function(message)
				return "handled: " .. message
			end)
			local g, h = pcall(bit32.band, {})
			local i, j = pcall(select, "#", 1, 2)
			return a, b, c, d, e, f, g, h, i, j
		]=],
	},
	{
		Name = "builtins/builtin-results-in-expressions",
		Source = [=[
			local x = 7.5
			return math.floor(x) + math.ceil(x) * 2, math.max(1, 2) .. "|" .. math.min(3, 4), bit32.band(0xFF, 0x0F) == 15 and "yes" or "no", #string.char(65, 66), -math.abs(x), not math.isnan(x), math.floor(x) < math.ceil(x), (math.modf(x)), math.sqrt(math.abs(-16))
		]=],
	},
	{
		Name = "builtins/builtin-calls-with-side-effect-arguments",
		Source = [=[
			local log = {}
			local function note(value)
				log[#log + 1] = value
				return value
			end
			local a = math.max(note(1), note(5), note(3))
			local b = bit32.band(note(15), note(7))
			local c = math.floor(note(2.5))
			local d = string.sub(note("hello"), note(2), note(3))
			return a, b, c, d, table.concat(log, ",")
		]=],
	},
	{
		Name = "builtins/builtin-nested-calls",
		Source = [=[
			local x = -2.5
			return math.floor(math.abs(math.max(x, -7))), math.sqrt(math.abs(math.min(x, -1.5))), bit32.band(bit32.bor(1, 2), bit32.bxor(3, 5)), string.char(string.byte("a") + 1), tostring(tonumber(tostring(12))), select("#", math.modf(math.floor(2.5)))
		]=],
	},
	{
		Name = "builtins/string-format-variants",
		Source = [=[
			return string.format("%d|%5d|%-5d|%05d|%+d", 42, 42, 42, 42, 42), string.format("%x|%X|%#x|%o", 255, 255, 255, 8), string.format("%5.2f|%.0f|%e|%g|%g", 3.14159, 2.5, 12345.678, 0.0001, 1e20), string.format("%s|%10s|%-10s|%.2s", "str", "str", "str", "string"), string.format("%q", 'a "quoted"\n\0z'), string.format("%c%c%c", 72, 105, 33), string.format("%%|%i", 7), string.format("%s %s %s", tostring(nil), tostring(true), 12), string.format("%d", "10"), string.format("%.3f", "1.23456")
		]=],
	},
	{
		Name = "builtins/string-format-errors",
		Source = [=[
			local function try(f, ...)
				local ok, err = pcall(f, ...)
				return ok and "ok" or err
			end
			return try(string.format, "%d", 1.5), try(string.format, "%d", "x"), try(string.format, "%d"), try(string.format, "%y", 1), try(string.format, "%", 1), try(string.format, "%s"), try(string.format), try(string.format, "%d", {}), try(string.format, "%10.123f", 1), try(string.format, "%c", "x")
		]=],
	},
	{
		Name = "builtins/string-find-match-patterns",
		Source = [=[
			local s = "hello world 123"
			return string.find(s, "world"), string.find(s, "o", 6), string.find(s, "xyz"), string.find(s, "l+"), string.find(s, "(%d+)"), string.find(s, ".", 1, true), string.find("a.b", ".", 1, true), string.find(s, "^hello"), string.find(s, "123$"), string.find(s, "", 20), string.find(s, "o", -5), string.match(s, "%a+"), string.match(s, "(%a+) (%a+)"), string.match(s, "%d+"), string.match(s, "()ll()"), string.match("key=value", "(%w+)=(%w+)"), string.match(s, "^(%w+)"), string.match(s, "xyz")
		]=],
	},
	{
		Name = "builtins/string-gmatch-gsub",
		Source = [=[
			local words = {}
			for word in string.gmatch("one two  three", "%a+") do
				words[#words + 1] = word
			end
			local pairsFound = {}
			for key, value in string.gmatch("a=1, b=2, c=3", "(%w+)=(%w+)") do
				pairsFound[#pairsFound + 1] = key .. value
			end
			return table.concat(words, ","), table.concat(pairsFound, ","), string.gsub("hello world", "o", "0"), string.gsub("hello", "l", "L", 1), string.gsub("abc", "%w", "%0%0"), string.gsub("abc", "(a)(b)", "%2%1"), string.gsub("hello world", "%w+", string.upper), string.gsub("$name is $age", "%$(%w+)", { name = "Bob", age = 30 }), string.gsub("abc", "", "-"), string.gsub("x", "x", "%%"), string.gsub("f(a,b)", "%b()", "[]"), string.gsub("THE (quick) fox", "%f[%a]%a+", "W")
		]=],
	},
	{
		Name = "builtins/string-pattern-errors",
		Source = [=[
			local function try(f, ...)
				local ok, err = pcall(f, ...)
				return ok and "ok" or err
			end
			return try(string.find, "a", "%"), try(string.find, "a", "[a"), try(string.find, "a", "(a"), try(string.find, "a", "a)"), try(string.gsub, "a", "a", "%2"), try(string.gsub, "a", "a", "%"), try(string.match, "a", "%b"), try(string.rep, "x", -1), try(string.gsub, "a", "a", 5), try(string.gsub, "a", "a", true), try(string.gmatch, "a")
		]=],
	},
	{
		Name = "builtins/string-rep-reverse-case-split",
		Source = [=[
			local parts = string.split("a,b,,c", ",")
			return string.rep("ab", 3), string.rep("ab", 3, "-"), string.rep("x", 0), string.rep("x", 1, "sep"), string.rep("", 5), string.reverse("abc"), string.reverse(""), string.lower("ABC def"), string.upper("abc DEF 123"), #parts, parts[3] == "", table.concat(string.split("one two", " "), "|"), #string.split("", ","), #string.split("abc", ""), string.len(string.rep("ab", 1000))
		]=],
	},
	{
		Name = "builtins/string-pack-unpack",
		Source = [=[
			local packed = string.pack("<i4 <I2 z s1 d", -2, 513, "text", "ab", 1.5)
			local a, b, c, d, e, nextPosition = string.unpack("<i4 <I2 z s1 d", packed)
			return #packed, a, b, c, d, e, nextPosition, string.packsize("<i4 <I2 d"), string.unpack(">I2", "\1\2"), string.unpack("<I3", "\1\2\3"), pcall(string.unpack, "<i4", "ab"), pcall(string.pack, "i1", 200), string.pack(">I4", 1) == "\0\0\0\1"
		]=],
	},
	{
		Name = "builtins/utf8-functions",
		Source = [=[
			local s = "héllo €"
			local codes = {}
			for position, code in utf8.codes(s) do
				codes[#codes + 1] = position .. ":" .. code
			end
			return utf8.char(72, 228, 8364, 128512), utf8.len(s), #s, utf8.codepoint(s, 1, 3), utf8.offset(s, 3), utf8.offset(s, -1), table.concat(codes, ","), utf8.len("\255"), utf8.len(s, 3), utf8.charpattern, utf8.len(""), utf8.codepoint("€")
		]=],
	},
	{
		Name = "builtins/utf8-errors",
		Source = [=[
			local function try(f, ...)
				local ok, err = pcall(f, ...)
				return ok and "ok" or err
			end
			return try(utf8.char, -1), try(utf8.char, 0x80000000), try(utf8.codepoint, "\255"), try(utf8.codepoint, "abc", 10), try(utf8.offset, "abc", 1, 10), try(utf8.len, "abc", 10), try(utf8.char, "x"), try(utf8.codepoint), try(utf8.codes, 5)
		]=],
	},
	{
		Name = "builtins/uncaught-builtin-error-line",
		Source = [=[
			local x = 1

			local y = bit32.extract(1, 40, 5)
			return y
		]=],
	},
	{
		Name = "builtins/fastcall-constants-beyond-255-and-1023",
		Source = `local pad = \{\} {PaddingText} local a, s, x = 7, "hello world", 0xDEADBEEF return math.max(a, 9999.5), math.min(a, 0.125), math.clamp(a, 1.5, 2.5), bit32.extract(x, 3, 5), bit32.band(x, 0xFF00), bit32.lshift(a, 4), string.sub(s, 2, 3), string.byte(s, 4), math.floor(a / 2), pad.k`,
	},
	{
		Name = "builtins/fastcall-shadow-after-many-constants",
		Source = `local pad = \{\} {PaddingText} local max = function() return "fake" end local math = \{ floor = function() return "floor" end \} return max(1, 2), math.floor(1.5), pad.k`,
	},
}

return Cases
