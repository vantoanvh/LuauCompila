--!optimize 2
--!strict

--[[
	Logic cases: AND/OR/ANDK/ORK/NOT with every truthiness class, short-circuit side effects, if-expressions, and assignment evaluation order.

	Design Notes
		Sweeps record each result of every operand form over a value pack so nil and false are distinguishable from missing results.
]]

const Types = require("../Types")

const Prologue = [[
local T1 = {}
local F1 = function() end
local Values = table.pack(nil, false, true, 0, -0, 1, -1.5, "", "x", T1, F1, 0/0, 1/0)
]]

const RegisterTemplate = [[
$Prologue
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

const RegisterFunctions = [[
function(a, b) return a and b end,
function(a, b) return a or b end,
function(a, b) local r = a and b return r end,
function(a, b) local r = a or b return r end,
function(a, b) local r r = a and b return r end,
function(a, b) local r = a r = r or b return r end,
function(a, b) return a and b and a end,
function(a, b) return a or b or a end,
function(a, b) return a and b or a end,
function(a, b) return a or b and a end,
function(a, b) return (a or b) and a end,
function(a, b) return (a and b) or b end,
function(a, b) return not a and b end,
function(a, b) return a and not b end,
function(a, b) return not a or b end,
function(a, b) return a or not b end,
function(a, b) return not (a and b) end,
function(a, b) return not (a or b) end,
function(a, b) return not a and not b end,
function(a, b) return not a or not b end,
function(a, b) return not not a and not not b end,
function(a, b) return (a and b) == (b and a) end,
function(a, b) return a and b ~= nil end,
function(a, b) return (a or b) ~= nil end,
function(a, b) if a and b then return 1 end return 2 end,
function(a, b) if a or b then return 1 end return 2 end,
function(a, b) if not (a and b) then return 1 end return 2 end,
function(a, b) if not (a or b) then return 1 end return 2 end,
function(a, b) if a and not b then return 1 end return 2 end,
function(a, b) if (a or b) and not (a and b) then return 1 end return 2 end,
function(a, b) while a and b do return 1 end return 2 end,
function(a, b) repeat if a or b then return 1 end until true return 2 end,
function(a, b) return if a then b else a end,
function(a, b) return if a and b then 1 elseif a or b then 2 else 3 end,
function(a, b) return if not a then b else not b end,
function(a, b) local t = {a and b, a or b, not a, not b} return t[1], t[2], t[3], t[4] end,
function(a, b) local t = {x = a and b, y = a or b} return t.x, t.y end,
function(a, b) return select("#", a and b, a or b) end,
function(a, b) return type(a and b), type(a or b) end,
function(a, b) local x = a x = x and b x = x or a return x end,
function(a, b) local x = a and b or "default" return x end,
function(a, b) local x = a or b and "both" return x end,
]]

const ConstantFunctions = [[
function(a) return a and 5 end,
function(a) return a or 5 end,
function(a) return a and "s" end,
function(a) return a or "s" end,
function(a) return a and nil end,
function(a) return a or nil end,
function(a) return a and true end,
function(a) return a and false end,
function(a) return a or false end,
function(a) return a or true end,
function(a) return a and 0 end,
function(a) return a or 0 end,
function(a) return a and 1.5 end,
function(a) return a or "" end,
function(a) return a and -1 end,
function(a) return a or -1 end,
function(a) return 5 and a end,
function(a) return 5 or a end,
function(a) return nil and a end,
function(a) return nil or a end,
function(a) return false and a end,
function(a) return false or a end,
function(a) return true and a end,
function(a) return true or a end,
function(a) return "s" and a end,
function(a) return "s" or a end,
function(a) return 0 and a end,
function(a) return 0 or a end,
function(a) local r = a and 5 return r end,
function(a) local r = a or 5 return r end,
function(a) local r = a and "s" return r end,
function(a) local r = a or "s" return r end,
function(a) local r = a r = r or 1 return r end,
function(a) local r = a r = r and 1 return r end,
function(a) local r = a r = r or "k" r = r and "j" return r end,
function(a) return (a and 5) or 6 end,
function(a) return (a or 5) and 6 end,
function(a) return a and 5 or 6 end,
function(a) return a and nil or 6 end,
function(a) return a and false or 6 end,
function(a) return a or nil and 6 end,
function(a) return a ~= nil and a or "nil" end,
function(a) return a == nil and "isnil" or a == false and "isfalse" or "other" end,
function(a) return not a and 1 or 2 end,
function(a) return not a or 3 end,
function(a) return not (a and 5) end,
function(a) return not (a or 5) end,
function(a) return if a then 1 else 2 end,
function(a) return if a then nil else 2 end,
function(a) return if a then false else nil end,
function(a) return if not a then "falsy" else "truthy" end,
function(a) return if a == nil then "nil" elseif a == false then "false" elseif a == 0 then "zero" elseif a == "" then "empty" else "other" end,
function(a) if a and 5 then return 1 end return 2 end,
function(a) if a or false then return 1 end return 2 end,
function(a) if a and nil then return 1 end return 2 end,
function(a) if not a or 0 then return 1 end return 2 end,
function(a) local t = {a and 1, a or 2, a and nil, a or nil, 3} return t[1], t[2], t[3], t[4], t[5] end,
]]

const TruthExpressions = {
	"a and b or c", "a or b and c", "not a and b or c", "a and (b or c)", "(a or b) and (b or c)", "not (a or b) and c", "not (a and b) or c", "a and b and c", "a or b or c",
	"not a or not b", "not (not a and not b)", "(a and b) == (b and a)", "a == b and b == c", "a ~= b or b ~= c", "a and not b or not a and b", "(a or b) and not (a and b)",
	"a and b or a and c or b and c", "not (a or b or c)", "not (a and b and c)", "a and (b and c)", "(a and b) and c", "a or (b or c)", "(a or b) or c", "a and (b or c) and (a or c)",
	"not not a or b", "a and b ~= c", "a == nil and b or c", "(a or b) == (b or a)", "a and b or c and a", "not a == not b",
}

const TruthTemplate = [[
local Values = table.pack(nil, false, true, 0, "x")
local Functions = {
$Functions
}
local Out = {}
for _, Fn in Functions do
	for i = 1, Values.n do
		for j = 1, Values.n do
			for k = 1, Values.n do
				Out[#Out + 1] = Fn(Values[i], Values[j], Values[k])
			end
		end
	end
end
return Out
]]

const function TruthFunctions(): string
	const Lines: { string } = {}

	for _, Expression in TruthExpressions do
		table.insert(Lines, `function(a, b, c) return {Expression} end,`)
		table.insert(Lines, `function(a, b, c) if {Expression} then return 1 else return 0 end end,`)
		table.insert(Lines, `function(a, b, c) if not ({Expression}) then return 1 else return 0 end end,`)
		table.insert(Lines, `function(a, b, c) while {Expression} do return 1 end return 0 end,`)
		table.insert(Lines, `function(a, b, c) local r = {Expression} return r end,`)
		table.insert(Lines, `function(a, b, c) return if {Expression} then "y" else "n" end,`)
		table.insert(Lines, `function(a, b, c) local t = \{{Expression}, c\} return t[1], t[2] end,`)
	end

	return table.concat(Lines, "\n")
end

const Cases: { Types.Case } = {
	{
		Name = "logic/constant-conditions",
		Source = [[
			local Out = {}
			if true then Out[1] = "t" end
			if false then Out[2] = "f" end
			if nil then Out[3] = "n" end
			if 0 then Out[4] = "zero" end
			if "" then Out[5] = "empty" end
			if not nil then Out[6] = "not-nil" end
			if not 0 then Out[7] = "not-zero" end
			if 1 == 1 then Out[8] = "eq" end
			if 1 == 2 then Out[9] = "ne" end
			if "a" == "a" then Out[10] = "str" end
			if nil == false then Out[11] = "nilfalse" end
			if 1 < 2 then Out[12] = "lt" end
			if 2 < 1 then Out[13] = "gt" end
			if true and false then Out[14] = "andf" end
			if true or false then Out[15] = "ort" end
			if nil or 0 then Out[16] = "nilor0" end
			if false and error("unreached") then Out[17] = "x" end
			while false do Out[18] = "never" end
			repeat Out[19] = "once" until true
			Out[20] = true and 1 or 2
			Out[21] = false and 1 or 2
			Out[22] = nil or "default"
			Out[23] = 1 and nil
			Out[24] = if true then "a" else "b"
			Out[25] = if false then "a" else "b"
			Out[26] = if nil then "a" elseif 0 then "b" else "c"
			Out[27] = not true
			Out[28] = not not nil
			Out[29] = 1 and 2 and 3
			Out[30] = nil or false or 0
			if true then
				Out[31] = "block"
			else
				Out[31] = "other"
			end
			if false then
				Out[32] = "block"
			elseif nil then
				Out[32] = "elseif-nil"
			else
				Out[32] = "else"
			end
			for i = 1, 3 do
				if true then
					Out[33] = i
					break
				end
			end
			return Out
		]],
	},
	{
		Name = "logic/operand-kinds",
		Source = [[
			Global = nil
			GlobalSet = "g"
			local Up = false
			local UpSet = "u"
			local t = {f = 0, s = "field"}
			local function F() return nil end
			local function G() return "call" end
			local function Run(...)
				return Up or t.f, Up and t.f, Global or t.f, GlobalSet and t.s, F() or t.f, G() and t.s, (...) or "va", select(1, ...) and "x", t.missing or Global or Up or "end", UpSet and GlobalSet and t.s, Up or Global or F(), t.f and t.s or Up,
					Global and Global.x, t.missing and t.missing.x, (nil or G()):upper(), #(GlobalSet or ""), (Up or UpSet) .. "!", -(t.f or 1), not (Global or Up)
			end
			return Run(nil)
		]],
	},
	{
		Name = "logic/index-order-in-conditions",
		Source = [[
			local Log = {}
			local Data = setmetatable({}, {
				__index = function(_, key)
					Log[#Log + 1] = key
					return key == "yes" or key == "also"
				end,
			})
			local Out = {}
			Out[1] = Data.no and Data.yes
			Out[2] = Data.yes and Data.no
			Out[3] = Data.yes or Data.no
			Out[4] = Data.no or Data.also or Data.never
			Out[5] = Data.yes and Data.also and Data.last
			if Data.first and Data.second then Out[6] = "x" end
			if Data.yes or Data.third then Out[7] = "y" end
			if not Data.no and not Data.fourth then Out[8] = "z" end
			Out[9] = if Data.yes then Data.cond_true else Data.cond_false
			Out[10] = Log
			return Out
		]],
	},
	{
		Name = "logic/operators-in-arguments-and-constructors",
		Source = [[
			local function Pack(...) return select("#", ...), ... end
			local a, b, c = nil, false, 0
			local Out = {}
			Out[1] = {Pack(a and b, a or b, b and c, b or c, c and a, c or a)}
			Out[2] = {a and 1, b or 2, c and 3, not a, not c}
			Out[3] = {x = a or "dx", y = c and "dy", z = not b}
			Out[4] = {[a or "k1"] = 1, [b or "k2"] = 2, [c and "k3"] = 3}
			Out[5] = {Pack(a and b or c, (a or b) and c)}
			Out[6] = Pack(if a then 1 else 2, if c then 3 else 4)
			Out[7] = #{a or 1, b or 2, c or 3}
			Out[8] = select("#", a and b, nil)
			return Out
		]],
	},
	{
		Name = "logic/loop-conditions-with-logic",
		Source = [[
			local Out = {}
			local i, j = 0, 10
			while i < 5 and j > 5 do
				i += 1
				j -= 1
			end
			Out[1] = {i, j}
			local n = 0
			while not (n >= 3 or n < 0) do
				n += 1
			end
			Out[2] = n
			local Items = {1, 2, nil, 4}
			local k = 1
			while Items[k] or k < 3 do
				k += 1
			end
			Out[3] = k
			local x = 0
			repeat
				x += 3
				local done = x > 10 or x % 7 == 0
			until done
			Out[4] = x
			local count = 0
			for v = 1, 20 do
				if v % 2 == 0 and v % 3 == 0 or v == 5 then
					count += v
				end
			end
			Out[5] = count
			local steps = 0
			local a, b = 48, 18
			while b ~= 0 and steps < 100 do
				a, b = b, a % b
				steps += 1
			end
			Out[6] = {a, steps}
			return Out
		]],
	},
	{
		Name = "logic/closures-in-conditions",
		Source = [[
			local Log = {}
			local function Predicate(Name, Value)
				return function(...)
					Log[#Log + 1] = Name .. select("#", ...)
					return Value
				end
			end
			local P1, P2, P3 = Predicate("p1", true), Predicate("p2", false), Predicate("p3", nil)
			local Out = {}
			Out[1] = P1() and P2() or P3()
			Out[2] = P2(1) or P1(1, 2) and P3(1, 2, 3)
			Out[3] = (P3() or P2()) and P1()
			if P1(0) and (P2(0) or P1(0)) and not P3(0) then
				Out[4] = "all"
			end
			Out[5] = {P1(), P2(), P3()}
			Out[6] = Log
			return Out
		]],
	},
	{
		Name = "logic/short-circuit-side-effects",
		Source = [[
			local Log = {}
			local function Eval(Name, Value)
				Log[#Log + 1] = Name
				return Value
			end
			local Out = {}
			Out[1] = Eval("a1", false) and Eval("a2", true)
			Out[2] = Eval("b1", true) and Eval("b2", true)
			Out[3] = Eval("c1", nil) or Eval("c2", "c")
			Out[4] = Eval("d1", 0) or Eval("d2", 1)
			Out[5] = Eval("e1", 1) and Eval("e2", nil) or Eval("e3", "e")
			Out[6] = Eval("f1", false) or Eval("f2", false) or Eval("f3", "f")
			Out[7] = Eval("g1", true) and Eval("g2", true) and Eval("g3", "g")
			Out[8] = (Eval("h1", nil) or Eval("h2", false)) and Eval("h3", 1)
			Out[9] = not Eval("i1", nil) and Eval("i2", "i")
			Out[10] = Eval("j1", false) and Eval("j2", 1) or Eval("j3", 2) and Eval("j4", 3)
			if Eval("k1", true) and Eval("k2", false) or Eval("k3", true) then
				Out[11] = "if"
			end
			while Eval("l1", false) and Eval("l2", true) do
				Out[12] = "never"
			end
			repeat
				Out[13] = "once"
			until Eval("m1", true) or Eval("m2", false)
			local x = Eval("n1", 1) == 1 and Eval("n2", "yes") or Eval("n3", "no")
			Out[14] = x
			Out[15] = Log
			return Out
		]],
	},
	{
		Name = "logic/short-circuit-errors-avoided",
		Source = [[
			local Missing = nil
			local Tbl = {Inner = {Value = 5}}
			local Out = {}
			Out[1] = Missing and Missing.field
			Out[2] = Tbl and Tbl.Inner and Tbl.Inner.Value
			Out[3] = Tbl.Missing and Tbl.Missing.Value
			Out[4] = Missing == nil or Missing.field
			Out[5] = Missing ~= nil and Missing.field
			Out[6] = pcall(function() return Missing.field and 1 end)
			Out[7] = select(2, pcall(function() return Missing.field and 1 end))
			Out[8] = select(2, pcall(function() return Tbl.Missing.Value or 1 end))
			Out[9] = #Tbl == 0 and "empty" or "nonempty"
			Out[10] = (Tbl.Inner or {}).Value
			Out[11] = (Tbl.Nope or {}).Value
			Out[12] = Tbl.Nope and Tbl.Nope.x or Tbl.Inner.Value
			return Out
		]],
	},
	{
		Name = "logic/default-idioms",
		Source = [[
			local Config = {Speed = 0, Name = "", Flag = false}
			local function Get(Key, Default)
				return Config[Key] or Default
			end
			local Out = {Get("Speed", 10), Get("Name", "anon"), Get("Flag", true), Get("Other", "d"), Get("Other", nil), Get("Other", false)}
			local Counts = {}
			for _, Word in {"a", "b", "a", "c", "a", "b"} do
				Counts[Word] = (Counts[Word] or 0) + 1
			end
			Out[#Out + 1] = Counts
			local Cache = {}
			local Calls = 0
			local function Compute(n)
				local Hit = Cache[n]
				if Hit then
					return Hit
				end
				Calls += 1
				Cache[n] = n * n
				return Cache[n]
			end
			Out[#Out + 1] = {Compute(4), Compute(4), Compute(5), Calls}
			local value
			value = value or "first"
			value = value or "second"
			Out[#Out + 1] = value
			local n = nil
			n = n and n + 1 or 0
			n = n and n + 1 or 0
			Out[#Out + 1] = n
			local function Sign(x)
				return x > 0 and 1 or x < 0 and -1 or 0
			end
			Out[#Out + 1] = {Sign(5), Sign(-5), Sign(0)}
			local function Abs(x)
				return x < 0 and -x or x
			end
			Out[#Out + 1] = {Abs(-3), Abs(3), Abs(0)}
			return Out
		]],
	},
	{
		Name = "logic/ternary-pitfall",
		Source = [[
			local Out = {}
			for _, Cond in {true, false, nil} do
				for _, Yes in {"yes", false, nil, 0} do
					Out[#Out + 1] = Cond and Yes or "no"
					Out[#Out + 1] = if Cond then Yes else "no"
				end
			end
			return Out
		]],
	},
	{
		Name = "logic/multiple-results-truncation",
		Source = [[
			local function Many() return 1, 2, 3 end
			local function None() end
			local function Falsy() return false, "x" end
			local Out = {}
			Out[1] = {Many() and Many()}
			Out[2] = {None() or Many()}
			Out[3] = {Many() or None()}
			Out[4] = {Falsy() and Many()}
			Out[5] = {Falsy() or Many()}
			Out[6] = {(Many())}
			Out[7] = {true and Many()}
			Out[8] = {false or Many()}
			Out[9] = {Many(), Many()}
			Out[10] = {Many(), (Many())}
			Out[11] = {not Many()}
			Out[12] = select("#", Many() and Many())
			Out[13] = select("#", None() or None())
			Out[14] = {if Many() then Many() else None()}
			Out[15] = {(Many() and Many())}
			return Out
		]],
	},
	{
		Name = "logic/not-chain",
		Source = [[
			local Values = table.pack(nil, false, true, 0, 1, "", "a", {}, print, 0/0)
			local Out = {}
			for i = 1, Values.n do
				local v = Values[i]
				Out[#Out + 1] = not v
				Out[#Out + 1] = not not v
				Out[#Out + 1] = not not not v
				Out[#Out + 1] = (not v) == true
				Out[#Out + 1] = not (v == nil)
				Out[#Out + 1] = not (v ~= nil)
				Out[#Out + 1] = not (v == false)
				Out[#Out + 1] = not v == not v
				Out[#Out + 1] = not v and "f" or "t"
				Out[#Out + 1] = (not v) and (not v)
				Out[#Out + 1] = type(not v)
			end
			return Out
		]],
	},
	{
		Name = "logic/not-metatables",
		Source = [[
			local Log = {}
			local Obj = setmetatable({}, {
				__eq = function() Log[#Log + 1] = "eq" return false end,
				__lt = function() Log[#Log + 1] = "lt" return false end,
				__len = function() Log[#Log + 1] = "len" return 0 end,
				__call = function() Log[#Log + 1] = "call" return false end,
				__index = function() Log[#Log + 1] = "index" return false end,
				__unm = function() Log[#Log + 1] = "unm" return false end,
				__concat = function() Log[#Log + 1] = "concat" return false end,
			})
			local Out = {}
			Out[1] = not Obj
			Out[2] = not not Obj
			Out[3] = Obj and "yes"
			Out[4] = Obj or "no"
			Out[5] = not (Obj == Obj)
			Out[6] = not (Obj < Obj)
			Out[7] = not #Obj
			Out[8] = not Obj()
			Out[9] = not Obj.field
			Out[10] = not -Obj
			Out[11] = not (Obj .. "x")
			Out[12] = Log
			return Out
		]],
	},
	{
		Name = "logic/precedence",
		Arguments = { 1, 2, 3 },
		Source = [[
			local a, b, c = ...
			return a or b and c, (a or b) and c, a and b or c, a and (b or c), not a == b, not (a == b), a == b and c, a == (b and c), a < b and b < c, a < (b and c), a + b and c, a and b + c, a or b + c, #"abc" and a, not a and b or c, not (a and b) or c, a and b and c or nil, a or b or c and nil,
				1 and 2, nil and 2, false or nil, nil or false, 1 or error("unreached"), nil and error("unreached"), a == 1 or error("unreached"), a ~= 1 and error("unreached")
		]],
	},
	{
		Name = "logic/if-expression",
		Source = [[
			local Log = {}
			local function Eval(Name, Value)
				Log[#Log + 1] = Name
				return Value
			end
			local Out = {}
			Out[1] = if Eval("c1", true) then Eval("t1", "t") else Eval("f1", "f")
			Out[2] = if Eval("c2", false) then Eval("t2", "t") else Eval("f2", "f")
			Out[3] = if Eval("c3", nil) then 1 elseif Eval("c3b", 0) then 2 else 3
			Out[4] = if Eval("c4", false) then 1 elseif Eval("c4b", false) then 2 elseif Eval("c4c", "x") then 4 else 5
			Out[5] = if true then if false then 1 else 2 else 3
			Out[6] = if false then 1 else if true then 2 else 3
			Out[7] = (if Eval("c7", 1) then 10 else 20) + (if Eval("c7b", nil) then 1 else 2)
			Out[8] = {if Eval("c8", true) then "a" else "b", if Eval("c8b", false) then "a" else "b"}
			Out[9] = (if Eval("c9", true) then 1 else 2) == 1
			Out[10] = if Eval("c10", 1) < Eval("c10b", 2) then "less" else "notless"
			Out[11] = if Eval("c11", "x") == "x" then "eq" else "ne"
			Out[12] = if Eval("c12", nil) == nil then "isnil" else "notnil"
			Out[13] = #(if Eval("c13", true) then "abc" else "")
			Out[14] = if Eval("c14", true) then nil else 1
			Out[15] = Log
			local function Pick(x)
				return if x > 0 then "pos" elseif x < 0 then "neg" else "zero"
			end
			Out[16] = {Pick(1), Pick(-1), Pick(0), Pick(0/0)}
			local n = 5
			local m = if n > 3 then n * 2 else n / 2
			Out[17] = m
			return Out
		]],
	},
	{
		Name = "logic/elseif-chains",
		Source = [[
			local function Classify(x)
				if x == nil then
					return "nil"
				elseif x == false then
					return "false"
				elseif x == true then
					return "true"
				elseif x == 0 then
					return "zero"
				elseif x == "" then
					return "empty"
				elseif type(x) == "number" and x < 0 then
					return "negative"
				elseif type(x) == "number" and x > 100 then
					return "big"
				elseif type(x) == "number" then
					return "number"
				elseif type(x) == "string" and #x > 3 then
					return "longstring"
				elseif type(x) == "string" then
					return "string"
				elseif type(x) == "table" then
					return "table"
				else
					return "other"
				end
			end
			local Out = {}
			for _, v in {false, true, 0, "", -5, 500, 7, "abcd", "ab", {}, print} do
				Out[#Out + 1] = Classify(v)
			end
			Out[#Out + 1] = Classify(nil)
			Out[#Out + 1] = Classify(0/0)
			return Out
		]],
	},
	{
		Name = "logic/assignment-swap",
		Arguments = { 1, 2, 3 },
		Source = [[
			local a, b, c = ...
			a, b = b, a
			local r = {a, b}
			a, b, c = c, a, b
			r[3] = a
			r[4] = b
			r[5] = c
			local t = {10, 20, 30}
			t[1], t[3] = t[3], t[1]
			r[6] = t
			local i = 1
			i, t[i] = i + 1, 99
			r[7] = {i, t[1], t[2]}
			local x, y = 1
			r[8] = {x, y}
			local p, q = 1, 2, 3
			r[9] = {p, q}
			local function F() return 7, 8, 9 end
			local u, v, w, z = F()
			r[10] = {u, v, w, z}
			local u2, v2 = F(), 100
			r[11] = {u2, v2}
			local u3, v3, w3 = 0, F()
			r[12] = {u3, v3, w3}
			local d, d2 = 1, 2
			d, d2 = d2, d
			r[13] = {d, d2}
			local m, n = 1, 2
			m, n = n, m + n
			m, n = n, m + n
			r[14] = {m, n}
			return r
		]],
	},
	{
		Name = "logic/assignment-evaluation-order",
		Source = [[
			local Log = {}
			local function Eval(Name, Value)
				Log[#Log + 1] = Name
				return Value
			end
			local t = {}
			t[Eval("k1", 1)], t[Eval("k2", 2)], t[Eval("k3", 3)] = Eval("v1", "a"), Eval("v2", "b"), Eval("v3", "c")
			local Out = {t, Log}
			local Order = {}
			local Proxy = setmetatable({}, {
				__newindex = function(_, key, value)
					Order[#Order + 1] = `{key}={value}`
				end,
			})
			Proxy.a, Proxy.b, Proxy.c = 1, 2, 3
			Out[3] = Order
			local a, b = 1, 2
			a, b = b, a
			Out[4] = {a, b}
			local T = {1, 2, 3}
			local idx = 1
			idx, T[idx] = 2, "changed"
			Out[5] = {idx, T}
			local T2 = {1, 2, 3}
			local j = 1
			T2[j], j = "set", 3
			Out[6] = {j, T2}
			local R = {}
			R.x, R.y, R.z = 1, 2
			Out[7] = R
			local S = {}
			S.x, S.x = 1, 2
			Out[8] = S
			local g1, g2 = Eval("g1", 1), Eval("g2", 2)
			Out[9] = {g1, g2, Log}
			return Out
		]],
	},
	{
		Name = "logic/assignment-globals-and-upvalues",
		Source = [[
			Counter = 0
			local Up1, Up2 = 1, 2
			local function Swap()
				Up1, Up2 = Up2, Up1
				Counter, Other = Counter + 1, Up1
			end
			Swap()
			Swap()
			Swap()
			local Out = {Up1, Up2, Counter, Other}
			A, B, C = 1, 2
			Out[5] = {A, B, C}
			A, B = B, A
			Out[6] = {A, B}
			local t = {}
			t.x, A, Up1 = 5, 6, 7
			Out[7] = {t.x, A, Up1}
			return Out
		]],
	},
	{
		Name = "logic/conditions-with-calls",
		Source = [[
			local Log = {}
			local function Check(Name, Result)
				return function(...)
					Log[#Log + 1] = Name
					return Result
				end
			end
			local T, F = Check("T", true), Check("F", false)
			local Out = {}
			if T() and F() or T() then Out[1] = "a" end
			if F() or F() or T() then Out[2] = "b" end
			if not F() and not F() then Out[3] = "c" end
			if (T() or F()) and (F() or T()) then Out[4] = "d" end
			Out[5] = T() and F() and T()
			Out[6] = F() or T() and F()
			while F() or F() do Out[7] = "never" end
			local n = 0
			repeat n += 1 until T() and n > 2
			Out[8] = n
			Out[9] = Log
			return Out
		]],
	},
	{
		Name = "logic/boolean-materialization",
		Arguments = { 1, 2 },
		Source = [[
			local a, b = ...
			local Out = {}
			Out[1] = a < b
			Out[2] = a > b
			Out[3] = a == 1
			Out[4] = a ~= 1
			Out[5] = a == nil
			Out[6] = a ~= nil
			Out[7] = not a
			Out[8] = a and b
			Out[9] = not (a and b)
			Out[10] = a < b and b < 3
			Out[11] = a < b or error("x")
			Out[12] = (a < b) and (b < a)
			Out[13] = (a < b) == (b > a)
			Out[14] = a == 1 and b == 2
			Out[15] = a == 1 or b == 3
			Out[16] = not (a == 1 or b == 3)
			Out[17] = a ~= 1 or b ~= 2
			Out[18] = {a < b, a == b, a > b, a <= b, a >= b, a ~= b}
			local function Flag() return a < b end
			Out[19] = Flag()
			Out[20] = Flag() and Flag()
			Out[21] = #{Flag(), not Flag(), Flag() and nil}
			return Out
		]],
	},
}

table.insert(Cases, {
	Name = "logic/and-or-register-sweep",
	Source = (string.gsub(RegisterTemplate, "%$(%w+)", { Prologue = Prologue, Functions = RegisterFunctions })),
})
table.insert(Cases, {
	Name = "logic/and-or-constant-sweep",
	Source = (string.gsub(ConstantTemplate, "%$(%w+)", { Prologue = Prologue, Functions = ConstantFunctions })),
})

table.insert(Cases, {
	Name = "logic/truth-tables",
	Source = (string.gsub(TruthTemplate, "%$(%w+)", { Functions = TruthFunctions() })),
})

return Cases
