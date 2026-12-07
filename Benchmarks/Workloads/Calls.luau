--!optimize 2
--!strict

--[[
	Call-heavy workloads: recursion, tail calls, varargs, multiple returns, protected calls, method dispatch, and higher-order functions.
]]

const Workloads = {
	{
		Name = "calls/fib",
		Iterations = 20,
		Source = [=[
			local function Fib(n)
				if n < 2 then
					return n
				end
				return Fib(n - 1) + Fib(n - 2)
			end
			return function(N)
				return Fib(N)
			end
		]=],
	},
	{
		Name = "calls/ackermann",
		Iterations = 32,
		Source = [=[
			local function Ack(m, n)
				if m == 0 then
					return n + 1
				end
				if n == 0 then
					return Ack(m - 1, 1)
				end
				return Ack(m - 1, Ack(m, n - 1))
			end
			return function(N)
				local Total = 0
				for Index = 1, N do
					Total += Ack(2, 3) + Ack(3, 2) + Index
				end
				return Total
			end
		]=],
	},
	{
		Name = "calls/tak",
		Iterations = 16,
		Source = [=[
			local function Tak(x, y, z)
				if y >= x then
					return z
				end
				return Tak(Tak(x - 1, y, z), Tak(y - 1, z, x), Tak(z - 1, x, y))
			end
			return function(N)
				return Tak(N, N * 2 // 3, N // 3)
			end
		]=],
	},
	{
		Name = "calls/tail-position-deep",
		Iterations = 12,
		Source = [=[
			local function Loop(n, acc)
				if n == 0 then
					return acc
				end
				return Loop(n - 1, acc + n % 7)
			end
			return function(N)
				local Total = 0
				for Round = 1, N do
					Total += Loop(2000 + Round, 0)
				end
				return Total
			end
		]=],
	},
	{
		Name = "calls/tail-position-mutual",
		Iterations = 16,
		Source = [=[
			local IsOdd
			local function IsEven(n)
				if n == 0 then
					return true
				end
				return IsOdd(n - 1)
			end
			function IsOdd(n)
				if n == 0 then
					return false
				end
				return IsEven(n - 1)
			end
			return function(N)
				local Count = 0
				for Index = 1, N do
					if IsEven(1000 + Index) then
						Count += Index
					end
				end
				return Count
			end
		]=],
	},
	{
		Name = "calls/non-tail-depth",
		Iterations = 60,
		Source = [=[
			local function SumTo(n)
				if n == 0 then
					return 0
				end
				return n + SumTo(n - 1)
			end
			return function(N)
				local Total = 0
				for Index = 1, N do
					Total += SumTo(400 + Index)
				end
				return Total
			end
		]=],
	},
	{
		Name = "calls/vararg-forward",
		Iterations = 4000,
		Source = [=[
			local function Count(...)
				return select("#", ...)
			end
			local function Forward(...)
				return Count(...)
			end
			local function ForwardTwice(...)
				return Forward(...)
			end
			return function(N)
				local Total = 0
				for Index = 1, N do
					Total += Forward(Index) + ForwardTwice(Index, Index) + ForwardTwice(1, 2, 3, 4, 5) + ForwardTwice()
				end
				return Total
			end
		]=],
	},
	{
		Name = "calls/vararg-select-loop",
		Iterations = 1500,
		Source = [=[
			local function SumAll(...)
				local Total = 0
				for Index = 1, select("#", ...) do
					Total += select(Index, ...)
				end
				return Total
			end
			return function(N)
				local Total = 0
				for Index = 1, N do
					Total += SumAll(Index, 2, 3, 4, 5, 6, 7, 8)
				end
				return Total
			end
		]=],
	},
	{
		Name = "calls/vararg-pack-unpack",
		Iterations = 3000,
		Source = [=[
			local function Pack(...)
				local Values = { ... }
				return #Values, Values[1], Values[#Values]
			end
			local function PackN(...)
				local Values = table.pack(...)
				return Values.n
			end
			local function Reverse(...)
				local Values = { ... }
				local Count = #Values
				for Index = 1, Count // 2 do
					Values[Index], Values[Count + 1 - Index] = Values[Count + 1 - Index], Values[Index]
				end
				return table.unpack(Values)
			end
			return function(N)
				local Total = 0
				for Index = 1, N do
					local Count, First, Last = Pack(Index, 2, 3, 4)
					Total += Count + First + Last + PackN(Index, nil, nil)
					local A, B, C = Reverse(1, 2, Index)
					Total += A * 3 + B + C
				end
				return Total
			end
		]=],
	},
	{
		Name = "calls/many-args",
		Iterations = 4000,
		Source = [=[
			local function Eight(a, b, c, d, e, f, g, h)
				return a + b * 2 + c * 3 + d * 4 + e * 5 + f * 6 + g * 7 + h * 8
			end
			local function Twelve(a, b, c, d, e, f, g, h, i, j, k, l)
				return a + b + c + d + e + f + g + h + i + j + k + l
			end
			local function Missing(a, b, c, d)
				return (a or 0) + (b or 0) + (c or 0) + (d or 0)
			end
			return function(N)
				local Total = 0
				for Index = 1, N do
					Total += Eight(Index, 1, 2, 3, 4, 5, 6, 7)
					Total += Twelve(Index, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11)
					Total += Missing(Index) + Missing(Index, 1, 2, 3, 4, 5)
				end
				return Total
			end
		]=],
	},
	{
		Name = "calls/multiple-returns",
		Iterations = 4000,
		Source = [=[
			local function Swap(a, b)
				return b, a
			end
			local function Triple(a)
				return a, a + 1, a + 2
			end
			local function PassThrough(a)
				return Triple(a)
			end
			local function Ten()
				return 1, 2, 3, 4, 5, 6, 7, 8, 9, 10
			end
			local function None()
			end
			return function(N)
				local Total = 0
				for Index = 1, N do
					local A, B = Swap(Index, 5)
					local C, D, E = PassThrough(A)
					local F, G, H, I, J, K, L, M, O, P = Ten()
					Total += A * B + C + D * 2 + E * 3 + F + G + H + I + J + K + L + M + O + P
					local Value = None()
					if Value == nil then
						Total += 1
					end
					Total += select("#", Ten()) + select("#", None())
				end
				return Total
			end
		]=],
	},
	{
		Name = "calls/pcall-success",
		Iterations = 10000,
		Source = [=[
			local function Work(x, y)
				return x + y, x * y
			end
			return function(N)
				local Total = 0
				for Index = 1, N do
					local Ok, Sum, Product = pcall(Work, Index, 3)
					if Ok then
						Total += Sum + Product
					end
					local Ok2, Value = pcall(function()
						return Index
					end)
					Total += Value
				end
				return Total
			end
		]=],
	},
	{
		Name = "calls/pcall-error",
		Iterations = 3000,
		Source = [=[
			local function FailTable(x)
				error({ Code = x })
			end
			local function FailString()
				error("failure", 0)
			end
			local function FailBoolean()
				error(false)
			end
			return function(N)
				local Total = 0
				for Index = 1, N do
					local _, Err = pcall(FailTable, Index)
					Total += Err.Code
					local _, Message = pcall(FailString)
					if string.find(Message, "failure", 1, true) then
						Total += 7
					end
					local _, Flag = pcall(FailBoolean)
					if Flag == false then
						Total += 1
					end
				end
				return Total
			end
		]=],
	},
	{
		Name = "calls/pcall-error-number",
		Iterations = 4000,
		Source = [=[
			local function FailNumber(x)
				error(x * 2, 0)
			end
			return function(N)
				local Total = 0
				for Index = 1, N do
					local _, Number = pcall(FailNumber, Index)
					if type(Number) == "number" then
						Total += Number
					else
						Total += 1
					end
				end
				return Total
			end
		]=],
	},
	{
		Name = "calls/pcall-nested-xpcall",
		Iterations = 1500,
		Source = [=[
			local function Handler(Err)
				return Err.Code * 2
			end
			local function Thrower(x)
				error({ Code = x })
			end
			local function Middle(x)
				local Ok, Err = pcall(Thrower, x)
				if not Ok then
					error({ Code = Err.Code + 1 })
				end
			end
			return function(N)
				local Total = 0
				for Index = 1, N do
					local Ok, Result = xpcall(Middle, Handler, Index)
					Total += Result
					local Ok2, Result2 = xpcall(function(a, b)
						return a + b
					end, Handler, Index, 1)
					Total += Result2
				end
				return Total
			end
		]=],
	},
	{
		Name = "calls/runtime-error-pcall",
		Iterations = 1500,
		Source = [=[
			local Holder = {}
			local function BadIndex()
				return Holder.Missing.Field
			end
			local function BadArithmetic(x)
				return x + {}
			end
			local function BadCall()
				local Value = 5
				return Value()
			end
			return function(N)
				local Total = 0
				for Index = 1, N do
					local Ok1 = pcall(BadIndex)
					local Ok2 = pcall(BadArithmetic, Index)
					local Ok3 = pcall(BadCall)
					if not Ok1 and not Ok2 and not Ok3 then
						Total += Index
					end
				end
				return Total
			end
		]=],
	},
	{
		Name = "calls/method-chain",
		Iterations = 3000,
		Source = [=[
			local Builder = {}
			Builder.__index = Builder
			function Builder.new()
				return setmetatable({ Total = 0, Count = 0 }, Builder)
			end
			function Builder:Add(x)
				self.Total += x
				self.Count += 1
				return self
			end
			function Builder:Mul(x)
				self.Total *= x
				return self
			end
			function Builder:Mod(x)
				self.Total %= x
				return self
			end
			function Builder:Result()
				return self.Total + self.Count
			end
			return function(N)
				local Total = 0
				for Index = 1, N do
					Total += Builder.new():Add(Index):Mul(3):Add(7):Mod(1000):Add(Index):Result()
				end
				return Total
			end
		]=],
	},
	{
		Name = "calls/higher-order",
		Iterations = 120,
		Source = [=[
			local function Map(Array, Fn)
				local Out = table.create(#Array)
				for Index = 1, #Array do
					Out[Index] = Fn(Array[Index])
				end
				return Out
			end
			local function Filter(Array, Predicate)
				local Out = {}
				for Index = 1, #Array do
					local Value = Array[Index]
					if Predicate(Value) then
						Out[#Out + 1] = Value
					end
				end
				return Out
			end
			local function Reduce(Array, Fn, Initial)
				local Accumulator = Initial
				for Index = 1, #Array do
					Accumulator = Fn(Accumulator, Array[Index])
				end
				return Accumulator
			end
			local Source = {}
			for Index = 1, 50 do
				Source[Index] = Index
			end
			return function(N)
				local Total = 0
				for Round = 1, N do
					local Squares = Map(Source, function(x)
						return x * x + Round
					end)
					local Evens = Filter(Squares, function(x)
						return x % 2 == 0
					end)
					Total += Reduce(Evens, function(a, b)
						return a + b
					end, 0) % 100003
				end
				return Total
			end
		]=],
	},
	{
		Name = "calls/function-table-dispatch",
		Iterations = 5000,
		Source = [=[
			local Handlers = {
				function(x) return x + 1 end,
				function(x) return x * 2 end,
				function(x) return x - 3 end,
				function(x) return x // 2 end,
			}
			local Named = {
				Inc = function(x) return x + 1 end,
				Dbl = function(x) return x * 2 end,
			}
			return function(N)
				local Value = 0
				for Index = 1, N do
					Value = Handlers[Index % 4 + 1](Value + Index) % 100003
					Value = Named.Inc(Value) + Named.Dbl(Value)
				end
				return Value
			end
		]=],
	},
	{
		Name = "calls/recursive-closure-upvalue",
		Iterations = 18,
		Source = [=[
			local Fib
			Fib = function(n)
				if n < 2 then
					return n
				end
				return Fib(n - 1) + Fib(n - 2)
			end
			local function Collatz(n)
				local Steps = 0
				while n ~= 1 do
					if n % 2 == 0 then
						n //= 2
					else
						n = 3 * n + 1
					end
					Steps += 1
				end
				return Steps
			end
			return function(N)
				local Total = Fib(N)
				for Index = 1, 200 do
					Total += Collatz(Index)
				end
				return Total
			end
		]=],
	},
	{
		Name = "calls/builtin-via-register",
		Iterations = 10000,
		Source = [=[
			local Max = math.max
			local Abs = math.abs
			local Byte = string.byte
			local Insert = table.insert
			return function(N)
				local Total = 0
				local Scratch = {}
				for Index = 1, N do
					Total += Max(Index, 10) + Abs(-Index) + Byte("a", 1)
					Insert(Scratch, Index)
				end
				return Total + #Scratch
			end
		]=],
	},
	{
		Name = "calls/string-method-calls",
		Iterations = 10000,
		Source = [=[
			local Text = "The quick brown fox"
			return function(N)
				local Total = 0
				for Index = 1, N do
					Total += Text:len() + Text:byte(Index % 10 + 1) + #Text:sub(2, Index % 5 + 2) + #Text:upper()
				end
				return Total
			end
		]=],
	},
}

return Workloads
