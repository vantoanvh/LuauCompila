--!optimize 2
--!strict

--[[
	Metatable workloads: __index chains, __newindex, __call, operator metamethods, OOP classes with inheritance, and proxies.
]]

const Workloads = {
	{
		Name = "metatables/index-table",
		Iterations = 30000,
		Source = [=[
			local Base = { Speed = 3, Name = "base" }
			local Object = setmetatable({ Own = 1 }, { __index = Base })
			return function(N)
				local Sum = 0
				for Index = 1, N do
					Sum += Object.Own + Object.Speed + #Object.Name
				end
				return Sum
			end
		]=],
	},
	{
		Name = "metatables/index-chain-deep",
		Iterations = 18000,
		Source = [=[
			local Level1 = { Value1 = 1 }
			local Level2 = setmetatable({ Value2 = 2 }, { __index = Level1 })
			local Level3 = setmetatable({ Value3 = 3 }, { __index = Level2 })
			local Level4 = setmetatable({ Value4 = 4 }, { __index = Level3 })
			local Object = setmetatable({}, { __index = Level4 })
			return function(N)
				local Sum = 0
				for Index = 1, N do
					Sum += Object.Value1 + Object.Value2 + Object.Value3 + Object.Value4
					if Object.Missing == nil then
						Sum += 1
					end
				end
				return Sum
			end
		]=],
	},
	{
		Name = "metatables/index-function",
		Iterations = 8000,
		Source = [=[
			local Computed = setmetatable({}, {
				__index = function(Table, Key)
					return #Key * 2
				end,
			})
			local Numeric = setmetatable({}, {
				__index = function(Table, Key)
					return Key * Key
				end,
			})
			return function(N)
				local Sum = 0
				for Index = 1, N do
					Sum += Computed.alpha + Computed.be + Numeric[Index % 100]
				end
				return Sum
			end
		]=],
	},
	{
		Name = "metatables/newindex-function",
		Iterations = 60000,
		Source = [=[
			local Writes = 0
			local Store = {}
			local Tracked = setmetatable({}, {
				__newindex = function(Table, Key, Value)
					Writes += 1
					rawset(Table, Key, Value)
				end,
			})
			return function(N)
				Writes = 0
				for Index = 1, N do
					Tracked[Index % 50 + 1000] = Index
				end
				return Writes + Tracked[1000]
			end
		]=],
	},
	{
		Name = "metatables/newindex-table-redirect",
		Iterations = 20000,
		Source = [=[
			local Backing = {}
			local Facade = setmetatable({}, { __newindex = Backing, __index = Backing })
			return function(N)
				local Sum = 0
				for Index = 1, N do
					Facade.Slot = Index
					Facade[Index % 10 + 1] = Index
					Sum += Facade.Slot + Facade[Index % 10 + 1]
				end
				return Sum + #Backing + (if rawget(Facade, "Slot") == nil then 1 else 0)
			end
		]=],
	},
	{
		Name = "metatables/call-metamethod",
		Iterations = 20000,
		Source = [=[
			local Adder = setmetatable({ Offset = 5 }, {
				__call = function(self, a, b)
					return a + b + self.Offset
				end,
			})
			return function(N)
				local Sum = 0
				for Index = 1, N do
					Sum += Adder(Index, 2) % 100
				end
				return Sum
			end
		]=],
	},
	{
		Name = "metatables/arithmetic-metamethods",
		Iterations = 1000,
		Source = [=[
			local Vec = {}
			Vec.__index = Vec
			local function New(x, y)
				return setmetatable({ x = x, y = y }, Vec)
			end
			Vec.__add = function(a, b)
				return New(a.x + b.x, a.y + b.y)
			end
			Vec.__sub = function(a, b)
				return New(a.x - b.x, a.y - b.y)
			end
			Vec.__mul = function(a, b)
				if type(b) == "number" then
					return New(a.x * b, a.y * b)
				end
				return a.x * b.x + a.y * b.y
			end
			Vec.__div = function(a, b)
				return New(a.x / b, a.y / b)
			end
			Vec.__unm = function(a)
				return New(-a.x, -a.y)
			end
			Vec.__idiv = function(a, b)
				return New(a.x // b, a.y // b)
			end
			Vec.__mod = function(a, b)
				return New(a.x % b, a.y % b)
			end
			Vec.__pow = function(a, b)
				return New(a.x ^ b, a.y ^ b)
			end
			return function(N)
				local Sum = 0
				for Index = 1, N do
					local A = New(Index, 2)
					local B = New(3, Index % 5)
					local C = (A + B) * 2 - (-B) / 2
					local D = (A // 2) + (A % 3) + B ^ 2
					Sum += C.x + C.y + D.x + D.y + A * B
				end
				return Sum
			end
		]=],
	},
	{
		Name = "metatables/comparison-metamethods",
		Iterations = 4000,
		Source = [=[
			local Version = {}
			Version.__eq = function(a, b)
				return a.Major == b.Major and a.Minor == b.Minor
			end
			Version.__lt = function(a, b)
				if a.Major ~= b.Major then
					return a.Major < b.Major
				end
				return a.Minor < b.Minor
			end
			Version.__le = function(a, b)
				return not (b < a)
			end
			local Versions = {}
			for Index = 1, 8 do
				Versions[Index] = setmetatable({ Major = Index // 3, Minor = Index % 3 }, Version)
			end
			return function(N)
				local Count = 0
				for Index = 1, N do
					local A = Versions[Index % 8 + 1]
					local B = Versions[Index * 3 % 8 + 1]
					if A == B then
						Count += 1
					end
					if A < B then
						Count += 2
					end
					if A <= B then
						Count += 4
					end
					if A > B then
						Count += 8
					end
					if A ~= B then
						Count += 16
					end
				end
				return Count
			end
		]=],
	},
	{
		Name = "metatables/concat-len-tostring",
		Iterations = 1600,
		Source = [=[
			local Text = {}
			Text.__concat = function(a, b)
				local Left = if type(a) == "table" then a.Value else a
				local Right = if type(b) == "table" then b.Value else b
				return Left .. Right
			end
			Text.__len = function(self)
				return #self.Value
			end
			Text.__tostring = function(self)
				return `<{self.Value}>`
			end
			local A = setmetatable({ Value = "left" }, Text)
			local B = setmetatable({ Value = "right!" }, Text)
			return function(N)
				local Sum = 0
				for Index = 1, N do
					Sum += #(A .. B) + #A + #B + #tostring(A) + #(A .. "x") + #("y" .. B)
				end
				return Sum
			end
		]=],
	},
	{
		Name = "metatables/oop-class-methods",
		Iterations = 15000,
		Source = [=[
			local Counter = {}
			Counter.__index = Counter
			function Counter.new(Start)
				return setmetatable({ Value = Start, Steps = 0 }, Counter)
			end
			function Counter:Increment(Amount)
				self.Value += Amount
				self.Steps += 1
			end
			function Counter:Get()
				return self.Value
			end
			function Counter:Reset()
				self.Value = 0
			end
			return function(N)
				local Instance = Counter.new(10)
				local Sum = 0
				for Index = 1, N do
					Instance:Increment(Index % 5)
					if Index % 100 == 0 then
						Sum += Instance:Get()
						Instance:Reset()
					end
				end
				return Sum + Instance.Steps
			end
		]=],
	},
	{
		Name = "metatables/oop-inheritance-super",
		Iterations = 2500,
		Source = [=[
			local Animal = {}
			Animal.__index = Animal
			function Animal.new(Name, Legs)
				return setmetatable({ Name = Name, Legs = Legs, Energy = 10 }, Animal)
			end
			function Animal:Speak()
				return #self.Name
			end
			function Animal:Eat(Amount)
				self.Energy += Amount
			end
			function Animal:Describe()
				return self.Legs * 10 + self:Speak()
			end
			local Dog = setmetatable({}, { __index = Animal })
			Dog.__index = Dog
			function Dog.new(Name)
				local self = Animal.new(Name, 4)
				self.Tricks = 0
				return setmetatable(self, Dog)
			end
			function Dog:Speak()
				return Animal.Speak(self) * 2 + 1
			end
			function Dog:Learn()
				self.Tricks += 1
				self:Eat(1)
			end
			local Puppy = setmetatable({}, { __index = Dog })
			Puppy.__index = Puppy
			function Puppy.new(Name)
				return setmetatable(Dog.new(Name), Puppy)
			end
			function Puppy:Speak()
				return Dog.Speak(self) + 100
			end
			return function(N)
				local Sum = 0
				for Index = 1, N do
					local Pet = if Index % 2 == 0 then Dog.new("rex") else Puppy.new("bit")
					Pet:Learn()
					Pet:Eat(Index % 3)
					Sum += Pet:Describe() + Pet.Energy + Pet.Tricks
				end
				return Sum
			end
		]=],
	},
	{
		Name = "metatables/object-allocation",
		Iterations = 8000,
		Source = [=[
			local Point = {}
			Point.__index = Point
			function Point.new(x, y)
				return setmetatable({ x = x, y = y }, Point)
			end
			function Point:Length2()
				return self.x * self.x + self.y * self.y
			end
			return function(N)
				local Sum = 0
				for Index = 1, N do
					Sum += Point.new(Index, 3):Length2() % 1009
				end
				return Sum
			end
		]=],
	},
	{
		Name = "metatables/proxy-logging",
		Iterations = 12000,
		Source = [=[
			local Reads = 0
			local Writes = 0
			local function Wrap(Target)
				return setmetatable({}, {
					__index = function(_, Key)
						Reads += 1
						return Target[Key]
					end,
					__newindex = function(_, Key, Value)
						Writes += 1
						Target[Key] = Value
					end,
					__len = function()
						return #Target
					end,
				})
			end
			return function(N)
				Reads = 0
				Writes = 0
				local Proxy = Wrap({ Health = 100 })
				for Index = 1, N do
					Proxy.Health = Proxy.Health + Index % 3
				end
				return Proxy.Health + Reads * 7 + Writes
			end
		]=],
	},
	{
		Name = "metatables/read-only-proxy-errors",
		Iterations = 3000,
		Source = [=[
			local Frozen = setmetatable({}, {
				__index = { Value = 42 },
				__newindex = function()
					error({ Reason = "read-only" })
				end,
			})
			return function(N)
				local Sum = 0
				for Index = 1, N do
					local Ok, Err = pcall(function()
						Frozen.Value = Index
					end)
					if not Ok and Err.Reason == "read-only" then
						Sum += Frozen.Value
					end
				end
				return Sum
			end
		]=],
	},
	{
		Name = "metatables/iter-metamethod",
		Iterations = 1000,
		Source = [=[
			local Collection = setmetatable({ Items = { 5, 10, 15, 20, 25, 30, 35, 40 } }, {
				__iter = function(self)
					local Position = 0
					return function()
						Position += 1
						local Value = self.Items[Position]
						if Value then
							return Position, Value
						end
						return nil
					end
				end,
			})
			return function(N)
				local Sum = 0
				for Round = 1, N do
					for Index, Value in Collection do
						Sum += Value + Index + Round
					end
				end
				return Sum
			end
		]=],
	},
	{
		Name = "metatables/getmetatable-setmetatable",
		Iterations = 5000,
		Source = [=[
			local MetaA = { Tag = "a" }
			local MetaB = { Tag = "b" }
			local Locked = setmetatable({}, { __metatable = "locked" })
			return function(N)
				local Sum = 0
				local Object = {}
				for Index = 1, N do
					setmetatable(Object, if Index % 2 == 0 then MetaA else MetaB)
					Sum += #getmetatable(Object).Tag + #getmetatable(Locked)
					local Ok = pcall(setmetatable, Locked, MetaA)
					if not Ok then
						Sum += 1
					end
				end
				return Sum
			end
		]=],
	},
	{
		Name = "metatables/default-values-and-inheritance-function",
		Iterations = 6000,
		Source = [=[
			local Defaults = { Color = "red", Size = 10 }
			local function WithDefaults(Table)
				return setmetatable(Table, {
					__index = function(_, Key)
						return Defaults[Key]
					end,
				})
			end
			return function(N)
				local Sum = 0
				for Index = 1, N do
					local Widget = WithDefaults({ Size = Index % 7 })
					Sum += Widget.Size + #Widget.Color + (Widget.Missing or 3)
				end
				return Sum
			end
		]=],
	},
	{
		Name = "metatables/stack-class",
		Iterations = 5000,
		Source = [=[
			local Stack = {}
			Stack.__index = Stack
			Stack.__len = function(self)
				return self.Size
			end
			function Stack.new()
				return setmetatable({ Size = 0, Items = {} }, Stack)
			end
			function Stack:Push(Value)
				self.Size += 1
				self.Items[self.Size] = Value
			end
			function Stack:Pop()
				local Value = self.Items[self.Size]
				self.Items[self.Size] = nil
				self.Size -= 1
				return Value
			end
			return function(N)
				local Stack1 = Stack.new()
				local Sum = 0
				for Index = 1, N do
					Stack1:Push(Index)
					Stack1:Push(Index * 2)
					Sum += Stack1:Pop() + #Stack1
					if Index % 3 == 0 then
						Sum += Stack1:Pop()
					end
				end
				return Sum
			end
		]=],
	},
}

return Workloads
