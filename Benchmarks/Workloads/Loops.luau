--!optimize 2
--!strict

--[[
	Loop and branch workloads: numeric and generic loops, iterators, every comparison jump form, logic operators, and long-offset jumps.

	Design Notes
		LongBody is a straight-line block that exceeds the 16-bit jump offset so the compiler emits extended jumps (JUMPX).
]]

const LongBody = string.rep("Count += 1\n", 33000)

const LongJumpTemplate = [=[
	local Flag = true
	return function(N)
		local Count = 0
		for Round = 1, N do
			if Flag then
				%s
			end
			local Index = 0
			while Index < 2 do
				Index += 1
				%s
			end
		end
		return Count
	end
]=]

const LongJumpSource = string.format(LongJumpTemplate, LongBody, LongBody)

const Workloads = {
	{
		Name = "loops/numeric-for-sum",
		Iterations = 140000,
		Source = [=[
			return function(N)
				local Sum = 0
				for Index = 1, N do
					Sum += Index
				end
				return Sum
			end
		]=],
	},
	{
		Name = "loops/numeric-for-nested",
		Iterations = 110,
		Source = [=[
			return function(N)
				local Sum = 0
				for A = 1, N do
					for B = 1, N do
						for C = 1, 4 do
							Sum += A * B + C
						end
					end
				end
				return Sum
			end
		]=],
	},
	{
		Name = "loops/numeric-for-step",
		Iterations = 120000,
		Source = [=[
			return function(N)
				local Sum = 0
				for Index = 1, N, 3 do
					Sum += Index
				end
				for Index = N, 1, -2 do
					Sum -= Index // 2
				end
				for Value = 0, N / 100, 0.25 do
					Sum += Value
				end
				return Sum
			end
		]=],
	},
	{
		Name = "loops/numeric-for-empty-and-single",
		Iterations = 32000,
		Source = [=[
			return function(N)
				local Sum = 0
				for Index = 1, N do
					for Skipped = 5, 1 do
						Sum += 1000
					end
					for Once = Index, Index do
						Sum += Once % 7
					end
				end
				return Sum
			end
		]=],
	},
	{
		Name = "loops/while-counter",
		Iterations = 60000,
		Source = [=[
			return function(N)
				local Index = 0
				local Sum = 0
				while Index < N do
					Index += 1
					Sum += Index % 5
				end
				return Sum
			end
		]=],
	},
	{
		Name = "loops/repeat-until",
		Iterations = 60000,
		Source = [=[
			return function(N)
				local Index = 0
				local Sum = 0
				repeat
					local Step = Index % 4
					Sum += Step
					Index += 1
				until Index >= N and Step == 3
				return Sum
			end
		]=],
	},
	{
		Name = "loops/break-continue",
		Iterations = 30000,
		Source = [=[
			return function(N)
				local Sum = 0
				for Index = 1, N do
					if Index % 3 == 0 then
						continue
					end
					if Index > N - 5 then
						break
					end
					Sum += Index
				end
				local Count = 0
				while true do
					Count += 1
					if Count % 2 == 0 then
						continue
					end
					Sum += Count
					if Count >= N then
						break
					end
				end
				return Sum
			end
		]=],
	},
	{
		Name = "loops/ipairs-array",
		Iterations = 600,
		Source = [=[
			local Array = {}
			for Index = 1, 100 do
				Array[Index] = Index
			end
			return function(N)
				local Sum = 0
				for Round = 1, N do
					for Index, Value in ipairs(Array) do
						Sum += Value + Index + Round
					end
				end
				return Sum
			end
		]=],
	},
	{
		Name = "loops/pairs-array",
		Iterations = 600,
		Source = [=[
			local Array = {}
			for Index = 1, 100 do
				Array[Index] = Index
			end
			return function(N)
				local Sum = 0
				for Round = 1, N do
					for Key, Value in pairs(Array) do
						Sum += Value + Key + Round
					end
				end
				return Sum
			end
		]=],
	},
	{
		Name = "loops/pairs-hash",
		Iterations = 400,
		Source = [=[
			local Map = {}
			for Index = 1, 100 do
				Map[`field{Index}`] = Index
			end
			return function(N)
				local Sum = 0
				for Round = 1, N do
					for Key, Value in pairs(Map) do
						Sum += Value + #Key + Round
					end
				end
				return Sum
			end
		]=],
	},
	{
		Name = "loops/pairs-mixed-table",
		Iterations = 2400,
		Source = [=[
			local Mixed = { 1, 2, 3, 4, 5, Name = 10, Count = 20, [100] = 30, [-1] = 40 }
			return function(N)
				local Sum = 0
				for Round = 1, N do
					for Key, Value in pairs(Mixed) do
						Sum += Value + Round
						if type(Key) == "number" then
							Sum += Key
						end
					end
				end
				return Sum
			end
		]=],
	},
	{
		Name = "loops/bare-table-iteration",
		Iterations = 150,
		Source = [=[
			local Array = {}
			for Index = 1, 100 do
				Array[Index] = Index * 2
			end
			return function(N)
				local Sum = 0
				for Round = 1, N do
					for Index, Value in Array do
						Sum += Value - Index + Round
					end
				end
				return Sum
			end
		]=],
	},
	{
		Name = "loops/next-explicit",
		Iterations = 400,
		Source = [=[
			local Map = {}
			for Index = 1, 80 do
				Map[Index * 3] = Index
			end
			return function(N)
				local Sum = 0
				for Round = 1, N do
					for Key, Value in next, Map do
						Sum += Value + Round
					end
					local Key, Value = next(Map)
					while Key do
						Sum += Key
						Key, Value = next(Map, Key)
					end
				end
				return Sum
			end
		]=],
	},
	{
		Name = "loops/pairs-delete-during",
		Iterations = 600,
		Source = [=[
			return function(N)
				local Sum = 0
				for Round = 1, N do
					local Map = {}
					for Index = 1, 60 do
						Map[Index * 7] = Index + Round
					end
					for Key, Value in pairs(Map) do
						Sum += Value
						Map[Key] = nil
					end
					Sum += next(Map) == nil and 1 or 0
				end
				return Sum
			end
		]=],
	},
	{
		Name = "loops/custom-iterator-closure",
		Iterations = 15000,
		Source = [=[
			local function Range(Limit)
				local Current = 0
				return function()
					Current += 1
					if Current <= Limit then
						return Current, Current * Current
					end
					return nil
				end
			end
			return function(N)
				local Sum = 0
				for Round = 1, N // 50 do
					for Value, Square in Range(50) do
						Sum += Square % 11 + Value
					end
				end
				return Sum
			end
		]=],
	},
	{
		Name = "loops/stateless-iterator",
		Iterations = 25000,
		Source = [=[
			local function Step(Limit, Control)
				if Control < Limit then
					return Control + 1, Control * 2
				end
				return nil
			end
			local function Iterate(Limit)
				return Step, Limit, 0
			end
			return function(N)
				local Sum = 0
				for Round = 1, N // 50 do
					for Index, Double in Iterate(50) do
						Sum += Double + Index
					end
				end
				return Sum
			end
		]=],
	},
	{
		Name = "loops/compare-register-forms",
		Iterations = 18000,
		Source = [=[
			return function(N)
				local Count = 0
				local Other = N // 2
				for Index = 1, N do
					if Index < Other then
						Count += 1
					end
					if Index <= Other then
						Count += 2
					end
					if Index > Other then
						Count += 3
					end
					if Index >= Other then
						Count += 4
					end
					if Index == Other then
						Count += 5
					end
					if Index ~= Other then
						Count += 6
					end
					if not (Index < Other) then
						Count += 7
					end
					if not (Index <= Other) then
						Count += 8
					end
					if not (Index == Other) then
						Count += 9
					end
				end
				return Count
			end
		]=],
	},
	{
		Name = "loops/compare-as-value",
		Iterations = 24000,
		Source = [=[
			return function(N)
				local Count = 0
				local Other = N // 3
				for Index = 1, N do
					local A = Index < Other
					local B = Index >= Other
					local C = Index == Other
					local D = Index ~= Other
					local E = A == B
					if A or C then
						Count += 1
					end
					if D and not E then
						Count += 2
					end
				end
				return Count
			end
		]=],
	},
	{
		Name = "loops/compare-constant-forms",
		Iterations = 18000,
		Source = [=[
			return function(N)
				local Count = 0
				for Index = 1, N do
					local Value = Index % 10
					if Value == 3 then
						Count += 1
					end
					if Value ~= 4 then
						Count += 2
					end
					if Value < 5 then
						Count += 3
					end
					if Value <= 2 then
						Count += 4
					end
					if Value > 7 then
						Count += 5
					end
					if Value >= 9 then
						Count += 6
					end
					if Value == 2.5 then
						Count += 100
					end
				end
				return Count
			end
		]=],
	},
	{
		Name = "loops/compare-nil-bool-string",
		Iterations = 12000,
		Source = [=[
			local Values = { false, true, "a", "b", 1, 2.5 }
			local Holes = { nil, 1, nil, 2 }
			return function(N)
				local Count = 0
				for Index = 1, N do
					local Value = Values[Index % 6 + 1]
					if Value == true then
						Count += 1
					end
					if Value == false then
						Count += 2
					end
					if Value == "a" then
						Count += 3
					end
					if Value ~= "b" then
						Count += 4
					end
					if Value == 1 then
						Count += 5
					end
					if Value == nil then
						Count += 100
					end
					local Hole = Holes[Index % 4 + 1]
					if Hole == nil then
						Count += 6
					end
					if Hole ~= nil then
						Count += 7
					end
				end
				return Count
			end
		]=],
	},
	{
		Name = "loops/compare-strings",
		Iterations = 18000,
		Source = [=[
			local Words = { "apple", "banana", "cherry", "date", "elder", "fig", "grape" }
			return function(N)
				local Count = 0
				for Index = 1, N do
					local A = Words[Index % 7 + 1]
					local B = Words[Index * 3 % 7 + 1]
					if A < B then
						Count += 1
					end
					if A <= B then
						Count += 2
					end
					if A == B then
						Count += 3
					end
					if A > B then
						Count += 4
					end
				end
				return Count
			end
		]=],
	},
	{
		Name = "loops/logic-and-or-not",
		Iterations = 14000,
		Source = [=[
			return function(N)
				local Count = 0
				local Flag = true
				local Empty
				for Index = 1, N do
					local A = Index % 3 == 0
					local B = Index % 5 == 0
					local Pick = A and Index or -Index
					local Fallback = Empty or Index % 4
					local Constant = A and 10
					local Default = Empty or 20
					if A and B or not Flag then
						Count += 1
					end
					if not A and not B then
						Count += 2
					end
					Count += Pick + Fallback + (Constant or 0) + Default
					Flag = not Flag
				end
				return Count
			end
		]=],
	},
	{
		Name = "loops/logic-register-operands",
		Iterations = 16000,
		Source = [=[
			return function(N)
				local Sum = 0
				local Zero = 0
				local Empty
				local Flag = false
				for Index = 1, N do
					local Left = Index % 4
					local Right = Index % 6
					local Both = Left and Right
					local Either = Empty or Right
					local Chain = Flag and Left
					local Fallback = Chain or Zero
					Sum += Both + Either + Fallback
					Flag = Index % 3 == 0
				end
				return Sum
			end
		]=],
	},
	{
		Name = "loops/if-elseif-ladder",
		Iterations = 24000,
		Source = [=[
			return function(N)
				local Sum = 0
				for Index = 1, N do
					local Kind = Index % 8
					if Kind == 0 then
						Sum += 1
					elseif Kind == 1 then
						Sum += 2
					elseif Kind == 2 then
						Sum += 3
					elseif Kind == 3 then
						Sum += 4
					elseif Kind == 4 then
						Sum += 5
					elseif Kind == 5 then
						Sum += 6
					elseif Kind == 6 then
						Sum += 7
					else
						Sum += 8
					end
				end
				return Sum
			end
		]=],
	},
	{
		Name = "loops/prime-sieve-trial",
		Iterations = 6000,
		Source = [=[
			return function(N)
				local Count = 0
				for Candidate = 2, N do
					local IsPrime = true
					local Divisor = 2
					while Divisor * Divisor <= Candidate do
						if Candidate % Divisor == 0 then
							IsPrime = false
							break
						end
						Divisor += 1
					end
					if IsPrime then
						Count += 1
					end
				end
				return Count
			end
		]=],
	},
	{
		Name = "loops/nested-loop-with-labels-exit",
		Iterations = 45,
		Source = [=[
			return function(N)
				local Found = 0
				for A = 1, N do
					local Done = false
					for B = 1, N do
						for C = 1, N do
							if A * A + B * B == C * C then
								Found += 1
								Done = true
								break
							end
						end
						if Done then
							break
						end
					end
				end
				return Found
			end
		]=],
	},
	{
		Name = "loops/long-jump-offsets",
		Iterations = 1,
		Source = LongJumpSource,
	},
}

return Workloads
