--!optimize 2
--!strict

--[[
	Realistic programs: numeric kernels, sorting, data structures, text processing, search, dynamic programming, and small interpreters.

	Design Notes
		Every program derives its pseudo-random data from a Park-Miller generator (Seed * 16807 % 2147483647) so results are exact and identical on every engine.
]]

const Workloads = {
	{
		Name = "realworld/nbody",
		Iterations = 600,
		Source = [=[
			local SolarMass = 4 * math.pi * math.pi
			local DaysPerYear = 365.24
			local function NewBodies()
				return {
					{ x = 0, y = 0, z = 0, vx = 0, vy = 0, vz = 0, mass = SolarMass },
					{
						x = 4.84143144246472090e+00, y = -1.16032004402742839e+00, z = -1.03622044471123109e-01,
						vx = 1.66007664274403694e-03 * DaysPerYear, vy = 7.69901118419740425e-03 * DaysPerYear,
						vz = -6.90460016972063023e-05 * DaysPerYear, mass = 9.54791938424326609e-04 * SolarMass,
					},
					{
						x = 8.34336671824457987e+00, y = 4.12479856412430479e+00, z = -4.03523417114321381e-01,
						vx = -2.76742510726862411e-03 * DaysPerYear, vy = 4.99852801234917238e-03 * DaysPerYear,
						vz = 2.30417297573763929e-05 * DaysPerYear, mass = 2.85885980666130812e-04 * SolarMass,
					},
					{
						x = 1.28943695621391310e+01, y = -1.51111514016986312e+01, z = -2.23307578892655734e-01,
						vx = 2.96460137564761618e-03 * DaysPerYear, vy = 2.37847173959480950e-03 * DaysPerYear,
						vz = -2.96589568540237556e-05 * DaysPerYear, mass = 4.36624404335156298e-05 * SolarMass,
					},
					{
						x = 1.53796971148509165e+01, y = -2.59193146099879641e+01, z = 1.79258772950371181e-01,
						vx = 2.68067772490389322e-03 * DaysPerYear, vy = 1.62824170038242295e-03 * DaysPerYear,
						vz = -9.51592254519715870e-05 * DaysPerYear, mass = 5.15138902046611451e-05 * SolarMass,
					},
				}
			end
			local function Advance(Bodies, dt)
				local Count = #Bodies
				for i = 1, Count do
					local bi = Bodies[i]
					for j = i + 1, Count do
						local bj = Bodies[j]
						local dx = bi.x - bj.x
						local dy = bi.y - bj.y
						local dz = bi.z - bj.z
						local Distance2 = dx * dx + dy * dy + dz * dz
						local Magnitude = dt / (Distance2 * math.sqrt(Distance2))
						local bm = bj.mass * Magnitude
						bi.vx -= dx * bm
						bi.vy -= dy * bm
						bi.vz -= dz * bm
						bm = bi.mass * Magnitude
						bj.vx += dx * bm
						bj.vy += dy * bm
						bj.vz += dz * bm
					end
				end
				for i = 1, Count do
					local b = Bodies[i]
					b.x += dt * b.vx
					b.y += dt * b.vy
					b.z += dt * b.vz
				end
			end
			local function Energy(Bodies)
				local Total = 0
				local Count = #Bodies
				for i = 1, Count do
					local bi = Bodies[i]
					Total += 0.5 * bi.mass * (bi.vx * bi.vx + bi.vy * bi.vy + bi.vz * bi.vz)
					for j = i + 1, Count do
						local bj = Bodies[j]
						local dx = bi.x - bj.x
						local dy = bi.y - bj.y
						local dz = bi.z - bj.z
						Total -= bi.mass * bj.mass / math.sqrt(dx * dx + dy * dy + dz * dz)
					end
				end
				return Total
			end
			return function(N)
				local Bodies = NewBodies()
				local px, py, pz = 0, 0, 0
				for _, b in Bodies do
					px += b.vx * b.mass
					py += b.vy * b.mass
					pz += b.vz * b.mass
				end
				Bodies[1].vx = -px / SolarMass
				Bodies[1].vy = -py / SolarMass
				Bodies[1].vz = -pz / SolarMass
				for _ = 1, N do
					Advance(Bodies, 0.01)
				end
				return Energy(Bodies)
			end
		]=],
	},
	{
		Name = "realworld/spectral-norm",
		Iterations = 24,
		Source = [=[
			local function A(i, j)
				local ij = i + j - 1
				return 1.0 / (ij * (ij - 1) * 0.5 + i)
			end
			local function Av(x, y, n)
				for i = 1, n do
					local a = 0
					for j = 1, n do
						a += x[j] * A(i, j)
					end
					y[i] = a
				end
			end
			local function Atv(x, y, n)
				for i = 1, n do
					local a = 0
					for j = 1, n do
						a += x[j] * A(j, i)
					end
					y[i] = a
				end
			end
			local function AtAv(x, y, t, n)
				Av(x, t, n)
				Atv(t, y, n)
			end
			return function(N)
				local u, v, t = {}, {}, {}
				for i = 1, N do
					u[i] = 1
				end
				for _ = 1, 6 do
					AtAv(u, v, t, N)
					AtAv(v, u, t, N)
				end
				local vBv, vv = 0, 0
				for i = 1, N do
					local ui, vi = u[i], v[i]
					vBv += ui * vi
					vv += vi * vi
				end
				return math.sqrt(vBv / vv)
			end
		]=],
	},
	{
		Name = "realworld/fannkuch",
		Iterations = 7,
		Source = [=[
			local function Fannkuch(n)
				local p, q, s = {}, {}, {}
				local sign, maxflips, sum = 1, 0, 0
				for i = 1, n do
					p[i] = i
					q[i] = i
					s[i] = i
				end
				repeat
					local q1 = p[1]
					if q1 ~= 1 then
						for i = 2, n do
							q[i] = p[i]
						end
						local flips = 1
						while true do
							local qq = q[q1]
							if qq == 1 then
								sum += sign * flips
								if flips > maxflips then
									maxflips = flips
								end
								break
							end
							q[q1] = q1
							if q1 >= 4 then
								local i, j = 2, q1 - 1
								repeat
									q[i], q[j] = q[j], q[i]
									i += 1
									j -= 1
								until i >= j
							end
							q1 = qq
							flips += 1
						end
					end
					if sign == 1 then
						p[2], p[1] = p[1], p[2]
						sign = -1
					else
						p[2], p[3] = p[3], p[2]
						sign = 1
						for i = 3, n do
							local sx = s[i]
							if sx ~= 1 then
								s[i] = sx - 1
								break
							end
							if i == n then
								return sum * 100 + maxflips
							end
							s[i] = i
							local t = p[1]
							for j = 1, i do
								p[j] = p[j + 1]
							end
							p[i + 1] = t
						end
					end
				until false
			end
			return function(N)
				return Fannkuch(N)
			end
		]=],
	},
	{
		Name = "realworld/mandelbrot",
		Iterations = 40,
		Source = [=[
			return function(N)
				local Inside, Total = 0, 0
				for Py = 0, N - 1 do
					local Ci = Py * 2 / N - 1
					for Px = 0, N - 1 do
						local Cr = Px * 3 / N - 2
						local Zr, Zi, Iteration = 0, 0, 0
						while Iteration < 30 and Zr * Zr + Zi * Zi <= 4 do
							Zr, Zi = Zr * Zr - Zi * Zi + Cr, 2 * Zr * Zi + Ci
							Iteration += 1
						end
						Total += Iteration
						if Iteration == 30 then
							Inside += 1
						end
					end
				end
				return Inside * 100000 + Total
			end
		]=],
	},
	{
		Name = "realworld/sieve",
		Iterations = 20000,
		Source = [=[
			return function(N)
				local Flags = table.create(N, true)
				Flags[1] = false
				for i = 2, N do
					if Flags[i] then
						for j = i * i, N, i do
							Flags[j] = false
						end
					end
				end
				local Count = 0
				for i = 1, N do
					if Flags[i] then
						Count += 1
					end
				end
				return Count
			end
		]=],
	},
	{
		Name = "realworld/matrix-multiply",
		Iterations = 36,
		Source = [=[
			local function NewMatrix(n, Seed)
				local Matrix = {}
				for i = 1, n do
					local Row = {}
					for j = 1, n do
						Row[j] = (i * Seed + j * 3) % 11 + 1
					end
					Matrix[i] = Row
				end
				return Matrix
			end
			return function(N)
				local A = NewMatrix(N, 5)
				local B = NewMatrix(N, 7)
				local C = {}
				for i = 1, N do
					local Row = table.create(N, 0)
					local Ai = A[i]
					for k = 1, N do
						local Aik = Ai[k]
						local Bk = B[k]
						for j = 1, N do
							Row[j] += Aik * Bk[j]
						end
					end
					C[i] = Row
				end
				local Trace, Sum = 0, 0
				for i = 1, N do
					Trace += C[i][i]
					for j = 1, N do
						Sum += C[i][j] % 13
					end
				end
				return Trace * 1000 + Sum
			end
		]=],
	},
	{
		Name = "realworld/binary-trees",
		Iterations = 9,
		Source = [=[
			local function BottomUp(Depth)
				if Depth == 0 then
					return {}
				end
				Depth -= 1
				return { BottomUp(Depth), BottomUp(Depth) }
			end
			local function ItemCheck(Tree)
				if Tree[1] then
					return 1 + ItemCheck(Tree[1]) + ItemCheck(Tree[2])
				end
				return 1
			end
			return function(N)
				local Stretch = ItemCheck(BottomUp(N + 1))
				local LongLived = BottomUp(N)
				local Total = Stretch
				for Depth = 2, N, 2 do
					local Iterations = 2 ^ (N - Depth + 2)
					local Check = 0
					for _ = 1, Iterations do
						Check += ItemCheck(BottomUp(Depth))
					end
					Total += Check
				end
				return Total + ItemCheck(LongLived)
			end
		]=],
	},
	{
		Name = "realworld/heap-sort",
		Iterations = 12,
		Source = [=[
			local function SiftDown(Array, Start, Stop)
				local Root = Start
				while Root * 2 <= Stop do
					local Child = Root * 2
					if Child + 1 <= Stop and Array[Child] < Array[Child + 1] then
						Child += 1
					end
					if Array[Root] < Array[Child] then
						Array[Root], Array[Child] = Array[Child], Array[Root]
						Root = Child
					else
						return
					end
				end
			end
			local function HeapSort(Array, Count)
				for Start = Count // 2, 1, -1 do
					SiftDown(Array, Start, Count)
				end
				for Stop = Count, 2, -1 do
					Array[1], Array[Stop] = Array[Stop], Array[1]
					SiftDown(Array, 1, Stop - 1)
				end
			end
			return function(N)
				local Total = 0
				local Seed = 42
				for Round = 1, N do
					local Array = {}
					for Index = 1, 200 do
						Seed = Seed * 16807 % 2147483647
						Array[Index] = Seed % 1000
					end
					HeapSort(Array, 200)
					for Index = 2, 200 do
						assert(Array[Index - 1] <= Array[Index])
					end
					Total += Array[1] + Array[100] * 3 + Array[200]
				end
				return Total
			end
		]=],
	},
	{
		Name = "realworld/quick-sort",
		Iterations = 18,
		Source = [=[
			local function QuickSort(Array, Low, High)
				while Low < High do
					local Pivot = Array[(Low + High) // 2]
					local i, j = Low, High
					while i <= j do
						while Array[i] < Pivot do
							i += 1
						end
						while Array[j] > Pivot do
							j -= 1
						end
						if i <= j then
							Array[i], Array[j] = Array[j], Array[i]
							i += 1
							j -= 1
						end
					end
					if j - Low < High - i then
						QuickSort(Array, Low, j)
						Low = i
					else
						QuickSort(Array, i, High)
						High = j
					end
				end
			end
			return function(N)
				local Total = 0
				local Seed = 99
				for Round = 1, N do
					local Array = {}
					for Index = 1, 250 do
						Seed = Seed * 16807 % 2147483647
						Array[Index] = Seed % 5000
					end
					QuickSort(Array, 1, 250)
					for Index = 2, 250 do
						assert(Array[Index - 1] <= Array[Index])
					end
					Total += Array[1] + Array[125] * 3 + Array[250]
				end
				return Total
			end
		]=],
	},
	{
		Name = "realworld/merge-sort",
		Iterations = 12,
		Source = [=[
			local function MergeSort(Array, Scratch, Low, High)
				if Low >= High then
					return
				end
				local Mid = (Low + High) // 2
				MergeSort(Array, Scratch, Low, Mid)
				MergeSort(Array, Scratch, Mid + 1, High)
				local i, j, k = Low, Mid + 1, Low
				while i <= Mid and j <= High do
					if Array[i] <= Array[j] then
						Scratch[k] = Array[i]
						i += 1
					else
						Scratch[k] = Array[j]
						j += 1
					end
					k += 1
				end
				while i <= Mid do
					Scratch[k] = Array[i]
					i += 1
					k += 1
				end
				while j <= High do
					Scratch[k] = Array[j]
					j += 1
					k += 1
				end
				for Index = Low, High do
					Array[Index] = Scratch[Index]
				end
			end
			return function(N)
				local Total = 0
				local Seed = 7
				local Scratch = table.create(200, 0)
				for Round = 1, N do
					local Array = {}
					for Index = 1, 200 do
						Seed = Seed * 16807 % 2147483647
						Array[Index] = Seed % 777
					end
					MergeSort(Array, Scratch, 1, 200)
					for Index = 2, 200 do
						assert(Array[Index - 1] <= Array[Index])
					end
					Total += Array[1] + Array[100] * 3 + Array[200]
				end
				return Total
			end
		]=],
	},
	{
		Name = "realworld/insertion-and-shell-sort",
		Iterations = 20,
		Source = [=[
			return function(N)
				local Total = 0
				local Seed = 5
				for Round = 1, N do
					local Insertion = {}
					for Index = 1, 80 do
						Seed = Seed * 16807 % 2147483647
						Insertion[Index] = Seed % 300
					end
					local Shell = table.clone(Insertion)
					for i = 2, 80 do
						local Value = Insertion[i]
						local j = i - 1
						while j >= 1 and Insertion[j] > Value do
							Insertion[j + 1] = Insertion[j]
							j -= 1
						end
						Insertion[j + 1] = Value
					end
					local Gap = 40
					while Gap > 0 do
						for i = Gap + 1, 80 do
							local Value = Shell[i]
							local j = i
							while j > Gap and Shell[j - Gap] > Value do
								Shell[j] = Shell[j - Gap]
								j -= Gap
							end
							Shell[j] = Value
						end
						Gap //= 2
					end
					for Index = 1, 80 do
						assert(Insertion[Index] == Shell[Index])
					end
					Total += Insertion[1] + Insertion[40] * 2 + Insertion[80]
				end
				return Total
			end
		]=],
	},
	{
		Name = "realworld/json-roundtrip",
		Iterations = 7,
		Source = [=[
			local function EncodeString(Text)
				local Escaped = string.gsub(Text, '[%c"\\]', function(Character)
					return string.format("\\u%04x", string.byte(Character))
				end)
				return '"' .. Escaped .. '"'
			end
			local function Encode(Value, Out)
				local Kind = type(Value)
				if Kind == "table" then
					if #Value > 0 or next(Value) == nil then
						Out[#Out + 1] = "["
						for Index = 1, #Value do
							if Index > 1 then
								Out[#Out + 1] = ","
							end
							Encode(Value[Index], Out)
						end
						Out[#Out + 1] = "]"
					else
						local Keys = {}
						for Key in pairs(Value) do
							Keys[#Keys + 1] = Key
						end
						table.sort(Keys)
						Out[#Out + 1] = "{"
						for Index, Key in ipairs(Keys) do
							if Index > 1 then
								Out[#Out + 1] = ","
							end
							Out[#Out + 1] = EncodeString(Key)
							Out[#Out + 1] = ":"
							Encode(Value[Key], Out)
						end
						Out[#Out + 1] = "}"
					end
				elseif Kind == "string" then
					Out[#Out + 1] = EncodeString(Value)
				else
					Out[#Out + 1] = tostring(Value)
				end
			end
			local function SkipWhitespace(Text, Position)
				while true do
					local Character = string.byte(Text, Position)
					if Character == 32 or Character == 10 or Character == 9 then
						Position += 1
					else
						return Position
					end
				end
			end
			local function ParseString(Text, Position)
				local Stop = string.find(Text, '"', Position + 1, true)
				local Raw = string.sub(Text, Position + 1, Stop - 1)
				if string.find(Raw, "\\", 1, true) then
					Raw = string.gsub(Raw, "\\u(%x%x%x%x)", function(Hex)
						return string.char(tonumber(Hex, 16))
					end)
				end
				return Raw, Stop + 1
			end
			local ParseValue
			function ParseValue(Text, Position)
				Position = SkipWhitespace(Text, Position)
				local Character = string.byte(Text, Position)
				if Character == 123 then
					local Object = {}
					Position = SkipWhitespace(Text, Position + 1)
					if string.byte(Text, Position) == 125 then
						return Object, Position + 1
					end
					while true do
						local Key, Value
						Position = SkipWhitespace(Text, Position)
						Key, Position = ParseString(Text, Position)
						Position = SkipWhitespace(Text, Position) + 1
						Value, Position = ParseValue(Text, Position)
						Object[Key] = Value
						Position = SkipWhitespace(Text, Position)
						local Delimiter = string.byte(Text, Position)
						Position += 1
						if Delimiter == 125 then
							return Object, Position
						end
					end
				elseif Character == 91 then
					local Array = {}
					Position = SkipWhitespace(Text, Position + 1)
					if string.byte(Text, Position) == 93 then
						return Array, Position + 1
					end
					while true do
						local Value
						Value, Position = ParseValue(Text, Position)
						Array[#Array + 1] = Value
						Position = SkipWhitespace(Text, Position)
						local Delimiter = string.byte(Text, Position)
						Position += 1
						if Delimiter == 93 then
							return Array, Position
						end
					end
				elseif Character == 34 then
					return ParseString(Text, Position)
				elseif Character == 116 then
					return true, Position + 4
				elseif Character == 102 then
					return false, Position + 5
				end
				local Number = string.match(Text, "^-?%d+%.?%d*", Position)
				return tonumber(Number), Position + #Number
			end
			local function Checksum(Value)
				local Kind = type(Value)
				if Kind == "number" then
					return Value
				elseif Kind == "string" then
					return #Value + string.byte(Value, 1)
				elseif Kind == "boolean" then
					return Value and 1 or 0
				end
				local Total = 0
				for _, Item in pairs(Value) do
					Total += Checksum(Item)
				end
				return Total
			end
			local function MakeData(Seed)
				local function Next()
					Seed = Seed * 16807 % 2147483647
					return Seed
				end
				local Items = {}
				for Index = 1, 10 do
					Items[Index] = {
						id = Index,
						name = "item\"" .. Next() % 100 .. "\"",
						price = (Next() % 1000) / 4,
						tags = { "t" .. Next() % 5, "t" .. Next() % 5 },
						active = Next() % 2 == 0,
						nested = { a = Next() % 10, b = { Next() % 7, Next() % 7 } },
					}
				end
				return { items = Items, count = 10, label = "catalog" }
			end
			return function(N)
				local Total = 0
				for Round = 1, N do
					local Data = MakeData(Round)
					local Out = {}
					Encode(Data, Out)
					local Text = table.concat(Out)
					local Decoded = ParseValue(Text, 1)
					local Again = {}
					Encode(Decoded, Again)
					assert(table.concat(Again) == Text)
					Total += #Text + Checksum(Decoded)
				end
				return Total
			end
		]=],
	},
	{
		Name = "realworld/csv-parser",
		Iterations = 30,
		Source = [=[
			local function BuildCsv(Rows, Seed)
				local Lines = {}
				for Row = 1, Rows do
					Seed = Seed * 16807 % 2147483647
					local Fields = {
						tostring(Row),
						"name" .. Seed % 100,
						'"quoted, with comma ' .. Seed % 10 .. '"',
						'"say ""hi"" ' .. Seed % 7 .. '"',
						tostring(Seed % 1000 / 8),
					}
					Lines[Row] = table.concat(Fields, ",")
				end
				return table.concat(Lines, "\n")
			end
			local function ParseCsv(Text)
				local Rows = {}
				local Row = {}
				local Field = {}
				local InQuotes = false
				local Position = 1
				local Length = #Text
				while Position <= Length do
					local Character = string.sub(Text, Position, Position)
					if InQuotes then
						if Character == '"' then
							if string.sub(Text, Position + 1, Position + 1) == '"' then
								Field[#Field + 1] = '"'
								Position += 1
							else
								InQuotes = false
							end
						else
							Field[#Field + 1] = Character
						end
					elseif Character == '"' then
						InQuotes = true
					elseif Character == "," then
						Row[#Row + 1] = table.concat(Field)
						Field = {}
					elseif Character == "\n" then
						Row[#Row + 1] = table.concat(Field)
						Field = {}
						Rows[#Rows + 1] = Row
						Row = {}
					else
						Field[#Field + 1] = Character
					end
					Position += 1
				end
				Row[#Row + 1] = table.concat(Field)
				Rows[#Rows + 1] = Row
				return Rows
			end
			local Text = BuildCsv(12, 31)
			return function(N)
				local Total = 0
				for Round = 1, N do
					local Rows = ParseCsv(Text)
					for _, Row in ipairs(Rows) do
						Total += #Row + #Row[3] + #Row[4] + tonumber(Row[1]) + tonumber(Row[5])
					end
					Total += Round
				end
				return Total
			end
		]=],
	},
	{
		Name = "realworld/expression-evaluator",
		Iterations = 280,
		Source = [=[
			local Precedence = { ["+"] = 1, ["-"] = 1, ["*"] = 2, ["/"] = 2, ["^"] = 3 }
			local RightAssociative = { ["^"] = true }
			local function Tokenize(Text)
				local Tokens = {}
				local Position = 1
				while Position <= #Text do
					local Start, Stop = string.find(Text, "^%s+", Position)
					if Start then
						Position = Stop + 1
					else
						local Number = string.match(Text, "^%d+%.?%d*", Position)
						if Number then
							Tokens[#Tokens + 1] = tonumber(Number)
							Position += #Number
						else
							Tokens[#Tokens + 1] = string.sub(Text, Position, Position)
							Position += 1
						end
					end
				end
				return Tokens
			end
			local function ToRpn(Tokens)
				local Output, Operators = {}, {}
				for _, Token in ipairs(Tokens) do
					if type(Token) == "number" then
						Output[#Output + 1] = Token
					elseif Token == "(" then
						Operators[#Operators + 1] = Token
					elseif Token == ")" then
						while Operators[#Operators] ~= "(" do
							Output[#Output + 1] = table.remove(Operators)
						end
						table.remove(Operators)
					else
						while #Operators > 0 do
							local Top = Operators[#Operators]
							if Top == "(" then
								break
							end
							if Precedence[Top] > Precedence[Token] or (Precedence[Top] == Precedence[Token] and not RightAssociative[Token]) then
								Output[#Output + 1] = table.remove(Operators)
							else
								break
							end
						end
						Operators[#Operators + 1] = Token
					end
				end
				while #Operators > 0 do
					Output[#Output + 1] = table.remove(Operators)
				end
				return Output
			end
			local function Evaluate(Rpn)
				local Stack = {}
				for _, Token in ipairs(Rpn) do
					if type(Token) == "number" then
						Stack[#Stack + 1] = Token
					else
						local Right = table.remove(Stack)
						local Left = table.remove(Stack)
						if Token == "+" then
							Stack[#Stack + 1] = Left + Right
						elseif Token == "-" then
							Stack[#Stack + 1] = Left - Right
						elseif Token == "*" then
							Stack[#Stack + 1] = Left * Right
						elseif Token == "/" then
							Stack[#Stack + 1] = Left / Right
						else
							Stack[#Stack + 1] = Left ^ Right
						end
					end
				end
				return Stack[1]
			end
			local Expressions = {
				"3 + 4 * 2 / (1 - 5) ^ 2 ^ 3",
				"(1 + 2) * (3 + 4) - 5 / 2",
				"2 ^ 10 - 100 * 3 + 7.5",
				"((15 / (7 - (1 + 1))) * 3) - (2 + (1 + 1))",
			}
			return function(N)
				local Total = 0
				for Index = 1, N do
					Total += Evaluate(ToRpn(Tokenize(Expressions[Index % 4 + 1])))
				end
				return Total
			end
		]=],
	},
	{
		Name = "realworld/base64",
		Iterations = 35,
		Source = [=[
			local Alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
			local EncodeTable = {}
			local DecodeTable = {}
			for Index = 0, 63 do
				EncodeTable[Index] = string.sub(Alphabet, Index + 1, Index + 1)
				DecodeTable[string.byte(Alphabet, Index + 1)] = Index
			end
			local function Encode(Text)
				local Out = {}
				for Position = 1, #Text, 3 do
					local A, B, C = string.byte(Text, Position, Position + 2)
					local Word = bit32.lshift(A, 16) + bit32.lshift(B or 0, 8) + (C or 0)
					Out[#Out + 1] = EncodeTable[bit32.rshift(Word, 18)]
					Out[#Out + 1] = EncodeTable[bit32.band(bit32.rshift(Word, 12), 63)]
					Out[#Out + 1] = B and EncodeTable[bit32.band(bit32.rshift(Word, 6), 63)] or "="
					Out[#Out + 1] = C and EncodeTable[bit32.band(Word, 63)] or "="
				end
				return table.concat(Out)
			end
			local function Decode(Text)
				local Out = {}
				for Position = 1, #Text, 4 do
					local A, B, C, D = string.byte(Text, Position, Position + 3)
					local Va, Vb = DecodeTable[A], DecodeTable[B]
					local Vc, Vd = DecodeTable[C], DecodeTable[D]
					local Word = bit32.lshift(Va, 18) + bit32.lshift(Vb, 12) + bit32.lshift(Vc or 0, 6) + (Vd or 0)
					Out[#Out + 1] = string.char(bit32.rshift(Word, 16))
					if Vc then
						Out[#Out + 1] = string.char(bit32.band(bit32.rshift(Word, 8), 255))
					end
					if Vd then
						Out[#Out + 1] = string.char(bit32.band(Word, 255))
					end
				end
				return table.concat(Out)
			end
			return function(N)
				local Total = 0
				local Seed = 11
				for Round = 1, N do
					local Bytes = {}
					for Index = 1, 150 + Round % 3 do
						Seed = Seed * 16807 % 2147483647
						Bytes[Index] = string.char(Seed % 256)
					end
					local Text = table.concat(Bytes)
					local Encoded = Encode(Text)
					assert(Decode(Encoded) == Text)
					Total += #Encoded + string.byte(Encoded, 5)
				end
				return Total
			end
		]=],
	},
	{
		Name = "realworld/crc32",
		Iterations = 32,
		Source = [=[
			local Table = {}
			for Index = 0, 255 do
				local Value = Index
				for _ = 1, 8 do
					if bit32.band(Value, 1) == 1 then
						Value = bit32.bxor(bit32.rshift(Value, 1), 0xEDB88320)
					else
						Value = bit32.rshift(Value, 1)
					end
				end
				Table[Index] = Value
			end
			return function(N)
				local Seed = 3
				local Result = 0
				for Round = 1, N do
					local Crc = 0xFFFFFFFF
					for _ = 1, 400 do
						Seed = Seed * 16807 % 2147483647
						Crc = bit32.bxor(Table[bit32.band(bit32.bxor(Crc, Seed % 256), 255)], bit32.rshift(Crc, 8))
					end
					Result = (Result + bit32.bxor(Crc, 0xFFFFFFFF)) % 4294967296
				end
				return Result
			end
		]=],
	},
	{
		Name = "realworld/lru-cache",
		Iterations = 6000,
		Source = [=[
			local function NewCache(Capacity)
				local Head = {}
				local Tail = {}
				Head.Next = Tail
				Tail.Prev = Head
				return { Capacity = Capacity, Size = 0, Map = {}, Head = Head, Tail = Tail, Evictions = 0 }
			end
			local function Unlink(Node)
				Node.Prev.Next = Node.Next
				Node.Next.Prev = Node.Prev
			end
			local function PushFront(Cache, Node)
				local First = Cache.Head.Next
				Node.Next = First
				Node.Prev = Cache.Head
				First.Prev = Node
				Cache.Head.Next = Node
			end
			local function Get(Cache, Key)
				local Node = Cache.Map[Key]
				if not Node then
					return nil
				end
				Unlink(Node)
				PushFront(Cache, Node)
				return Node.Value
			end
			local function Put(Cache, Key, Value)
				local Node = Cache.Map[Key]
				if Node then
					Node.Value = Value
					Unlink(Node)
					PushFront(Cache, Node)
					return
				end
				Node = { Key = Key, Value = Value }
				Cache.Map[Key] = Node
				PushFront(Cache, Node)
				Cache.Size += 1
				if Cache.Size > Cache.Capacity then
					local Last = Cache.Tail.Prev
					Unlink(Last)
					Cache.Map[Last.Key] = nil
					Cache.Size -= 1
					Cache.Evictions += 1
				end
			end
			return function(N)
				local Cache = NewCache(32)
				local Seed = 17
				local Hits = 0
				for Index = 1, N do
					Seed = Seed * 16807 % 2147483647
					local Key = if Seed % 4 == 0 then Seed % 80 else Seed % 24
					if Get(Cache, Key) then
						Hits += 1
					else
						Put(Cache, Key, Index)
					end
				end
				return Hits * 100000 + Cache.Evictions
			end
		]=],
	},
	{
		Name = "realworld/astar-grid",
		Iterations = 8,
		Source = [=[
			local Size = 18
			local function Search(Seed)
				local Walls = {}
				for Index = 1, Size * Size do
					Seed = Seed * 16807 % 2147483647
					Walls[Index] = Seed % 100 < 24
				end
				local Start, Goal = 1, Size * Size
				Walls[Start] = false
				Walls[Goal] = false
				local HeapKeys, HeapNodes, HeapSize = {}, {}, 0
				local function Push(Key, Node)
					HeapSize += 1
					local Index = HeapSize
					while Index > 1 do
						local Parent = Index // 2
						if HeapKeys[Parent] <= Key then
							break
						end
						HeapKeys[Index] = HeapKeys[Parent]
						HeapNodes[Index] = HeapNodes[Parent]
						Index = Parent
					end
					HeapKeys[Index] = Key
					HeapNodes[Index] = Node
				end
				local function Pop()
					local TopKey, TopNode = HeapKeys[1], HeapNodes[1]
					local Key, Node = HeapKeys[HeapSize], HeapNodes[HeapSize]
					HeapSize -= 1
					local Index = 1
					while true do
						local Child = Index * 2
						if Child > HeapSize then
							break
						end
						if Child < HeapSize and HeapKeys[Child + 1] < HeapKeys[Child] then
							Child += 1
						end
						if Key <= HeapKeys[Child] then
							break
						end
						HeapKeys[Index] = HeapKeys[Child]
						HeapNodes[Index] = HeapNodes[Child]
						Index = Child
					end
					HeapKeys[Index] = Key
					HeapNodes[Index] = Node
					return TopKey, TopNode
				end
				local function Heuristic(Node)
					local X, Y = (Node - 1) % Size, (Node - 1) // Size
					return (Size - 1 - X) + (Size - 1 - Y)
				end
				local Cost = { [Start] = 0 }
				local Closed = {}
				local Sequence = 0
				local Expanded = 0
				Push(Heuristic(Start) * 100000, Start)
				while HeapSize > 0 do
					local _, Node = Pop()
					if not Closed[Node] then
						Closed[Node] = true
						Expanded += 1
						if Node == Goal then
							return Expanded * 1000 + Cost[Node]
						end
						local X, Y = (Node - 1) % Size, (Node - 1) // Size
						for Direction = 1, 4 do
							local NX = X + (if Direction == 1 then 1 elseif Direction == 2 then -1 else 0)
							local NY = Y + (if Direction == 3 then 1 elseif Direction == 4 then -1 else 0)
							if NX >= 0 and NX < Size and NY >= 0 and NY < Size then
								local Next = NY * Size + NX + 1
								if not Walls[Next] and not Closed[Next] then
									local NewCost = Cost[Node] + 1
									if Cost[Next] == nil or NewCost < Cost[Next] then
										Cost[Next] = NewCost
										Sequence += 1
										Push((NewCost + Heuristic(Next)) * 100000 + Sequence, Next)
									end
								end
							end
						end
					end
				end
				return Expanded * 1000 - 1
			end
			return function(N)
				local Total = 0
				for Round = 1, N do
					Total += Search(Round * 13)
				end
				return Total
			end
		]=],
	},
	{
		Name = "realworld/game-of-life",
		Iterations = 14,
		Source = [=[
			local Width = 20
			return function(N)
				local Grid = {}
				local Seed = 23
				for Index = 1, Width * Width do
					Seed = Seed * 16807 % 2147483647
					Grid[Index] = if Seed % 3 == 0 then 1 else 0
				end
				local Scratch = table.create(Width * Width, 0)
				for _ = 1, N do
					for Y = 0, Width - 1 do
						local Above = (Y - 1) % Width * Width
						local Here = Y * Width
						local Below = (Y + 1) % Width * Width
						for X = 0, Width - 1 do
							local Left = (X - 1) % Width
							local Right = (X + 1) % Width
							local Neighbors = Grid[Above + Left + 1] + Grid[Above + X + 1] + Grid[Above + Right + 1]
								+ Grid[Here + Left + 1] + Grid[Here + Right + 1]
								+ Grid[Below + Left + 1] + Grid[Below + X + 1] + Grid[Below + Right + 1]
							local Alive = Grid[Here + X + 1]
							if Neighbors == 3 or (Alive == 1 and Neighbors == 2) then
								Scratch[Here + X + 1] = 1
							else
								Scratch[Here + X + 1] = 0
							end
						end
					end
					Grid, Scratch = Scratch, Grid
				end
				local Live, Hash = 0, 0
				for Index = 1, Width * Width do
					Live += Grid[Index]
					Hash = (Hash * 31 + Grid[Index] * Index) % 1000003
				end
				return Live * 1000003 + Hash
			end
		]=],
	},
	{
		Name = "realworld/bfs-maze",
		Iterations = 14,
		Source = [=[
			local Size = 24
			return function(N)
				local Total = 0
				local Seed = 71
				for Round = 1, N do
					local Walls = {}
					for Index = 1, Size * Size do
						Seed = Seed * 16807 % 2147483647
						Walls[Index] = Seed % 100 < 28
					end
					Walls[1] = false
					local Distance = { [1] = 0 }
					local Queue = { 1 }
					local Head, Tail = 1, 1
					local Farthest = 0
					while Head <= Tail do
						local Node = Queue[Head]
						Head += 1
						local X, Y = (Node - 1) % Size, (Node - 1) // Size
						local Base = Distance[Node] + 1
						if X > 0 and not Walls[Node - 1] and Distance[Node - 1] == nil then
							Distance[Node - 1] = Base
							Tail += 1
							Queue[Tail] = Node - 1
						end
						if X < Size - 1 and not Walls[Node + 1] and Distance[Node + 1] == nil then
							Distance[Node + 1] = Base
							Tail += 1
							Queue[Tail] = Node + 1
						end
						if Y > 0 and not Walls[Node - Size] and Distance[Node - Size] == nil then
							Distance[Node - Size] = Base
							Tail += 1
							Queue[Tail] = Node - Size
						end
						if Y < Size - 1 and not Walls[Node + Size] and Distance[Node + Size] == nil then
							Distance[Node + Size] = Base
							Tail += 1
							Queue[Tail] = Node + Size
						end
						if Base - 1 > Farthest then
							Farthest = Base - 1
						end
					end
					Total += Tail * 100 + Farthest
				end
				return Total
			end
		]=],
	},
	{
		Name = "realworld/lcs-dynamic-programming",
		Iterations = 12,
		Source = [=[
			local function RandomText(Length, Seed)
				local Bytes = {}
				for Index = 1, Length do
					Seed = Seed * 16807 % 2147483647
					Bytes[Index] = Seed % 4 + 97
				end
				return Bytes
			end
			return function(N)
				local Total = 0
				for Round = 1, N do
					local A = RandomText(45, Round)
					local B = RandomText(45, Round * 7 + 1)
					local Table = {}
					for I = 0, #A do
						Table[I] = table.create(#B + 1, 0)
						Table[I][0] = 0
					end
					for I = 1, #A do
						for J = 1, #B do
							if A[I] == B[J] then
								Table[I][J] = Table[I - 1][J - 1] + 1
							else
								Table[I][J] = math.max(Table[I - 1][J], Table[I][J - 1])
							end
						end
					end
					Total += Table[#A][#B]
				end
				return Total
			end
		]=],
	},
	{
		Name = "realworld/lcs-memoized-recursion",
		Iterations = 20,
		Source = [=[
			return function(N)
				local Total = 0
				for Round = 1, N do
					local Seed = Round * 5
					local A, B = {}, {}
					for Index = 1, 24 do
						Seed = Seed * 16807 % 2147483647
						A[Index] = Seed % 3
						Seed = Seed * 16807 % 2147483647
						B[Index] = Seed % 3
					end
					local Cache = {}
					local Solve
					Solve = function(I, J)
						if I > 24 or J > 24 then
							return 0
						end
						local Key = I * 100 + J
						local Cached = Cache[Key]
						if Cached then
							return Cached
						end
						local Result
						if A[I] == B[J] then
							Result = 1 + Solve(I + 1, J + 1)
						else
							Result = math.max(Solve(I + 1, J), Solve(I, J + 1))
						end
						Cache[Key] = Result
						return Result
					end
					Total += Solve(1, 1)
				end
				return Total
			end
		]=],
	},
	{
		Name = "realworld/knapsack",
		Iterations = 20,
		Source = [=[
			return function(N)
				local Total = 0
				local Seed = 29
				for Round = 1, N do
					local Weights, Values = {}, {}
					for Item = 1, 24 do
						Seed = Seed * 16807 % 2147483647
						Weights[Item] = Seed % 15 + 3
						Seed = Seed * 16807 % 2147483647
						Values[Item] = Seed % 50 + 5
					end
					local Capacity = 90
					local Best = table.create(Capacity + 1, 0)
					for Item = 1, 24 do
						local Weight, Value = Weights[Item], Values[Item]
						for Space = Capacity, Weight, -1 do
							local Candidate = Best[Space - Weight + 1] + Value
							if Candidate > Best[Space + 1] then
								Best[Space + 1] = Candidate
							end
						end
					end
					Total += Best[Capacity + 1]
				end
				return Total
			end
		]=],
	},
	{
		Name = "realworld/levenshtein",
		Iterations = 10,
		Source = [=[
			local function RandomWord(Length, Seed)
				local Parts = {}
				for Index = 1, Length do
					Seed = Seed * 16807 % 2147483647
					Parts[Index] = string.char(97 + Seed % 5)
				end
				return table.concat(Parts)
			end
			local function Distance(A, B)
				local Previous, Current = {}, {}
				for J = 0, #B do
					Previous[J] = J
				end
				for I = 1, #A do
					Current[0] = I
					local ByteA = string.byte(A, I)
					for J = 1, #B do
						local Cost = if ByteA == string.byte(B, J) then 0 else 1
						Current[J] = math.min(Previous[J] + 1, Current[J - 1] + 1, Previous[J - 1] + Cost)
					end
					Previous, Current = Current, Previous
				end
				return Previous[#B]
			end
			return function(N)
				local Total = 0
				for Round = 1, N do
					Total += Distance(RandomWord(40, Round), RandomWord(36, Round + 100))
				end
				return Total
			end
		]=],
	},
	{
		Name = "realworld/word-frequency",
		Iterations = 200,
		Source = [=[
			local Vocabulary = { "lua", "luau", "table", "string", "closure", "coroutine", "vector", "buffer", "upvalue", "metatable", "bytecode", "register" }
			return function(N)
				local Seed = 41
				local Words = {}
				for Index = 1, 120 do
					Seed = Seed * 16807 % 2147483647
					Words[Index] = Vocabulary[Seed % 12 + 1]
				end
				local Text = table.concat(Words, " ")
				local Total = 0
				for Round = 1, N do
					local Counts = {}
					for Word in string.gmatch(Text, "%a+") do
						Counts[Word] = (Counts[Word] or 0) + 1
					end
					local Keys = {}
					for Word in pairs(Counts) do
						Keys[#Keys + 1] = Word
					end
					table.sort(Keys, function(a, b)
						if Counts[a] ~= Counts[b] then
							return Counts[a] > Counts[b]
						end
						return a < b
					end)
					for Rank = 1, 5 do
						Total += Counts[Keys[Rank]] * Rank + #Keys[Rank]
					end
					Total += Round
				end
				return Total
			end
		]=],
	},
	{
		Name = "realworld/bank-simulation",
		Iterations = 3600,
		Source = [=[
			local Account = {}
			Account.__index = Account
			function Account.new(Id, Balance)
				return setmetatable({ Id = Id, Balance = Balance, History = {} }, Account)
			end
			function Account:Deposit(Amount)
				self.Balance += Amount
				self.History[#self.History + 1] = Amount
			end
			function Account:Withdraw(Amount)
				if Amount > self.Balance then
					error({ Code = "INSUFFICIENT", Need = Amount - self.Balance })
				end
				self.Balance -= Amount
				self.History[#self.History + 1] = -Amount
			end
			local Savings = setmetatable({}, { __index = Account })
			Savings.__index = Savings
			function Savings.new(Id, Balance, Rate)
				local self = Account.new(Id, Balance)
				self.Rate = Rate
				return setmetatable(self, Savings)
			end
			function Savings:Withdraw(Amount)
				if Amount > 500 then
					error({ Code = "LIMIT", Need = Amount - 500 })
				end
				Account.Withdraw(self, Amount)
			end
			function Savings:AddInterest()
				self:Deposit(self.Balance * self.Rate // 1)
			end
			local function Transfer(From, To, Amount)
				local Ok, Err = pcall(From.Withdraw, From, Amount)
				if not Ok then
					return Err
				end
				To:Deposit(Amount)
				return nil
			end
			return function(N)
				local Accounts = {}
				for Index = 1, 8 do
					Accounts[Index] = if Index % 2 == 0 then Savings.new(Index, 1000, 0.02) else Account.new(Index, 800)
				end
				local Seed = 53
				local Failures = 0
				local FailureNeed = 0
				for Step = 1, N do
					Seed = Seed * 16807 % 2147483647
					local From = Accounts[Seed % 8 + 1]
					Seed = Seed * 16807 % 2147483647
					local To = Accounts[Seed % 8 + 1]
					Seed = Seed * 16807 % 2147483647
					local Err = Transfer(From, To, Seed % 700)
					if Err then
						Failures += 1
						FailureNeed += Err.Need
					end
					if Step % 50 == 0 then
						for _, Item in ipairs(Accounts) do
							if Item.AddInterest then
								Item:AddInterest()
							end
						end
					end
				end
				local Total, Entries = 0, 0
				for _, Item in ipairs(Accounts) do
					Total += Item.Balance
					Entries += #Item.History
				end
				return Total + Failures * 1000003 + FailureNeed + Entries * 7
			end
		]=],
	},
	{
		Name = "realworld/n-queens",
		Iterations = 8,
		Source = [=[
			local function Solve(Size)
				local Columns, Diagonal1, Diagonal2 = {}, {}, {}
				local Count = 0
				local function Place(Row)
					if Row > Size then
						Count += 1
						return
					end
					for Column = 1, Size do
						local D1, D2 = Row + Column, Row - Column + Size
						if not Columns[Column] and not Diagonal1[D1] and not Diagonal2[D2] then
							Columns[Column] = true
							Diagonal1[D1] = true
							Diagonal2[D2] = true
							Place(Row + 1)
							Columns[Column] = false
							Diagonal1[D1] = false
							Diagonal2[D2] = false
						end
					end
				end
				Place(1)
				return Count
			end
			return function(N)
				return Solve(N)
			end
		]=],
	},
	{
		Name = "realworld/n-queens-bitmask",
		Iterations = 9,
		Source = [=[
			local function Solve(Size)
				local Full = bit32.lshift(1, Size) - 1
				local function Place(Columns, Left, Right)
					if Columns == Full then
						return 1
					end
					local Count = 0
					local Free = bit32.band(bit32.bnot(bit32.bor(Columns, Left, Right)), Full)
					while Free ~= 0 do
						local Bit = bit32.band(Free, -Free)
						Free = bit32.bxor(Free, Bit)
						Count += Place(bit32.bor(Columns, Bit), bit32.band(bit32.lshift(bit32.bor(Left, Bit), 1), Full), bit32.rshift(bit32.bor(Right, Bit), 1))
					end
					return Count
				end
				return Place(0, 0, 0)
			end
			return function(N)
				return Solve(N)
			end
		]=],
	},
	{
		Name = "realworld/permutations",
		Iterations = 7,
		Source = [=[
			return function(N)
				local Items = {}
				for Index = 1, N do
					Items[Index] = Index
				end
				local Count, Sum = 0, 0
				local function Permute(Size)
					if Size == 1 then
						Count += 1
						Sum = (Sum + Items[1] * 3 + Items[N] * 5 + Items[N // 2] * 7) % 1000003
						return
					end
					for Index = 1, Size do
						Permute(Size - 1)
						local Swap = if Size % 2 == 0 then Index else 1
						Items[Swap], Items[Size] = Items[Size], Items[Swap]
					end
				end
				Permute(N)
				return Count * 1000003 + Sum
			end
		]=],
	},
	{
		Name = "realworld/tower-of-hanoi",
		Iterations = 12,
		Source = [=[
			return function(N)
				local Pegs = { {}, {}, {} }
				for Disk = N, 1, -1 do
					Pegs[1][#Pegs[1] + 1] = Disk
				end
				local Moves, Check = 0, 0
				local function Move(Count, From, To, Via)
					if Count == 0 then
						return
					end
					Move(Count - 1, From, Via, To)
					local Disk = table.remove(Pegs[From])
					local Target = Pegs[To]
					assert(#Target == 0 or Target[#Target] > Disk)
					Target[#Target + 1] = Disk
					Moves += 1
					Check = (Check * 3 + Disk + To) % 1000003
					Move(Count - 1, Via, To, From)
				end
				Move(N, 1, 3, 2)
				return Moves * 1000003 + Check + #Pegs[3]
			end
		]=],
	},
	{
		Name = "realworld/brainfuck-interpreter",
		Iterations = 30,
		Source = [=[
			local Program = "++++++++[>++++[>++>+++>+++>+<<<<-]>+>+>->>+[<]<-]>>.>---.+++++++..+++.>>.<-.<.+++.------.--------.>>+.>++."
			local Jumps = {}
			do
				local Stack = {}
				for Position = 1, #Program do
					local Character = string.byte(Program, Position)
					if Character == 91 then
						Stack[#Stack + 1] = Position
					elseif Character == 93 then
						local Open = table.remove(Stack)
						Jumps[Open] = Position
						Jumps[Position] = Open
					end
				end
			end
			local Codes = {}
			for Position = 1, #Program do
				Codes[Position] = string.byte(Program, Position)
			end
			local function Run()
				local Tape = table.create(32, 0)
				local Pointer, Counter = 1, 1
				local Output = {}
				local Length = #Codes
				while Counter <= Length do
					local Code = Codes[Counter]
					if Code == 43 then
						Tape[Pointer] = (Tape[Pointer] + 1) % 256
					elseif Code == 45 then
						Tape[Pointer] = (Tape[Pointer] - 1) % 256
					elseif Code == 62 then
						Pointer += 1
					elseif Code == 60 then
						Pointer -= 1
					elseif Code == 46 then
						Output[#Output + 1] = string.char(Tape[Pointer])
					elseif Code == 91 then
						if Tape[Pointer] == 0 then
							Counter = Jumps[Counter]
						end
					elseif Code == 93 then
						if Tape[Pointer] ~= 0 then
							Counter = Jumps[Counter]
						end
					end
					Counter += 1
				end
				return table.concat(Output)
			end
			return function(N)
				local Total = 0
				for Round = 1, N do
					local Output = Run()
					Total += #Output + string.byte(Output, 1 + Round % 5)
				end
				return Total
			end
		]=],
	},
	{
		Name = "realworld/stack-vm-interpreter",
		Iterations = 1200,
		Source = [=[
			local Ops, Args = {}, {}
			local function Emit(Op, Arg)
				Ops[#Ops + 1] = Op
				Args[#Ops] = Arg or 0
				return #Ops
			end
			Emit(1, 0)
			Emit(3, 0)
			Emit(1, 1)
			Emit(3, 1)
			local LoopStart = #Ops + 1
			Emit(2, 1)
			Emit(2, 2)
			Emit(10)
			local ExitJump = Emit(8, 0)
			Emit(2, 0)
			Emit(2, 1)
			Emit(2, 1)
			Emit(6)
			Emit(1, 7)
			Emit(7)
			Emit(4)
			Emit(3, 0)
			Emit(2, 1)
			Emit(1, 1)
			Emit(4)
			Emit(3, 1)
			Emit(9, LoopStart)
			Args[ExitJump] = #Ops + 1
			Emit(2, 0)
			Emit(11)
			local function Run(Limit)
				local Stack, Slots = {}, { 0, 0, Limit + 1 }
				local Top, Pc = 0, 1
				while true do
					local Op = Ops[Pc]
					Pc += 1
					if Op == 1 then
						Top += 1
						Stack[Top] = Args[Pc - 1]
					elseif Op == 2 then
						Top += 1
						Stack[Top] = Slots[Args[Pc - 1] + 1]
					elseif Op == 3 then
						Slots[Args[Pc - 1] + 1] = Stack[Top]
						Top -= 1
					elseif Op == 4 then
						Stack[Top - 1] += Stack[Top]
						Top -= 1
					elseif Op == 5 then
						Stack[Top - 1] -= Stack[Top]
						Top -= 1
					elseif Op == 6 then
						Stack[Top - 1] *= Stack[Top]
						Top -= 1
					elseif Op == 7 then
						Stack[Top - 1] %= Stack[Top]
						Top -= 1
					elseif Op == 8 then
						local Value = Stack[Top]
						Top -= 1
						if Value == 0 then
							Pc = Args[Pc - 1]
						end
					elseif Op == 9 then
						Pc = Args[Pc - 1]
					elseif Op == 10 then
						Stack[Top - 1] = if Stack[Top - 1] < Stack[Top] then 1 else 0
						Top -= 1
					else
						return Stack[Top]
					end
				end
			end
			return function(N)
				return Run(N)
			end
		]=],
	},
	{
		Name = "realworld/hash-table-open-addressing",
		Iterations = 12,
		Source = [=[
			local Capacity = 256
			local function Hash(Key)
				local Value = 2166136261
				for Index = 1, #Key do
					Value = bit32.bxor(Value, string.byte(Key, Index))
					Value = bit32.band(Value * 16777619, 0xFFFFFFFF)
				end
				return Value
			end
			return function(N)
				local Probes, Sum = 0, 0
				for Round = 1, N do
					local Keys, Values = table.create(Capacity, false), table.create(Capacity, 0)
					for Index = 1, 150 do
						local Key = `key{Index * Round}`
						local Slot = Hash(Key) % Capacity + 1
						while Keys[Slot] and Keys[Slot] ~= Key do
							Slot = Slot % Capacity + 1
							Probes += 1
						end
						Keys[Slot] = Key
						Values[Slot] = Index
					end
					for Index = 1, 150 do
						local Key = `key{Index * Round}`
						local Slot = Hash(Key) % Capacity + 1
						while Keys[Slot] ~= Key do
							Slot = Slot % Capacity + 1
							Probes += 1
						end
						Sum += Values[Slot]
					end
				end
				return Sum * 1000 + Probes
			end
		]=],
	},
	{
		Name = "realworld/raytrace-spheres",
		Iterations = 45,
		Source = [=[
			local Spheres = {
				{ Center = vector.create(0, 0, -5), Radius = 1.5, Shade = 0.9 },
				{ Center = vector.create(2.5, 0.5, -6), Radius = 1.0, Shade = 0.6 },
				{ Center = vector.create(-2.5, -0.5, -4), Radius = 0.8, Shade = 0.4 },
			}
			local Light = vector.normalize(vector.create(1, 1, 1))
			return function(N)
				local Total = 0
				local Origin = vector.zero
				for Py = 1, N do
					for Px = 1, N do
						local Direction = vector.normalize(vector.create((Px / N - 0.5) * 2, (Py / N - 0.5) * 2, -1))
						local BestDistance = math.huge
						local BestSphere
						for _, Sphere in Spheres do
							local Offset = Origin - Sphere.Center
							local B = vector.dot(Offset, Direction)
							local C = vector.dot(Offset, Offset) - Sphere.Radius * Sphere.Radius
							local Discriminant = B * B - C
							if Discriminant > 0 then
								local Distance = -B - math.sqrt(Discriminant)
								if Distance > 0 and Distance < BestDistance then
									BestDistance = Distance
									BestSphere = Sphere
								end
							end
						end
						if BestSphere then
							local Hit = Direction * BestDistance
							local Normal = vector.normalize(Hit - BestSphere.Center)
							local Lambert = math.max(0, vector.dot(Normal, Light))
							Total += math.floor((0.1 + Lambert * BestSphere.Shade) * 255)
						end
					end
				end
				return Total
			end
		]=],
	},
}

return Workloads
