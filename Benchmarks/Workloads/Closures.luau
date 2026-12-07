--!optimize 2
--!strict

--[[
	Closure workloads: upvalue access, closure creation and closing, shared state, currying, memoization, and callbacks.
]]

const Workloads = {
	{
		Name = "closures/upvalue-read",
		Iterations = 20000,
		Source = [=[
			local Base = 10
			local Scale = 3
			local function Compute(x)
				return x * Scale + Base
			end
			Base = 12
			return function(N)
				local Sum = 0
				for Index = 1, N do
					Sum += Compute(Index) % 1000
				end
				return Sum
			end
		]=],
	},
	{
		Name = "closures/upvalue-write-counter",
		Iterations = 26000,
		Source = [=[
			local Count = 0
			local function Increment()
				Count += 1
				return Count
			end
			return function(N)
				local Last = 0
				for Index = 1, N do
					Last = Increment()
				end
				return Last + Count
			end
		]=],
	},
	{
		Name = "closures/shared-upvalues",
		Iterations = 10000,
		Source = [=[
			local function MakePair()
				local Value = 0
				local function Add(x)
					Value += x
					return Value
				end
				local function Read()
					return Value
				end
				return Add, Read
			end
			local Add, Read = MakePair()
			return function(N)
				local Sum = 0
				for Index = 1, N do
					Add(Index % 7)
					Sum += Read() % 11
				end
				return Sum
			end
		]=],
	},
	{
		Name = "closures/create-in-loop",
		Iterations = 15000,
		Source = [=[
			return function(N)
				local Sum = 0
				for Index = 1, N do
					local Offset = Index * 2
					local Adder = function(x)
						return x + Offset
					end
					Sum += Adder(Index) % 100
				end
				return Sum
			end
		]=],
	},
	{
		Name = "closures/create-and-collect",
		Iterations = 800,
		Source = [=[
			return function(N)
				local Sum = 0
				for Round = 1, N do
					local Functions = {}
					for Index = 1, 20 do
						Functions[Index] = function()
							return Index * Round
						end
					end
					for Index = 1, 20 do
						Sum += Functions[Index]()
					end
				end
				return Sum
			end
		]=],
	},
	{
		Name = "closures/dupclosure-no-captures",
		Iterations = 8000,
		Source = [=[
			return function(N)
				local Sum = 0
				for Index = 1, N do
					local Double = function(x)
						return x * 2
					end
					local Negate = function(x)
						return -x
					end
					Sum += Double(Index) + Negate(Index % 5)
				end
				return Sum
			end
		]=],
	},
	{
		Name = "closures/currying",
		Iterations = 6000,
		Source = [=[
			local function Curry3(f)
				return function(a)
					return function(b)
						return function(c)
							return f(a, b, c)
						end
					end
				end
			end
			local function Volume(a, b, c)
				return a * b * c
			end
			local CurriedVolume = Curry3(Volume)
			return function(N)
				local Sum = 0
				for Index = 1, N do
					Sum += CurriedVolume(Index % 5 + 1)(2)(Index % 3 + 1)
				end
				return Sum
			end
		]=],
	},
	{
		Name = "closures/compose-pipeline",
		Iterations = 4500,
		Source = [=[
			local function Compose(...)
				local Functions = { ... }
				local Count = #Functions
				return function(Value)
					for Index = 1, Count do
						Value = Functions[Index](Value)
					end
					return Value
				end
			end
			local Pipeline = Compose(function(x)
				return x + 1
			end, function(x)
				return x * 3
			end, function(x)
				return x % 1009
			end, function(x)
				return x - 2
			end)
			return function(N)
				local Sum = 0
				for Index = 1, N do
					Sum += Pipeline(Index)
				end
				return Sum
			end
		]=],
	},
	{
		Name = "closures/memoize",
		Iterations = 18000,
		Source = [=[
			local function Memoize(f)
				local Cache = {}
				return function(x)
					local Cached = Cache[x]
					if Cached == nil then
						Cached = f(x)
						Cache[x] = Cached
					end
					return Cached
				end
			end
			local Slow = Memoize(function(x)
				local Result = 0
				for Index = 1, 10 do
					Result += x * Index % 7
				end
				return Result
			end)
			return function(N)
				local Sum = 0
				for Index = 1, N do
					Sum += Slow(Index % 50)
				end
				return Sum
			end
		]=],
	},
	{
		Name = "closures/memoized-fibonacci",
		Iterations = 400,
		Source = [=[
			return function(N)
				local Total = 0
				for Round = 1, N do
					local Cache = {}
					local Fib
					Fib = function(n)
						if n < 2 then
							return n
						end
						local Cached = Cache[n]
						if Cached then
							return Cached
						end
						local Value = Fib(n - 1) + Fib(n - 2)
						Cache[n] = Value
						return Value
					end
					Total += Fib(30 + Round % 5)
				end
				return Total
			end
		]=],
	},
	{
		Name = "closures/nested-upvalue-chain",
		Iterations = 12000,
		Source = [=[
			local function Outer()
				local A = 1
				return function()
					local B = 2
					return function()
						local C = 3
						return function()
							A += 1
							B += A
							C += B % 5
							return A + B + C
						end
					end
				end
			end
			local Innermost = Outer()()()
			return function(N)
				local Sum = 0
				for Index = 1, N do
					Sum = (Sum + Innermost()) % 1000003
				end
				return Sum
			end
		]=],
	},
	{
		Name = "closures/counter-factory",
		Iterations = 6000,
		Source = [=[
			local function NewCounter(Start, Step)
				local Value = Start
				return function()
					Value += Step
					return Value
				end
			end
			return function(N)
				local Sum = 0
				for Index = 1, N do
					local Counter = NewCounter(Index, 2)
					Counter()
					Counter()
					Sum += Counter()
				end
				return Sum
			end
		]=],
	},
	{
		Name = "closures/iterator-factory",
		Iterations = 6000,
		Source = [=[
			local function Chunks(Array, Size)
				local Position = 1
				return function()
					if Position > #Array then
						return nil
					end
					local Total = 0
					for Index = Position, math.min(Position + Size - 1, #Array) do
						Total += Array[Index]
					end
					Position += Size
					return Total
				end
			end
			local Data = {}
			for Index = 1, 40 do
				Data[Index] = Index
			end
			return function(N)
				local Sum = 0
				for Round = 1, N // 10 do
					for Total in Chunks(Data, 5) do
						Sum += Total + Round
					end
				end
				return Sum
			end
		]=],
	},
	{
		Name = "closures/event-callbacks",
		Iterations = 2000,
		Source = [=[
			local Listeners = {}
			local Received = 0
			for Index = 1, 8 do
				Listeners[Index] = function(Value)
					Received += Value * Index
				end
			end
			local function Emit(Value)
				for Index = 1, #Listeners do
					Listeners[Index](Value)
				end
			end
			return function(N)
				Received = 0
				for Index = 1, N do
					Emit(Index % 13)
				end
				return Received
			end
		]=],
	},
	{
		Name = "closures/closure-based-objects",
		Iterations = 5000,
		Source = [=[
			local function NewAccount(Balance)
				local self = {}
				function self.Deposit(Amount)
					Balance += Amount
				end
				function self.Withdraw(Amount)
					if Amount > Balance then
						return false
					end
					Balance -= Amount
					return true
				end
				function self.Balance()
					return Balance
				end
				return self
			end
			return function(N)
				local Sum = 0
				for Index = 1, N do
					local Account = NewAccount(100)
					Account.Deposit(Index)
					if Account.Withdraw(150) then
						Sum += 1
					end
					Sum += Account.Balance()
				end
				return Sum
			end
		]=],
	},
	{
		Name = "closures/capture-in-while-and-break",
		Iterations = 2000,
		Source = [=[
			return function(N)
				local Sum = 0
				for Round = 1, N do
					local Collected = {}
					local Index = 0
					while true do
						Index += 1
						local Local = Index * Round
						Collected[Index] = function()
							return Local + Index
						end
						if Index >= 6 then
							break
						end
					end
					repeat
						local Last = Index
						Collected[#Collected + 1] = function()
							return Last
						end
						Index -= 1
					until Index <= 4
					for _, Fn in Collected do
						Sum += Fn() % 17
					end
				end
				return Sum
			end
		]=],
	},
	{
		Name = "closures/vararg-closures",
		Iterations = 2500,
		Source = [=[
			local function Bind(f, ...)
				local Bound = { ... }
				local Count = select("#", ...)
				return function(...)
					local Args = { table.unpack(Bound, 1, Count) }
					for Index = 1, select("#", ...) do
						Args[Count + Index] = select(Index, ...)
					end
					return f(table.unpack(Args, 1, Count + select("#", ...)))
				end
			end
			local function Sum4(a, b, c, d)
				return a + b * 2 + c * 3 + d * 4
			end
			return function(N)
				local Sum = 0
				for Index = 1, N do
					local Partial = Bind(Sum4, Index, 2)
					Sum += Partial(3, 4)
				end
				return Sum
			end
		]=],
	},
	{
		Name = "closures/state-machine",
		Iterations = 18000,
		Source = [=[
			local State
			local Visits = 0
			local function Idle(Event)
				Visits += 1
				if Event % 3 == 0 then
					State = Idle
					return 1
				end
				State = nil
				return 2
			end
			local function Running(Event)
				Visits += 2
				return Event % 4
			end
			local Transitions = { Idle, Running }
			return function(N)
				Visits = 0
				State = nil
				local Sum = 0
				for Index = 1, N do
					State = State or Transitions[Index % 2 + 1]
					Sum += State(Index)
				end
				return Sum + Visits
			end
		]=],
	},
}

return Workloads
