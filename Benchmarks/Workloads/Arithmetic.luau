--!optimize 2
--!strict

--[[
	Arithmetic workloads: register and constant operand forms, division and modulo variants, bit32, math library, and vectors.
]]

const Workloads = {
	{
		Name = "arithmetic/add-sub-mul-registers",
		Iterations = 30000,
		Source = [=[
			return function(N)
				local A = 3
				local B = 7
				local C = 11
				for Index = 1, N do
					A = A + B
					B = B * C % 1009
					C = C - A % 5
					A = A - C + Index
					C = C + B
					A = A % 100003
				end
				return A + B + C
			end
		]=],
	},
	{
		Name = "arithmetic/constant-operand-forms",
		Iterations = 12000,
		Source = [=[
			return function(N)
				local Sum = 0
				for Index = 1, N do
					local X = Index
					Sum += X + 5
					Sum += X - 3
					Sum += X * 7
					Sum += 5 - X
					Sum += 100 / X
					Sum += X / 4
					Sum += X % 13
					Sum += X ^ 2
					Sum += X // 3
					Sum += 7 * X
					Sum += 9 + X
					Sum = Sum % 1000003
				end
				return Sum
			end
		]=],
	},
	{
		Name = "arithmetic/float-division",
		Iterations = 35000,
		Source = [=[
			return function(N)
				local Sum = 0
				for Index = 1, N do
					Sum += Index / 3 + 1 / Index + Index / (Index + 1.5)
				end
				return Sum
			end
		]=],
	},
	{
		Name = "arithmetic/modulo",
		Iterations = 15000,
		Source = [=[
			return function(N)
				local Sum = 0
				for Index = 1, N do
					local Divisor = Index % 17 + 1
					Sum += Index % Divisor
					Sum += -Index % Divisor
					Sum += Index % -Divisor
					Sum += (Index + 0.5) % 3
					Sum += -7.25 % Divisor
					Sum += Index % 10
					Sum += -Index % 10
				end
				return Sum
			end
		]=],
	},
	{
		Name = "arithmetic/floor-division",
		Iterations = 15000,
		Source = [=[
			return function(N)
				local Sum = 0
				for Index = 1, N do
					local Divisor = Index % 9 + 1
					Sum += Index // Divisor
					Sum += -Index // Divisor
					Sum += Index // -Divisor
					Sum += (Index + 0.75) // 2
					Sum += Index // 4
					Sum += -Index // 4
					Sum += Index // 0.5
				end
				return Sum
			end
		]=],
	},
	{
		Name = "arithmetic/division-by-zero-special-values",
		Iterations = 20000,
		Source = [=[
			return function(N)
				local Zero = 0
				local Count = 0
				for Index = 1, N do
					local A = Index / Zero
					local B = -Index / Zero
					local C = Zero / Zero
					local D = Index // Zero
					local E = Index % math.huge
					if A == math.huge and B == -math.huge then
						Count += 1
					end
					if C ~= C then
						Count += 2
					end
					if D == math.huge then
						Count += 4
					end
					Count += E % 3
				end
				return Count
			end
		]=],
	},
	{
		Name = "arithmetic/pow",
		Iterations = 20000,
		Source = [=[
			return function(N)
				local Sum = 0
				for Index = 1, N do
					local Exponent = Index % 5
					Sum += Index ^ 2 + Index ^ 0.5 + 2 ^ Exponent + (Index % 7) ^ Exponent + Index ^ -1
				end
				return Sum
			end
		]=],
	},
	{
		Name = "arithmetic/unary-minus-and-not",
		Iterations = 28000,
		Source = [=[
			return function(N)
				local Sum = 0
				local Flag = false
				for Index = 1, N do
					local Value = -Index
					Sum += -Value + (-(Index % 3))
					Flag = not Flag
					if not Flag then
						Sum += 1
					end
				end
				return Sum
			end
		]=],
	},
	{
		Name = "arithmetic/compound-assignment",
		Iterations = 28000,
		Source = [=[
			return function(N)
				local Value = 1
				local Float = 1.5
				for Index = 1, N do
					Value += Index
					Value -= 3
					Value *= 2
					Value //= 3
					Value %= 100003
					Float /= 1.01
					Float ^= 1.001
					Float += 0.25
				end
				return Value + Float
			end
		]=],
	},
	{
		Name = "arithmetic/int-float-mixed",
		Iterations = 24000,
		Source = [=[
			return function(N)
				local Sum = 0
				for Index = 1, N do
					local Whole = Index * 1000003
					local Fraction = Index + 0.125
					Sum += Whole * Fraction % 1000
					Sum += (Whole + 0.5) - (Fraction * 2)
					Sum += 2 ^ 53 + Index - 2 ^ 53
				end
				return Sum
			end
		]=],
	},
	{
		Name = "arithmetic/bit32-basic",
		Iterations = 8000,
		Source = [=[
			return function(N)
				local Sum = 0
				for Index = 1, N do
					local A = Index * 2654435761 % 4294967296
					local B = bit32.bxor(A, Index)
					Sum += bit32.band(A, 0xFFFF) + bit32.bor(B, 0xF0F0) % 1024
					Sum += bit32.bnot(Index) % 4096
					Sum += bit32.lshift(Index, 3) + bit32.rshift(A, 12) % 100
					Sum += bit32.arshift(A, 4) % 1000
					Sum += (if bit32.btest(A, 0x100) then 1 else 0)
					Sum = Sum % 1000003
				end
				return Sum
			end
		]=],
	},
	{
		Name = "arithmetic/bit32-advanced",
		Iterations = 8000,
		Source = [=[
			return function(N)
				local Sum = 0
				for Index = 1, N do
					local A = Index * 2654435761 % 4294967296
					Sum += bit32.lrotate(A, Index % 32) % 1000
					Sum += bit32.rrotate(A, 5) % 1000
					Sum += bit32.extract(A, 4, 8) + bit32.extract(A, Index % 20)
					Sum += bit32.replace(A, Index, 8, 6) % 1000
					Sum += bit32.countlz(A) + bit32.countrz(A + 1)
					Sum += bit32.byteswap(A) % 1000
					Sum = Sum % 1000003
				end
				return Sum
			end
		]=],
	},
	{
		Name = "arithmetic/bit-hash-mixing",
		Iterations = 12000,
		Source = [=[
			return function(N)
				local Hash = 2166136261
				for Index = 1, N do
					Hash = bit32.bxor(Hash, Index % 256)
					Hash = bit32.band(Hash * 16777619, 0xFFFFFFFF)
					Hash = bit32.bxor(Hash, bit32.rshift(Hash, 13))
					Hash = bit32.lrotate(Hash, 5)
				end
				return Hash
			end
		]=],
	},
	{
		Name = "arithmetic/math-fastcalls",
		Iterations = 6000,
		Source = [=[
			return function(N)
				local Sum = 0
				for Index = 1, N do
					local X = Index / 10
					Sum += math.abs(-X) + math.floor(X) + math.ceil(X) + math.sqrt(X)
					Sum += math.sin(X) + math.cos(X)
					Sum += math.max(X, 5) + math.min(X, 50) + math.max(X, 3, 9)
					Sum += math.clamp(X, 10, 20) + math.sign(X - 100) + math.round(X)
				end
				return Sum
			end
		]=],
	},
	{
		Name = "arithmetic/math-library-misc",
		Iterations = 3000,
		Source = [=[
			return function(N)
				local Sum = 0
				for Index = 1, N do
					local X = Index / 7 + 1
					Sum += math.log(X) + math.log(X, 2) + math.log10(X) + math.exp(X / 10)
					Sum += math.atan2(X, 3) + math.atan(X) + math.tan(X / 50) + math.asin(1 / X) + math.acos(1 / X)
					Sum += math.fmod(X, 3) + math.fmod(-X, 3) + math.pow(X, 1.5)
					local Whole, Fraction = math.modf(X)
					Sum += Whole + Fraction
					local Mantissa, Exponent = math.frexp(X)
					Sum += Mantissa + Exponent + math.ldexp(0.5, Index % 8)
					Sum += math.deg(X) + math.rad(X) + math.cosh(X / 20) + math.sinh(X / 20) + math.tanh(X / 20)
					Sum += math.lerp(0, 10, X / 100) + math.noise(X, 0.5)
				end
				return Sum
			end
		]=],
	},
	{
		Name = "arithmetic/math-aliased-calls",
		Iterations = 14000,
		Source = [=[
			local Sqrt = math.sqrt
			local Floor = math.floor
			local Max = math.max
			local Band = bit32.band
			return function(N)
				local Sum = 0
				for Index = 1, N do
					Sum += Sqrt(Index) + Floor(Index / 3) + Max(Index, 100, 7) + Band(Index, 255)
				end
				return Sum
			end
		]=],
	},
	{
		Name = "arithmetic/math-random-seeded",
		Iterations = 25000,
		Source = [=[
			return function(N)
				math.randomseed(20240601)
				local Sum = 0
				for Index = 1, N do
					Sum += math.random(1, 100) + math.random(10) + math.random() * 10
				end
				return Sum
			end
		]=],
	},
	{
		Name = "arithmetic/gcd-and-digits",
		Iterations = 3000,
		Source = [=[
			local function Gcd(a, b)
				while b ~= 0 do
					a, b = b, a % b
				end
				return a
			end
			return function(N)
				local Sum = 0
				for Index = 1, N do
					Sum += Gcd(Index * 7, 360) + Gcd(Index, Index + 12)
					local Value = Index * 12345
					while Value > 0 do
						Sum += Value % 10
						Value //= 10
					end
				end
				return Sum
			end
		]=],
	},
	{
		Name = "arithmetic/vector-operators",
		Iterations = 25000,
		Source = [=[
			return function(N)
				local Position = vector.create(0, 0, 0)
				local Velocity = vector.create(1, 2, 3)
				local Scale = vector.create(0.5, 0.25, 2)
				for Index = 1, N do
					Position = Position + Velocity * 0.1
					Velocity = Velocity - Position * 0.01
					Velocity = Velocity * Scale / 1.01
					Position = -Position + Velocity // 7
				end
				return Position.x + Position.y + Position.z + Velocity.x + Velocity.y + Velocity.z
			end
		]=],
	},
	{
		Name = "arithmetic/vector-library",
		Iterations = 4000,
		Source = [=[
			return function(N)
				local Sum = 0
				local Basis = vector.create(1, 0, 0)
				for Index = 1, N do
					local A = vector.create(Index, Index % 7, 3)
					local B = vector.create(2, 1, Index % 5 + 1)
					Sum += vector.dot(A, B) + vector.magnitude(A)
					local Cross = vector.cross(A, B)
					local Unit = vector.normalize(A)
					Sum += Cross.x + Cross.y + Cross.z + Unit.x + Unit.y + Unit.z
					Sum += vector.angle(A, Basis) + vector.floor(A * 0.3).x + vector.max(A, B).z + vector.min(A, B).y
					Sum += vector.abs(-A).x + vector.sign(B - A).x + vector.clamp(A, vector.zero, vector.one * 4).x
				end
				return Sum
			end
		]=],
	},
	{
		Name = "arithmetic/vector-fields-and-compare",
		Iterations = 16000,
		Source = [=[
			local Origin = vector.create(0, 0, 0)
			local Fixed = vector.create(1, 2, 3)
			return function(N)
				local Count = 0
				local Sum = 0
				for Index = 1, N do
					local Current = vector.create(Index % 3, Index % 5, Index % 7)
					Sum += Current.x * 100 + Current.y * 10 + Current.z
					if Current == Fixed then
						Count += 1
					end
					if Current ~= Origin then
						Count += 2
					end
				end
				return Sum + Count
			end
		]=],
	},
	{
		Name = "arithmetic/vector-rotation-integration",
		Iterations = 18000,
		Source = [=[
			return function(N)
				local Point = vector.create(1, 0, 0)
				local Axis = vector.create(0, 0, 1)
				local Cosine = math.cos(0.01)
				local Sine = math.sin(0.01)
				for Index = 1, N do
					local Parallel = Axis * vector.dot(Point, Axis)
					local Perpendicular = Point - Parallel
					Point = Parallel + Perpendicular * Cosine + vector.cross(Axis, Perpendicular) * Sine
				end
				return Point.x + Point.y + Point.z
			end
		]=],
	},
}

return Workloads
