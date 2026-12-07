--!optimize 2
--!strict

--[[
	Table workloads: array and hash access, constructors, library functions, and key-type variety.
]]

const ConstantLines: { string } = {}

for Index = 1, 34000 do
	ConstantLines[Index] = `Sum += {Index + 0.5}`
end

const ConstantPoolTemplate = [=[
	return function(N)
		local Sum = 0
		for Round = 1, N do
			%s
		end
		return Sum
	end
]=]

const ConstantPoolSource = string.format(ConstantPoolTemplate, table.concat(ConstantLines, "\n"))

const Workloads = {
	{
		Name = "tables/array-grow",
		Iterations = 50000,
		Source = [=[
			return function(N)
				local Array = {}
				for Index = 1, N do
					Array[Index] = Index * 2
				end
				local Sum = 0
				for Index = 1, N do
					Sum += Array[Index]
				end
				return Sum
			end
		]=],
	},
	{
		Name = "tables/array-preallocated",
		Iterations = 40000,
		Source = [=[
			return function(N)
				local Array = table.create(N, 0)
				for Index = 1, N do
					Array[Index] = Index
				end
				for Index = 2, N do
					Array[Index] += Array[Index - 1] % 1000
				end
				return Array[N]
			end
		]=],
	},
	{
		Name = "tables/array-append-length",
		Iterations = 20000,
		Source = [=[
			return function(N)
				local Array = {}
				for Index = 1, N do
					Array[#Array + 1] = Index
				end
				for Index = 1, N do
					table.insert(Array, Index)
				end
				local Sum = #Array
				for _ = 1, N do
					Sum += table.remove(Array)
				end
				return Sum + #Array
			end
		]=],
	},
	{
		Name = "tables/field-access",
		Iterations = 16000,
		Source = [=[
			local Point = { x = 1, y = 2, z = 3 }
			return function(N)
				for Index = 1, N do
					Point.x = Point.x + Point.y
					Point.y = Point.y + Point.z
					Point.z = (Point.z + Point.x) % 1000
					Point.x %= 100003
				end
				return Point.x + Point.y + Point.z
			end
		]=],
	},
	{
		Name = "tables/nested-field-chain",
		Iterations = 18000,
		Source = [=[
			local Root = { a = { b = { c = { d = 1, e = 2 } } } }
			return function(N)
				local Sum = 0
				for Index = 1, N do
					Sum += Root.a.b.c.d + Root.a.b.c.e
					Root.a.b.c.d = Index % 17
					Root.a.b.c.e = Index % 13
				end
				return Sum
			end
		]=],
	},
	{
		Name = "tables/hash-string-keys",
		Iterations = 40000,
		Source = [=[
			local Keys = {}
			for Index = 1, 64 do
				Keys[Index] = `key{Index}`
			end
			return function(N)
				local Map = {}
				for Index = 1, N do
					local Key = Keys[Index % 64 + 1]
					Map[Key] = (Map[Key] or 0) + Index
				end
				local Sum = 0
				for Index = 1, 64 do
					Sum += Map[Keys[Index]] % 1009
				end
				return Sum
			end
		]=],
	},
	{
		Name = "tables/hash-integer-sparse",
		Iterations = 30000,
		Source = [=[
			return function(N)
				local Map = {}
				for Index = 1, N do
					Map[Index * 7919 % 100003] = Index
				end
				local Sum = 0
				for Index = 1, N do
					local Value = Map[Index * 31 % 100003]
					if Value then
						Sum += Value
					end
				end
				return Sum
			end
		]=],
	},
	{
		Name = "tables/hash-float-bool-keys",
		Iterations = 28000,
		Source = [=[
			return function(N)
				local Map = {}
				for Index = 1, N do
					Map[Index + 0.5] = Index
					Map[Index % 2 == 0] = Index
				end
				local Sum = Map[true] + Map[false]
				for Index = 1, N do
					Sum += Map[Index + 0.5]
				end
				return Sum
			end
		]=],
	},
	{
		Name = "tables/object-keys",
		Iterations = 40000,
		Source = [=[
			local Objects = {}
			for Index = 1, 32 do
				Objects[Index] = { Id = Index }
			end
			return function(N)
				local Map = {}
				for Index = 1, N do
					local Object = Objects[Index % 32 + 1]
					Map[Object] = (Map[Object] or 0) + Index
				end
				local Sum = 0
				for Index = 1, 32 do
					Sum += Map[Objects[Index]] % 1013
				end
				return Sum
			end
		]=],
	},
	{
		Name = "tables/constructor-array",
		Iterations = 18000,
		Source = [=[
			return function(N)
				local Sum = 0
				for Index = 1, N do
					local Triple = { Index, Index + 1, Index + 2 }
					local Pair = { Triple[3], Triple[1] }
					Sum += Triple[2] + Pair[1] + Pair[2] + #Triple
				end
				return Sum
			end
		]=],
	},
	{
		Name = "tables/constructor-record",
		Iterations = 18000,
		Source = [=[
			return function(N)
				local Sum = 0
				for Index = 1, N do
					local Record = { x = Index, y = Index + 1, z = Index * 2, Name = "n" }
					Sum += Record.x + Record.y + Record.z + #Record.Name
				end
				return Sum
			end
		]=],
	},
	{
		Name = "tables/constructor-constant-template",
		Iterations = 20000,
		Source = [=[
			return function(N)
				local Sum = 0
				for Index = 1, N do
					local Config = { Width = 80, Height = 24, Title = "Console", Visible = true }
					Config.Width += Index
					Sum += Config.Width + Config.Height + #Config.Title
					if Config.Visible then
						Sum += 1
					end
				end
				return Sum
			end
		]=],
	},
	{
		Name = "tables/constructor-nested",
		Iterations = 10000,
		Source = [=[
			return function(N)
				local Sum = 0
				for Index = 1, N do
					local Scene = {
						Position = { x = Index, y = 2 },
						Children = { { Id = 1 }, { Id = 2 }, { Id = Index } },
						Tags = { "a", "b" },
					}
					Sum += Scene.Position.x + Scene.Children[3].Id + #Scene.Tags + Scene.Children[1].Id
				end
				return Sum
			end
		]=],
	},
	{
		Name = "tables/setlist-large",
		Iterations = 10000,
		Source = [=[
			return function(N)
				local Sum = 0
				for Index = 1, N do
					local Values = {
						1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20,
						21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 40,
						41, 42, 43, 44, 45, 46, 47, 48, 49, 50, 51, 52, 53, 54, 55, 56, 57, 58, 59, Index,
					}
					Sum += Values[60] + Values[51] + #Values
				end
				return Sum
			end
		]=],
	},
	{
		Name = "tables/setlist-vararg",
		Iterations = 7500,
		Source = [=[
			local function Collect(...)
				return { ... }
			end
			local function CollectTail(a, ...)
				return { a, a + 1, ... }
			end
			return function(N)
				local Sum = 0
				for Index = 1, N do
					local A = Collect(Index, 2, 3, 4, 5, 6)
					local B = CollectTail(Index, 7, 8)
					Sum += #A + A[1] + #B + B[4]
				end
				return Sum
			end
		]=],
	},
	{
		Name = "tables/constant-index",
		Iterations = 12000,
		Source = [=[
			local Slots = { 10, 20, 30, 40, 50, 60, 70, 80 }
			return function(N)
				local Sum = 0
				for Index = 1, N do
					Slots[1] = Index
					Slots[2] = Slots[1] + Slots[3]
					Slots[8] = Slots[7] + Slots[2] % 100
					Sum += Slots[1] + Slots[2] + Slots[4] + Slots[5] + Slots[6] + Slots[8]
				end
				return Sum
			end
		]=],
	},
	{
		Name = "tables/grid-2d",
		Iterations = 32,
		Source = [=[
			return function(N)
				local Size = 24
				local Grid = {}
				for Y = 1, Size do
					local Row = {}
					for X = 1, Size do
						Row[X] = (X * Y) % 7
					end
					Grid[Y] = Row
				end
				local Sum = 0
				for Round = 1, N do
					for Y = 2, Size - 1 do
						for X = 2, Size - 1 do
							local Neighbors = Grid[Y - 1][X] + Grid[Y + 1][X] + Grid[Y][X - 1] + Grid[Y][X + 1]
							Grid[Y][X] = (Grid[Y][X] + Neighbors + Round) % 11
							Sum += Grid[Y][X]
						end
					end
				end
				return Sum
			end
		]=],
	},
	{
		Name = "tables/library-insert-remove",
		Iterations = 7000,
		Source = [=[
			return function(N)
				local List = {}
				for Index = 1, N do
					table.insert(List, 1, Index)
				end
				local Sum = 0
				for Index = 1, N // 2 do
					Sum += table.remove(List, 1)
					table.insert(List, #List // 2 + 1, Index)
				end
				return Sum + #List
			end
		]=],
	},
	{
		Name = "tables/library-misc",
		Iterations = 6000,
		Source = [=[
			local Template = { 5, 3, 8, 1, 9, 2, 7, 4, 6, 10 }
			return function(N)
				local Sum = 0
				for Index = 1, N do
					local Copy = table.clone(Template)
					Copy[1] = Index
					local Moved = table.move(Copy, 1, 5, 3, table.create(10, 0))
					Sum += select("#", table.unpack(Copy)) + (table.find(Copy, 9) or 0) + Moved[3] + Moved[7]
					Sum += #table.concat(Copy, ",") + #table.pack(table.unpack(Copy, 2, 6))
					table.clear(Moved)
					Sum += #Moved
				end
				return Sum
			end
		]=],
	},
	{
		Name = "tables/sort-numbers",
		Iterations = 8000,
		Source = [=[
			local Seed = 12345
			local Data = {}
			for Index = 1, 150 do
				Seed = (Seed * 16807) % 2147483647
				Data[Index] = Seed % 10000
			end
			return function(N)
				local Sum = 0
				for Round = 1, N do
					local Copy = table.clone(Data)
					table.sort(Copy)
					Sum += Copy[1] + Copy[75] + Copy[150] + Round
				end
				return Sum
			end
		]=],
	},
	{
		Name = "tables/sort-comparator",
		Iterations = 40,
		Source = [=[
			local Seed = 777
			local Data = {}
			for Index = 1, 120 do
				Seed = (Seed * 16807) % 2147483647
				Data[Index] = { Key = Seed % 1000, Id = Index }
			end
			return function(N)
				local Sum = 0
				for Round = 1, N do
					local Copy = table.clone(Data)
					table.sort(Copy, function(a, b)
						if a.Key ~= b.Key then
							return a.Key > b.Key
						end
						return a.Id < b.Id
					end)
					Sum += Copy[1].Id + Copy[60].Id * 3 + Copy[120].Id
				end
				return Sum
			end
		]=],
	},
	{
		Name = "tables/set-membership-delete",
		Iterations = 30000,
		Source = [=[
			return function(N)
				local Set = {}
				local Hits = 0
				for Index = 1, N do
					Set[Index % 211] = true
					if Set[Index % 97] then
						Hits += 1
					end
					if Index % 3 == 0 then
						Set[Index % 211] = nil
					end
				end
				local Remaining = 0
				for Key = 0, 210 do
					if Set[Key] then
						Remaining += 1
					end
				end
				return Hits * 1000 + Remaining
			end
		]=],
	},
	{
		Name = "tables/raw-operations",
		Iterations = 10000,
		Source = [=[
			local Proxy = setmetatable({}, {
				__index = function()
					return -1
				end,
				__newindex = function()
					error("blocked")
				end,
			})
			return function(N)
				local Sum = 0
				for Index = 1, N do
					rawset(Proxy, Index % 16, Index)
					Sum += rawget(Proxy, Index % 16) + rawlen(Proxy) + Proxy[1000]
					if rawequal(Proxy, Proxy) then
						Sum += 1
					end
				end
				return Sum
			end
		]=],
	},
	{
		Name = "tables/length-operator",
		Iterations = 24000,
		Source = [=[
			local Small = { 1, 2, 3 }
			local Large = table.create(200, 1)
			return function(N)
				local Sum = 0
				for Index = 1, N do
					Sum += #Small + #Large
					Large[#Large + 1] = Index
					Large[#Large] = nil
				end
				return Sum
			end
		]=],
	},
	{
		Name = "tables/globals",
		Iterations = 27000,
		Source = [=[
			Counter = 0
			Accumulator = 1
			Label = "x"
			return function(N)
				for Index = 1, N do
					Counter = Counter + 1
					Accumulator = (Accumulator * 3 + Counter) % 100003
					if Label == "x" then
						Counter += 2
					end
				end
				return Counter + Accumulator
			end
		]=],
	},
	{
		Name = "tables/stack-and-queue",
		Iterations = 30000,
		Source = [=[
			return function(N)
				local Stack = {}
				local Top = 0
				local Queue = {}
				local Head = 1
				local Tail = 0
				local Sum = 0
				for Index = 1, N do
					Top += 1
					Stack[Top] = Index
					Tail += 1
					Queue[Tail] = Index * 2
					if Index % 3 == 0 then
						Sum += Stack[Top]
						Stack[Top] = nil
						Top -= 1
						Sum += Queue[Head]
						Queue[Head] = nil
						Head += 1
					end
				end
				return Sum + Top + (Tail - Head)
			end
		]=],
	},
	{
		Name = "tables/array-of-structs",
		Iterations = 500,
		Source = [=[
			local Particles = {}
			for Index = 1, 40 do
				Particles[Index] = { X = Index, Y = Index * 2, VX = 1, VY = -1 }
			end
			return function(N)
				for Step = 1, N do
					for Index = 1, #Particles do
						local Particle = Particles[Index]
						Particle.X += Particle.VX
						Particle.Y += Particle.VY
						if Particle.X > 50 then
							Particle.VX = -1
						elseif Particle.X < 0 then
							Particle.VX = 1
						end
						if Particle.Y > 80 then
							Particle.VY = -1
						elseif Particle.Y < 0 then
							Particle.VY = 1
						end
					end
				end
				local Sum = 0
				for Index = 1, #Particles do
					Sum += Particles[Index].X * 3 + Particles[Index].Y
				end
				return Sum
			end
		]=],
	},
	{
		Name = "tables/clone-and-freeze-check",
		Iterations = 22000,
		Source = [=[
			local Template = { Name = "a", Value = 1, Nested = { 1, 2, 3 } }
			return function(N)
				local Sum = 0
				for Index = 1, N do
					local Copy = table.clone(Template)
					Copy.Value = Index
					Sum += Copy.Value + #Copy.Nested + (if table.isfrozen(Copy) then 1000 else 0)
				end
				return Sum
			end
		]=],
	},
	{
		Name = "tables/constant-pool-loadkx",
		Iterations = 2,
		Source = ConstantPoolSource,
	},
}

return Workloads
