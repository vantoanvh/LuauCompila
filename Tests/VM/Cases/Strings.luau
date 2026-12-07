--!optimize 2
--!strict

--[[
	String cases: CONCAT and __concat chains, NAMECALL on strings, the string and utf8 libraries, interpolation, escapes, and long strings.

	Design Notes
		Library cases list one expression per call and record pcall results so argument errors are compared too.
		Expressions never print table or function addresses, which differ between runs.
]]

const Types = require("../Types")

const ExpressionTemplate = [[
local T1 = setmetatable({}, {__tostring = function() return "T1" end})
local Functions = {
$Functions
}
local Out = {}
for _, Fn in Functions do
	Out[#Out + 1] = table.pack(pcall(Fn))
end
return Out
]]

const ConcatTemplate = [[
local T1 = setmetatable({}, {__tostring = function() return "T1" end})
local Values = table.pack(nil, false, true, 0, -0, 1, -1.5, 1e15, 1e16, 2^53, 1e100, 1/0, -1/0, 0/0, 0.1, "", "a", "bc", "1", T1)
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

const ConcatRegisterTemplate = [[
local T1 = {}
local Values = table.pack(true, 0, -0, 1.5, 2^53, 0/0, "", "a", "bc", "7", T1)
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

const function Fill(Template: string, Map: { [string]: string }): string
	return (string.gsub(Template, "%$(%w+)", Map))
end

const function Calls(Expressions: { string }): string
	const Lines: { string } = {}

	for _, Expression in Expressions do
		table.insert(Lines, `function() return {Expression} end,`)
	end

	return table.concat(Lines, "\n")
end

const function LibraryCase(Name: string, Expressions: { string }): Types.Case
	return {
		Name = `strings/{Name}`,
		Source = Fill(ExpressionTemplate, { Functions = Calls(Expressions) }),
	}
end

const ConcatFunctions = [[
function(a) return a .. a end,
function(a) return a .. "x" end,
function(a) return "x" .. a end,
function(a) return a .. 1 end,
function(a) return 1 .. a end,
function(a) return a .. 1.5 end,
function(a) return 2.5 .. a end,
function(a) return a .. "x" .. a end,
function(a) return "x" .. a .. "y" end,
function(a) return a .. a .. a .. a end,
function(a) return "p" .. a .. 1 .. a .. "q" end,
function(a) local s = "s" s ..= a return s end,
function(a) local s = a s ..= "t" return s end,
function(a) return ("[" .. a .. "]") end,
function(a) return #("x" .. a) end,
function(a) return ("a" .. a):upper() end,
function(a) return (a .. ""):len() end,
function(a) return tostring(a) .. "!" end,
function(a) local t = {a .. "k"} return t[1] end,
function(a) return ({x = "v" .. a}).x end,
]]

const ConcatRegisterFunctions = [[
function(a, b) return a .. b end,
function(a, b) return b .. a end,
function(a, b) return a .. b .. a end,
function(a, b) return a .. "-" .. b end,
function(a, b) return a .. b .. 1 end,
function(a, b) return 1 .. a .. b end,
function(a, b) return (a .. b) .. (b .. a) end,
function(a, b) return a .. (b .. a) end,
function(a, b) local s = a s ..= b s ..= a return s end,
]]

const LongChainLocals: { string } = {}
const LongChainNames: { string } = {}

for Index = 1, 120 do
	table.insert(LongChainLocals, `local v{Index} = "{Index}"`)
	table.insert(LongChainNames, `v{Index}`)
end

const LongChainSource = Fill([[
$Locals
return $Chain, #($Chain), ($Chain):sub(1, 20), ($Chain):sub(-20)
]], { Locals = table.concat(LongChainLocals, "\n"), Chain = table.concat(LongChainNames, " .. ") })

const LongNumberChainParts: { string } = {}

for Index = 1, 100 do
	table.insert(LongNumberChainParts, if Index % 3 == 0 then `{Index}.5` elseif Index % 3 == 1 then `{Index}` else `"s{Index}"`)
end

const LongNumberChainSource = Fill("local a = ...\nreturn a .. $Chain .. a", { Chain = table.concat(LongNumberChainParts, " .. ") })

const LongConstantChainSource = Fill("return $Chain", { Chain = table.concat(LongNumberChainParts, " .. ") })

const Cases: { Types.Case } = {
	{
		Name = "strings/concat-number-formatting",
		Arguments = { 0.1, 3, 7 },
		Source = [[
			local a, b, c = ...
			return 1 .. "", 1.5 .. "", 2^53 .. "", -0 .. "", 1e100 .. "", (0/0) .. "", (1/0) .. "", (-1/0) .. "", a .. "", b / c .. "", a + a + a .. "", 1e15 .. "", 1e16 .. "", 1e-5 .. "", 123456789012345678 .. "", 100 .. 200, 1.0 .. "", 5e-324 .. "", 2^63 .. "", (-2)^63 .. "",
				0.1 + 0.2 .. "", 255 // 1 .. "", 1e21 .. "", 1e14 + 0.5 .. "", 12345.6789 .. "", 1/3 .. "", -1.5e-10 .. "", 3 .. 4 .. 5, 3 .. -4
		]],
	},
	{
		Name = "strings/concat-long-chain-locals",
		Source = LongChainSource,
	},
	{
		Name = "strings/concat-long-chain-mixed",
		Arguments = { "<>" },
		Source = LongNumberChainSource,
	},
	{
		Name = "strings/concat-long-chain-constants",
		Source = LongConstantChainSource,
	},
	{
		Name = "strings/concat-chain-calls",
		Source = [[
			local Log = {}
			local function Part(Name, Value)
				Log[#Log + 1] = Name
				return Value
			end
			local Out = {}
			Out[1] = Part("a", "A") .. Part("b", 2) .. Part("c", "C") .. Part("d", 4.5)
			Out[2] = Part("e", "E") .. (Part("f", "F") .. Part("g", "G"))
			Out[3] = (Part("h", "H") .. Part("i", "I")) .. Part("j", "J")
			Out[4] = ("x"):rep(3) .. ("y"):upper() .. #("zz") .. tostring(nil)
			Out[5] = Log
			return Out
		]],
	},
	{
		Name = "strings/concat-in-loops",
		Source = [[
			local s = ""
			for i = 1, 20 do
				s ..= i
				if i % 5 == 0 then
					s ..= "|"
				end
			end
			local t = {}
			for i = 1, 5 do
				t[#t + 1] = "item" .. i .. ":" .. i * 1.5
			end
			local r = ""
			for _, v in t do
				r = r .. v .. ","
			end
			local acc = "x"
			for i = 1, 8 do
				acc = acc .. acc
			end
			return s, table.concat(t, ";"), r, #acc, acc:sub(1, 5), #(("ab"):rep(100) .. ("cd"):rep(100))
		]],
	},
	{
		Name = "strings/concat-meta-chain-order",
		Source = [[
			local Log = {}
			local function Name(x)
				if type(x) == "table" then
					return x.Id
				end
				return tostring(x)
			end
			local Mt = {
				__concat = function(a, b)
					Log[#Log + 1] = `{Name(a)}|{Name(b)}`
					return `({Name(a)}{Name(b)})`
				end,
			}
			local A = setmetatable({Id = "A"}, Mt)
			local B = setmetatable({Id = "B"}, Mt)
			local Out = {}
			Out[1] = A .. B
			Out[2] = "x" .. A
			Out[3] = A .. "x"
			Out[4] = "x" .. A .. "y"
			Out[5] = A .. "x" .. "y"
			Out[6] = "x" .. "y" .. A
			Out[7] = A .. B .. "z"
			Out[8] = "z" .. A .. B
			Out[9] = A .. "m" .. B .. "n"
			Out[10] = 1 .. A
			Out[11] = A .. 2
			Out[12] = 1 .. 2 .. A
			Out[13] = A .. 1 .. 2
			Out[14] = "a" .. "b" .. "c" .. A .. "d" .. "e"
			Out[15] = Log
			return Out
		]],
	},
	{
		Name = "strings/concat-meta-results",
		Source = [[
			local function Make(Result)
				local Mt = {__concat = function() return Result end}
				return setmetatable({}, Mt)
			end
			local Out = {}
			for _, Result in {1, "s", true, false, 2.5} do
				local O = Make(Result)
				Out[#Out + 1] = {pcall(function() return O .. "x" end)}
				Out[#Out + 1] = {pcall(function() return "x" .. O end)}
				Out[#Out + 1] = {pcall(function() return "a" .. O .. "b" end)}
			end
			local Nil = Make(nil)
			Out[#Out + 1] = Nil .. "x"
			Out[#Out + 1] = {Nil .. "x"}
			local Multi = setmetatable({}, {__concat = function() return "m1", "m2" end})
			Out[#Out + 1] = {Multi .. "x"}
			Out[#Out + 1] = {("y" .. Multi)}
			local Tbl = setmetatable({}, {__concat = function() return {1, 2, 3} end})
			Out[#Out + 1] = Tbl .. "x"
			Out[#Out + 1] = #(Tbl .. "x")
			return Out
		]],
	},
	{
		Name = "strings/concat-meta-rules",
		Source = [[
			local Log = {}
			local Left = setmetatable({}, {__concat = function(a, b) Log[#Log + 1] = "left" return "L" end})
			local Right = setmetatable({}, {__concat = function(a, b) Log[#Log + 1] = "right" return "R" end})
			local None = setmetatable({}, {})
			local Bare = {}
			local Out = {}
			Out[1] = Left .. Right
			Out[2] = Right .. Left
			Out[3] = Left .. None
			Out[4] = None .. Left
			Out[5] = Left .. Bare
			Out[6] = Bare .. Left
			Out[7] = Left .. nil
			Out[8] = nil .. Right
			Out[9] = Left .. true
			Out[10] = select(2, pcall(function() return None .. None end))
			Out[11] = select(2, pcall(function() return Bare .. "x" end))
			Out[12] = select(2, pcall(function() return "x" .. None end))
			Out[13] = select(2, pcall(function() return setmetatable({}, {__concat = function() error("boom") end}) .. "x" end))
			Out[14] = select(2, pcall(function() return setmetatable({}, {__concat = 5}) .. "x" end))
			Out[15] = Log
			return Out
		]],
	},
	{
		Name = "strings/concat-error-uncaught",
		Arguments = { "a", nil },
		Source = [[
			local a, b = ...
			local x = "start"
			local y = x ..
				a ..
				b
			return y
		]],
	},
	{
		Name = "strings/concat-error-uncaught-table",
		Arguments = { {} },
		Source = [[
			local t = ...
			local function Build()
				return "x" .. t
			end

			return Build()
		]],
	},
	{
		Name = "strings/namecall-strings",
		Source = [[
			local s = "Hello, World"
			local Out = {}
			Out[1] = s:upper()
			Out[2] = s:lower()
			Out[3] = s:len()
			Out[4] = s:sub(1, 5)
			Out[5] = s:sub(-5)
			Out[6] = s:rep(2, "|")
			Out[7] = s:reverse()
			Out[8] = {s:find("World")}
			Out[9] = {s:find("o", 6)}
			Out[10] = {s:match("(%a+), (%a+)")}
			Out[11] = s:byte(1, 3)
			Out[12] = ("%d-%s"):format(5, "x")
			Out[13] = s:gsub("o", "0")
			Out[14] = {s:gsub("l", "L", 2)}
			Out[15] = s:upper():lower():len()
			Out[16] = #s:rep(3)
			Out[17] = ("abc"):upper()
			Out[18] = ("x"):rep(3)
			Out[19] = s.len == string.len
			Out[20] = s.sub == string.sub
			Out[21] = s.nothing
			Out[22] = ("").len
			Out[24] = select(2, pcall(function() return s.nothing.deeper end))
			Out[25] = select(2, pcall(function() return (5):type() end))
			Out[26] = select(2, pcall(function() return s:rep() end))
			Out[27] = select(2, pcall(function() return s:sub("x") end))
			Out[28] = s[1]
			Out[29] = s["len"] == string.len
			Out[30] = getmetatable("").__index == string
			Out[31] = {("a,b,c"):split(",")}
			Out[32] = ("x"):byte()
			Out[33] = #("x"):rep(0)
			Out[34] = s:find("l", 1, true)
			return Out
		]],
	},
	{
		Name = "strings/namecall-missing-method",
		Source = [[
			local s = "text"
			local Cls = setmetatable({}, {__index = {Known = function() return 1 end}})
			local Out = {}
			Out[1] = select(2, pcall(function() return s:nothing() end))
			Out[2] = select(2, pcall(function() return Cls:Missing() end))
			Out[3] = select(2, pcall(function() return ("lit"):nothing() end))
			Out[4] = select(2, pcall(function() return ({}):nothing() end))
			Out[5] = select(2, pcall(function() return Cls.Known(Cls) end))
			Out[6] = select(2, pcall(function() return Cls:Known() end))
			Out[7] = select(2, pcall(function() return s.nothing(s) end))
			return Out
		]],
	},
	{
		Name = "strings/namecall-through-variables",
		Source = [[
			local Words = {"alpha", "beta", "gamma"}
			local Out = {}
			for i, Word in Words do
				Out[#Out + 1] = Word:upper()
				Out[#Out + 1] = Word:sub(2, -2)
				Out[#Out + 1] = Word:len() + i
				Out[#Out + 1] = Word:rep(i)
			end
			local t = {Name = "field"}
			Out[#Out + 1] = t.Name:upper()
			Out[#Out + 1] = t.Name:sub(1, 1):upper() .. t.Name:sub(2)
			local function Get() return "called" end
			Out[#Out + 1] = Get():upper()
			Out[#Out + 1] = (Get()):len()
			local Method = ("x").rep
			Out[#Out + 1] = Method("ab", 2)
			local s = "up"
			Out[#Out + 1] = s.upper(s)
			Out[#Out + 1] = s.upper("explicit")
			return Out
		]],
	},
	{
		Name = "strings/namecall-on-object-with-index",
		Source = [[
			local Log = {}
			local Obj = setmetatable({}, {
				__index = function(_, key)
					Log[#Log + 1] = key
					return function(self, a, b)
						return key, rawequal(self, _), a, b
					end
				end,
			})
			local Out = {}
			Out[1] = {Obj:Method(1, 2)}
			Out[2] = {Obj:Other()}
			Out[3] = {Obj.Field(Obj, 3)}
			Out[4] = Log
			local Cls = {}
			Cls.__index = Cls
			function Cls.Get(self) return self.Value end
			function Cls.Add(self, n) self.Value += n return self end
			local Inst = setmetatable({Value = 1}, Cls)
			Out[5] = Inst:Add(2):Add(3):Get()
			Out[7] = select(2, pcall(function() local n = nil return n:Method() end))
			Out[8] = select(2, pcall(function() return (true):Method() end))
			return Out
		]],
	},
	{
		Name = "strings/interpolation",
		Arguments = { 5, "text" },
		Source = [[
			local n, s = ...
			local Obj = setmetatable({}, {__tostring = function() return "OBJ" end})
			local Out = {}
			Out[1] = `plain`
			Out[2] = `{n}`
			Out[3] = `{s}`
			Out[4] = `n={n}, s={s}`
			Out[5] = `{n + 1}{n * 2}`
			Out[6] = `{nil}`
			Out[7] = `{true} {false}`
			Out[8] = `{Obj}`
			Out[9] = `a{`b{n}c`}d`
			Out[10] = `\{escaped}`
			Out[11] = `{1.5} {-0} {1/0} {0/0} {2^53} {1e100}`
			Out[12] = `{s:upper()}-{string.rep("ab", n)}`
			Out[13] = `{#{1}}`
			Out[14] = `tab\there\nnewline \u{48}\65`
			Out[15] = `{vector.create(1, 2, 3)}`
			Out[16] = `{n}{n}{n}{s}{s}`
			Out[17] = `{#s}`
			Out[18] = `{if n > 3 then "big" else "small"}`
			Out[19] = `{select("#", n, s)}`
			Out[20] = #`{n}{s}`
			Out[21] = `{0.1 + 0.2}`
			Out[22] = `{"quoted"}`
			Out[23] = select(2, pcall(function() return `{setmetatable({}, {__tostring = function() return 5 end})}` end))
			Out[24] = select(2, pcall(function() return `{setmetatable({}, {__tostring = function() error("tostring failed") end})}` end))
			Out[25] = `before {Obj} after {Obj}`
			Out[26] = `{n}` == "5"
			Out[27] = `{buffer.create(2) ~= nil}`
			return Out
		]],
	},
	{
		Name = "strings/interpolation-evaluation-order",
		Source = [[
			local Log = {}
			local function Eval(Name, Value)
				Log[#Log + 1] = Name
				return Value
			end
			local Out = {}
			Out[1] = `{Eval("a", 1)}{Eval("b", 2)}{Eval("c", 3)}`
			Out[2] = `{Eval("d", "x")}-{Eval("e", Eval("f", "y"))}`
			Out[3] = Log
			return Out
		]],
	},
	{
		Name = "strings/escapes",
		Source = [[
			local Out = {}
			Out[1] = "\n\t\\\"\'\a\b\f\v\r"
			Out[2] = "\065\066\067\x41\x42\x43"
			Out[3] = "\u{48}\u{49}\u{20AC}\u{1F600}\u{10FFFF}\u{7F}\u{80}\u{7FF}\u{800}\u{FFFF}"
			Out[4] = "a\0b\0\0c"
			Out[5] = #"a\0b\0\0c"
			Out[6] = "\1\12\123\0001"
			Out[7] = "line1\
line2"
			Out[8] = "skip\z
			         spaces"
			Out[9] = 'single "double" inside'
			Out[10] = "double 'single' inside"
			Out[11] = "\x00\xFF\x7F\x80"
			Out[12] = {("\xFF\xFE"):byte(1, -1)}
			Out[13] = {("\u{20AC}"):byte(1, -1)}
			Out[14] = #"\u{1F600}"
			Out[15] = "tab:\there"
			Out[16] = "\\n is not a newline"
			Out[17] = "\"\""
			Out[18] = '\''
			Out[19] = "\z
			          "
			Out[20] = "a\
b\
c"
			return Out
		]],
	},
	{
		Name = "strings/long-strings",
		Source = [===[
			local Out = {}
			Out[1] = [[plain]]
			Out[2] = [[
skipped first newline]]
			Out[3] = [[
]]
			Out[4] = [=[contains ]] inside]=]
			Out[5] = [==[contains ]=] and ]] inside]==]
			Out[6] = [[no \n escapes \t here]]
			Out[7] = [[multi
line
text]]
			Out[8] = #[[
abc]]
			Out[9] = [[]]
			Out[10] = [=[]=]
			Out[11] = [[trailing newline
]]
			Out[12] = [[
  indented]]
			Out[13] = [[a]] .. [[b]]
			Out[14] = #[[x
y]]
			Out[15] = [=[[nested brackets]]=]
			return Out
		]===],
	},
	{
		Name = "strings/length-and-bytes",
		Source = [[
			local Values = {"", "a", "abc", "a\0b", "\u{20AC}", "\u{1F600}x", "héllo", string.rep("ab", 500), "\255\254", "line\nbreak"}
			local Out = {}
			for _, v in Values do
				Out[#Out + 1] = #v
				Out[#Out + 1] = v:len()
				Out[#Out + 1] = string.len(v)
				Out[#Out + 1] = {v:byte(1, -1)}
			end
			return Out
		]],
	},
	{
		Name = "strings/rep-and-large",
		Source = [[
			local Out = {}
			Out[1] = ("x"):rep(0)
			Out[2] = ("x"):rep(-1)
			Out[3] = ("ab"):rep(3)
			Out[4] = ("ab"):rep(3, ", ")
			Out[5] = ("ab"):rep(1, ", ")
			Out[6] = ""
			Out[7] = (""):rep(100)
			Out[8] = #("x"):rep(100000)
			Out[9] = #("xy"):rep(50000, "z")
			Out[10] = select(2, pcall(string.rep, "x", 2^40))
			Out[11] = select(2, pcall(string.rep, "xx", 2^31))
			Out[12] = select(2, pcall(string.rep, "x"))
			Out[13] = ("x"):rep(2.0)
			Out[14] = select(2, pcall(string.rep, "x", 2.5))
			Out[15] = ("ab"):rep("3")
			Out[16] = ("-"):rep(10)
			return Out
		]],
	},
	{
		Name = "strings/utf8",
		Source = [[
			local Text = "h\u{E9}llo \u{20AC}\u{1F600}!"
			local Out = {}
			Out[1] = utf8.char(72, 233, 8364, 128512)
			Out[2] = utf8.len(Text)
			Out[3] = #Text
			Out[4] = {utf8.codepoint(Text, 1, -1)}
			Out[5] = {utf8.len("\xFF")}
			Out[6] = {utf8.len(Text, 3)}
			Out[7] = utf8.offset(Text, 3)
			Out[8] = utf8.offset(Text, -1)
			Out[9] = utf8.offset(Text, 0, 3)
			local Points = {}
			for Position, Code in utf8.codes(Text) do
				Points[#Points + 1] = Position
				Points[#Points + 1] = Code
			end
			Out[10] = Points
			Out[11] = utf8.charpattern
			local Chars = {}
			for Char in string.gmatch(Text, utf8.charpattern) do
				Chars[#Chars + 1] = Char
			end
			Out[12] = Chars
			Out[13] = select(2, pcall(utf8.codepoint, "\xFF"))
			Out[14] = select(2, pcall(utf8.char, -1))
			Out[15] = utf8.char()
			Out[16] = utf8.len("")
			Out[17] = {utf8.len("abc", 4)}
			Out[18] = select(2, pcall(utf8.len, "abc", 5))
			Out[19] = utf8.char(0x7FF, 0x800, 0xFFFF, 0x10000, 0x10FFFF)
			Out[20] = select(2, pcall(function()
				for _ in utf8.codes("a\xFFb") do end
			end))
			return Out
		]],
	},
	{
		Name = "strings/tostring-values",
		Source = [[
			local Obj = setmetatable({}, {__tostring = function() return "custom" end})
			local Named = setmetatable({}, {__type = "MyType"})
			local Out = {}
			Out[1] = tostring(nil)
			Out[2] = tostring(true)
			Out[3] = tostring(false)
			Out[4] = tostring(12)
			Out[5] = tostring(-0.0)
			Out[6] = tostring("s")
			Out[7] = tostring(Obj)
			Out[8] = tostring(vector.create(1, 2, 3))
			Out[9] = select("#", tostring(1))
			Out[10] = select(2, pcall(tostring))
			Out[11] = select(2, pcall(tostring, setmetatable({}, {__tostring = function() return 1 end})))
			Out[12] = typeof(Named)
			Out[13] = type(Named)
			Out[14] = typeof(Obj)
			Out[15] = tostring(1e300 * 1e300)
			Out[16] = tostring(buffer.create(1)):sub(1, 6)
			Out[17] = tostring(type):sub(1, 9)
			Out[18] = tostring(print == nil)
			Out[19] = {pcall(string.format, "%s|%s|%s", nil, true, Obj)}
			Out[20] = ("x"):rep(3) == tostring("xxx")
			return Out
		]],
	},
	{
		Name = "strings/table-concat-and-numbers",
		Source = [[
			local Out = {}
			Out[1] = table.concat({1, 2, 3}, ", ")
			Out[2] = table.concat({1.5, 2, "x"}, "")
			Out[3] = table.concat({}, ",")
			Out[4] = table.concat({"a", "b", "c"}, ",", 2)
			Out[5] = table.concat({"a", "b", "c"}, ",", 2, 3)
			Out[6] = table.concat({"a", "b", "c"}, ",", 3, 2)
			Out[7] = select(2, pcall(table.concat, {1, {}, 3}))
			Out[8] = select(2, pcall(table.concat, {1, 2}, ",", 1, 3))
			Out[9] = table.concat({2^53, 0.1, -0, 1e100}, " ")
			Out[10] = table.concat({"x"}, "--")
			Out[11] = table.concat({true and "t"}, "")
			return Out
		]],
	},
}

table.insert(Cases, {
	Name = "strings/concat-single-operand-sweep",
	Source = Fill(ConcatTemplate, { Functions = ConcatFunctions }),
})
table.insert(Cases, {
	Name = "strings/concat-register-sweep",
	Source = Fill(ConcatRegisterTemplate, { Functions = ConcatRegisterFunctions }),
})

table.insert(Cases, LibraryCase("sub", {
	[[("hello"):sub(2, 3)]], [[("hello"):sub(2)]], [[("hello"):sub(-3)]], [[("hello"):sub(-3, -2)]], [[("hello"):sub(0)]], [[("hello"):sub(1, 0)]], [[("hello"):sub(5, 10)]],
	[[("hello"):sub(6)]], [[("hello"):sub(7)]], [[("hello"):sub(-100, 100)]], [[("hello"):sub(2.5)]], [[("hello"):sub(2^31)]], [[("hello"):sub(-2^31)]], [[("hello"):sub(0/0)]],
	[[("hello"):sub("2", "3")]], [[("hello"):sub(2, nil)]], [[string.sub("hello")]], [[string.sub(12345, 2, 3)]], [[string.sub({}, 1)]], [[("hello"):sub(3, 2)]], [[("hello"):sub(-1, -1)]],
	[[("hello"):sub(1, -1)]], [[("hello"):sub(1, 1)]], [[("hello"):sub(5, 5)]], [[("hello"):sub(-5, -5)]], [[("hello"):sub(-6, 2)]], [[(""):sub(1, 1)]], [[(""):sub(0)]], [[("a\0b"):sub(2, 2)]],
	[[("hello"):sub(1/0)]], [[("hello"):sub(-1/0, 2)]], [[("hello"):sub(2, 1/0)]], [[("hello"):sub(true)]], [[("hello"):sub(1, {})]], [[string.sub()]], [[string.sub(nil, 1)]],
}))
table.insert(Cases, LibraryCase("byte-char", {
	[[("abc"):byte()]], [[("abc"):byte(1)]], [[("abc"):byte(2, 3)]], [[("abc"):byte(-1)]], [[("abc"):byte(1, -1)]], [[("abc"):byte(0)]], [[("abc"):byte(4)]], [[("abc"):byte(2, 1)]],
	[[("abc"):byte(-10, 10)]], [[(""):byte()]], [[("a\0b"):byte(1, 3)]], [[("\xFF"):byte()]], [[string.byte("abc", 1.5)]], [[string.byte()]], [[string.byte(5)]], [[string.byte("a", "1")]],
	[[string.char()]], [[string.char(65)]], [[string.char(72, 105)]], [[string.char(0, 255)]], [[string.char(256)]], [[string.char(-1)]], [[string.char(65.5)]], [[string.char("66")]], [[string.char({})]],
	[[#string.char(0, 0, 0)]], [[string.char(("abc"):byte(1, -1))]], [[string.char(table.unpack({104, 105}))]], [[string.char(0/0)]], [[string.char(1/0)]],
}))
table.insert(Cases, LibraryCase("find", {
	[[("hello world"):find("o")]], [[("hello world"):find("o", 6)]], [[("hello world"):find("o", -3)]], [[("hello world"):find("xyz")]], [[("hello world"):find("")]], [[("hello world"):find("", 20)]],
	[[("hello world"):find("", 12)]], [[("hello world"):find("l+")]], [[("hello world"):find("(l+)(o)")]], [[("hello world"):find("()")]], [[("hello world"):find("o w", 1, true)]],
	[[("a.b"):find(".", 1, true)]], [[("a.b"):find(".")]], [[("a.b"):find("%.")]], [[("a+b"):find("+", 1, true)]], [[("a+b"):find("+")]], [[("hello"):find("^h")]], [[("hello"):find("^e")]],
	[[("hello"):find("o$")]], [[("hello"):find("l$")]], [[("hello"):find("[el]+")]], [[("hello"):find("[^h]+")]], [[("hello"):find("%a+")]], [[("hello 123"):find("%d+")]], [[("hello"):find(".", 3)]],
	[[("hello"):find("l", 0)]], [[("hello"):find("l", 100)]], [[("hello"):find("l", -100)]], [[("a\0b"):find("\0")]], [[("a\0b"):find("b")]], [[("abc"):find("b", nil, true)]],
	[[string.find("abc")]], [[string.find(123, 2)]], [[("abc"):find("[")]], [[("abc"):find("%")]], [[("abc"):find("(")]], [[("abc"):find(")")]], [[("abc"):find("%1")]], [[("abc"):find("(a)%2")]],
	[[("aXb"):find("%u")]], [[("a b"):find("%s")]], [[("a_b"):find("%w+")]], [[("a_b"):find("[%w_]+")]], [[("  x"):find("%S")]], [[("ab"):find("a-b")]], [[("aaab"):find("a-b")]],
	[[("hello"):find("l", 1, false)]], [[("(x)"):find("(", 1, true)]], [[("x"):find("x", 1, 5)]], [[("abc"):find("b", 2.0)]], [[("abc"):find("b", 2.5)]], [[("abc"):find("%f[%w]%w+")]],
}))
table.insert(Cases, LibraryCase("match", {
	[[("key=value"):match("(%w+)=(%w+)")]], [[("key=value"):match("(%w+)=")]], [[("key=value"):match("=(.*)")]], [[("  trim  "):match("^%s*(.-)%s*$")]], [[("2024-05-06"):match("(%d+)-(%d+)-(%d+)")]],
	[[("abc"):match("b")]], [[("abc"):match("x")]], [[("abc"):match("()b()")]], [[("abc"):match(".", 2)]], [[("abc"):match(".", -1)]], [[("abc"):match("^b")]], [[("abc"):match("^b", 2)]],
	[[("abc"):match("")]], [[("abc"):match("", 10)]], [[("a1b2"):match("%d")]], [[("a1b2"):match("%a%d%a%d")]], [[("[tag]"):match("%[(.-)%]")]], [[("f(a,b)"):match("%((.-)%)")]],
	[[("x=1, y=2"):match("y=(%d)")]], [[("hello"):match("(h)(e)(l)(l)(o)")]], [[("hello"):match("((h)(e))")]], [[("THE (quick) fox"):match("%((%a+)%)")]], [[("a.b.c"):match("^(.-)%.")]],
	[[("path/to/file.txt"):match("([^/]+)$")]], [[("path/to/file.txt"):match("(.+)/")]], [[("file.tar.gz"):match("%.(%w+)$")]], [[("0x1F"):match("^0[xX](%x+)$")]], [[("%d"):match("%%d")]],
	[[("aaa"):match("a*")]], [[("aaa"):match("a-")]], [[("aaa"):match("a+")]], [[("aaa"):match("a?")]], [[("baaa"):match("a?")]], [[("abc"):match("(a)(b)(c)(d?)")]], [[("abab"):match("(ab)%1")]],
	[[("abcabc"):match("(abc)%1")]], [[("x"):match("(")]], [[("x"):match("%b")]], [[("(a(b)c)"):match("%b()")]], [[("abc"):match("%f[%w]")]], [[string.match()]], [[string.match("x")]], [[string.match(12, 1)]],
	[[("é"):match(".")]], [[("a\0b"):match("%z")]], [[("a\0b"):match("[%z]")]], [[("a\0b"):match("a.b")]], [[("hello"):match("%l+")]], [[("Hello"):match("%u%l+")]], [[("a,b"):match("[^,]+")]],
	[[("x"):match(("a?"):rep(40) .. ("a"):rep(40))]], [[("a b c"):match("(%S+) (%S+) (%S+)")]], [[("   "):match("^%s*$")]], [[("1.5e10"):match("^[+-]?%d+%.?%d*[eE]?[+-]?%d*$")]],
}))
table.insert(Cases, LibraryCase("gsub", {
	[[("hello world"):gsub("o", "0")]], [[("hello world"):gsub("o", "0", 1)]], [[("hello world"):gsub("o", "0", 0)]], [[("hello world"):gsub("o", "0", -1)]], [[("hello world"):gsub("l+", "L")]],
	[[("hello world"):gsub("(l+)", "[%1]")]], [[("hello world"):gsub("(h)(e)", "%2%1")]], [[("hello world"):gsub("%w+", "<%0>")]], [[("hello"):gsub("", "-")]], [[("hello"):gsub(".", "%0%0")]],
	[[("hello"):gsub("l", {l = "L"})]], [[("hello"):gsub("[el]", {e = "E", l = false})]], [[("hello"):gsub("[el]", {e = 1})]], [[("hello"):gsub("l", {})]], [[("hello"):gsub("(l)", {l = "X"})]],
	[[("hello"):gsub("l", function(c) return c:upper() end)]], [[("hello"):gsub("l", function() end)]], [[("hello"):gsub("l", function() return false end)]], [[("hello"):gsub("l", function() return 7 end)]],
	[[("hello"):gsub("(h)(e)", function(a, b) return b .. a end)]], [[("hello"):gsub("()", function(p) return p end)]], [[("hello"):gsub("l", function() return {} end)]],
	[[("hello"):gsub("^h", "J")]], [[("hello"):gsub("o$", "0")]], [[("hello"):gsub("^", ">")]], [[("hello"):gsub("$", "<")]], [[("a b  c"):gsub("%s+", " ")]], [[("  x  "):gsub("^%s+", "")]],
	[[("hello"):gsub("l", "%%")]], [[("hello"):gsub("l", "%")]], [[("hello"):gsub("l", "%2")]], [[("hello"):gsub("(l)", "%2")]], [[("hello"):gsub("l", "%a")]], [[("hello"):gsub("(", "x")]],
	[[("abc"):gsub("%w", "%0%0")]], [[("abc"):gsub("", "")]], [[("one two"):gsub("(%w+) (%w+)", "%2 %1")]], [[("x"):gsub("x", "a%0b")]], [[("$name is $age"):gsub("%$(%w+)", {name = "Bob", age = 30})]],
	[[string.gsub("abc", "b")]], [[string.gsub("abc")]], [[string.gsub("abc", "b", 5)]], [[string.gsub("abc", "b", true)]], [[string.gsub(12321, 2, "x")]], [[("a.b"):gsub("%.", "%%")]],
	[[("hello world"):gsub("o", "0", 1.5)]], [[("hello world"):gsub("o", "0", "1")]], [[("aaa"):gsub("a", "b", 2)]], [[("a\0b"):gsub("\0", "0")]], [[("héllo"):gsub("é", "e")]],
	[[("abc"):gsub(".", {a = 1, b = 2.5, c = true})]], [[("abc"):gsub("%a", string.upper)]], [[("x"):gsub("x", string.rep, 1)]],
}))
table.insert(Cases, LibraryCase("gmatch", {
	[[(function() local r = {} for w in ("one two three"):gmatch("%a+") do r[#r + 1] = w end return r end)()]],
	[[(function() local r = {} for k, v in ("a=1, b=2, c=3"):gmatch("(%w+)=(%w+)") do r[#r + 1] = k .. v end return r end)()]],
	[[(function() local r = {} for p in ("abc"):gmatch("()") do r[#r + 1] = p end return r end)()]],
	[[(function() local r = {} for c in ("abc"):gmatch(".") do r[#r + 1] = c end return r end)()]],
	[[(function() local r = {} for c in ("abc"):gmatch("") do r[#r + 1] = c end return r end)()]],
	[[(function() local r = {} for c in ("a,b,,c"):gmatch("([^,]*)") do r[#r + 1] = c end return r end)()]],
	[[(function() local r = {} for c in ("hello"):gmatch("l") do r[#r + 1] = c end return r end)()]],
	[[(function() local r = {} for c in ("hello"):gmatch("^h") do r[#r + 1] = c end return r end)()]],
	[[(function() local r = {} for n in ("1 22 333"):gmatch("%d+") do r[#r + 1] = tonumber(n) end return r end)()]],
	[[(function() local r = {} for a, b in ("k1=v1;k2=v2"):gmatch("(%w+)=(%w+)") do r[a] = b end return r end)()]],
	[[(function() local r = {} for w in ("x"):gmatch("y") do r[#r + 1] = w end return r end)()]],
	[[(function() local it = ("ab"):gmatch(".") return {it(), it(), it(), it()} end)()]],
	[[(function() local r = {} for c in ("a\0b"):gmatch("%z") do r[#r + 1] = #c end return r end)()]],
	[[(function() local r = {} for l in ("l1\nl2\nl3"):gmatch("[^\n]+") do r[#r + 1] = l end return r end)()]],
	[[(function() local r = {} for w in string.gmatch("The quick brown fox", "%a+") do r[#r + 1] = #w end return r end)()]],
	[[string.gmatch("abc")]], [[string.gmatch()]], [[string.gmatch("abc", "(")]], [[(function() for c in ("abc"):gmatch("%") do end end)()]],
	[[(function() local r = {} for a in ("abc"):gmatch("(a)(b)") do r[#r + 1] = a end return r end)()]],
	[[(function() local r = {} for a, b in ("abc"):gmatch("a(b)") do r[#r + 1] = tostring(a) .. tostring(b) end return r end)()]],
	[[(function() local r = {} for a in ("aaa"):gmatch("a-") do r[#r + 1] = a end return #r end)()]],
	[[(function() local r = {} for a in ("one  two"):gmatch("%S*") do r[#r + 1] = a end return r end)()]],
	[[(function() local r = {} for a in ("x y z"):gmatch("%f[%w]%w+") do r[#r + 1] = a end return r end)()]],
}))
table.insert(Cases, LibraryCase("format-integers", {
	[[("%d"):format(5)]], [[("%d"):format(-5)]], [[("%d"):format(0)]], [[("%d"):format(2^31)]], [[("%d"):format(2^53)]], [[("%d"):format(-2^31)]], [[("%d"):format(2^63)]], [[("%d"):format(1e15)]],
	[[("%d"):format(5.5)]], [[("%d"):format("5")]], [[("%d"):format("x")]], [[("%d"):format(nil)]], [[("%d"):format()]], [[("%d"):format(0/0)]], [[("%d"):format(1/0)]], [[("%i"):format(42)]],
	[[("%5d"):format(42)]], [[("%-5d|"):format(42)]], [[("%05d"):format(42)]], [[("%+d"):format(42)]], [[("% d"):format(42)]], [[("%.3d"):format(7)]], [[("%5.3d"):format(7)]], [[("%+05d"):format(-7)]],
	[[("%u"):format(42)]], [[("%u"):format(-1)]], [[("%x"):format(255)]], [[("%X"):format(255)]], [[("%#x"):format(255)]], [[("%#X"):format(255)]], [[("%08x"):format(255)]], [[("%x"):format(-1)]],
	[[("%x"):format(2^32)]], [[("%x"):format(2^40)]], [[("%o"):format(8)]], [[("%#o"):format(8)]], [[("%o"):format(-1)]], [[("%c"):format(65)]], [[("%c%c%c"):format(72, 105, 33)]], [[("%c"):format(0) == "\0"]],
	[[("%5c|"):format(65)]], [[("%-5c|"):format(65)]], [[("%c"):format(256)]], [[("%d %d"):format(1)]], [[("%d"):format(1, 2, 3)]], [[("%%"):format()]], [[("100%%"):format()]], [[("%5%"):format()]],
	[[("%ld"):format(5)]], [[("%hd"):format(5)]], [[("%lld"):format(5)]], [[("%y"):format(5)]], [[("%"):format()]], [[("%1d"):format(5)]], [[("%123d"):format(5)]], [[("%.123d"):format(5)]],
}))
table.insert(Cases, LibraryCase("format-floats", {
	[[("%f"):format(1.5)]], [[("%.2f"):format(3.14159)]], [[("%.0f"):format(2.5)]], [[("%.0f"):format(3.5)]], [[("%.0f"):format(0.5)]], [[("%10.3f|"):format(3.14159)]], [[("%-10.3f|"):format(3.14159)]],
	[[("%+f"):format(1)]], [[("%+.1f"):format(-1)]], [[("%010.2f"):format(-3.14159)]], [[("%f"):format(1/0)]], [[("%f"):format(-1/0)]], [[("%f"):format(0/0)]], [[("%.2f"):format(-0)]], [[("%f"):format(1e300)]],
	[[("%e"):format(12345.6789)]], [[("%E"):format(12345.6789)]], [[("%.2e"):format(0.000123)]], [[("%e"):format(0)]], [[("%e"):format(1/0)]], [[("%g"):format(100000)]], [[("%g"):format(1000000)]],
	[[("%g"):format(1e-5)]], [[("%g"):format(1e-4)]], [[("%g"):format(0.1)]], [[("%g"):format(123456789)]], [[("%.3g"):format(123456)]], [[("%.10g"):format(0.1)]], [[("%.17g"):format(0.1)]],
	[[("%G"):format(1e-10)]], [[("%#g"):format(1)]], [[("%g"):format(-0)]], [[("%g"):format(0/0)]], [[("%a"):format(1)]], [[("%.2f"):format("3.14159")]], [[("%f"):format("x")]], [[("%f"):format({})]],
	[[("%.20f"):format(0.1)]], [[("%.99f"):format(1)]], [[("%.100f"):format(1)]], [[("%99.99f"):format(1)]], [[("%5.1f|%-8.2e|%g"):format(2.25, 1234.5, 5e20)]], [[("%.14g"):format(2^53)]],
	[[("%.0e"):format(15)]], [[("%f"):format(2^63)]], [[("%.3f"):format(2/3)]], [[("%5.2f%%"):format(99.555)]], [[("%f"):format(1e15 + 0.5)]], [[("%.15g"):format(0.1 + 0.2)]],
}))
table.insert(Cases, LibraryCase("format-strings", {
	[[("%s"):format("text")]], [[("%s"):format(5)]], [[("%s"):format(1.5)]], [[("%s"):format(nil)]], [[("%s"):format(true)]], [[("%s"):format(T1)]], [[("%s"):format()]], [[("%10s|"):format("abc")]],
	[[("%-10s|"):format("abc")]], [[("%.2s"):format("abcdef")]], [[("%10.2s|"):format("abcdef")]], [[("%s %s"):format("a")]], [[("%s"):format("a\0b")]], [[#("%s"):format("a\0b")]], [[("%5s"):format("a\0b")]],
	[[("%q"):format("line\nbreak")]], [[("%q"):format('quote"d')]], [[("%q"):format("back\\slash")]], [[("%q"):format("nul\0char")]], [[("%q"):format("tab\tcr\r")]], [[("%q"):format("\1\2\200")]], [[("%q"):format("123")]],
	[[("%q"):format(5)]], [[("%q"):format(1.5)]], [[("%q"):format(nil)]], [[("%q"):format(true)]], [[("%q"):format({})]], [[("%q"):format("\0001")]], [[("%q"):format("é")]], [[("%q"):format(1/0)]], [[("%q"):format(0/0)]],
	[[("%s=%d"):format("k", 1)]], [[("%s"):rep(3, ","):format(1, 2, 3)]], [[string.format("no args")]], [[string.format("%s", string.rep("x", 100))]], [[#string.format("%099d", 1)]], [[string.format("%100d", 1)]],
	[[string.format()]], [[string.format(5)]], [[string.format("%s %s %s", 1, 2)]], [[string.format("%.3s", T1)]], [[string.format("%s", setmetatable({}, {__tostring = function() return "ts" end}))]],
	[[string.format("%s", setmetatable({}, {__tostring = function() return 1 end}))]], [[string.format("%-5s|%5s|", "ab", "cd")]], [[string.format("%s", string.rep("é", 3))]], [[string.format("%5s", "é")]],
	[[string.format("%d%%", 50)]], [[string.format("%s", 1e100)]], [[string.format("%s", 2^53)]], [[string.format("%s", -0)]], [[string.format("%s", 0/0)]], [[string.format("%s %s", 1/0, -1/0)]],
	[[string.format("%s", vector.create(1, 2, 3))]],
}))
table.insert(Cases, LibraryCase("case-reverse-misc", {
	[[("Hello"):upper()]], [[("Hello"):lower()]], [[(""):upper()]], [[("a\0B"):upper()]], [[("é"):upper()]], [[("123abc"):upper()]], [[("ABC"):lower()]], [[string.upper()]], [[string.upper(5)]], [[string.lower({})]],
	[[("abc"):reverse()]], [[(""):reverse()]], [[("a\0b"):reverse()]], [[("ab"):reverse():reverse()]], [[string.reverse(123)]], [[string.reverse()]], [[("x"):len()]], [[string.len("abc")]], [[string.len(123)]],
	[[string.len()]], [[string.len({})]], [[string.len("a\0b")]], [[("abc"):split("")]], [[("a,b,c"):split(",")]], [[("a,b,c"):split(",", 1)]], [[(""):split(",")]], [[("abc"):split("x")]], [[(",a,,b,"):split(",")]],
	[[("a b"):split(" ")]], [[("a--b--c"):split("--")]], [[("abc"):split()]], [[string.split()]], [[("x"):split(5)]], [[("a1b2"):split("%d")]], [[("a.b"):split(".")]],
}))
table.insert(Cases, LibraryCase("pack-unpack", {
	[[string.pack("i4", 100)]], [[string.pack("<i4", 100)]], [[string.pack(">i4", 100)]], [[string.pack("b", -1)]], [[string.pack("B", 255)]], [[string.pack("B", 256)]], [[string.pack("h", 1000)]], [[string.pack("<I2", 65535)]],
	[[string.pack("<d", 1.5)]], [[string.pack("<f", 1.5)]], [[string.pack("z", "hi")]], [[string.pack("s1", "hi")]], [[string.pack("s", "hi")]], [[string.pack("<i4i4", 1, 2)]], [[string.pack("<i4", "x")]],
	[[string.pack("<i3", 8388607)]], [[string.pack("<i3", 8388608)]], [[string.unpack("<i4", "\100\0\0\0")]], [[string.unpack("<I2", "\255\255")]], [[string.unpack("<i2", "\255\255")]],
	[[string.unpack("<d", string.pack("<d", 1.5))]], [[string.unpack("z", "hi\0rest")]], [[string.unpack("s1", "\2hi")]], [[string.unpack("<i4", "\1\0")]], [[string.unpack("<i4i4", string.pack("<i4i4", 5, 6))]],
	[[string.unpack("<i4", "\1\0\0\0\2\0\0\0", 5)]], [[string.unpack("B", "x", 2)]], [[string.packsize("<i4i8")]], [[string.packsize("i4")]], [[string.packsize("z")]], [[string.packsize("<d")]], [[string.packsize("!4 i1 i4")]],
	[[string.pack("!4 i1 i4", 1, 2)]], [[string.pack("<i1 x i1", 1, 2)]], [[string.pack("<j", 5)]], [[string.pack("<T", 5)]], [[string.pack("y", 5)]], [[string.pack("<i17", 5)]], [[string.unpack(">I3", "\1\2\3")]],
}))
table.insert(Cases, LibraryCase("alias-calls-vs-fastcalls", {
	[[(function() local f = string.sub return f("hello", 2, 3) end)()]], [[(function() local f = string.byte return f("hello", 1, -1) end)()]], [[(function() local f = string.char return f(104, 105) end)()]],
	[[(function() local f = string.len return f("hello") end)()]], [[(function() local f = string.rep return f("ab", 3) end)()]], [[(function() local f = string.upper return f("ab") end)()]],
	[[(function() local sub, byte, char, len = string.sub, string.byte, string.char, string.len return sub("hello", 2, 3), byte("a"), char(98), len("xyz") end)()]],
	[[(function() local s = "hello" return string.sub(s, 2, 3), string.byte(s, 1), string.len(s), string.char(s:byte(1, 2)) end)()]],
	[[(function() local s = "hello" return s:sub(2, 3), s:byte(1), s:len() end)()]], [[(function() return string.sub("hello", 0 / 0, 3) end)()]], [[(function() return string.sub("hello", 2, 3, 4, 5) end)()]],
	[[(function() return string.byte("hello", 1, 2, 3) end)()]], [[(function() return string.char(104, 105, 106, 107, 108, 109, 110, 111) end)()]], [[(function() return string.len("hello", "x") end)()]],
	[[(function() local n = "5" return string.char(n + 60) end)()]], [[(function() local n = 5 return string.rep("x", n, "-") end)()]], [[(function() return ("x"):rep(3, nil) end)()]],
}))

return Cases
