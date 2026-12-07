--!strict
--!optimize 2
--!native

--[[
	Evaluates builtin calls and library constants at compile time.

	Invariants
		Results carry the bits upstream's C++ produces on x86-64, including its integer conversions of out of range and
		NaN arguments. Transcendental functions are the host's.

	Design Notes
		Builtin ids are `LuauBuiltinFunction` values.
]]

const Constants = require("./Constants")

const ConstantUnknown = 0
const ConstantNil = 1
const ConstantBoolean = 2
const ConstantNumber = 3
const ConstantVectorf = 4
const ConstantString = 6

--// values of `LuauBuiltinFunction`
const BuiltinMathAtan2 = 5
const BuiltinMathFloor = 12
const BuiltinMathFmod = 13
const BuiltinMathLdexp = 15
const BuiltinMathLog = 17
const BuiltinMathMax = 18
const BuiltinMathMin = 19
const BuiltinMathPow = 21
const BuiltinBit32Arshift = 28
const BuiltinBit32Band = 29
const BuiltinBit32Bnot = 30
const BuiltinBit32Bor = 31
const BuiltinBit32Bxor = 32
const BuiltinBit32Btest = 33
const BuiltinBit32Extract = 34
const BuiltinBit32Lrotate = 35
const BuiltinBit32Lshift = 36
const BuiltinBit32Replace = 37
const BuiltinBit32Rrotate = 38
const BuiltinBit32Rshift = 39
const BuiltinType = 40
const BuiltinStringByte = 41
const BuiltinStringChar = 42
const BuiltinStringLen = 43
const BuiltinTypeof = 44
const BuiltinStringSub = 45
const BuiltinMathClamp = 46
const BuiltinVector = 54
const BuiltinMathLerp = 89
const BuiltinMathIsnan = 91
const BuiltinMathIsinf = 92
const BuiltinMathIsfinite = 93

const StringCharLimit = 128

--// builtins folded from exactly one number to the number the library function of the same name returns
const UnaryMath = {
	[2] = math.abs,
	[3] = math.acos,
	[4] = math.asin,
	[6] = math.atan,
	[7] = math.ceil,
	[8] = math.cosh,
	[9] = math.cos,
	[10] = math.deg,
	[11] = math.exp,
	[16] = math.log10,
	[22] = math.rad,
	[23] = math.sinh,
	[24] = math.sin,
	[25] = math.sqrt,
	[26] = math.tanh,
	[27] = math.tan,
	[47] = math.sign,
	[48] = math.round,
}

--// records are immutable, so fixed results can be shared
-- from BuiltinFolding.cpp:cvar
const Unknown = { kind = ConstantUnknown } :: Constants.Constant
-- from BuiltinFolding.cpp:cbool
const True = { kind = ConstantBoolean, value = true } :: Constants.Constant
-- from BuiltinFolding.cpp:cbool
const False = { kind = ConstantBoolean, value = false } :: Constants.Constant
-- from BuiltinFolding.cpp:cstring
const EmptyString = { kind = ConstantString, value = "" } :: Constants.Constant

--// `math.nan` leaves the sign and payload to the host; upstream's constant is the positive quiet NaN
const PositiveNan = buffer.readf64(buffer.fromstring("\0\0\0\0\0\0\248\127"), 0)

-- from BuiltinFolding.cpp:foldBuiltinMath
const LibraryConstants = {
	pi = { kind = ConstantNumber, value = math.pi } :: Constants.Constant,
	huge = { kind = ConstantNumber, value = math.huge } :: Constants.Constant,
	nan = { kind = ConstantNumber, value = PositiveNan } :: Constants.Constant,
	e = { kind = ConstantNumber, value = math.e } :: Constants.Constant,
	phi = { kind = ConstantNumber, value = math.phi } :: Constants.Constant,
	sqrt2 = { kind = ConstantNumber, value = math.sqrt2 } :: Constants.Constant,
	tau = { kind = ConstantNumber, value = math.tau } :: Constants.Constant,
}

-- from BuiltinFolding.cpp:ctype
const NameOfNil = { kind = ConstantString, value = "nil" } :: Constants.Constant
-- from BuiltinFolding.cpp:ctype
const NameOfBoolean = { kind = ConstantString, value = "boolean" } :: Constants.Constant
-- from BuiltinFolding.cpp:ctype
const NameOfNumber = { kind = ConstantString, value = "number" } :: Constants.Constant
-- from BuiltinFolding.cpp:ctype
const NameOfVector = { kind = ConstantString, value = "vector" } :: Constants.Constant
-- from BuiltinFolding.cpp:ctype
const NameOfString = { kind = ConstantString, value = "string" } :: Constants.Constant

const CharacterScratch = buffer.create(StringCharLimit)

-- from BuiltinFolding.cpp:cnum
const function Number(Value: number): Constants.Constant
	return { kind = ConstantNumber, value = Value }
end

--// C++ `int(double)` on x86-64: truncation, and INT_MIN for NaN or a value out of range
const function ToInt(Value: number): number
	if Value > -2147483649 and Value < 2147483648 then
		return (math.modf(Value))
	end

	return -2147483648
end

--// goes through a signed 64-bit integer, whose out of range result has zero low bits; `bit32` leaves that range to the host
-- from BuiltinFolding.cpp:bit32
const function ToBit32(Value: number): number
	if Value >= -9223372036854775808 and Value < 9223372036854775808 then
		return math.modf(Value) % 4294967296
	end

	return 0
end

--// `type` of a constant; `typeof` differs only for vectors
-- from BuiltinFolding.cpp:ctype, ctypeof
const function TypeName(Value: Constants.Constant): Constants.Constant
	const Kind = Value.kind

	if Kind == ConstantNil then
		return NameOfNil
	elseif Kind == ConstantBoolean then
		return NameOfBoolean
	elseif Kind == ConstantNumber then
		return NameOfNumber
	elseif Kind == ConstantVectorf then
		return NameOfVector
	elseif Kind == ConstantString then
		return NameOfString
	end

	return Unknown
end

--// the folds of `band`, `bor`, `bxor` and `btest`
-- from BuiltinFolding.cpp:foldBuiltin
const function FoldBitwise(Id: number, Arguments: { Constants.Constant }, Count: number): Constants.Constant
	const First = Arguments[1]

	if Count < 1 or First.kind ~= ConstantNumber then
		return Unknown
	end

	local Result = ToBit32(First.value :: number)

	for Index = 2, Count do
		const Argument = Arguments[Index]

		if Argument.kind ~= ConstantNumber then
			return Unknown
		end

		const Operand = ToBit32(Argument.value :: number)

		if Id == BuiltinBit32Bor then
			Result = bit32.bor(Result, Operand)
		elseif Id == BuiltinBit32Bxor then
			Result = bit32.bxor(Result, Operand)
		else
			Result = bit32.band(Result, Operand)
		end
	end

	if Id == BuiltinBit32Btest then
		return if Result ~= 0 then True else False
	end

	return Number(Result)
end

--// `math.min` and `math.max` are spelled out: which operand survives a NaN or a signed zero must match
-- from BuiltinFolding.cpp:foldBuiltin
const function FoldExtremum(Id: number, Arguments: { Constants.Constant }, Count: number): Constants.Constant
	const First = Arguments[1]

	if Count < 1 or First.kind ~= ConstantNumber then
		return Unknown
	end

	local Result = First.value :: number

	for Index = 2, Count do
		const Argument = Arguments[Index]

		if Argument.kind ~= ConstantNumber then
			return Unknown
		end

		const Operand = Argument.value :: number

		if Id == BuiltinMathMax then
			Result = if Operand > Result then Operand else Result
		else
			Result = if Operand < Result then Operand else Result
		end
	end

	return Number(Result)
end

--// `extract` and `replace`; `Position` is the index of the field argument, which the optional width follows
-- from BuiltinFolding.cpp:foldBuiltin
const function FoldBitField(Arguments: { Constants.Constant }, Count: number, Position: number): Constants.Constant
	if Count < Position then
		return Unknown
	end

	for Index = 1, math.min(Count, Position + 1) do
		if Arguments[Index].kind ~= ConstantNumber then
			return Unknown
		end
	end

	const Field = ToInt(Arguments[Position].value :: number)
	const Width = if Count == Position then 1 else ToInt(Arguments[Position + 1].value :: number)

	--// upstream adds in 32 bits, so a sum past INT_MAX wraps around and passes the range check
	const End = Field + Width

	if Field < 0 or Width <= 0 or (End > 32 and End <= 2147483647) then
		return Unknown
	end

	--// the shifts below take their counts modulo 32, as x86-64 does for the wrapped case
	const Shift = Field % 32
	const Mask = bit32.bnot(bit32.lshift(0xfffffffe, (Width - 1) % 32))
	const Source = ToBit32(Arguments[1].value :: number)

	if Position == 2 then
		return Number(bit32.band(bit32.rshift(Source, Shift), Mask))
	end

	const Inserted = bit32.lshift(bit32.band(ToBit32(Arguments[2].value :: number), Mask), Shift)

	return Number(bit32.bor(bit32.band(Source, bit32.bnot(bit32.lshift(Mask, Shift))), Inserted))
end

-- from BuiltinFolding.cpp:foldBuiltin
const function FoldStringChar(Arguments: { Constants.Constant }, Count: number): Constants.Constant
	if Count >= StringCharLimit then
		return Unknown
	end

	for Index = 1, Count do
		const Argument = Arguments[Index]

		if Argument.kind ~= ConstantNumber then
			return Unknown
		end

		const Code = ToInt(Argument.value :: number)

		if Code < 0 or Code > 255 then
			return Unknown
		end

		buffer.writeu8(CharacterScratch, Index - 1, Code)
	end

	return { kind = ConstantString, value = buffer.readstring(CharacterScratch, 0, Count) }
end

-- from BuiltinFolding.cpp:foldBuiltin
const function FoldStringSub(Arguments: { Constants.Constant }, Count: number): Constants.Constant
	if Count < 2 or Arguments[1].kind ~= ConstantString or Arguments[2].kind ~= ConstantNumber or (Count >= 3 and Arguments[3].kind ~= ConstantNumber) then
		return Unknown
	end

	const Text = Arguments[1].value :: string
	const Length = #Text
	local Start = ToInt(Arguments[2].value :: number)
	local Stop = if Count >= 3 then ToInt(Arguments[3].value :: number) else Length

	--// negative positions count back from the end
	if Start < 0 then
		Start += Length + 1
	end

	if Stop < 0 then
		Stop += Length + 1
	end

	if Stop < 1 then
		return EmptyString
	end

	Start = math.max(Start, 1)
	Stop = math.min(Stop, Length)

	if Start <= Stop then
		return { kind = ConstantString, value = string.sub(Text, Start, Stop) }
	end

	return EmptyString
end

--// components are rounded to float, as is `w`, which comparisons read before it reaches the constant pool
-- from BuiltinFolding.cpp:foldBuiltin, cvectorf
const function FoldVector(Arguments: { Constants.Constant }, Count: number): Constants.Constant
	if Count < 2 or Count > 4 then
		return Unknown
	end

	for Index = 1, Count do
		if Arguments[Index].kind ~= ConstantNumber then
			return Unknown
		end
	end

	const X = Arguments[1].value :: number
	const Y = Arguments[2].value :: number
	const Z = if Count >= 3 then Arguments[3].value :: number else 0
	const W = if Count == 4 then Arguments[4].value :: number else 0

	return { kind = ConstantVectorf, value = vector.create(X, Y, Z), w = vector.create(W, 0, 0).x }
end

--// FREXP and MODF are not folded since they return multiple values
-- from BuiltinFolding.cpp:foldBuiltin
const function FoldBuiltin(Id: number, Arguments: { Constants.Constant }, Count: number): Constants.Constant
	if const Operation = UnaryMath[Id] then
		if Count == 1 and Arguments[1].kind == ConstantNumber then
			return Number(Operation(Arguments[1].value :: number))
		end
	elseif Id == BuiltinMathFloor then
		if Count == 1 and Arguments[1].kind == ConstantNumber then
			return Number((Arguments[1].value :: number) // 1)
		end
	elseif Id == BuiltinMathAtan2 or Id == BuiltinMathFmod or Id == BuiltinMathPow or Id == BuiltinMathLdexp then
		if Count == 2 and Arguments[1].kind == ConstantNumber and Arguments[2].kind == ConstantNumber then
			const Left = Arguments[1].value :: number
			const Right = Arguments[2].value :: number

			if Id == BuiltinMathAtan2 then
				return Number(math.atan2(Left, Right))
			elseif Id == BuiltinMathFmod then
				return Number(math.fmod(Left, Right))
			elseif Id == BuiltinMathPow then
				return Number(Left ^ Right)
			end

			return Number(math.ldexp(Left, ToInt(Right)))
		end
	elseif Id == BuiltinMathLog then
		if Count == 1 and Arguments[1].kind == ConstantNumber then
			return Number(math.log(Arguments[1].value :: number))
		elseif Count == 2 and Arguments[1].kind == ConstantNumber and Arguments[2].kind == ConstantNumber then
			--// the library picks `log2`, `log10` or a quotient of logarithms by the base, as upstream does
			return Number(math.log(Arguments[1].value :: number, Arguments[2].value :: number))
		end
	elseif Id == BuiltinMathMax or Id == BuiltinMathMin then
		return FoldExtremum(Id, Arguments, Count)
	elseif Id == BuiltinMathClamp or Id == BuiltinMathLerp then
		if Count == 3 and Arguments[1].kind == ConstantNumber and Arguments[2].kind == ConstantNumber and Arguments[3].kind == ConstantNumber then
			const First = Arguments[1].value :: number
			const Second = Arguments[2].value :: number
			const Third = Arguments[3].value :: number

			if Id == BuiltinMathLerp then
				if Third == 1 then
					return Number(Second)
				end

				const Delta = Second - First
				--// as in `FoldBinary`: the host may swap the operands, which changes which of two NaNs survives
				const Step = if Delta ~= Delta then Delta else Delta * Third

				return Number(if Step ~= Step then Step else First + Step)
			elseif Second <= Third then
				const Raised = if First < Second then Second else First

				return Number(if Raised > Third then Third else Raised)
			end
		end
	elseif Id == BuiltinMathIsnan or Id == BuiltinMathIsinf or Id == BuiltinMathIsfinite then
		if Count == 1 and Arguments[1].kind == ConstantNumber then
			const Value = Arguments[1].value :: number
			local Holds = false

			if Id == BuiltinMathIsnan then
				Holds = math.isnan(Value)
			elseif Id == BuiltinMathIsinf then
				Holds = math.isinf(Value)
			else
				Holds = math.isfinite(Value)
			end

			return if Holds then True else False
		end
	elseif Id == BuiltinBit32Band or Id == BuiltinBit32Bor or Id == BuiltinBit32Bxor or Id == BuiltinBit32Btest then
		return FoldBitwise(Id, Arguments, Count)
	elseif Id == BuiltinBit32Bnot then
		if Count == 1 and Arguments[1].kind == ConstantNumber then
			return Number(bit32.bnot(ToBit32(Arguments[1].value :: number)))
		end
	elseif Id == BuiltinBit32Arshift or Id == BuiltinBit32Lshift or Id == BuiltinBit32Rshift or Id == BuiltinBit32Lrotate or Id == BuiltinBit32Rrotate then
		if Count == 2 and Arguments[1].kind == ConstantNumber and Arguments[2].kind == ConstantNumber then
			const Source = ToBit32(Arguments[1].value :: number)
			const Shift = ToInt(Arguments[2].value :: number)

			if Id == BuiltinBit32Lrotate then
				return Number(bit32.lrotate(Source, Shift % 32))
			elseif Id == BuiltinBit32Rrotate then
				return Number(bit32.rrotate(Source, Shift % 32))
			elseif Shift >= 0 and Shift < 32 then
				if Id == BuiltinBit32Arshift then
					return Number(bit32.arshift(Source, Shift))
				elseif Id == BuiltinBit32Lshift then
					return Number(bit32.lshift(Source, Shift))
				end

				return Number(bit32.rshift(Source, Shift))
			end
		end
	elseif Id == BuiltinBit32Extract then
		return FoldBitField(Arguments, Count, 2)
	elseif Id == BuiltinBit32Replace then
		return FoldBitField(Arguments, Count, 3)
	elseif Id == BuiltinType or Id == BuiltinTypeof then
		--// a vector can have a custom `typeof` name at runtime
		if Count == 1 and not (Id == BuiltinTypeof and Arguments[1].kind == ConstantVectorf) then
			return TypeName(Arguments[1])
		end
	elseif Id == BuiltinStringByte then
		if (Count == 1 or Count == 2) and Arguments[1].kind == ConstantString then
			local Position = 1

			if Count == 2 then
				if Arguments[2].kind ~= ConstantNumber then
					return Unknown
				end

				Position = ToInt(Arguments[2].value :: number)
			end

			const Text = Arguments[1].value :: string

			if Position > 0 and Position <= #Text then
				return Number(string.byte(Text, Position))
			end
		end
	elseif Id == BuiltinStringLen then
		if Count == 1 and Arguments[1].kind == ConstantString then
			return Number(#(Arguments[1].value :: string))
		end
	elseif Id == BuiltinStringChar then
		return FoldStringChar(Arguments, Count)
	elseif Id == BuiltinStringSub then
		return FoldStringSub(Arguments, Count)
	elseif Id == BuiltinVector then
		return FoldVector(Arguments, Count)
	end

	return Unknown
end

-- from BuiltinFolding.cpp:foldBuiltinMath
const function FoldBuiltinMath(Index: string): Constants.Constant
	return LibraryConstants[Index] or Unknown
end

return {
	FoldBuiltin = FoldBuiltin,
	FoldBuiltinMath = FoldBuiltinMath,
}
