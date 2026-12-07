--!optimize 2
--!strict

--[[
	Coroutine workloads: generators, resume/yield value passing, producer/consumer pipelines, schedulers, errors, and cleanup.
]]

const Workloads = {
	{
		Name = "coroutines/generator-wrap",
		Iterations = 30000,
		Source = [=[
			return function(N)
				local Generator = coroutine.wrap(function()
					for Index = 1, N do
						coroutine.yield(Index)
					end
					return nil
				end)
				local Sum = 0
				while true do
					local Value = Generator()
					if not Value then
						break
					end
					Sum += Value % 13
				end
				return Sum
			end
		]=],
	},
	{
		Name = "coroutines/resume-yield-values",
		Iterations = 24000,
		Source = [=[
			return function(N)
				local Thread = coroutine.create(function(Start)
					local Total = Start
					while true do
						local Received = coroutine.yield(Total)
						Total += Received
					end
				end)
				local _, Value = coroutine.resume(Thread, 0)
				local Sum = 0
				for Index = 1, N do
					local _, Result = coroutine.resume(Thread, Index % 9)
					Sum += Result % 101
				end
				return Sum + Value
			end
		]=],
	},
	{
		Name = "coroutines/multiple-values-through-yield",
		Iterations = 18000,
		Source = [=[
			return function(N)
				local Thread = coroutine.create(function(a, b, c)
					while true do
						a, b, c = coroutine.yield(a + 1, b + 2, c + 3, a + b + c)
					end
				end)
				local A, B, C = 1, 2, 3
				local Sum = 0
				for Index = 1, N do
					local _, X, Y, Z, W = coroutine.resume(Thread, A, B, C)
					A, B, C = X % 10, Y % 10, Z % 10
					Sum += W
				end
				return Sum
			end
		]=],
	},
	{
		Name = "coroutines/producer-consumer",
		Iterations = 14000,
		Source = [=[
			return function(N)
				local Producer = coroutine.create(function()
					for Index = 1, N do
						coroutine.yield(Index * 3)
					end
					return "done"
				end)
				local Filter = coroutine.create(function()
					while true do
						local _, Value = coroutine.resume(Producer)
						if type(Value) ~= "number" then
							return Value
						end
						if Value % 2 == 0 then
							coroutine.yield(Value)
						end
					end
				end)
				local Sum = 0
				while true do
					local _, Value = coroutine.resume(Filter)
					if type(Value) ~= "number" then
						break
					end
					Sum += Value
				end
				return Sum
			end
		]=],
	},
	{
		Name = "coroutines/short-lived-creation",
		Iterations = 10000,
		Source = [=[
			return function(N)
				local Sum = 0
				for Index = 1, N do
					local Thread = coroutine.create(function(x)
						return x * 2
					end)
					local _, Value = coroutine.resume(Thread, Index)
					Sum += Value
					Sum += if coroutine.status(Thread) == "dead" then 1 else 0
				end
				return Sum
			end
		]=],
	},
	{
		Name = "coroutines/wrap-per-iteration",
		Iterations = 8000,
		Source = [=[
			return function(N)
				local Sum = 0
				for Index = 1, N do
					local Step = coroutine.wrap(function(a)
						local b = coroutine.yield(a + 1)
						local c = coroutine.yield(b * 2)
						return a + b + c
					end)
					Sum += Step(Index) + Step(3) + Step(4)
				end
				return Sum
			end
		]=],
	},
	{
		Name = "coroutines/for-in-wrap-iterator",
		Iterations = 20000,
		Source = [=[
			local function Range(From, To)
				return coroutine.wrap(function()
					for Value = From, To do
						coroutine.yield(Value, Value * Value)
					end
				end)
			end
			return function(N)
				local Sum = 0
				for Round = 1, N // 10 do
					for Value, Square in Range(1, 10) do
						Sum += Square + Value + Round
					end
				end
				return Sum
			end
		]=],
	},
	{
		Name = "coroutines/yield-across-pcall",
		Iterations = 8000,
		Source = [=[
			return function(N)
				local Thread = coroutine.create(function()
					for Index = 1, N do
						local Ok, Value = pcall(function()
							local Resumed = coroutine.yield(Index)
							if Resumed % 5 == 0 then
								error({ Code = Resumed })
							end
							return Resumed
						end)
						if not Ok then
							Value = -Value.Code
						end
						coroutine.yield(Value)
					end
				end)
				local Sum = 0
				coroutine.resume(Thread)
				for Index = 1, N do
					local _, Value = coroutine.resume(Thread, Index)
					Sum += Value
					coroutine.resume(Thread)
				end
				return Sum
			end
		]=],
	},
	{
		Name = "coroutines/status-queries",
		Iterations = 10000,
		Source = [=[
			return function(N)
				local Sum = 0
				local Main = coroutine.running()
				local Thread
				Thread = coroutine.create(function()
					while true do
						local Inside = coroutine.status(Thread) == "running" and coroutine.isyieldable()
						coroutine.yield(Inside)
					end
				end)
				for Index = 1, N do
					local Before = coroutine.status(Thread)
					local _, Inside = coroutine.resume(Thread)
					local After = coroutine.status(Thread)
					if Inside and Before == "suspended" and After == "suspended" then
						Sum += 1
					end
					if not coroutine.isyieldable() and coroutine.running() == Main then
						Sum += 2
					end
				end
				return Sum
			end
		]=],
	},
	{
		Name = "coroutines/recursive-tree-generator",
		Iterations = 180,
		Source = [=[
			local function Build(Low, High)
				if Low > High then
					return nil
				end
				local Mid = (Low + High) // 2
				return { Value = Mid, Left = Build(Low, Mid - 1), Right = Build(Mid + 1, High) }
			end
			local function Walk(Node)
				if Node then
					Walk(Node.Left)
					coroutine.yield(Node.Value)
					Walk(Node.Right)
				end
			end
			local Tree = Build(1, 63)
			return function(N)
				local Sum = 0
				for Round = 1, N do
					local Position = 0
					for Value in coroutine.wrap(function()
						Walk(Tree)
					end) do
						Position += 1
						Sum += Value * Position + Round
					end
				end
				return Sum
			end
		]=],
	},
	{
		Name = "coroutines/round-robin-scheduler",
		Iterations = 3000,
		Source = [=[
			return function(N)
				local Tasks = {}
				local Log = 0
				for Id = 1, 8 do
					Tasks[Id] = coroutine.create(function()
						for Step = 1, N do
							Log = (Log * 31 + Id * Step) % 1000003
							coroutine.yield()
						end
					end)
				end
				local Rounds = 0
				for Round = 1, N do
					for Id = 1, #Tasks do
						if coroutine.status(Tasks[Id]) == "suspended" then
							coroutine.resume(Tasks[Id])
						end
					end
					Rounds += 1
				end
				return Log + Rounds
			end
		]=],
	},
	{
		Name = "coroutines/error-in-coroutine",
		Iterations = 3000,
		Source = [=[
			return function(N)
				local Sum = 0
				for Index = 1, N do
					local Thread = coroutine.create(function(x)
						coroutine.yield(x)
						error({ Code = x * 2 })
					end)
					local _, First = coroutine.resume(Thread, Index)
					local Ok, Err = coroutine.resume(Thread)
					Sum += First
					if not Ok then
						Sum += Err.Code
					end
					Sum += if coroutine.status(Thread) == "dead" then 1 else 0
				end
				return Sum
			end
		]=],
	},
	{
		Name = "coroutines/yield-from-deep-calls",
		Iterations = 1500,
		Source = [=[
			local function Descend(Depth)
				if Depth == 0 then
					return coroutine.yield(Depth)
				end
				return Descend(Depth - 1) + 1
			end
			return function(N)
				local Sum = 0
				for Index = 1, N do
					local Thread = coroutine.create(function()
						return Descend(12)
					end)
					coroutine.resume(Thread)
					local _, Result = coroutine.resume(Thread, Index)
					Sum += Result
				end
				return Sum
			end
		]=],
	},
	{
		Name = "coroutines/close-and-wrap-cleanup",
		Iterations = 8000,
		Source = [=[
			return function(N)
				local Sum = 0
				for Index = 1, N do
					local Thread = coroutine.create(function()
						coroutine.yield(1)
						coroutine.yield(2)
					end)
					coroutine.resume(Thread)
					local Ok = coroutine.close(Thread)
					Sum += if Ok then 1 else 0
					Sum += if coroutine.status(Thread) == "dead" then 1 else 0
					local Ok2, Message = coroutine.resume(Thread)
					Sum += if Ok2 then 100 else 2
				end
				return Sum
			end
		]=],
	},
	{
		Name = "coroutines/fibonacci-generator",
		Iterations = 25000,
		Source = [=[
			return function(N)
				local Generator = coroutine.wrap(function()
					local A, B = 0, 1
					while true do
						coroutine.yield(A)
						A, B = B, (A + B) % 1000003
					end
				end)
				local Sum = 0
				for Index = 1, N do
					Sum += Generator() % 1009
				end
				return Sum
			end
		]=],
	},
	{
		Name = "coroutines/pipeline-stages",
		Iterations = 5000,
		Source = [=[
			local function Source(Count)
				return coroutine.wrap(function()
					for Index = 1, Count do
						coroutine.yield(Index)
					end
				end)
			end
			local function Map(Upstream, Fn)
				return coroutine.wrap(function()
					for Value in Upstream do
						coroutine.yield(Fn(Value))
					end
				end)
			end
			local function Take(Upstream, Limit)
				return coroutine.wrap(function()
					local Taken = 0
					for Value in Upstream do
						coroutine.yield(Value)
						Taken += 1
						if Taken >= Limit then
							break
						end
					end
				end)
			end
			return function(N)
				local Pipeline = Take(Map(Map(Source(N * 2), function(x)
					return x * 3
				end), function(x)
					return x + 1
				end), N)
				local Sum = 0
				for Value in Pipeline do
					Sum += Value % 1009
				end
				return Sum
			end
		]=],
	},
	{
		Name = "coroutines/yield-in-iterator-function",
		Iterations = 12000,
		Source = [=[
			return function(N)
				local Thread = coroutine.wrap(function()
					local Sum = 0
					for Index, Value in function(_, Control)
						Control = Control or 0
						if Control >= N then
							return nil
						end
						return coroutine.yield(Control + 1)
					end do
						Sum += Index
					end
					return -Sum
				end)
				local Fed = 0
				local Result = Thread()
				while Result and Result > 0 do
					Fed += Result
					Result = Thread(Result)
				end
				return Fed + (Result or 0)
			end
		]=],
	},
}

return Workloads
