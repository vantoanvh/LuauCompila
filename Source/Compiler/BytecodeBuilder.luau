--!strict
--!optimize 2
--!native

--[[
	Assembles functions, constants, line and debug information into a bytecode blob.

	Owned State
		The module under construction; one compilation uses it at a time, starting with `Reset`.

	Design Notes
		Strings, constants and finished functions are serialized as they arrive; nothing rewrites them later.
		Code, lines, jumps and local ranges of the current function stay in buffers until `EndFunction`.
		Program counters, labels, constant ids and function ids are zero-based.
]]

-- from Bytecode.h:LuauBytecodeTag
const BytecodeVersion = 14
const ClassesBytecodeVersion = 100
const TypeEncodingVersion = 3
const ConstantNil = 0
const ConstantBoolean = 1
const ConstantNumber = 2
const ConstantString = 3
const ConstantImport = 4
const ConstantTable = 5
const ConstantClosure = 6
const ConstantVector = 7
const ConstantTableWithConstants = 8
const ConstantClassShape = 10

-- from Bytecode.h:LuauOpcode
const OpReturn = 22
const OpJump = 23
const OpJumpX = 67

-- from Bytecode.h:LuauProtoFlag
const FlagInlinable = 8

-- from Bytecode.h:LuauFeedbackType
const FeedbackCallTarget = 0
const FeedbackConstruct = 1

-- from BytecodeBuilder.h:kMaxConstantCount
const MaxConstantCount = 8388608
-- from BytecodeBuilder.h:kMaxClosureCount
const MaxClosureCount = 32768
-- from BytecodeBuilder.h:kMaxJumpDistance
const MaxJumpDistance = 8388608
-- from BytecodeBuilder.cpp:expandJumps
const MaxConservativeJumpDistance = 32767 // 3
-- from BytecodeBuilder.cpp:calcLinesSpan
const MaxLineSpan = 16777216

--// the longest varint prefix of a function or of its type information
const SizePrefixRoom = 5
--// a local range is four words: name or type, start pc, end pc, register
const RangeSize = 16
const JumpSize = 8
--// `table.clear` costs as much as the largest size a table ever had, so tables grown past this are replaced
const ReusedTableLimit = 256

-- from BytecodeUtils.h:getOpLength
const OpcodesWithAux = {
	[7] = true,
	[8] = true,
	[12] = true,
	[15] = true,
	[16] = true,
	[20] = true,
	[27] = true,
	[28] = true,
	[29] = true,
	[30] = true,
	[31] = true,
	[32] = true,
	[53] = true,
	[55] = true,
	[58] = true,
	[60] = true,
	[66] = true,
	[74] = true,
	[75] = true,
	[77] = true,
	[78] = true,
	[79] = true,
	[80] = true,
	[83] = true,
	[84] = true,
	[85] = true,
	[86] = true,
	[87] = true,
	[88] = true,
	[90] = true,
	[91] = true,
	[93] = true,
	[94] = true,
}

-- from BytecodeBuilder.h:TableShape
export type TableShape = { keys: { number }, constants: { number }, hasConstants: boolean }

local Strings = buffer.create(4096)
local StringsLength = 0
local StringCount = 0
local StringIndices: { [string]: number } = {}

local Functions = buffer.create(16384)
local FunctionsLength = 0
local FunctionCount = 0
local MainFunction = 0
local TotalInstructionCount = 0

local ParameterTotal = 0
local VarargFunction = false
local DebugName = 0
local DebugLineDefined = 0
local DebugLine = 0
local TypeInformation = ""
local HasLongJumps = false

local Code = buffer.create(4096)
local Lines = buffer.create(4096)
local InstructionCount = 0

local Jumps = buffer.create(512)
local JumpCount = 0

local Constants = buffer.create(1024)
local ConstantsLength = 0
local ConstantCount = 0
local NumberConstants: { [number]: number } = {}
local StringConstants: { [string]: number } = {}
local ImportConstants: { [number]: number } = {}
local ClosureConstants: { [number]: number } = {}
--// nil, booleans, vectors, table shapes and the numbers a table key cannot tell apart, by serialized bytes
local EncodedConstants: { [string]: number } = {}
--// large enough for a vector or for a table shape of 32 keys
const Encoding = buffer.create(512)

local ChildIndices: { [number]: number } = {}
local Children: { number } = {}

local DebugLocals = buffer.create(1024)
local DebugLocalCount = 0
local TypedLocals = buffer.create(1024)
local TypedLocalCount = 0
const DebugUpvalues: { number } = {}
const TypedUpvalues: { number } = {}
--// a feedback slot's kind, and its call's pc or its construct shape's constant id
local FeedbackKinds: { number } = {}
local FeedbackValues: { number } = {}

const function Grow(Source: buffer, Needed: number): buffer
	const Result = buffer.create(math.max(buffer.len(Source) * 2, Needed))

	buffer.copy(Result, 0, Source)

	return Result
end

-- from BytecodeBuilder.cpp:writeVarInt
const function WriteVarInt(Target: buffer, Offset: number, Value: number): number
	local Position = Offset
	local Remaining = Value

	while Remaining > 127 do
		buffer.writeu8(Target, Position, Remaining % 128 + 128)
		Remaining //= 128
		Position += 1
	end

	buffer.writeu8(Target, Position, Remaining)

	return Position + 1
end

const function GetVarIntSize(Value: number): number
	local Size = 1
	local Remaining = Value

	while Remaining > 127 do
		Remaining //= 128
		Size += 1
	end

	return Size
end

-- from BytecodeBuilder.cpp:clearState
const function ClearState()
	if ConstantCount > ReusedTableLimit then
		NumberConstants = {}
		StringConstants = {}
		ImportConstants = {}
		ClosureConstants = {}
		EncodedConstants = {}
	else
		table.clear(NumberConstants)
		table.clear(StringConstants)
		table.clear(ImportConstants)
		table.clear(ClosureConstants)
		table.clear(EncodedConstants)
	end

	if #Children > ReusedTableLimit then
		Children = {}
		ChildIndices = {}
	else
		table.clear(Children)
		table.clear(ChildIndices)
	end

	if #FeedbackKinds > ReusedTableLimit then
		FeedbackKinds = {}
		FeedbackValues = {}
	else
		table.clear(FeedbackKinds)
		table.clear(FeedbackValues)
	end

	--// a function holds too few upvalues to outgrow the limit
	table.clear(DebugUpvalues)
	table.clear(TypedUpvalues)

	InstructionCount = 0
	JumpCount = 0
	ConstantsLength = 0
	ConstantCount = 0
	DebugLocalCount = 0
	TypedLocalCount = 0
end

const function Reset()
	ClearState()

	StringIndices = {}
	StringsLength = 0
	StringCount = 0
	FunctionsLength = 0
	FunctionCount = 0
	MainFunction = 0
	TotalInstructionCount = 0
end

-- from BytecodeBuilder.cpp:beginFunction
const function BeginFunction(ParameterCount: number, IsVararg: boolean): number
	const Id = FunctionCount

	FunctionCount += 1
	ParameterTotal = ParameterCount
	VarargFunction = IsVararg
	DebugName = 0
	DebugLineDefined = 0
	DebugLine = 0
	TypeInformation = ""
	HasLongJumps = false

	return Id
end

-- from BytecodeBuilder.cpp:calcLinesSpan
const function CalculateLineSpan(): number
	local Span = MaxLineSpan
	local Offset = 0

	while Offset < InstructionCount do
		local Minimum = buffer.readi32(Lines, Offset * 4)
		local Maximum = Minimum

		for Index = Offset + 1, math.min(Offset + Span, InstructionCount) - 1 do
			const Line = buffer.readi32(Lines, Index * 4)

			if Line > Maximum then
				Maximum = Line
			elseif Line < Minimum then
				Minimum = Line
			else
				continue
			end

			if Maximum - Minimum > 255 then
				--// the largest power of two that does not exceed the run
				Span = bit32.lshift(1, 31 - bit32.countlz(Index - Offset))

				break
			end
		end

		Offset += Span
	end

	return Span
end

--// writes the line section including its presence byte; `Target` must have room for `5 * InstructionCount + 6` bytes
-- from BytecodeBuilder.cpp:writeFunction, writeLineInfo, fillBaselineInfo
const function WriteLineInfo(Target: buffer, Offset: number): number
	const DeltaStart = Offset + 2
	local Previous = buffer.readi32(Lines, 0)
	local Minimum = Previous
	local Maximum = Previous

	--// an instruction's byte is its step from the previous line, except at the start of a block, which is rewritten below
	for Index = 0, InstructionCount - 1 do
		const Line = buffer.readi32(Lines, Index * 4)

		buffer.writeu8(Target, DeltaStart + Index, Line - Previous)
		Previous = Line

		if Line > Maximum then
			Maximum = Line
		elseif Line < Minimum then
			Minimum = Line
		end
	end

	--// lines are never negative, so a zero minimum means some instruction has no line
	if Minimum == 0 then
		buffer.writeu8(Target, Offset, 0)

		return Offset + 1
	end

	const Span = if Maximum - Minimum > 255 then CalculateLineSpan() else MaxLineSpan

	buffer.writeu8(Target, Offset, 1)
	buffer.writeu8(Target, Offset + 1, bit32.countrz(Span))

	local BaselineOffset = DeltaStart + InstructionCount
	local LastBaseline = 0

	for Start = 0, InstructionCount - 1, Span do
		const First = buffer.readi32(Lines, Start * 4)
		local Baseline = Minimum

		if InstructionCount > Span then
			Baseline = First

			for Index = Start + 1, math.min(Start + Span, InstructionCount) - 1 do
				const Line = buffer.readi32(Lines, Index * 4)

				if Line < Baseline then
					Baseline = Line
				end
			end
		end

		--// the block's first byte steps from the last delta of the previous block, which had another baseline
		const LastDelta = if Start == 0 then 0 else buffer.readi32(Lines, Start * 4 - 4) - LastBaseline

		buffer.writeu8(Target, DeltaStart + Start, First - Baseline - LastDelta)
		buffer.writei32(Target, BaselineOffset, Baseline - LastBaseline)
		LastBaseline = Baseline
		BaselineOffset += 4
	end

	return BaselineOffset
end

--// `Cost` is the 8-byte cost model, given for inlinable functions
-- from BytecodeBuilder.cpp:endFunction, writeFunction
const function EndFunction(MaxStackSize: number, UpvalueCount: number, Flags: number, Cost: buffer?)
	const UpvalueTypeCount = #TypedUpvalues
	const FeedbackCount = #FeedbackKinds
	const UpvalueNameCount = #DebugUpvalues
	const ChildCount = #Children

	--// an upper bound for the whole function, so that the writes below need no capacity checks
	const Bound = 128 + #TypeInformation + UpvalueTypeCount + TypedLocalCount * 12 + InstructionCount * 9 + ConstantsLength + ChildCount * 5 + DebugLocalCount * 16 + UpvalueNameCount * 5 + FeedbackCount * 6

	if FunctionsLength + Bound > buffer.len(Functions) then
		Functions = Grow(Functions, FunctionsLength + Bound)
	end

	const Target = Functions
	const Start = FunctionsLength + SizePrefixRoom
	local Offset = Start

	buffer.writeu8(Target, Offset, MaxStackSize)
	buffer.writeu8(Target, Offset + 1, ParameterTotal)
	buffer.writeu8(Target, Offset + 2, UpvalueCount)
	buffer.writeu8(Target, Offset + 3, if VarargFunction then 1 else 0)
	buffer.writeu8(Target, Offset + 4, Flags)
	Offset += 5

	if TypeInformation ~= "" or UpvalueTypeCount > 0 or TypedLocalCount > 0 then
		const PayloadStart = Offset + SizePrefixRoom
		local Position = WriteVarInt(Target, PayloadStart, #TypeInformation)

		Position = WriteVarInt(Target, Position, UpvalueTypeCount)
		Position = WriteVarInt(Target, Position, TypedLocalCount)
		buffer.writestring(Target, Position, TypeInformation)
		Position += #TypeInformation

		for _, Type in TypedUpvalues do
			buffer.writeu8(Target, Position, Type)
			Position += 1
		end

		for Range = 0, TypedLocalCount * RangeSize - 1, RangeSize do
			const StartPc = buffer.readu32(TypedLocals, Range + 4)

			buffer.writeu8(Target, Position, buffer.readu32(TypedLocals, Range))
			buffer.writeu8(Target, Position + 1, buffer.readu32(TypedLocals, Range + 12))
			Position = WriteVarInt(Target, Position + 2, StartPc)
			Position = WriteVarInt(Target, Position, buffer.readu32(TypedLocals, Range + 8) - StartPc)
		end

		const PayloadSize = Position - PayloadStart

		Offset = WriteVarInt(Target, Offset, PayloadSize)
		buffer.copy(Target, Offset, Target, PayloadStart, PayloadSize)
		Offset += PayloadSize
	else
		buffer.writeu8(Target, Offset, 0)
		Offset += 1
	end

	Offset = WriteVarInt(Target, Offset, InstructionCount)
	buffer.copy(Target, Offset, Code, 0, InstructionCount * 4)
	Offset += InstructionCount * 4

	Offset = WriteVarInt(Target, Offset, ConstantCount)
	buffer.copy(Target, Offset, Constants, 0, ConstantsLength)
	Offset += ConstantsLength

	Offset = WriteVarInt(Target, Offset, ChildCount)

	for _, Child in Children do
		Offset = WriteVarInt(Target, Offset, Child)
	end

	Offset = WriteVarInt(Target, Offset, DebugLineDefined)
	Offset = WriteVarInt(Target, Offset, DebugName)
	Offset = WriteLineInfo(Target, Offset)

	if DebugLocalCount > 0 or UpvalueNameCount > 0 then
		buffer.writeu8(Target, Offset, 1)
		Offset = WriteVarInt(Target, Offset + 1, DebugLocalCount)

		for Range = 0, DebugLocalCount * RangeSize - 1, RangeSize do
			Offset = WriteVarInt(Target, Offset, buffer.readu32(DebugLocals, Range))
			Offset = WriteVarInt(Target, Offset, buffer.readu32(DebugLocals, Range + 4))
			Offset = WriteVarInt(Target, Offset, buffer.readu32(DebugLocals, Range + 8))
			buffer.writeu8(Target, Offset, buffer.readu32(DebugLocals, Range + 12))
			Offset += 1
		end

		Offset = WriteVarInt(Target, Offset, UpvalueNameCount)

		for _, Name in DebugUpvalues do
			Offset = WriteVarInt(Target, Offset, Name)
		end
	else
		buffer.writeu8(Target, Offset, 0)
		Offset += 1
	end

	Offset = WriteVarInt(Target, Offset, FeedbackCount)

	for Slot, Kind in FeedbackKinds do
		buffer.writeu8(Target, Offset, Kind)
		Offset = WriteVarInt(Target, Offset + 1, FeedbackValues[Slot])
	end

	if bit32.btest(Flags, FlagInlinable) then
		--// the model is a 64-bit integer, which a number cannot hold exactly
		local Low = if Cost then buffer.readu32(Cost, 0) else 0
		local High = if Cost then buffer.readu32(Cost, 4) else 0

		while High ~= 0 or Low > 127 do
			buffer.writeu8(Target, Offset, Low % 128 + 128)
			Low = bit32.bor(bit32.rshift(Low, 7), bit32.lshift(High, 25))
			High = bit32.rshift(High, 7)
			Offset += 1
		end

		buffer.writeu8(Target, Offset, Low)
		Offset += 1
	end

	const Size = Offset - Start
	const DataStart = WriteVarInt(Target, FunctionsLength, Size)

	buffer.copy(Target, DataStart, Target, Start, Size)
	FunctionsLength = DataStart + Size
	TotalInstructionCount += InstructionCount
	ClearState()
end

-- from BytecodeBuilder.cpp:setMainFunction
const function SetMainFunction(Id: number)
	MainFunction = Id
end

--// the 1-based string table index; 0 is reserved to mean nil
-- from BytecodeBuilder.cpp:addStringTableEntry, writeStringTable
const function AddStringTableEntry(Value: string): number
	if const Found = StringIndices[Value] then
		return Found
	end

	const Length = #Value

	if StringsLength + Length + 5 > buffer.len(Strings) then
		Strings = Grow(Strings, StringsLength + Length + 5)
	end

	const Position = WriteVarInt(Strings, StringsLength, Length)

	buffer.writestring(Strings, Position, Value)
	StringsLength = Position + Length
	StringCount += 1
	StringIndices[Value] = StringCount

	return StringCount
end

--// takes the `Size` bytes the caller wrote at the end of `Constants` as the next constant
-- from BytecodeBuilder.cpp:addConstant
const function CommitConstant(Size: number): number
	const Id = ConstantCount

	if Id >= MaxConstantCount then
		return -1
	end

	ConstantCount = Id + 1
	ConstantsLength += Size

	return Id
end

-- from BytecodeBuilder.cpp:addConstant, addConstantTable
const function AddEncodedConstant(Bytes: string): number
	if const Found = EncodedConstants[Bytes] then
		return Found
	end

	const Size = #Bytes

	if ConstantsLength + Size > buffer.len(Constants) then
		Constants = Grow(Constants, ConstantsLength + Size)
	end

	buffer.writestring(Constants, ConstantsLength, Bytes)

	const Id = CommitConstant(Size)

	EncodedConstants[Bytes] = Id

	return Id
end

-- from BytecodeBuilder.cpp:addConstantNil
const function AddConstantNil(): number
	return AddEncodedConstant(string.char(ConstantNil))
end

-- from BytecodeBuilder.cpp:addConstantBoolean
const function AddConstantBoolean(Value: boolean): number
	return AddEncodedConstant(string.char(ConstantBoolean, if Value then 1 else 0))
end

-- from BytecodeBuilder.cpp:addConstantNumber
const function AddConstantNumber(Value: number): number
	--// constants are distinct by bit pattern: -0 compares equal to 0, and NaN cannot be a table key
	if Value ~= Value or (Value == 0 and 1 / Value < 0) then
		buffer.writeu8(Encoding, 0, ConstantNumber)
		buffer.writef64(Encoding, 1, Value)

		return AddEncodedConstant(buffer.readstring(Encoding, 0, 9))
	end

	if const Found = NumberConstants[Value] then
		return Found
	end

	if ConstantsLength + 9 > buffer.len(Constants) then
		Constants = Grow(Constants, ConstantsLength + 9)
	end

	buffer.writeu8(Constants, ConstantsLength, ConstantNumber)
	buffer.writef64(Constants, ConstantsLength + 1, Value)

	const Id = CommitConstant(9)

	NumberConstants[Value] = Id

	return Id
end

-- from BytecodeBuilder.cpp:addConstantVectorf
const function AddConstantVector(Value: vector, W: number): number
	buffer.writeu8(Encoding, 0, ConstantVector)
	buffer.writef32(Encoding, 1, Value.x)
	buffer.writef32(Encoding, 5, Value.y)
	buffer.writef32(Encoding, 9, Value.z)
	buffer.writef32(Encoding, 13, W)

	return AddEncodedConstant(buffer.readstring(Encoding, 0, 17))
end

-- from BytecodeBuilder.cpp:addConstantString
const function AddConstantString(Value: string): number
	if const Found = StringConstants[Value] then
		return Found
	end

	const Index = AddStringTableEntry(Value)

	if ConstantsLength + 6 > buffer.len(Constants) then
		Constants = Grow(Constants, ConstantsLength + 6)
	end

	buffer.writeu8(Constants, ConstantsLength, ConstantString)

	const Id = CommitConstant(WriteVarInt(Constants, ConstantsLength + 1, Index) - ConstantsLength)

	StringConstants[Value] = Id

	return Id
end

-- from BytecodeBuilder.cpp:addImport
const function AddImport(ImportId: number): number
	if const Found = ImportConstants[ImportId] then
		return Found
	end

	if ConstantsLength + 5 > buffer.len(Constants) then
		Constants = Grow(Constants, ConstantsLength + 5)
	end

	buffer.writeu8(Constants, ConstantsLength, ConstantImport)
	buffer.writeu32(Constants, ConstantsLength + 1, ImportId)

	const Id = CommitConstant(5)

	ImportConstants[ImportId] = Id

	return Id
end

--// the serialized shape holds exactly what upstream's shape equality compares
-- from BytecodeBuilder.cpp:addConstantTable, writeFunction, TableShape::operator==
const function AddConstantTable(Shape: TableShape): number
	const HasConstants = Shape.hasConstants
	const Values = Shape.constants
	const Keys = Shape.keys

	buffer.writeu8(Encoding, 0, if HasConstants then ConstantTableWithConstants else ConstantTable)

	local Offset = WriteVarInt(Encoding, 1, #Keys)

	for Index, Key in Keys do
		Offset = WriteVarInt(Encoding, Offset, Key)

		if HasConstants then
			buffer.writei32(Encoding, Offset, Values[Index])
			Offset += 4
		end
	end

	return AddEncodedConstant(buffer.readstring(Encoding, 0, Offset))
end

--// class shapes are never shared; names are string constant ids
-- from BytecodeBuilder.cpp:addClassShape, writeClassShape
const function AddClassShape(ClassName: number, PrivateInstanceCount: number, PrivateStaticCount: number, PropertyNames: { number }, MethodNames: { number }): number
	const Bound = 18 + (#PropertyNames + #MethodNames) * 5

	if ConstantsLength + Bound > buffer.len(Constants) then
		Constants = Grow(Constants, ConstantsLength + Bound)
	end

	buffer.writeu8(Constants, ConstantsLength, ConstantClassShape)

	local Offset = WriteVarInt(Constants, ConstantsLength + 1, ClassName)

	buffer.writeu8(Constants, Offset, PrivateInstanceCount)
	buffer.writeu8(Constants, Offset + 1, PrivateStaticCount)
	Offset = WriteVarInt(Constants, Offset + 2, #PropertyNames + PrivateInstanceCount)
	Offset = WriteVarInt(Constants, Offset, #MethodNames + PrivateStaticCount)

	for _, Property in PropertyNames do
		Offset = WriteVarInt(Constants, Offset, Property)
	end

	for _, Method in MethodNames do
		Offset = WriteVarInt(Constants, Offset, Method)
	end

	return CommitConstant(Offset - ConstantsLength)
end

-- from BytecodeBuilder.cpp:addConstantClosure
const function AddConstantClosure(FunctionId: number): number
	if const Found = ClosureConstants[FunctionId] then
		return Found
	end

	if ConstantsLength + 6 > buffer.len(Constants) then
		Constants = Grow(Constants, ConstantsLength + 6)
	end

	buffer.writeu8(Constants, ConstantsLength, ConstantClosure)

	const Id = CommitConstant(WriteVarInt(Constants, ConstantsLength + 1, FunctionId) - ConstantsLength)

	ClosureConstants[FunctionId] = Id

	return Id
end

-- from BytecodeBuilder.cpp:addCallTargetSlot
const function AddCallTargetSlot(Pc: number): number
	table.insert(FeedbackKinds, FeedbackCallTarget)
	table.insert(FeedbackValues, Pc)

	return #FeedbackKinds - 1
end

-- from BytecodeBuilder.cpp:addConstructSlot
const function AddConstructSlot(ShapeCid: number): number
	table.insert(FeedbackKinds, FeedbackConstruct)
	table.insert(FeedbackValues, ShapeCid)

	return #FeedbackKinds - 1
end

-- from BytecodeBuilder.cpp:addChildFunction
const function AddChildFunction(FunctionId: number): number
	if const Found = ChildIndices[FunctionId] then
		return Found
	end

	const Id = #Children

	if Id >= MaxClosureCount then
		return -1
	end

	ChildIndices[FunctionId] = Id
	table.insert(Children, FunctionId)

	return Id
end

const function GrowCode()
	Code = Grow(Code, 0)
	Lines = Grow(Lines, 0)
end

--// operands wrap to their field width as upstream's parameter types make them
-- from BytecodeBuilder.cpp:emitABC
const function EmitABC(Opcode: number, A: number, B: number, C: number)
	const Offset = InstructionCount * 4

	if Offset == buffer.len(Code) then
		GrowCode()
	end

	buffer.writeu8(Code, Offset, Opcode)
	buffer.writeu8(Code, Offset + 1, A)
	buffer.writeu8(Code, Offset + 2, B)
	buffer.writeu8(Code, Offset + 3, C)
	buffer.writei32(Lines, Offset, DebugLine)
	InstructionCount += 1
end

-- from BytecodeBuilder.cpp:emitAD
const function EmitAD(Opcode: number, A: number, D: number)
	const Offset = InstructionCount * 4

	if Offset == buffer.len(Code) then
		GrowCode()
	end

	buffer.writeu8(Code, Offset, Opcode)
	buffer.writeu8(Code, Offset + 1, A)
	buffer.writei16(Code, Offset + 2, D)
	buffer.writei32(Lines, Offset, DebugLine)
	InstructionCount += 1
end

-- from BytecodeBuilder.cpp:emitE
const function EmitE(Opcode: number, E: number)
	const Offset = InstructionCount * 4

	if Offset == buffer.len(Code) then
		GrowCode()
	end

	buffer.writeu32(Code, Offset, Opcode + bit32.lshift(E, 8))
	buffer.writei32(Lines, Offset, DebugLine)
	InstructionCount += 1
end

-- from BytecodeBuilder.cpp:emitAux
const function EmitAux(Word: number)
	const Offset = InstructionCount * 4

	if Offset == buffer.len(Code) then
		GrowCode()
	end

	buffer.writeu32(Code, Offset, Word)
	buffer.writei32(Lines, Offset, DebugLine)
	InstructionCount += 1
end

--// drops the ranges that start at `Pc` and shortens those that end there; returns how many remain
-- from BytecodeBuilder.cpp:undoEmit
const function RetractRanges(Ranges: buffer, Count: number, Pc: number): number
	local Kept = 0

	for Offset = 0, Count * RangeSize - 1, RangeSize do
		if buffer.readu32(Ranges, Offset + 4) == Pc then
			continue
		end

		if buffer.readu32(Ranges, Offset + 8) == Pc then
			buffer.writeu32(Ranges, Offset + 8, Pc - 1)
		end

		if Kept * RangeSize ~= Offset then
			buffer.copy(Ranges, Kept * RangeSize, Ranges, Offset, RangeSize)
		end

		Kept += 1
	end

	return Kept
end

--// `Opcode` is the instruction the caller removes; upstream only asserts on it
-- from BytecodeBuilder.cpp:undoEmit
const function UndoEmit(Opcode: number)
	DebugLocalCount = RetractRanges(DebugLocals, DebugLocalCount, InstructionCount)
	TypedLocalCount = RetractRanges(TypedLocals, TypedLocalCount, InstructionCount)
	InstructionCount -= 1
end

-- from BytecodeBuilder.cpp:lastInstruction
const function LastInstruction(): number
	return buffer.readu32(Code, InstructionCount * 4 - 4)
end

-- from BytecodeBuilder.cpp:emitLabel
const function EmitLabel(): number
	return InstructionCount
end

-- from BytecodeBuilder.cpp:patchJumpD
const function PatchJumpD(JumpLabel: number, TargetLabel: number): boolean
	const Distance = TargetLabel - JumpLabel - 1

	if Distance >= -32768 and Distance <= 32767 then
		buffer.writei16(Code, JumpLabel * 4 + 2, Distance)
	elseif math.abs(Distance) < MaxJumpDistance then
		--// `ExpandJumps` rewrites the function with trampolines
		HasLongJumps = true
	else
		return false
	end

	const Offset = JumpCount * JumpSize

	if Offset == buffer.len(Jumps) then
		Jumps = Grow(Jumps, 0)
	end

	buffer.writeu32(Jumps, Offset, JumpLabel)
	buffer.writeu32(Jumps, Offset + 4, TargetLabel)
	JumpCount += 1

	return true
end

-- from BytecodeBuilder.cpp:patchSkipC
const function PatchSkipC(JumpLabel: number, TargetLabel: number): boolean
	const Distance = TargetLabel - JumpLabel - 1

	if Distance < 0 or Distance > 255 then
		return false
	end

	buffer.writeu8(Code, JumpLabel * 4 + 3, Distance)

	return true
end

-- from BytecodeBuilder.cpp:patchAux
const function PatchAux(Label: number, Value: number)
	buffer.writeu32(Code, Label * 4, Value)
end

-- from BytecodeBuilder.cpp:foldJumps
const function FoldJumps()
	if HasLongJumps then
		return
	end

	for Offset = 0, JumpCount * JumpSize - 1, JumpSize do
		const JumpLabel = buffer.readu32(Jumps, Offset)
		local TargetLabel = JumpLabel + 1 + buffer.readi16(Code, JumpLabel * 4 + 2)

		--// only forward jumps are followed, so that this terminates
		while buffer.readu8(Code, TargetLabel * 4) == OpJump and buffer.readi16(Code, TargetLabel * 4 + 2) >= 0 do
			TargetLabel += 1 + buffer.readi16(Code, TargetLabel * 4 + 2)
		end

		const Distance = TargetLabel - JumpLabel - 1

		if buffer.readu8(Code, JumpLabel * 4) == OpJump and buffer.readu8(Code, TargetLabel * 4) == OpReturn then
			buffer.copy(Code, JumpLabel * 4, Code, TargetLabel * 4, 4)
		elseif Distance >= -32768 and Distance <= 32767 then
			buffer.writei16(Code, JumpLabel * 4 + 2, Distance)
		end

		buffer.writeu32(Jumps, Offset + 4, TargetLabel)
	end
end

-- from BytecodeBuilder.cpp:expandJumps
const function RemapRanges(Ranges: buffer, Count: number, Remap: { number })
	for Offset = 0, Count * RangeSize - 1, RangeSize do
		const StartPc = buffer.readu32(Ranges, Offset + 4)
		const EndPc = buffer.readu32(Ranges, Offset + 8)

		--// the end is exclusive, so the instruction before it is the one that moves
		buffer.writeu32(Ranges, Offset + 8, if StartPc ~= EndPc then Remap[EndPc - 1] + 1 else Remap[EndPc])
		buffer.writeu32(Ranges, Offset + 4, Remap[StartPc])
	end
end

--// returns the new offset of each instruction, keyed by its old zero-based offset, and whether a jump is too long to encode
-- from BytecodeBuilder.cpp:expandJumps
const function ExpandJumps(): ({ number }, boolean)
	if not HasLongJumps then
		return {}, false
	end

	--// a jump instruction is patched once, so a lookup by source replaces upstream's sort
	const TargetsBySource: { [number]: number } = {}

	for Offset = 0, JumpCount * JumpSize - 1, JumpSize do
		TargetsBySource[buffer.readu32(Jumps, Offset)] = buffer.readu32(Jumps, Offset + 4)
	end

	--// each jump gains at most a two-word trampoline
	const NewLines = buffer.create((InstructionCount + JumpCount * 2) * 4)
	const NewCode = buffer.create((InstructionCount + JumpCount * 2) * 4)
	const Remap: { number } = {}
	local NewCount = 0
	local Pc = 0

	while Pc < InstructionCount do
		const Target = TargetsBySource[Pc]

		if Target and math.abs(Target - Pc - 1) >= MaxConservativeJumpDistance then
			const Line = buffer.readi32(Lines, Pc * 4)

			--// `JUMP +1` skips the `JUMPX` that the original instruction then jumps back to
			buffer.writeu32(NewCode, NewCount * 4, OpJump + 65536)
			buffer.writeu32(NewCode, NewCount * 4 + 4, OpJumpX)
			buffer.writei32(NewLines, NewCount * 4, Line)
			buffer.writei32(NewLines, NewCount * 4 + 4, Line)
			NewCount += 2
		end

		const Length = if OpcodesWithAux[buffer.readu8(Code, Pc * 4)] then 2 else 1

		buffer.copy(NewCode, NewCount * 4, Code, Pc * 4, Length * 4)
		buffer.copy(NewLines, NewCount * 4, Lines, Pc * 4, Length * 4)

		for Word = 0, Length - 1 do
			Remap[Pc + Word] = NewCount + Word
		end

		NewCount += Length
		Pc += Length
	end

	for Offset = 0, JumpCount * JumpSize - 1, JumpSize do
		const Source = buffer.readu32(Jumps, Offset)
		const Target = buffer.readu32(Jumps, Offset + 4)
		const NewSource = Remap[Source]
		const NewDistance = Remap[Target] - NewSource - 1

		if math.abs(NewDistance) + 1 >= MaxJumpDistance then
			return {}, true
		elseif math.abs(Target - Source - 1) >= MaxConservativeJumpDistance then
			--// the new distance is relative to the instruction, one past the `JUMPX`
			buffer.writeu32(NewCode, NewSource * 4 - 4, OpJumpX + bit32.lshift(NewDistance + 1, 8))
			buffer.writei16(NewCode, NewSource * 4 + 2, -2)
		else
			buffer.writei16(NewCode, NewSource * 4 + 2, NewDistance)
		end
	end

	Code = NewCode
	Lines = NewLines
	InstructionCount = NewCount

	RemapRanges(DebugLocals, DebugLocalCount, Remap)
	RemapRanges(TypedLocals, TypedLocalCount, Remap)

	for Slot, Kind in FeedbackKinds do
		if Kind == FeedbackCallTarget then
			FeedbackValues[Slot] = Remap[FeedbackValues[Slot]]
		end
	end

	return Remap, false
end

-- from BytecodeBuilder.cpp:setFunctionTypeInfo
const function SetFunctionTypeInfo(TypeInfo: string)
	TypeInformation = TypeInfo
end

-- from BytecodeBuilder.cpp:pushLocalTypeInfo
const function PushLocalTypeInfo(Type: number, Register: number, StartPc: number, EndPc: number)
	const Offset = TypedLocalCount * RangeSize

	if Offset == buffer.len(TypedLocals) then
		TypedLocals = Grow(TypedLocals, 0)
	end

	buffer.writeu32(TypedLocals, Offset, Type)
	buffer.writeu32(TypedLocals, Offset + 4, StartPc)
	buffer.writeu32(TypedLocals, Offset + 8, EndPc)
	buffer.writeu32(TypedLocals, Offset + 12, Register)
	TypedLocalCount += 1
end

-- from BytecodeBuilder.cpp:pushUpvalTypeInfo
const function PushUpvalueTypeInfo(Type: number)
	table.insert(TypedUpvalues, Type)
end

-- from BytecodeBuilder.cpp:setDebugFunctionName
const function SetDebugFunctionName(Name: string)
	DebugName = AddStringTableEntry(Name)
end

-- from BytecodeBuilder.cpp:setDebugFunctionLineDefined
const function SetDebugFunctionLineDefined(Line: number)
	DebugLineDefined = Line
end

-- from BytecodeBuilder.cpp:setDebugLine
const function SetDebugLine(Line: number)
	DebugLine = Line
end

-- from BytecodeBuilder.cpp:pushDebugLocal
const function PushDebugLocal(Name: string, Register: number, StartPc: number, EndPc: number)
	const Offset = DebugLocalCount * RangeSize

	if Offset == buffer.len(DebugLocals) then
		DebugLocals = Grow(DebugLocals, 0)
	end

	buffer.writeu32(DebugLocals, Offset, AddStringTableEntry(Name))
	buffer.writeu32(DebugLocals, Offset + 4, StartPc)
	buffer.writeu32(DebugLocals, Offset + 8, EndPc)
	buffer.writeu32(DebugLocals, Offset + 12, Register)
	DebugLocalCount += 1
end

-- from BytecodeBuilder.cpp:pushDebugUpval
const function PushDebugUpvalue(Name: string)
	table.insert(DebugUpvalues, AddStringTableEntry(Name))
end

-- from BytecodeBuilder.cpp:getInstructionCount
const function GetInstructionCount(): number
	return InstructionCount
end

-- from BytecodeBuilder.cpp:getTotalInstructionCount
const function GetTotalInstructionCount(): number
	return TotalInstructionCount
end

-- from BytecodeBuilder.cpp:getDebugPC
const function GetDebugPc(): number
	return InstructionCount
end

--// each id is a constant index below 1024
-- from BytecodeBuilder.cpp:getImportId
const function GetImportId(First: number, Second: number?, Third: number?): number
	if Second == nil then
		return 1073741824 + First * 1048576
	elseif Third == nil then
		return 2147483648 + First * 1048576 + Second * 1024
	end

	return 3221225472 + First * 1048576 + Second * 1024 + Third
end

-- from BytecodeBuilder.cpp:getStringHash
const function GetStringHash(Value: string): number
	local Hash = #Value

	for Index = #Value, 1, -1 do
		--// `bxor` wraps the sum to 32 bits
		Hash = bit32.bxor(Hash, bit32.lshift(Hash, 5) + bit32.rshift(Hash, 2) + string.byte(Value, Index))
	end

	return Hash
end

--// `Classes` selects the version upstream writes with `DebugLuauUserDefinedClasses`
-- from BytecodeBuilder.cpp:finalize, getBytecode, getVersion
const function Finalize(Classes: boolean): buffer
	const Length = 3 + GetVarIntSize(StringCount) + StringsLength + GetVarIntSize(FunctionCount) + FunctionsLength + GetVarIntSize(MainFunction)
	const Result = buffer.create(Length)

	buffer.writeu8(Result, 0, if Classes then ClassesBytecodeVersion else BytecodeVersion)
	buffer.writeu8(Result, 1, TypeEncodingVersion)

	local Offset = WriteVarInt(Result, 2, StringCount)

	buffer.copy(Result, Offset, Strings, 0, StringsLength)
	Offset += StringsLength

	--// the end of the userdata type name mapping, which is always empty here
	buffer.writeu8(Result, Offset, 0)

	Offset = WriteVarInt(Result, Offset + 1, FunctionCount)
	buffer.copy(Result, Offset, Functions, 0, FunctionsLength)
	WriteVarInt(Result, Offset + FunctionsLength, MainFunction)

	return Result
end

return {
	Reset = Reset,
	BeginFunction = BeginFunction,
	EndFunction = EndFunction,
	SetMainFunction = SetMainFunction,
	AddConstantNil = AddConstantNil,
	AddConstantBoolean = AddConstantBoolean,
	AddConstantNumber = AddConstantNumber,
	AddConstantVector = AddConstantVector,
	AddConstantString = AddConstantString,
	AddImport = AddImport,
	AddConstantTable = AddConstantTable,
	AddClassShape = AddClassShape,
	AddConstantClosure = AddConstantClosure,
	AddCallTargetSlot = AddCallTargetSlot,
	AddConstructSlot = AddConstructSlot,
	AddChildFunction = AddChildFunction,
	EmitABC = EmitABC,
	EmitAD = EmitAD,
	EmitE = EmitE,
	EmitAux = EmitAux,
	UndoEmit = UndoEmit,
	LastInstruction = LastInstruction,
	EmitLabel = EmitLabel,
	PatchJumpD = PatchJumpD,
	PatchSkipC = PatchSkipC,
	PatchAux = PatchAux,
	FoldJumps = FoldJumps,
	ExpandJumps = ExpandJumps,
	SetFunctionTypeInfo = SetFunctionTypeInfo,
	PushLocalTypeInfo = PushLocalTypeInfo,
	PushUpvalueTypeInfo = PushUpvalueTypeInfo,
	SetDebugFunctionName = SetDebugFunctionName,
	SetDebugFunctionLineDefined = SetDebugFunctionLineDefined,
	SetDebugLine = SetDebugLine,
	PushDebugLocal = PushDebugLocal,
	PushDebugUpvalue = PushDebugUpvalue,
	GetInstructionCount = GetInstructionCount,
	GetTotalInstructionCount = GetTotalInstructionCount,
	GetDebugPc = GetDebugPc,
	GetImportId = GetImportId,
	GetStringHash = GetStringHash,
	Finalize = Finalize,
}
