--!optimize 2
--!strict

--[[
	Vector cases: constant and runtime vectors, arithmetic opcodes on vectors and scalars, component access, the vector library, and error behaviour.

	Design Notes
		Vectors store single-precision components, so printed doubles expose any engine that widens or narrows differently.
		Sweeps record pcall results so unsupported vector/scalar combinations become comparable error messages.
]]

const Types = require("../Types")

type Operator = { Name: string, Symbol: string }

const Operators: { Operator } = {
	{ Name = "add", Symbol = "+" },
	{ Name = "sub", Symbol = "-" },
	{ Name = "mul", Symbol = "*" },
	{ Name = "div", Symbol = "/" },
	{ Name = "mod", Symbol = "%" },
	{ Name = "pow", Symbol = "^" },
	{ Name = "idiv", Symbol = "//" },
}

const Prologue = [[
local Values = table.pack(
	vector.create(1, 2, 3),
	vector.create(0, 0, 0),
	vector.create(-1.5, 2.5, -0),
	vector.create(0/0, 1, 2),
	vector.create(1/0, -1/0, 0),
	vector.create(1e30, 1e-30, 3),
	vector.create(0.1, 0.2, 0.3),
	vector.zero,
	vector.one,
	2, 0, -1, 0.5, 1/0, 0/0, "2", true, {}
)
]]

const Constants = { "2", "0", "-1", "0.5", "3", "1e30", "1e-30", "0.1", "1/0" }

const RegisterTemplate = [[
$Prologue
local Out = {}
local function Op(a, b)
	return a $Symbol b
end
for i = 1, Values.n do
	for j = 1, Values.n do
		local ok, r = pcall(Op, Values[i], Values[j])
		Out[#Out + 1] = ok
		Out[#Out + 1] = r
	end
end
return Out
]]

const ConstantTemplate = [[
$Prologue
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

const LibraryTemplate = [[
$Prologue
local Small = table.pack(vector.create(1, 2, 3), vector.create(-1, 0.5, 4), vector.zero, 2, 0.5, "3")
local Alias = vector.$Name
local Out = {}
local Direct0 = function() return vector.$Name() end
local Direct1 = function(a) return vector.$Name(a) end
local Direct2 = function(a, b) return vector.$Name(a, b) end
local Direct2K = function(a) return vector.$Name(a, 2) end
local Direct3 = function(a, b, c) return vector.$Name(a, b, c) end
local Direct3K = function(a, b) return vector.$Name(a, b, 0.5) end
local Direct4 = function(a, b, c, d) return vector.$Name(a, b, c, d) end
local Via1 = function(a) return Alias(a) end
local Via2 = function(a, b) return Alias(a, b) end
local Via3 = function(a, b, c) return Alias(a, b, c) end
Out[#Out + 1] = table.pack(pcall(Direct0))
for i = 1, Values.n do
	local a = Values[i]
	Out[#Out + 1] = table.pack(pcall(Direct1, a))
	Out[#Out + 1] = table.pack(pcall(Direct2K, a))
	Out[#Out + 1] = table.pack(pcall(Via1, a))
	for j = 1, Values.n do
		local b = Values[j]
		Out[#Out + 1] = table.pack(pcall(Direct2, a, b))
		Out[#Out + 1] = table.pack(pcall(Via2, a, b))
	end
end
for i = 1, Small.n do
	for j = 1, Small.n do
		Out[#Out + 1] = table.pack(pcall(Direct3K, Small[i], Small[j]))
		for k = 1, Small.n do
			Out[#Out + 1] = table.pack(pcall(Direct3, Small[i], Small[j], Small[k]))
			Out[#Out + 1] = table.pack(pcall(Via3, Small[i], Small[j], Small[k]))
			Out[#Out + 1] = table.pack(pcall(Direct4, Small[i], Small[j], Small[k], Small[1]))
		end
	end
end
return Out
]]

const AccessTemplate = [[
$Prologue
local Names = {$Names}
local Static = {
$Static
}
local Out = {}
for _, Fn in Static do
	for i = 1, Values.n do
		local ok, r = pcall(Fn, Values[i])
		Out[#Out + 1] = ok
		Out[#Out + 1] = r
	end
end
for _, Name in Names do
	for i = 1, Values.n do
		local ok, r = pcall(function(v) return v[Name] end, Values[i])
		Out[#Out + 1] = ok
		Out[#Out + 1] = r
		local ok2, r2 = pcall(function(v) v[Name] = 1 end, Values[i])
		Out[#Out + 1] = ok2
		Out[#Out + 1] = r2
	end
end
return Out
]]

const AccessNames = { "x", "y", "z", "X", "Y", "Z", "w", "W", "xy", "xyz", "zz", "x1", "", "len", "magnitude", "Magnitude", "unit", "Unit", "r", "g", "b", "xx", "Xx" }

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

const function Quoted(Names: { string }): string
	const Parts: { string } = {}

	for _, Name in Names do
		table.insert(Parts, `"{Name}"`)
	end

	return table.concat(Parts, ", ")
end

const function StaticAccess(Names: { string }): string
	const Lines: { string } = {}

	for _, Name in Names do
		if Name ~= "" and not string.find(Name, "%W") then
			table.insert(Lines, `function(v) return v.{Name} end,`)
			table.insert(Lines, `function(v) v.{Name} = 5 end,`)
			table.insert(Lines, `function(v) v.{Name} += 1 end,`)
		end
	end

	return table.concat(Lines, "\n")
end

const LibraryNames = { "magnitude", "normalize", "cross", "dot", "angle", "floor", "ceil", "abs", "sign", "clamp", "max", "min", "lerp", "create" }

const Cases: { Types.Case } = {
	{
		Name = "vectors/constants",
		Source = [[
			local V = vector.create(1, 2, 3)
			local W = vector.create(-1.5, 0.25, 1e10)
			return V, W, vector.create(0, 0, 0), vector.create(1, 2), vector.create(0.1, 0.2, 0.3), vector.zero, vector.one, vector.create(-0, 0, 1), V == vector.create(1, 2, 3), typeof(V), type(V), tostring(V), V.x, V.y, V.z, V.X, V.Y, V.Z
		]],
	},
	{
		Name = "vectors/create-runtime",
		Arguments = { 1, 2, 3, 0.1, -0, "4", 1e40, 1e-50 },
		Source = [[
			local a, b, c, d, e, f, g, h = ...
			return vector.create(a, b, c), vector.create(d, d, d), vector.create(e, e, e), vector.create(f, f, f), vector.create(g, h, a), vector.create(a, b), vector.create(a, b, c, d), vector.create(a + b, b * c, c - a), vector.create(a / 3, b / 3, c / 3)
		]],
	},
	{
		Name = "vectors/create-errors",
		Source = [[
			local Out = {}
			Out[1] = select(2, pcall(vector.create))
			Out[2] = select(2, pcall(vector.create, "x"))
			Out[3] = select(2, pcall(vector.create, 1, "y"))
			Out[4] = select(2, pcall(vector.create, 1, 2, {}))
			Out[5] = select(2, pcall(vector.create, nil, 2, 3))
			Out[6] = select(2, pcall(vector.create, true))
			Out[7] = select(2, pcall(vector.create, 1, 2, 3, "z"))
			Out[8] = {pcall(vector.create, 0/0, 0/0, 0/0)}
			Out[9] = {pcall(vector.create, 1/0, -1/0, 1e300)}
			Out[10] = {pcall(vector.create, "1", "2", "3")}
			return Out
		]],
	},
	{
		Name = "vectors/arithmetic-basic",
		Arguments = { 1, 2, 3, 4, 5, 6 },
		Source = [[
			local a, b, c, d, e, f = ...
			local V, W = vector.create(a, b, c), vector.create(d, e, f)
			return V + W, V - W, V * W, V / W, V // W, -V, V * 2, 2 * V, V / 2, 2 / V, V // 2, 2 // V, V * 0.5, 0.5 * V, V * -1, V / 0, V // 0, -V * -V, (V + W) * (V - W), V * W / W, V + V + V, V * V * V, 1 / V, V * e, f * V, V / e, e / V, V // e, e // V, -(-V)
		]],
	},
	{
		Name = "vectors/arithmetic-constants-folded",
		Source = [[
			local V = vector.create(1, 2, 3)
			local W = vector.create(4, 5, 6)
			return V + W, V - W, V * W, V / W, V // W, -V, V * 2, 2 * V, V / 2, 2 / V, V // 2, V * 0.1, 0.1 * V, vector.create(1, 2, 3) + vector.create(1, 1, 1), -vector.create(1, -2, 3), vector.create(1, 2, 3) * 3
		]],
	},
	{
		Name = "vectors/arithmetic-precision",
		Arguments = { 0.1, 0.2, 0.3, 3 },
		Source = [[
			local a, b, c, n = ...
			local V, W = vector.create(a, b, c), vector.create(c, a, b)
			local Acc = vector.zero
			for i = 1, 20 do
				Acc += V * 0.1 + W / n
			end
			return V, W, V + W, V * W, V / W, V / n, V * n, V * 1.1, 1e30 * V, V / 1e30, V * 1e-30, Acc, Acc * Acc, Acc.x + Acc.y + Acc.z, (V + W).x == 0.1 + 0.3, V.x == 0.1, V.x
		]],
	},
	{
		Name = "vectors/compound-assign",
		Arguments = { 1, 2, 3 },
		Source = [[
			local a, b, c = ...
			local V = vector.create(a, b, c)
			local Out = {}
			local X = V
			X += V
			Out[1] = X
			X -= vector.create(1, 1, 1)
			Out[2] = X
			X *= 2
			Out[3] = X
			X /= 4
			Out[4] = X
			X //= 0.5
			Out[5] = X
			X *= V
			Out[6] = X
			X /= V
			Out[7] = X
			local t = {V = V}
			t.V += V
			t.V *= 3
			Out[8] = t.V
			Out[9] = select(2, pcall(function() local y = V y %= 2 return y end))
			Out[10] = select(2, pcall(function() local y = V y ^= 2 return y end))
			Out[11] = select(2, pcall(function() local y = V y += 1 return y end))
			return Out
		]],
	},
	{
		Name = "vectors/components",
		Arguments = { 1.5, -2.5, 3.5 },
		Source = [[
			local a, b, c = ...
			local V = vector.create(a, b, c)
			local W = vector.create(1, 2, 3)
			return V.x, V.y, V.z, V.X, V.Y, V.Z, W.x + W.y + W.z, V.x * V.y, V.x < V.y, V.x == a, -V.z, V.x .. "", #tostring(V.y), {V.x, V.y, V.z}, math.max(V.x, V.y, V.z), V.x + 1, V.y * 2, vector.create(V.z, V.y, V.x)
		]],
	},
	{
		Name = "vectors/component-update-rebuild",
		Source = [[
			local V = vector.create(1, 2, 3)
			local Out = {}
			for i = 1, 4 do
				V = vector.create(V.x + 1, V.y * 2, V.z - 0.5)
				Out[i] = V
			end
			local function Swizzle(v)
				return vector.create(v.z, v.x, v.y)
			end
			Out[5] = Swizzle(V)
			Out[6] = Swizzle(Swizzle(Swizzle(V))) == V
			return Out
		]],
	},
	{
		Name = "vectors/tostring-and-format",
		Source = [[
			local V = vector.create(1, -2.5, 3.25)
			local Out = {}
			Out[1] = tostring(V)
			Out[2] = tostring(vector.create(0.1, 1e10, 1e-10))
			Out[3] = (tostring(vector.create(1/0, -1/0, 0/0)):gsub("%-?nan[^,]*", "nan"))
			Out[4] = select(2, pcall(string.format, "%s", V))
			Out[5] = `{V}`
			Out[6] = select(2, pcall(function() return V .. "x" end))
			Out[7] = select(2, pcall(function() return "x" .. V end))
			Out[8] = typeof(V)
			Out[9] = type(V)
			Out[10] = tostring(vector.zero)
			Out[11] = tostring(vector.one)
			Out[12] = tostring(vector.create(-0, 0, 0))
			Out[13] = tostring(vector.create(1e30, 1e-30, 123456789))
			Out[14] = tostring(vector.create(16777217, 0.30000001192092896, 2^24))
			return Out
		]],
	},
	{
		Name = "vectors/as-values",
		Source = [[
			local V = vector.create(1, 2, 3)
			local Out = {}
			local t = {V, V, vector.create(1, 2, 3)}
			Out[1] = t[1] == t[2]
			Out[2] = t[1] == t[3]
			local Keys = {}
			Keys[V] = "a"
			Keys[vector.create(1, 2, 3)] = "b"
			Keys[vector.create(3, 2, 1)] = "c"
			Out[3] = Keys[V]
			Out[4] = Keys[vector.create(3, 2, 1)]
			local Count = 0
			for k, v in Keys do
				Count += 1
			end
			Out[5] = Count
			Out[6] = {select(2, V, V + V)}
			Out[7] = (function(...) return select("#", ...) end)(V, V, V)
			Out[8] = (function(a, b) return a + b end)(V, V)
			local Up = V
			Out[9] = (function() return Up * 2 end)()
			Out[10] = {V = V}
			Out[11] = {V}
			Out[12] = rawequal(V, vector.create(1, 2, 3))
			Out[13] = V and "truthy"
			Out[14] = not V
			Out[15] = V == nil
			Out[16] = V ~= V
			Out[17] = table.pack(V, nil, V).n
			Out[18] = table.unpack({V, V})
			Out[19] = tostring(next({V}))
			return Out
		]],
	},
	{
		Name = "vectors/errors-arithmetic",
		Source = [[
			local V = vector.create(1, 2, 3)
			local Values = {nil, true, {}, "x", "2", 5, V, vector.zero, print}
			local Ops = {
				function(a, b) return a + b end,
				function(a, b) return a - b end,
				function(a, b) return a * b end,
				function(a, b) return a / b end,
				function(a, b) return a // b end,
				function(a, b) return a % b end,
				function(a, b) return a ^ b end,
			}
			local Out = {}
			for _, Op in Ops do
				for i = 1, 9 do
					local ok, r = pcall(Op, V, Values[i])
					Out[#Out + 1] = ok
					Out[#Out + 1] = r
					local ok2, r2 = pcall(Op, Values[i], V)
					Out[#Out + 1] = ok2
					Out[#Out + 1] = r2
				end
			end
			return Out
		]],
	},
	{
		Name = "vectors/errors-misc",
		Source = [[
			local V = vector.create(1, 2, 3)
			local Out = {}
			Out[1] = select(2, pcall(function() return #V end))
			Out[2] = select(2, pcall(function() return V < V end))
			Out[3] = select(2, pcall(function() return V <= V end))
			Out[4] = select(2, pcall(function() return V[1] end))
			Out[5] = select(2, pcall(function() V[1] = 1 end))
			Out[6] = select(2, pcall(function() return V.nothing end))
			Out[7] = select(2, pcall(function() V.x = 1 end))
			Out[8] = select(2, pcall(function() return V:method() end))
			Out[9] = select(2, pcall(function() return V() end))
			Out[10] = select(2, pcall(function() return math.floor(V) end))
			Out[11] = select(2, pcall(function() return tonumber(V) end))
			Out[12] = select(2, pcall(rawget, V, "x"))
			Out[13] = select(2, pcall(rawset, V, "x", 1))
			Out[14] = select(2, pcall(setmetatable, V, {}))
			Out[15] = select(2, pcall(function() for _ in V do end end))
			Out[16] = select(2, pcall(function() for i = V, 3 do end end))
			Out[17] = select(2, pcall(next, V))
			Out[18] = select(2, pcall(ipairs, V))
			Out[19] = select(2, pcall(function() return -"x" * V end))
			Out[20] = select(2, pcall(function() return V.x.y end))
			Out[21] = select(2, pcall(string.rep, V, 2))
			Out[22] = select(2, pcall(table.insert, V, 1))
			Out[23] = select(2, pcall(buffer.create, V))
			return Out
		]],
	},
	{
		Name = "vectors/error-uncaught-arith",
		Arguments = { 1, 2, 3 },
		Source = [[
			local a, b, c = ...
			local V = vector.create(a, b, c)
			local W = V * 2

			return W + 1
		]],
	},
	{
		Name = "vectors/error-uncaught-index",
		Arguments = { 1, 2, 3 },
		Source = [[
			local a, b, c = ...
			local V = vector.create(a, b, c)
			local x = V.x
			return x, V.nothing
		]],
	},
	{
		Name = "vectors/error-uncaught-newindex",
		Arguments = { 1, 2, 3 },
		Source = [[
			local a, b, c = ...
			local V = vector.create(a, b, c)
			V.x = 5
			return V
		]],
	},
	{
		Name = "vectors/error-uncaught-length",
		Arguments = { 1, 2, 3 },
		Source = [[
			local a, b, c = ...
			local V = vector.create(a, b, c)
			return #V
		]],
	},
	{
		Name = "vectors/error-uncaught-compare",
		Arguments = { 1, 2, 3 },
		Source = [[
			local a, b, c = ...
			local V = vector.create(a, b, c)

			return V < V
		]],
	},
	{
		Name = "vectors/geometry-algorithms",
		Source = [[
			local function Length(v) return vector.magnitude(v) end
			local A, B = vector.create(1, 0, 0), vector.create(0, 1, 0)
			local Out = {}
			Out[1] = vector.cross(A, B)
			Out[2] = vector.dot(A, B)
			Out[3] = vector.dot(A, A)
			Out[4] = Length(vector.create(3, 4, 12))
			Out[5] = vector.normalize(vector.create(3, 4, 0))
			Out[6] = vector.normalize(vector.zero)
			Out[7] = vector.angle(A, B)
			Out[8] = vector.angle(A, A)
			Out[9] = vector.angle(A, -A)
			Out[10] = vector.angle(A, B, vector.create(0, 0, 1))
			Out[11] = vector.floor(vector.create(1.7, -1.2, 0.5))
			Out[12] = vector.ceil(vector.create(1.2, -1.7, 0.5))
			Out[13] = vector.abs(vector.create(-1, 2, -3))
			Out[14] = vector.sign(vector.create(-5, 0, 3))
			Out[15] = vector.clamp(vector.create(-5, 0.5, 10), vector.zero, vector.one)
			Out[16] = vector.max(vector.create(1, 5, 3), vector.create(4, 2, 6))
			Out[17] = vector.min(vector.create(1, 5, 3), vector.create(4, 2, 6))
			Out[18] = vector.lerp(A, B, 0.25)
			Out[19] = (A + B + vector.create(0, 0, 1)) / 3
			local Sum = vector.zero
			for i = 1, 10 do
				Sum += vector.create(i, i * i, 1 / i)
			end
			Out[20] = Sum
			Out[21] = vector.magnitude(Sum)
			Out[22] = vector.normalize(Sum)
			Out[23] = vector.dot(Sum, Sum) == vector.magnitude(Sum) ^ 2
			Out[24] = vector.cross(Sum, A) + vector.cross(A, Sum)
			return Out
		]],
	},
	{
		Name = "vectors/library-fastcall-forms",
		Arguments = { 3, 4, 12 },
		Source = [[
			local x, y, z = ...
			local V = vector.create(x, y, z)
			local W = vector.create(z, x, y)
			local Alias = {Magnitude = vector.magnitude, Dot = vector.dot, Cross = vector.cross, Normalize = vector.normalize, Floor = vector.floor, Min = vector.min, Max = vector.max, Create = vector.create, Abs = vector.abs, Sign = vector.sign, Ceil = vector.ceil, Clamp = vector.clamp, Angle = vector.angle, Lerp = vector.lerp}
			return vector.magnitude(V), Alias.Magnitude(V), vector.dot(V, W), Alias.Dot(V, W), vector.cross(V, W), Alias.Cross(V, W), vector.normalize(V), Alias.Normalize(V), vector.floor(V / 5), Alias.Floor(V / 5), vector.min(V, W), Alias.Min(V, W), vector.max(V, W), Alias.Max(V, W), vector.create(x, y, z) == V, Alias.Create(x, y, z) == V,
				vector.abs(-V), Alias.Abs(-V), vector.sign(-V), Alias.Sign(-V), vector.ceil(V / 5), Alias.Ceil(V / 5), vector.clamp(V, vector.zero, vector.one * 5), Alias.Clamp(V, vector.zero, vector.one * 5), vector.angle(V, W), Alias.Angle(V, W), vector.lerp(V, W, 0.5), Alias.Lerp(V, W, 0.5)
		]],
	},
	{
		Name = "vectors/in-loops-and-calls",
		Source = [[
			local function Add(a, b) return a + b end
			local function Scale(v, s) return v * s end
			local function Dot(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end
			local Pos = vector.zero
			local Vel = vector.create(1, 0.5, -0.25)
			local History = {}
			for Step = 1, 30 do
				Pos = Add(Pos, Scale(Vel, 0.1))
				Vel = Vel * 0.99 + vector.create(0, -0.01, 0)
				if Step % 10 == 0 then
					History[#History + 1] = Pos
				end
			end
			return Pos, Vel, History, Dot(Pos, Vel), Dot(History[1], History[3])
		]],
	},
	{
		Name = "vectors/vararg-and-select",
		Source = [[
			local function Collect(...)
				local t = {...}
				local Sum = vector.zero
				for _, v in t do
					Sum += v
				end
				return Sum, select("#", ...), (select(2, ...))
			end
			return Collect(vector.one, vector.create(1, 2, 3), vector.create(-1, -1, -1))
		]],
	},
	{
		Name = "vectors/truthiness-and-logic",
		Source = [[
			local V = vector.create(0, 0, 0)
			return V and 1, V or 2, not V, if V then "t" else "f", V == vector.zero, V ~= vector.zero, V == vector.one, (V and V) == V, (nil or V) == V, (false and V) == false
		]],
	},
	{
		Name = "vectors/metatable-visible",
		Source = [[
			local V = vector.create(1, 2, 3)
			local Mt = getmetatable(V)
			return type(Mt), Mt ~= nil and type(Mt.__index), Mt == getmetatable(vector.zero)
		]],
	},
}

table.insert(Cases, {
	Name = "vectors/sweep-rr-compare-with-constants",
	Source = Fill(ConstantTemplate, {
		Prologue = Prologue,
		Functions = [[
function(v) return v == vector.create(1, 2, 3) end,
function(v) return v ~= vector.create(1, 2, 3) end,
function(v) return v == vector.zero end,
function(v) return v == 2 end,
function(v) return v == nil end,
function(v) if v == vector.one then return 1 end return 2 end,
function(v) return rawequal(v, vector.create(1, 2, 3)) end,
function(v) return type(v) end,
function(v) return typeof(v) end,
function(v) return v and 1 or 2 end,
function(v) return #tostring(v) end,
function(v) return tostring(v) == tostring(v) end,
]],
	}),
})

for _, Operator in Operators do
	table.insert(Cases, {
		Name = `vectors/{Operator.Name}-rr-sweep`,
		Source = Fill(RegisterTemplate, { Prologue = Prologue, Symbol = Operator.Symbol }),
	})
	table.insert(Cases, {
		Name = `vectors/{Operator.Name}-k-sweep`,
		Source = Fill(ConstantTemplate, { Prologue = Prologue, Functions = ConstantFunctions(Operator.Symbol, false) }),
	})
	table.insert(Cases, {
		Name = `vectors/{Operator.Name}-kl-sweep`,
		Source = Fill(ConstantTemplate, { Prologue = Prologue, Functions = ConstantFunctions(Operator.Symbol, true) }),
	})
end

table.insert(Cases, {
	Name = "vectors/minus-sweep",
	Source = Fill(ConstantTemplate, {
		Prologue = Prologue,
		Functions = "function(v) return -v end,\nfunction(v) return - -v end,\nfunction(v) return -v + v end,\nfunction(v) return -(v * 2) end,\nfunction(v) local w = -v return w end,",
	}),
})
table.insert(Cases, {
	Name = "vectors/component-access-sweep",
	Source = Fill(AccessTemplate, { Prologue = Prologue, Names = Quoted(AccessNames), Static = StaticAccess(AccessNames) }),
})

for _, Name in LibraryNames do
	table.insert(Cases, {
		Name = `vectors/library-{Name}`,
		Source = Fill(LibraryTemplate, { Prologue = Prologue, Name = Name }),
	})
end

return Cases
