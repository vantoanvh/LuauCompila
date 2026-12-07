--!optimize 2
--!strict

--[[
	Deserializer tests: version and truncation errors, string and buffer input, module structure, line info, constants,
	instruction decoding, constant resolution, and compiler-profile sweeps.

	Design Notes
		Every chunk is genuine compiler output: `Luau.compile` (lute's bundled compiler) and Source/Compiler through Tests/VM/Compiler
		(selectable -O, -g, -t levels); both emit bytecode version 14. Error cases corrupt that output, for example by flipping the
		version byte or cutting bytes off the end.
		Line numbers are checked against the stock VM by comparing the line each engine reports for the same runtime error.
]]

const Luau = require("@lute/luau")
const Fiu = require("../Fiu")
const CompileProfile = require("../Compiler")
const NewEnvironment = require("../Environment")
const Types = require("../Types")

type Store = { [unknown]: unknown }
type Constructor = (...number) -> unknown

type Inst = {
	Opcode: number,
	OpName: string,
	OpMode: number,
	KMode: number,
	UsesAux: boolean,
	A: number,
	B: number,
	C: number,
	D: number,
	E: number,
	Aux: number,
	K: unknown,
	K0: unknown,
	K1: unknown,
	K2: unknown,
	KC: number,
	KN: boolean,
}

type ProtoView = {
	MaxStackSize: number,
	ParamCount: number,
	UpvalueCount: number,
	IsVararg: boolean,
	LineDefined: number,
	DebugName: string,
	CodeSize: number,
	Code: { Inst },
	DebugCode: { number },
	ConstantCount: number,
	Constants: { unknown },
	ProtoCount: number,
	Protos: { number },
	LineInfoEnabled: boolean,
	InstructionLineInfo: { number },
	BytecodeId: number,
}

type ModuleView = {
	StringList: { string },
	ProtoList: { ProtoView },
	MainProto: ProtoView,
	TypesVersion: number,
}

const JumpNames: { [string]: boolean } = {
	JUMP = true,
	JUMPBACK = true,
	JUMPIF = true,
	JUMPIFNOT = true,
	JUMPIFEQ = true,
	JUMPIFLE = true,
	JUMPIFLT = true,
	JUMPIFNOTEQ = true,
	JUMPIFNOTLE = true,
	JUMPIFNOTLT = true,
	FORNPREP = true,
	FORNLOOP = true,
	FORGLOOP = true,
	FORGPREP = true,
	FORGPREP_INEXT = true,
	FORGPREP_NEXT = true,
	JUMPXEQKNIL = true,
	JUMPXEQKB = true,
	JUMPXEQKN = true,
	JUMPXEQKS = true,
}

const StructureSource = "local function Plus(A, B)\n\treturn A + B\nend\nlocal Captured = ...\nlocal function UsesUpvalue(X)\n\treturn X + Captured\nend\nlocal function Add(A, B, ...)\n\treturn A + B + select('#', ...)\nend\nreturn Plus, UsesUpvalue, Add"

const KitchenSource = [[
local function Fib(N: number): number
	if N < 2 then
		return N
	end
	return Fib(N - 1) + Fib(N - 2)
end
local Counter = 0
local function Bump()
	Counter += 1
	return Counter
end
local T = { 1, 2, 3, X = 4 }
for _, V in ipairs(T) do
	Counter += V
end
for _, V in pairs(T) do
	Counter += V
end
for _, V in T do
	Counter += V
end
while Counter < 100 do
	Counter += Bump()
end
repeat
	Counter -= 7
until Counter < 50
local Text = "a" .. Counter .. "b"
local Packed = table.pack(...)
return Fib(10), Text, #T, Packed.n, T.X, math.max(Counter, 1), string.format("%d", Counter), if Counter > 3 then "big" else "small", select("#", pcall(error, "x"))
]]

const function NewEnv(): Store
	return NewEnvironment() :: Store
end

const function Stock(Source: string): string
	return Luau.compile(Source).bytecode
end

const function Build(Source: string, Options: CompileProfile.Options?): string
	return CompileProfile(Source, Options)
end

const function ViewModule(Module: unknown): ModuleView
	return Module :: ModuleView
end

const function ExpectError(Needle: string, Callback: unknown, ...: unknown)
	const Success, Problem = pcall(Callback :: (...unknown) -> ...unknown, ...)

	assert(not Success, `expected an error containing "{Needle}" but the call succeeded`)
	assert(string.find(tostring(Problem), Needle, 1, true) ~= nil, `expected "{Needle}" in error, got: {tostring(Problem)}`)
end

const function Attempt(Bytecode: string | buffer): (boolean, ...unknown)
	return pcall((Fiu.Deserialize :: unknown) :: (...unknown) -> ...unknown, Bytecode)
end

const function WithVersion(Bytecode: string, Version: number): string
	return `{string.char(Version)}{string.sub(Bytecode, 2)}`
end

const function CreateTable(...: number): unknown
	return { ... }
end

const function NewConfig(): typeof(Fiu.NewSettings())
	const Config = Fiu.NewSettings()

	Config.VectorCtor = (CreateTable :: unknown) :: Constructor

	return Config
end

const function Describe(...: unknown): string
	const Parts: { string } = {}

	for Index = 1, select("#", ...) do
		Parts[Index] = tostring((select(Index, ...)))
	end

	return table.concat(Parts, ",")
end

const function OpcodeList(Proto: ProtoView): { number }
	const Opcodes: { number } = {}

	for _, Inst in Proto.Code do
		table.insert(Opcodes, Inst.Opcode)
	end

	return Opcodes
end

const function OpNameList(Proto: ProtoView): string
	const Names: { string } = {}

	for Index, Inst in Proto.Code do
		if Inst.Opcode >= 0 then
			table.insert(Names, `{Inst.OpName}@{Proto.InstructionLineInfo[Index]}`)
		end
	end

	return table.concat(Names, " ")
end

const function FindInst(Module: ModuleView, Name: string, Skip: number?): Inst
	local Remaining = Skip or 0

	for _, Proto in Module.ProtoList do
		for _, Inst in Proto.Code do
			if Inst.OpName == Name then
				if Remaining == 0 then
					return Inst
				end

				Remaining -= 1
			end
		end
	end

	error(`no {Name} instruction`)
end

const function FindProto(Module: ModuleView, Name: string): ProtoView
	for _, Proto in Module.ProtoList do
		if Proto.DebugName == Name then
			return Proto
		end
	end

	error(`no proto named {Name}`)
end

const function ReportedLines(Source: string): (number?, number?)
	const Compiled = Luau.compile(Source)
	const StockSuccess, StockMessage = pcall(Luau.load(Compiled, "=Stock", NewEnv()))
	const Entry = Fiu.Load(Compiled.bytecode, NewEnv())
	const FiuSuccess, FiuMessage = pcall(Entry)
	local FiuLine: number? = nil

	assert(not StockSuccess and not FiuSuccess, "both engines must raise the error")

	for Line in string.gmatch(tostring(FiuMessage), "Line: (%d+) PC:") do
		FiuLine = tonumber(Line)
	end

	return tonumber(string.match(tostring(StockMessage), "^Stock:(%d+):")), FiuLine
end

const function SparseSource(Requested: { number }): string
	const Seen: { [number]: boolean } = {}
	const Lines: { number } = {}
	local Source = ""
	local Current = 1

	for _, Line in Requested do
		if not Seen[Line] then
			Seen[Line] = true

			table.insert(Lines, Line)
		end
	end

	table.sort(Lines)

	for Index, Line in Lines do
		const Padding = string.rep("\n", Line - Current)

		if Index == #Lines then
			Source ..= `{Padding}error('x')`
		else
			Source ..= `{Padding}Sink = {Line}`
		end

		Current = Line
	end

	return Source
end

const function BigLoopSource(Statements: number): string
	const Lines = { "local T, Flag = ...", "while Flag do" }

	for _ = 1, Statements do
		table.insert(Lines, "T.A = 1")
	end

	table.insert(Lines, "Flag = nil")
	table.insert(Lines, "end")

	return table.concat(Lines, "\n")
end

const function CheckStructure(Proto: ProtoView, Label: string)
	assert(#Proto.Code == Proto.CodeSize, `{Label}: Code length equals CodeSize`)
	assert(#Proto.DebugCode == Proto.CodeSize, `{Label}: DebugCode length equals CodeSize`)

	for Index, Inst in Proto.Code do
		assert(Proto.DebugCode[Index] == Inst.Opcode, `{Label}: DebugCode[{Index}] mirrors the decoded opcode`)

		if Inst.UsesAux then
			const Aux = Proto.Code[Index + 1]

			assert(Aux ~= nil and Aux.Opcode == -1 and Aux.OpName == "auxvalue" and Aux.Aux == Inst.Aux, `{Label}: {Inst.OpName} at {Index} is followed by its AUX word`)
		elseif Inst.Opcode == -1 then
			const Owner = Proto.Code[Index - 1]

			assert(Owner ~= nil and Owner.UsesAux, `{Label}: AUX word at {Index} follows an instruction that uses one`)
		end
	end
end

-- Version, header, and truncation errors

const function ErrorVersionZero()
	const Bytecode = Luau.compile("local x = = 1").bytecode

	assert(string.byte(Bytecode, 1) == 0, "the compiler reports syntax errors as version 0 bytecode")

	ExpectError("Expected identifier when parsing expression", Fiu.Deserialize, Bytecode)
end

const function ErrorVersionZeroEmbedsMessage()
	ExpectError("Expected identifier when parsing expression", Fiu.Deserialize, Luau.compile("local x = = 1").bytecode)
end

const function ErrorVersionZeroByFlip()
	assert(not pcall(Fiu.Deserialize, WithVersion(Stock("return 1"), 0), nil), "version 0 is always an error message")
	assert(not pcall(Fiu.Deserialize, WithVersion(Build("return 1"), 0), nil), "version 0 is always an error message")
end

const function ErrorVersionHundred()
	ExpectError("bytecode version 100 is unsupported", Fiu.Deserialize, WithVersion(Build("return 1"), 100))
end

const function ErrorVersionBelowMinimum()
	for Version = 1, 2 do
		ExpectError("the version of the provided bytecode is unsupported", Fiu.Deserialize, WithVersion(Build("return 1"), Version))
	end
end

const function ErrorVersionAboveMaximum()
	for _, Version in { 15, 16, 50, 99, 101, 200, 255 } do
		ExpectError("the version of the provided bytecode is unsupported", Fiu.Deserialize, WithVersion(Build("return 1"), Version))
	end
end

const function ErrorBothCompilersAccepted()
	const Lute = Stock("return 1")
	const Ours = Build("return 1")

	assert(string.byte(Lute, 1) == 14, `lute's compiler emits version 14, got {string.byte(Lute, 1)}`)
	assert(string.byte(Ours, 1) == 14, `Source/Compiler emits version 14, got {string.byte(Ours, 1)}`)
	assert(Fiu.Load(Lute, NewEnv())() == 1 and Fiu.Load(Ours, NewEnv())() == 1, "both load and run")
end

const function ErrorEmptyInput()
	ExpectError("", Fiu.Deserialize, "")
	ExpectError("", Fiu.Deserialize, buffer.create(0))
end

const function ErrorTruncatedAtEveryLength()
	const Source = "local function Add(A, B)\n\treturn A + B\nend\nreturn Add(1, 2)"

	for _, Bytecode in { Stock(Source), Build(Source), Build(Source, { OptimizationLevel = 0, DebugLevel = 2 }) } do
		for Length = 0, #Bytecode - 1 do
			assert(not Attempt(string.sub(Bytecode, 1, Length)), `bytecode truncated to {Length} of {#Bytecode} bytes must not deserialize`)
		end
	end
end

const function ErrorTrailingByte()
	for _, Bytecode in { Stock("return 1"), Build("return 1") } do
		ExpectError("deserializer cursor position mismatch", Fiu.Deserialize, `{Bytecode}{string.char(0)}`)
	end
end

const function ErrorTrailingManyBytes()
	ExpectError("deserializer cursor position mismatch", Fiu.Deserialize, `{Build("return 1")}{string.rep("x", 40)}`)
end

const function ErrorMissingFinalByte()
	for _, Bytecode in { Stock("return 1"), Build("return 1") } do
		assert(not Attempt(string.sub(Bytecode, 1, #Bytecode - 1)), "the main proto id is required")
	end
end

const function ErrorMainProtoOutOfRange()
	for _, Bytecode in { Stock("return 1"), Build("return 1") } do
		assert(not Attempt(`{string.sub(Bytecode, 1, #Bytecode - 1)}{string.char(99)}`), "a main proto id past the proto list must not deserialize")
	end
end

const function ErrorDoesNotLeakPartialModule()
	const Success, Result = Attempt(`{Build("return 1")}{string.char(0)}`)

	assert(not Success and type(Result) == "string", "a failed deserialization raises instead of returning a module")
end

const function ErrorFlippedVersionOfValidDataStillRejected()
	const Bytecode = Build(StructureSource)

	for Version = 15, 30 do
		assert(not Attempt(WithVersion(Bytecode, Version)), `version {Version} must be rejected before any parsing`)
	end
end

-- Input types

const function InputString()
	assert(Fiu.Deserialize(Build("return 1")).MainProto.DebugName == "(main)", "string input")
end

const function InputBuffer()
	assert(Fiu.Deserialize(buffer.fromstring(Build("return 1"))).MainProto.DebugName == "(main)", "buffer input")
end

const function InputBufferMatchesString()
	const Source = "local function Add(A, B)\n\treturn A + B\nend\nreturn Add(1, 2), 'text', 3.5"

	for _, Bytecode in { Stock(Source), Build(Source) } do
		const FromString = ViewModule(Fiu.Deserialize(Bytecode))
		const FromBuffer = ViewModule(Fiu.Deserialize(buffer.fromstring(Bytecode)))

		assert(#FromString.ProtoList == #FromBuffer.ProtoList, "same proto count")
		assert(table.concat(FromString.StringList, "|") == table.concat(FromBuffer.StringList, "|"), "same strings")

		for Index, Proto in FromString.ProtoList do
			const Other = FromBuffer.ProtoList[Index]

			assert(table.concat(OpcodeList(Proto), ",") == table.concat(OpcodeList(Other), ","), `proto {Index} opcodes match`)
			assert(Proto.ConstantCount == Other.ConstantCount, `proto {Index} constant counts match`)
			assert(table.concat(Proto.InstructionLineInfo, ",") == table.concat(Other.InstructionLineInfo, ","), `proto {Index} line info matches`)
		end
	end
end

const function InputBufferIsNotModified()
	const Bytecode = Build("return 1")
	const Source = buffer.fromstring(Bytecode)

	Fiu.Deserialize(Source)

	assert(buffer.tostring(Source) == Bytecode, "the input buffer is left untouched")
end

const function InputSeparateModules()
	const Bytecode = Build("return 1")
	const First = Fiu.Deserialize(Bytecode)
	const Second = Fiu.Deserialize(Bytecode)

	assert(First ~= Second and First.MainProto ~= Second.MainProto, "every call builds a fresh module")
	assert(First.MainProto.Code[1] ~= Second.MainProto.Code[1], "instructions are not shared either")
end

const function InputLoadedBufferRuns()
	assert(Fiu.Load(buffer.fromstring(Build("return 'buffer'")), NewEnv())() == "buffer", "Load runs a buffer through Deserialize")
end

-- Module structure

const function StructureProtoCount()
	for _, Bytecode in { Stock(StructureSource), Build(StructureSource) } do
		assert(#ViewModule(Fiu.Deserialize(Bytecode)).ProtoList == 4, "three functions plus main")
	end
end

const function StructureMainIsInList()
	const Module = ViewModule(Fiu.Deserialize(Build(StructureSource)))

	assert(table.find(Module.ProtoList, Module.MainProto) ~= nil, "MainProto is one of the ProtoList entries")
end

const function StructureMainName()
	for _, Bytecode in { Stock(StructureSource), Build(StructureSource) } do
		assert(ViewModule(Fiu.Deserialize(Bytecode)).MainProto.DebugName == "(main)", "main proto is named (main)")
	end
end

const function StructureMainShape()
	const Main = ViewModule(Fiu.Deserialize(Build(StructureSource))).MainProto

	assert(Main.ParamCount == 0, "main takes no parameters")
	assert(Main.UpvalueCount == 0, "main has no upvalues")
	assert(Main.IsVararg == true, "main is vararg")
end

const function StructureStringList()
	const Module = ViewModule(Fiu.Deserialize(Build(StructureSource)))
	const Strings = table.concat(Module.StringList, "|")

	for _, Expected in { "Plus", "UsesUpvalue", "Add", "select" } do
		assert(string.find(Strings, Expected, 1, true) ~= nil, `string list should contain {Expected}, got {Strings}`)
	end
end

const function StructureTypesVersion()
	for _, Bytecode in { Stock(StructureSource), Build(StructureSource) } do
		assert(Fiu.Deserialize(Bytecode).TypesVersion == string.byte(Bytecode, 2), "TypesVersion is the second header byte")
	end
end

const function StructureKnownFunction()
	for _, Bytecode in { Stock(StructureSource), Build(StructureSource) } do
		const Plus = FindProto(ViewModule(Fiu.Deserialize(Bytecode)), "Plus")

		assert(Plus.ParamCount == 2, "Plus takes two parameters")
		assert(Plus.UpvalueCount == 0, "Plus captures nothing")
		assert(Plus.IsVararg == false, "Plus is not vararg")
		assert(Plus.MaxStackSize == 3, `Plus needs three registers, got {Plus.MaxStackSize}`)
		assert(Plus.CodeSize == 2, `ADD and RETURN, got {Plus.CodeSize}`)
		assert(Plus.LineDefined == 1, `Plus is defined on line 1, got {Plus.LineDefined}`)
	end
end

const function StructureUpvalueFunction()
	const Proto = FindProto(ViewModule(Fiu.Deserialize(Build(StructureSource))), "UsesUpvalue")

	assert(Proto.ParamCount == 1 and Proto.UpvalueCount == 1, "one parameter and one upvalue")
	assert(Proto.LineDefined == 5, `defined on line 5, got {Proto.LineDefined}`)
end

const function StructureVarargFunction()
	const Proto = FindProto(ViewModule(Fiu.Deserialize(Build(StructureSource))), "Add")

	assert(Proto.ParamCount == 2 and Proto.IsVararg == true, "two parameters plus varargs")
	assert(Proto.LineDefined == 8, `defined on line 8, got {Proto.LineDefined}`)
	assert(Proto.MaxStackSize >= 3, "enough registers for the parameters and temporaries")
end

const function StructureBytecodeIds()
	const Module = ViewModule(Fiu.Deserialize(Build(StructureSource)))

	for Index, Proto in Module.ProtoList do
		assert(Proto.BytecodeId == Index - 1, `proto {Index} has zero-based id {Proto.BytecodeId}`)
	end
end

const function StructureChildProtoIndices()
	const Module = ViewModule(Fiu.Deserialize(Build(StructureSource)))
	const Main = Module.MainProto

	assert(Main.ProtoCount == 3 and #Main.Protos == 3, "main declares three children")

	for _, Index in Main.Protos do
		assert(Module.ProtoList[Index] ~= nil, "child indices are one-based positions in ProtoList")
	end
end

const function StructureCodeShape()
	for _, Bytecode in { Stock(KitchenSource), Build(KitchenSource) } do
		for Index, Proto in ViewModule(Fiu.Deserialize(Bytecode, NewConfig())).ProtoList do
			CheckStructure(Proto, `proto {Index}`)
		end
	end
end

const function StructureUnnamedFunction()
	const Module = ViewModule(Fiu.Deserialize(Build("return function() return 1 end")))
	local Unnamed = 0

	for _, Proto in Module.ProtoList do
		if Proto.DebugName == "(??)" then
			Unnamed += 1
		end
	end

	assert(Unnamed == 1, `exactly one unnamed function expected, got {Unnamed}`)
end

const function StructureNoDebugNamesAtG0()
	const Module = ViewModule(Fiu.Deserialize(Build(StructureSource, { DebugLevel = 0 })))

	for _, Proto in Module.ProtoList do
		assert(Proto.DebugName == (if Proto == Module.MainProto then "(main)" else "(??)"), `-g0 strips function names, got {Proto.DebugName}`)
	end
end

const function StructureManyParameters()
	const Names: { string } = {}

	for Index = 1, 200 do
		Names[Index] = `P{Index}`
	end

	const Source = `local function Wide({table.concat(Names, ", ")})\n\treturn P199 + P200\nend\nreturn Wide`
	const Wide = FindProto(ViewModule(Fiu.Deserialize(Build(Source))), "Wide")
	local Largest = 0

	for _, Inst in Wide.Code do
		if Inst.OpName == "ADD" then
			Largest = math.max(Inst.A, Inst.B, Inst.C)
		end
	end

	assert(Wide.ParamCount == 200 and Wide.MaxStackSize >= 201, "two hundred parameters")
	assert(Largest >= 199, `register operands above 127 decode unsigned, largest was {Largest}`)
end

const function StructureManyUpvalues()
	const Names: { string } = {}
	const Terms: { string } = {}

	for Index = 1, 100 do
		Names[Index] = `V{Index}`
		Terms[Index] = `V{Index}`
	end

	const Source = `local {table.concat(Names, ", ")} = ...\nlocal function Reader()\n\treturn {table.concat(Terms, " + ")}\nend\nreturn Reader`
	const Reader = FindProto(ViewModule(Fiu.Deserialize(Build(Source))), "Reader")

	assert(Reader.UpvalueCount == 100, `a hundred captures, got {Reader.UpvalueCount}`)
end

const function StructureLineDefinedMultiByte()
	const Source = `{string.rep("\n", 99999)}local function Late()\n\treturn 1\nend\nreturn Late`

	assert(FindProto(ViewModule(Fiu.Deserialize(Build(Source))), "Late").LineDefined == 100000, "LineDefined uses a multi-byte varint")
end

const function StructureLargeCode()
	const Main = ViewModule(Fiu.Deserialize(Build(BigLoopSource(12000)))).MainProto

	assert(Main.CodeSize > 16383 and #Main.Code == Main.CodeSize, `a three-byte code size varint, got {Main.CodeSize}`)
end

const function StructureManyConstants()
	const Lines = { "local A = ..." }

	for Index = 1, 300 do
		Lines[Index + 1] = `A = A + {Index}.5`
	end

	table.insert(Lines, "return A")

	const Main = ViewModule(Fiu.Deserialize(Build(table.concat(Lines, "\n")))).MainProto
	local Found = 0

	for Index = 1, Main.ConstantCount do
		if Main.Constants[Index] == 1.5 or Main.Constants[Index] == 128.5 or Main.Constants[Index] == 300.5 then
			Found += 1
		end
	end

	assert(Main.ConstantCount >= 300, `two-byte constant count, got {Main.ConstantCount}`)
	assert(Found == 3, "constants decode in order across a multi-byte count")
end

const function StructureLongStrings()
	const Short = string.rep("s", 10)
	const Medium = string.rep("m", 200)
	const Long = string.rep("l", 20000)
	const Strings = Fiu.Deserialize(Build(`return "{Short}", "{Medium}", "{Long}"`)).StringList

	assert(table.find(Strings, Short) ~= nil and table.find(Strings, Medium) ~= nil and table.find(Strings, Long) ~= nil, "strings of one-, two-, and three-byte lengths round-trip")
end

const function StructureBinaryStrings()
	const Strings = Fiu.Deserialize(Build("return 'a\\0b\\255\\n', ''")).StringList

	assert(table.find(Strings, "a\0b\255\n") ~= nil, "embedded NUL and high bytes survive")
	assert(table.find(Strings, "") ~= nil, "empty strings are kept")
end

-- Line info

const function LineInfoEnabledForCompilerOutput()
	for _, Bytecode in { Stock("local A = ...\nreturn A"), Build("local A = ...\nreturn A") } do
		const Main = Fiu.Deserialize(Bytecode).MainProto

		assert(Main.LineInfoEnabled == true, "compiler output carries line info")
		assert(#Main.InstructionLineInfo == Main.CodeSize, "one line entry per word")
	end
end

const function LineInfoByDebugLevel()
	for Level = 0, 2 do
		const Main = Fiu.Deserialize(Build("local A = ...\nreturn A", { DebugLevel = Level })).MainProto

		assert(Main.LineInfoEnabled == (Level > 0), `-g{Level}: line info {Main.LineInfoEnabled}`)
		assert(#Main.InstructionLineInfo == (if Level > 0 then Main.CodeSize else 0), `-g{Level}: line table size`)
	end
end

const function LineInfoSmallSource()
	const Source = "local x = ...\nif x then\n  x = 2\nend\nreturn x"

	for _, Bytecode in { Stock(Source), Build(Source) } do
		const Names = OpNameList(ViewModule(Fiu.Deserialize(Bytecode)).MainProto)

		assert(string.find(Names, "PREPVARARGS@1", 1, true) == 1 and string.find(Names, "JUMPIFNOT@2", 1, true) ~= nil, `got {Names}`)
	end
end

const function LineInfoMatchesStockSmall()
	const Stock, Reported = ReportedLines("local A = ...\nlocal B = A\n\n\nerror('boom')")

	assert(Stock == 5 and Reported == 5, `stock {Stock}, Fiu {Reported}`)
end

const function LineInfoLongRunThenLineChange()
	const Statements: { string } = {}

	for Index = 1, 150 do
		Statements[Index] = `T[{Index}] = {Index}`
	end

	const Source = `local T = \{\}\n{table.concat(Statements, " ")}\nerror('late')`
	const Main = ViewModule(Fiu.Deserialize(Stock(Source))).MainProto
	local OnLineTwo = 0

	for _, Line in Main.InstructionLineInfo do
		if Line == 2 then
			OnLineTwo += 1
		end
	end

	assert(OnLineTwo > 255, `more than 255 instructions share line 2, got {OnLineTwo}`)

	const StockLine, Reported = ReportedLines(Source)

	assert(StockLine == 3 and Reported == 3, `stock reports {StockLine}, Fiu reports {Reported}`)
end

const function LineInfoLoopWrapsOffsets()
	const Source = "local Sum = 0\nfor I = 1, 3 do\n\tSum += I\nend\nerror('after')"

	for _, Bytecode in { Stock(Source), Build(Source) } do
		const Names = OpNameList(ViewModule(Fiu.Deserialize(Bytecode)).MainProto)

		assert(string.find(Names, "FORNLOOP@2", 1, true) ~= nil, "FORNLOOP maps back to the for line")
		assert(string.find(Names, "ADD@3 FORNLOOP@2", 1, true) ~= nil or string.find(Names, "ADDK@3 FORNLOOP@2", 1, true) ~= nil, `the line goes backwards, exercising wrapped deltas: {Names}`)
	end

	const StockLine, Reported = ReportedLines(Source)

	assert(StockLine == 5 and Reported == 5, `stock {StockLine}, Fiu {Reported}`)
end

const function LineInfoSparseLinesMatchStock()
	for _, Target in { 2, 3, 7, 50, 254, 255, 256, 257, 300, 513, 1000, 4097, 70000 } do
		const StockLine, Reported = ReportedLines(SparseSource({ 1, Target // 2 + 1, Target - 1, Target }))

		assert(StockLine == Target, `stock should report {Target}, got {StockLine}`)
		assert(Reported == Target, `Fiu should report {Target} like stock, got {Reported}`)
	end
end

const function LineInfoSparseLinesPerInstruction()
	const Source = SparseSource({ 1, 300, 301, 1000, 70000 })

	for _, Bytecode in { Stock(Source), Build(Source) } do
		const Lines = Fiu.Deserialize(Bytecode).MainProto.InstructionLineInfo

		assert(Lines[1] == 1 and Lines[#Lines] == 70000, "first and last instruction lines")

		for Index = 2, #Lines do
			assert(Lines[Index] >= Lines[Index - 1], "straight-line code never moves backwards")
		end

		assert(table.find(Lines, 300) ~= nil and table.find(Lines, 301) ~= nil and table.find(Lines, 1000) ~= nil, "statement lines survive the 8-bit deltas")
	end
end

const function LineInfoLineSweepMatchesStock()
	for Target = 1, 40 do
		const Lines: { string } = {}

		for Line = 1, Target - 1 do
			Lines[Line] = `Sink{Line} = {Line}`
		end

		Lines[Target] = "error('x')"

		const StockLine, Reported = ReportedLines(table.concat(Lines, "\n"))

		assert(StockLine == Target and Reported == Target, `target {Target}: stock {StockLine}, Fiu {Reported}`)
	end
end

const function LineInfoNestedFunctionLine()
	const StockLine, Reported = ReportedLines("local function Inner()\n\n\terror('inner')\nend\n\nInner()")

	assert(StockLine == 3 and Reported == 3, `error raised inside a nested function reports its own line: stock {StockLine}, Fiu {Reported}`)
end

const function LineInfoCompileProfilesMatchStock()
	const Source = "local Sum = 0\nfor I = 1, 3 do\n\tSum += I\nend\n\n\nlocal function Fail(Value)\n\tif Value > 3 then\n\t\terror('late')\n\tend\n\treturn Value\nend\nreturn Fail(Sum)"
	const StockSuccess, StockMessage = pcall(Luau.load(Luau.compile(Source), "=Stock", NewEnv()))

	assert(not StockSuccess, "stock fails")

	for Optimization = 0, 2 do
		for Debug = 1, 2 do
			const Entry = Fiu.Load(Build(Source, { OptimizationLevel = Optimization, DebugLevel = Debug }), NewEnv())
			const Success, Message = pcall(Entry)
			local Line: number? = nil

			for Found in string.gmatch(tostring(Message), "Line: (%d+) PC:") do
				Line = tonumber(Found)
			end

			assert(not Success and Line == tonumber(string.match(tostring(StockMessage), "^Stock:(%d+):")), `-O{Optimization} -g{Debug}: stock line {tostring(StockMessage)} vs Fiu {Line}`)
		end
	end
end

const function LineInfoCountsAuxWords()
	const Main = ViewModule(Fiu.Deserialize(Build("local T = ...\nT.Field = 1\nreturn T"))).MainProto

	assert(#Main.InstructionLineInfo == Main.CodeSize, "AUX words have a line entry too")
	assert(Main.InstructionLineInfo[1] == 1, "first instruction line")
end

-- Constants

const ConstantSource = "local X = ...\nlocal function Inner()\n\treturn X\nend\nlocal Shape = { A = X, B = 2 }\nlocal Const = { Flag = true, Off = false, Name = 'n', Count = 3, Nothing = nil }\nreturn math.abs(X + 3.5), 'text', vector.create(1, 2, 3), Inner, Shape, Const, 1 / 0, -(1 / 0), 2 ^ 53"

const function ConstantModule(): ModuleView
	return ViewModule(Fiu.Deserialize(Build(ConstantSource, { OptimizationLevel = 2 }), NewConfig()))
end

const function ConstantContains(Predicate: (unknown) -> boolean): boolean
	const Main = ConstantModule().MainProto

	for Index = 1, Main.ConstantCount do
		if Predicate(Main.Constants[Index]) then
			return true
		end
	end

	return false
end

const function IsTrue(Value: unknown): boolean
	return Value == true
end

const function IsFalse(Value: unknown): boolean
	return Value == false
end

const function IsNumberThreeAndAHalf(Value: unknown): boolean
	return Value == 3.5
end

const function IsText(Value: unknown): boolean
	return Value == "text"
end

const function IsInfinity(Value: unknown): boolean
	return Value == math.huge
end

const function IsNegativeInfinity(Value: unknown): boolean
	return Value == -math.huge
end

const function IsTwoToTheFiftyThree(Value: unknown): boolean
	return Value == 2 ^ 53
end

const function IsVectorTable(Value: unknown): boolean
	return type(Value) == "table" and (Value :: { number })[1] == 1 and (Value :: { number })[2] == 2 and (Value :: { number })[3] == 3
end

const function ConstantsBooleans()
	assert(ConstantContains(IsTrue) and ConstantContains(IsFalse), "boolean constants inside pre-filled tables")
end

const function ConstantNilDecoded()
	const Main = ConstantModule().MainProto
	local Nils = 0

	for Index = 1, Main.ConstantCount do
		if Main.Constants[Index] == nil then
			Nils += 1
		end
	end

	assert(Nils >= 1, "a nil constant occupies a constant slot (the `Nothing = nil` field)")
end

const function ConstantNumberDecoded()
	assert(ConstantContains(IsNumberThreeAndAHalf), "double precision number")
end

const function ConstantNumberSpecialValues()
	assert(ConstantContains(IsInfinity) and ConstantContains(IsNegativeInfinity), "infinities fold into constants")
	assert(ConstantContains(IsTwoToTheFiftyThree), "large integers are exact")
end

const function ConstantStringDecoded()
	assert(ConstantContains(IsText), "string constant resolves through the string list")
end

const function ConstantImportsResolveToNames()
	const Module = ConstantModule()
	const Inst = FindInst(Module, "GETIMPORT")

	assert(Inst.KC == 2 and Inst.K0 == "math" and Inst.K1 == "abs", "the packed import word names math.abs")
end

const function ConstantVectorDecoded()
	assert(ConstantContains(IsVectorTable), "default VectorSize 4 passes four components and the constructor's result is stored")
end

const function ConstantVectorComponents()
	const Calls: { { number } } = {}
	const Config = Fiu.NewSettings()

	const function Record(...: number): unknown
		table.insert(Calls, { ... })

		return Calls
	end

	Config.VectorCtor = Record

	Fiu.Deserialize(Build("return vector.create(1, 2, 3)", { OptimizationLevel = 2 }), Config)

	assert(#Calls == 1 and #Calls[1] == 4 and Calls[1][1] == 1 and Calls[1][2] == 2 and Calls[1][3] == 3, "four components x, y, z, w")
end

const function ConstantFloatVectorLosesPrecision()
	const Calls: { { number } } = {}
	const Config = Fiu.NewSettings()

	const function Record(...: number): unknown
		table.insert(Calls, { ... })

		return Calls
	end

	Config.VectorCtor = Record
	Config.VectorSize = 3

	Fiu.Deserialize(Build("return vector.create(0.1, 0.25, 1e10)", { OptimizationLevel = 2 }), Config)

	assert(#Calls[1] == 3, "three components for VectorSize 3")
	assert(Calls[1][1] ~= 0.1 and math.abs(Calls[1][1] - 0.1) < 1e-7, "single precision storage rounds 0.1")
	assert(Calls[1][2] == 0.25, "exact fractions survive")
end

const function ConstantPrefilledTemplate()
	const Module = ConstantModule()
	const Main = Module.MainProto
	local Expected = 0
	local Resolved: { [unknown]: unknown } = {}

	for _, Inst in Main.Code do
		if Inst.OpName == "DUPTABLE" and type(Inst.K) == "table" and (Inst.K :: { number })[1] == -1 then
			const Template = Inst.K :: { number }
			const Fields: { [unknown]: unknown } = {}

			for Index = 2, #Template, 2 do
				Fields[Main.Constants[Template[Index] + 1]] = if Template[Index + 1] >= 0 then Main.Constants[Template[Index + 1] + 1] else nil
			end

			if Fields.Flag ~= nil then
				Resolved = Fields
			end

			Expected += 1
		end
	end

	assert(Expected >= 2, "both table literals are pre-filled templates")
	assert(Resolved.Flag == true and Resolved.Off == false and Resolved.Name == "n" and Resolved.Count == 3, "template resolves to the literal's constant fields")
	assert(Resolved.Nothing == nil, "a nil field resolves to nothing")
end

const function ConstantPrefilledUnknownValuesAreNegative()
	const Main = ConstantModule().MainProto
	local Negatives = 0

	for _, Inst in Main.Code do
		if Inst.OpName == "DUPTABLE" and type(Inst.K) == "table" then
			for Index = 3, #(Inst.K :: { number }), 2 do
				if (Inst.K :: { number })[Index] < 0 then
					Negatives += 1
				end
			end
		end
	end

	assert(Negatives >= 1, "a runtime-valued field (A = X) is marked with -1")
end

const function ConstantClosureReference()
	const Module = ConstantModule()
	const Inst = FindInst(Module, "DUPCLOSURE")

	assert(type(Inst.K) == "number" and Module.ProtoList[(Inst.K :: number) + 1] ~= nil, "closure constants hold a zero-based proto id")
	assert(Module.ProtoList[(Inst.K :: number) + 1].DebugName == "Inner", "and it names the right proto")
end

const function ConstantsIndependentPerProto()
	const Module = ViewModule(Fiu.Deserialize(Build("local function A()\n\treturn 'one', 11.5\nend\nlocal function B()\n\treturn 'two', 22.5\nend\nreturn A, B")))
	const First = FindProto(Module, "A").Constants
	const Second = FindProto(Module, "B").Constants

	assert(table.find(First, "one") ~= nil and table.find(First, 11.5) ~= nil and table.find(First, "two") == nil, "A's constants")
	assert(table.find(Second, "two") ~= nil and table.find(Second, 22.5) ~= nil and table.find(Second, "one") == nil, "B's constants")
end

const function ConstantCountMatches()
	const Main = ConstantModule().MainProto

	assert(Main.ConstantCount >= 20, "enough constants for every kind")
	assert(Main.ConstantCount == 25, `constant count matches the compiled table, got {Main.ConstantCount}`)
end

const function ConstantsAcrossProfiles()
	for Optimization = 0, 2 do
		const Module = ViewModule(Fiu.Deserialize(Build(ConstantSource, { OptimizationLevel = Optimization }), NewConfig()))

		for Index, Proto in Module.ProtoList do
			CheckStructure(Proto, `-O{Optimization} proto {Index}`)
		end
	end
end

-- Instruction decoding

const function InstructionDefaults()
	const Inst = ViewModule(Fiu.Deserialize(Build("return 1"))).MainProto.Code[1]

	assert(Inst.OpName == "PREPVARARGS" and Inst.Opcode == 65, "main chunks open with PREPVARARGS")
	assert(Inst.Aux == 0 and Inst.KC == 0 and Inst.KN == false, "defaults for Aux, KC, KN")
	assert(Inst.K == nil and Inst.K0 == nil and Inst.K1 == nil and Inst.K2 == nil, "no constants resolved")
	assert(Inst.UsesAux == false and Inst.KMode == 0 and Inst.OpMode == 1, "PREPVARARGS metadata: A mode, no constants")
end

const function InstructionJumpTargetsAreInstructions()
	for _, Bytecode in { Stock(KitchenSource), Build(KitchenSource), Build(KitchenSource, { OptimizationLevel = 0 }), Build(KitchenSource, { OptimizationLevel = 2 }) } do
		for ProtoIndex, Proto in ViewModule(Fiu.Deserialize(Bytecode, NewConfig())).ProtoList do
			for Index, Inst in Proto.Code do
				if JumpNames[Inst.OpName] then
					const Target = Index + 1 + Inst.D

					assert(Target >= 1 and Target <= Proto.CodeSize and Proto.Code[Target].Opcode >= 0, `proto {ProtoIndex}: {Inst.OpName} at {Index} with D {Inst.D} must land on an instruction, not {Target}`)
				end
			end
		end
	end
end

const function InstructionNegativeJumpsDecodeSigned()
	const Module = ViewModule(Fiu.Deserialize(Build(KitchenSource)))
	local Backwards = 0

	for _, Proto in Module.ProtoList do
		for _, Inst in Proto.Code do
			if Inst.OpName == "JUMPBACK" or Inst.OpName == "FORNLOOP" or Inst.OpName == "FORGLOOP" then
				assert(Inst.D < 0, `{Inst.OpName} jumps backwards`)

				Backwards += 1
			end
		end
	end

	assert(Backwards >= 4, `several loop back edges, got {Backwards}`)
end

const function InstructionLargeNegativeJump()
	const Module = ViewModule(Fiu.Deserialize(Build(BigLoopSource(10000), { OptimizationLevel = 1 })))
	const Inst = FindInst(Module, "JUMPBACK")

	assert(Inst.D < -29000 and Inst.D >= -32768, `a 30000-word loop body gives a large negative D, got {Inst.D}`)
end

const function InstructionLargePositiveJump()
	const Module = ViewModule(Fiu.Deserialize(Build(BigLoopSource(10000), { OptimizationLevel = 1 })))
	local Largest = 0

	for _, Inst in Module.MainProto.Code do
		if Inst.OpName == "JUMPIFNOT" or Inst.OpName == "JUMP" then
			Largest = math.max(Largest, Inst.D)
		end
	end

	assert(Largest <= 32767, "D never exceeds the 16-bit range")
end

const function InstructionJumpXPositiveAndNegative()
	const Module = ViewModule(Fiu.Deserialize(Build(BigLoopSource(12000))))
	local Positive = 0
	local Negative = 0

	for Index, Inst in Module.MainProto.Code do
		if Inst.OpName == "JUMPX" then
			assert(Inst.OpMode == 5, "JUMPX uses the 24-bit E operand")
			assert(Inst.A == 0 and Inst.D == 0, "AE mode only fills E")

			if Inst.E > 0 then
				Positive += 1

				assert(Inst.E > 32767 and Module.MainProto.Code[Index + 1 + Inst.E].Opcode >= 0, "forward JUMPX lands on an instruction")
			else
				Negative += 1

				assert(Inst.E < -32768 and Module.MainProto.Code[Index + 1 + Inst.E].Opcode >= 0, "backward JUMPX lands on an instruction")
			end
		end
	end

	assert(Positive >= 1 and Negative >= 1, `both directions appear, got +{Positive} -{Negative}`)
end

const function InstructionRegisterOperandsAboveSignedRange()
	const Names: { string } = {}

	for Index = 1, 200 do
		Names[Index] = `P{Index}`
	end

	const Source = `local function Wide({table.concat(Names, ", ")})\n\treturn P198 * P199 + P200\nend\nreturn Wide`
	const Wide = FindProto(ViewModule(Fiu.Deserialize(Build(Source))), "Wide")
	local Seen = 0

	for _, Inst in Wide.Code do
		if Inst.OpName == "MUL" or Inst.OpName == "ADD" then
			assert(Inst.A >= 0 and Inst.B >= 0 and Inst.C >= 0, "register operands are unsigned bytes")

			Seen = math.max(Seen, Inst.A, Inst.B, Inst.C)
		end
	end

	assert(Seen >= 199, `operands above 127 decode intact, largest {Seen}`)
end

const function InstructionAuxShape()
	for _, Bytecode in { Stock(KitchenSource), Build(KitchenSource) } do
		const Module = ViewModule(Fiu.Deserialize(Bytecode, NewConfig()))
		local AuxOwners = 0

		for Index, Proto in Module.ProtoList do
			CheckStructure(Proto, `proto {Index}`)

			for _, Inst in Proto.Code do
				if Inst.UsesAux then
					AuxOwners += 1
				end
			end
		end

		assert(AuxOwners >= 10, `plenty of AUX-carrying instructions, got {AuxOwners}`)
	end
end

const function InstructionAuxEntryIsInert()
	const Main = ViewModule(Fiu.Deserialize(Build("local T = ...\nreturn T.Field"))).MainProto

	for Index, Inst in Main.Code do
		if Inst.Opcode == -1 then
			assert(Inst.A == 0 and Inst.B == 0 and Inst.C == 0 and Inst.D == 0 and Inst.E == 0, "operand fields stay zero")
			assert(Inst.KMode == 0 and Inst.OpMode == 0 and Inst.K == nil, `AUX entry {Index} resolves no constants`)
		end
	end
end

const function InstructionAuxOpsMetadata()
	const Inst = FindInst(ViewModule(Fiu.Deserialize(Build("return math.abs"))), "GETIMPORT")

	assert(Inst.OpMode == 4 and Inst.KMode == 4 and Inst.UsesAux == true, "GETIMPORT metadata")
end

const function InstructionOpcodeAndName()
	const Main = ViewModule(Fiu.Deserialize(Build("local F = ...\nF()"))).MainProto
	const Call = FindInst(ViewModule(Fiu.Deserialize(Build("local F = ...\nF()"))), "CALL")

	assert(Call.Opcode == 21 and Call.OpName == "CALL" and Call.OpMode == 3, "CALL is opcode 21 in ABC mode")
	assert(Main.Code[#Main.Code].OpName == "RETURN" and Main.Code[#Main.Code].Opcode == 22, "main ends with RETURN")
end

const function InstructionDebugCodeIncludesAux()
	const Main = ViewModule(Fiu.Deserialize(Build("return {}"))).MainProto

	assert(table.find(Main.DebugCode, -1) ~= nil, "AUX entries appear as -1 in DebugCode")
end

const function InstructionLoadkxForHugeConstantTables()
	const Lines = { "local T = ..." }

	for Index = 1, 33000 do
		Lines[Index + 1] = `T[{Index}] = {Index}.5`
	end

	table.insert(Lines, "return T")

	const Bytecode = Build(table.concat(Lines, "\n"))
	const Module = ViewModule(Fiu.Deserialize(Bytecode))
	const Inst = FindInst(Module, "LOADKX")

	assert(Inst.UsesAux and Inst.KMode == 1, "LOADKX reads its constant index from AUX")
	assert(Inst.K == Module.MainProto.Constants[Inst.Aux + 1] and type(Inst.K) == "number", "K is the AUX-indexed constant")
	assert(Inst.Aux > 32767, `the constant index exceeds what LOADK can address, got {Inst.Aux}`)

	const Table: { number } = {}

	Fiu.Load(Module, NewEnv())(Table)

	assert(Table[1] == 1.5 and Table[32768] == 32768.5 and Table[33000] == 33000.5, "constants past the LOADK range load correctly")
end

-- Constant resolution (KMode)

const function KModeAux()
	const Module = ViewModule(Fiu.Deserialize(Build("local T = ...\nT.Field = T.Other\nGlobalValue = 1\nreturn GlobalValue, T:Method()")))

	assert(FindInst(Module, "GETTABLEKS").K == "Other", "GETTABLEKS")
	assert(FindInst(Module, "SETTABLEKS").K == "Field", "SETTABLEKS")
	assert(FindInst(Module, "SETGLOBAL").K == "GlobalValue", "SETGLOBAL")
	assert(FindInst(Module, "GETGLOBAL").K == "GlobalValue", "GETGLOBAL")
	assert(FindInst(Module, "NAMECALL").K == "Method", "NAMECALL")
end

const function KModeAuxMatchesConstantTable()
	const Module = ViewModule(Fiu.Deserialize(Build("local T = ...\nT.Field = T.Other\nreturn T:Method()")))
	const Main = Module.MainProto

	for _, Inst in Main.Code do
		if Inst.KMode == 1 then
			assert(Inst.K == Main.Constants[Inst.Aux + 1], `{Inst.OpName}: K is Constants[Aux + 1]`)
		end
	end
end

const function KModeC()
	const Module = ViewModule(Fiu.Deserialize(Build("local A = ...\nreturn A + 3.5, A - 1.5, A * 2.5, A / 4.5, A % 5.5, A ^ 6.5, A // 7.5, A and 8.5, A or 9.5")))
	const Expected: { [string]: number } = { ADDK = 3.5, SUBK = 1.5, MULK = 2.5, DIVK = 4.5, MODK = 5.5, POWK = 6.5, IDIVK = 7.5, ANDK = 8.5, ORK = 9.5 }

	for Name, Value in Expected do
		const Inst = FindInst(Module, Name)

		assert(Inst.KMode == 2 and Inst.K == Value and Value == ViewModule(Module).MainProto.Constants[Inst.C + 1], `{Name}: K is the constant selected by C`)
	end
end

const function KModeD()
	const Module = ViewModule(Fiu.Deserialize(Build("return 'alpha'")))
	const Inst = FindInst(Module, "LOADK")

	assert(Inst.KMode == 3 and Inst.K == "alpha" and Module.MainProto.Constants[Inst.D + 1] == "alpha", "LOADK reads the constant selected by D")
end

const function KModeDClosure()
	const Module = ViewModule(Fiu.Deserialize(Build("local function F()\n\treturn 1\nend\nreturn F")))
	const Inst = FindInst(Module, "DUPCLOSURE")

	assert(Inst.KMode == 3 and Module.ProtoList[(Inst.K :: number) + 1].DebugName == "F", "DUPCLOSURE resolves to the closure constant (a proto id)")
end

const function KModeDTable()
	const Inst = FindInst(ViewModule(Fiu.Deserialize(Build("local X = ...\nreturn { A = X, B = 2 }"))), "DUPTABLE")

	assert(Inst.KMode == 3 and type(Inst.K) == "table", "DUPTABLE resolves the template constant selected by D")
end

const function KModeImportCountOne()
	const Inst = FindInst(ViewModule(Fiu.Deserialize(Build("return print"))), "GETIMPORT")

	assert(Inst.KC == 1 and Inst.K0 == "print" and Inst.K1 == nil and Inst.K2 == nil, "only K0 is set")
end

const function KModeImportCountTwo()
	const Inst = FindInst(ViewModule(Fiu.Deserialize(Build("return math.abs"))), "GETIMPORT")

	assert(Inst.KC == 2 and Inst.K0 == "math" and Inst.K1 == "abs" and Inst.K2 == nil, "K0 and K1 are set")
end

const function KModeImportCountThree()
	const Inst = FindInst(ViewModule(Fiu.Deserialize(Build("return Outer.Mid.Leaf"))), "GETIMPORT")

	assert(Inst.KC == 3 and Inst.K0 == "Outer" and Inst.K1 == "Mid" and Inst.K2 == "Leaf", "K0, K1, K2 are set")
end

const function KModeImportCountMatchesAuxBits()
	for _, Source in { "return print", "return math.abs", "return Outer.Mid.Leaf" } do
		const Inst = FindInst(ViewModule(Fiu.Deserialize(Build(Source))), "GETIMPORT")

		assert(Inst.KC == bit32.rshift(Inst.Aux, 30), "KC is the component count in the top two AUX bits")
	end
end

const function KModeImportLeavesKUnsetByDefault()
	assert(FindInst(ViewModule(Fiu.Deserialize(Build("return math.abs"))), "GETIMPORT").K == nil, "K stays unset unless UseImportConstants is on")
end

const function KModeImportResolvedWithStaticEnvironment()
	const Config = Fiu.NewSettings()

	Config.UseImportConstants = true
	Config.StaticEnvironment = { math = { abs = "resolved" }, print = "printer", Outer = { Mid = { Leaf = "deep" } }, Missing = {} }

	for _, Case in { { "return math.abs", "resolved" }, { "return print", "printer" }, { "return Outer.Mid.Leaf", "deep" }, { "return Absent.Name", false }, { "return Missing.Name.Deeper", false } } do
		const Inst = FindInst(ViewModule(Fiu.Deserialize(Build(Case[1] :: string), Config)), "GETIMPORT")

		assert(Inst.K == (if Case[2] == false then nil else Case[2]), `{Case[1]}: resolved at load time`)
	end
end

const function KModeJumpXEquality()
	const Module = ViewModule(Fiu.Deserialize(Build("local A = ...\nif A == 5 then return 1 end\nif A == 'x' then return 2 end\nif A ~= true then return 3 end\nif A ~= nil then return 4 end\nif A == false then return 5 end\nif A == nil then return 6 end")))
	local Negated = 0
	local Plain = 0

	for _, Proto in Module.ProtoList do
		for _, Inst in Proto.Code do
			if Inst.OpName == "JUMPXEQKN" or Inst.OpName == "JUMPXEQKS" then
				assert(Inst.K == Proto.Constants[bit32.band(Inst.Aux, 0xFFFFFF) + 1], `{Inst.OpName}: K is the constant at the low 24 bits`)
			elseif Inst.OpName == "JUMPXEQKB" or Inst.OpName == "JUMPXEQKNIL" then
				assert(Inst.K == (bit32.band(Inst.Aux, 1) == 1), `{Inst.OpName}: K is the low AUX bit`)
			end

			if Inst.KMode == 5 or Inst.KMode == 6 then
				assert(Inst.KN == (Inst.Aux >= 0x80000000), `{Inst.OpName}: KN is AUX bit 31`)

				if Inst.KN then
					Negated += 1
				else
					Plain += 1
				end
			end
		end
	end

	assert(Negated >= 2 and Plain >= 2, `both bit-31 states are exercised, got {Negated} set and {Plain} clear`)
end

const function KModeJumpXKinds()
	const Module = ViewModule(Fiu.Deserialize(Build("local A = ...\nif A == 5 then return 1 end\nif A == 'x' then return 2 end\nif A ~= true then return 3 end\nif A == nil then return 4 end")))

	assert(FindInst(Module, "JUMPXEQKN").K == 5 and FindInst(Module, "JUMPXEQKS").K == "x", "number and string comparands")
	assert(FindInst(Module, "JUMPXEQKB").K == true and FindInst(Module, "JUMPXEQKNIL").OpMode == 4, "boolean comparand and nil comparison")
end

const function KModeB()
	const Module = ViewModule(Fiu.Deserialize(Build("local A = ...\nreturn 7 - A, 9 / A")))

	assert(FindInst(Module, "SUBRK").K == 7 and FindInst(Module, "SUBRK").KMode == 7, "SUBRK")
	assert(FindInst(Module, "DIVRK").K == 9 and Module.MainProto.Constants[FindInst(Module, "DIVRK").B + 1] == 9, "DIVRK: K is the constant selected by B")
end

const function KModeForgloopCount()
	const Module = ViewModule(Fiu.Deserialize(Build("local T = ...\nfor K, V in T do end\nfor I, V in ipairs(T) do end\nfor K in pairs(T) do end\nfor A, B, C in T do end")))
	const Expected = { 2, 2, 1, 3 }

	for Index, Count in Expected do
		const Inst = FindInst(Module, "FORGLOOP", Index - 1)

		assert(Inst.KMode == 8 and Inst.K == Count and Inst.K == bit32.band(Inst.Aux, 0xFF), `FORGLOOP {Index}: variable count {Count}, got {Inst.K}`)
	end
end

const function KModeForgloopFlagMasked()
	const Module = ViewModule(Fiu.Deserialize(Build("local T = ...\nfor I, V in ipairs(T) do end")))
	const Inst = FindInst(Module, "FORGLOOP")

	assert(Inst.Aux >= 0x80000000, "ipairs loops set the inext flag in AUX bit 31")
	assert(Inst.K == 2, "the flag is masked off the variable count")
end

const function KModeNone()
	const Main = ViewModule(Fiu.Deserialize(Build("local A, B = ...\nreturn A + B, A, not A"))).MainProto

	for _, Inst in Main.Code do
		if Inst.OpName == "ADD" or Inst.OpName == "NOT" or Inst.OpName == "GETVARARGS" then
			assert(Inst.K == nil and Inst.KMode == 0, `{Inst.OpName} has no constant operand`)
		end
	end
end

-- Profile sweeps

const function RunKitchen(Bytecode: string): string
	const Entry = Fiu.Load(Bytecode, NewEnv(), NewConfig())

	return Describe(Entry(1, 2, 3))
end

const function StockKitchen(): string
	return Describe(Luau.load(Luau.compile(KitchenSource), "=Stock", NewEnv())(1, 2, 3))
end

const function ProfilesMatchStock()
	const Expected = StockKitchen()

	for Optimization = 0, 2 do
		for Debug = 0, 2 do
			for TypeLevel = 0, 1 do
				const Options: CompileProfile.Options = { OptimizationLevel = Optimization, DebugLevel = Debug, TypeLevel = TypeLevel }

				assert(RunKitchen(Build(KitchenSource, Options)) == Expected, `-O{Optimization} -g{Debug} -t{TypeLevel} disagrees with stock Luau`)
			end
		end
	end
end

const function ProfilesFeedbackAndFastpcall()
	const Bytecode = Build(KitchenSource, { OptimizationLevel = 2 })
	const Module = ViewModule(Fiu.Deserialize(Bytecode, NewConfig()))
	local HasFastpcall = false

	for _, Proto in Module.ProtoList do
		CheckStructure(Proto, "flags")

		for _, Inst in Proto.Code do
			HasFastpcall = HasFastpcall or Inst.OpName == "FASTPCALL"
		end
	end

	assert(HasFastpcall, "-O2 emits FASTPCALL for the pcall call")
	assert(RunKitchen(Bytecode) == StockKitchen(), "-O2 bytecode behaves like stock")
end

const function ProfilesSkipDebugInfo()
	const Plain = ViewModule(Fiu.Deserialize(Build(KitchenSource, { DebugLevel = 1 }), NewConfig()))
	const Full = ViewModule(Fiu.Deserialize(Build(KitchenSource, { DebugLevel = 2 }), NewConfig()))

	assert(#Plain.ProtoList == #Full.ProtoList, "-g2 locals and upvalue names are skipped without changing the proto list")

	for Index, Proto in Plain.ProtoList do
		assert(table.concat(OpcodeList(Proto), ",") == table.concat(OpcodeList(Full.ProtoList[Index]), ","), `proto {Index}: same code`)
	end
end

const function ProfilesSkipTypeInfo()
	const Without = ViewModule(Fiu.Deserialize(Build(KitchenSource, { TypeLevel = 0 }), NewConfig()))
	const With = ViewModule(Fiu.Deserialize(Build(KitchenSource, { TypeLevel = 1 }), NewConfig()))

	assert(#Without.ProtoList == #With.ProtoList, "-t1 type tables are skipped without changing the proto list")
end

const function ProfilesBytecodeSizesDiffer()
	assert(#Build(KitchenSource, { DebugLevel = 2 }) > #Build(KitchenSource, { DebugLevel = 0 }), "-g2 output is larger than -g0 output, so the sweep really changes the bytes")
end

const function ProfilesOptimizationChangesCode()
	const Low: { string } = {}
	const High: { string } = {}

	for _, Proto in ViewModule(Fiu.Deserialize(Build(KitchenSource, { OptimizationLevel = 0 }), NewConfig())).ProtoList do
		table.insert(Low, table.concat(OpcodeList(Proto), ","))
	end

	for _, Proto in ViewModule(Fiu.Deserialize(Build(KitchenSource, { OptimizationLevel = 2 }), NewConfig())).ProtoList do
		table.insert(High, table.concat(OpcodeList(Proto), ","))
	end

	assert(table.concat(Low, "|") ~= table.concat(High, "|"), "-O0 and -O2 produce different instruction streams")
end

const function ProfilesStockAndOursAgree()
	assert(RunKitchen(Stock(KitchenSource)) == RunKitchen(Build(KitchenSource)), "lute's and Source/Compiler's bytecode run identically")
end

const function ProfilesStringInputAndBufferInputAgree()
	for Optimization = 0, 2 do
		const Bytecode = Build(KitchenSource, { OptimizationLevel = Optimization })
		const Entry = Fiu.Load(buffer.fromstring(Bytecode), NewEnv(), NewConfig())

		assert(Describe(Entry(1, 2, 3)) == StockKitchen(), `-O{Optimization} buffer input`)
	end
end

const Tests: { Types.Test } = {
	{ Name = "deserializer/error-version-zero", Run = ErrorVersionZero },
	{ Name = "deserializer/error-version-zero-embeds-message", Run = ErrorVersionZeroEmbedsMessage },
	{ Name = "deserializer/error-version-zero-by-flip", Run = ErrorVersionZeroByFlip },
	{ Name = "deserializer/error-version-hundred", Run = ErrorVersionHundred },
	{ Name = "deserializer/error-version-below-minimum", Run = ErrorVersionBelowMinimum },
	{ Name = "deserializer/error-version-above-maximum", Run = ErrorVersionAboveMaximum },
	{ Name = "deserializer/error-both-compilers-accepted", Run = ErrorBothCompilersAccepted },
	{ Name = "deserializer/error-empty-input", Run = ErrorEmptyInput },
	{ Name = "deserializer/error-truncated-at-every-length", Run = ErrorTruncatedAtEveryLength },
	{ Name = "deserializer/error-trailing-byte", Run = ErrorTrailingByte },
	{ Name = "deserializer/error-trailing-many-bytes", Run = ErrorTrailingManyBytes },
	{ Name = "deserializer/error-missing-final-byte", Run = ErrorMissingFinalByte },
	{ Name = "deserializer/error-main-proto-out-of-range", Run = ErrorMainProtoOutOfRange },
	{ Name = "deserializer/error-does-not-leak-partial-module", Run = ErrorDoesNotLeakPartialModule },
	{ Name = "deserializer/error-flipped-version-of-valid-data-still-rejected", Run = ErrorFlippedVersionOfValidDataStillRejected },
	{ Name = "deserializer/input-string", Run = InputString },
	{ Name = "deserializer/input-buffer", Run = InputBuffer },
	{ Name = "deserializer/input-buffer-matches-string", Run = InputBufferMatchesString },
	{ Name = "deserializer/input-buffer-is-not-modified", Run = InputBufferIsNotModified },
	{ Name = "deserializer/input-separate-modules", Run = InputSeparateModules },
	{ Name = "deserializer/input-loaded-buffer-runs", Run = InputLoadedBufferRuns },
	{ Name = "deserializer/structure-proto-count", Run = StructureProtoCount },
	{ Name = "deserializer/structure-main-is-in-list", Run = StructureMainIsInList },
	{ Name = "deserializer/structure-main-name", Run = StructureMainName },
	{ Name = "deserializer/structure-main-shape", Run = StructureMainShape },
	{ Name = "deserializer/structure-string-list", Run = StructureStringList },
	{ Name = "deserializer/structure-types-version", Run = StructureTypesVersion },
	{ Name = "deserializer/structure-known-function", Run = StructureKnownFunction },
	{ Name = "deserializer/structure-upvalue-function", Run = StructureUpvalueFunction },
	{ Name = "deserializer/structure-vararg-function", Run = StructureVarargFunction },
	{ Name = "deserializer/structure-bytecode-ids", Run = StructureBytecodeIds },
	{ Name = "deserializer/structure-child-proto-indices", Run = StructureChildProtoIndices },
	{ Name = "deserializer/structure-code-shape", Run = StructureCodeShape },
	{ Name = "deserializer/structure-unnamed-function", Run = StructureUnnamedFunction },
	{ Name = "deserializer/structure-no-debug-names-at-g0", Run = StructureNoDebugNamesAtG0 },
	{ Name = "deserializer/structure-many-parameters", Run = StructureManyParameters },
	{ Name = "deserializer/structure-many-upvalues", Run = StructureManyUpvalues },
	{ Name = "deserializer/structure-line-defined-multi-byte", Run = StructureLineDefinedMultiByte },
	{ Name = "deserializer/structure-large-code", Run = StructureLargeCode },
	{ Name = "deserializer/structure-many-constants", Run = StructureManyConstants },
	{ Name = "deserializer/structure-long-strings", Run = StructureLongStrings },
	{ Name = "deserializer/structure-binary-strings", Run = StructureBinaryStrings },
	{ Name = "deserializer/line-info-enabled-for-compiler-output", Run = LineInfoEnabledForCompilerOutput },
	{ Name = "deserializer/line-info-by-debug-level", Run = LineInfoByDebugLevel },
	{ Name = "deserializer/line-info-small-source", Run = LineInfoSmallSource },
	{ Name = "deserializer/line-info-matches-stock-small", Run = LineInfoMatchesStockSmall },
	{ Name = "deserializer/line-info-long-run-then-line-change", Run = LineInfoLongRunThenLineChange },
	{ Name = "deserializer/line-info-loop-wraps-offsets", Run = LineInfoLoopWrapsOffsets },
	{ Name = "deserializer/line-info-sparse-lines-match-stock", Run = LineInfoSparseLinesMatchStock },
	{ Name = "deserializer/line-info-sparse-lines-per-instruction", Run = LineInfoSparseLinesPerInstruction },
	{ Name = "deserializer/line-info-line-sweep-matches-stock", Run = LineInfoLineSweepMatchesStock },
	{ Name = "deserializer/line-info-nested-function-line", Run = LineInfoNestedFunctionLine },
	{ Name = "deserializer/line-info-compile-profiles-match-stock", Run = LineInfoCompileProfilesMatchStock },
	{ Name = "deserializer/line-info-counts-aux-words", Run = LineInfoCountsAuxWords },
	{ Name = "deserializer/constants-booleans", Run = ConstantsBooleans },
	{ Name = "deserializer/constant-nil-decoded", Run = ConstantNilDecoded },
	{ Name = "deserializer/constant-number-decoded", Run = ConstantNumberDecoded },
	{ Name = "deserializer/constant-number-special-values", Run = ConstantNumberSpecialValues },
	{ Name = "deserializer/constant-string-decoded", Run = ConstantStringDecoded },
	{ Name = "deserializer/constant-imports-resolve-to-names", Run = ConstantImportsResolveToNames },
	{ Name = "deserializer/constant-vector-decoded", Run = ConstantVectorDecoded },
	{ Name = "deserializer/constant-vector-components", Run = ConstantVectorComponents },
	{ Name = "deserializer/constant-float-vector-loses-precision", Run = ConstantFloatVectorLosesPrecision },
	{ Name = "deserializer/constant-prefilled-template", Run = ConstantPrefilledTemplate },
	{ Name = "deserializer/constant-prefilled-unknown-values-are-negative", Run = ConstantPrefilledUnknownValuesAreNegative },
	{ Name = "deserializer/constant-closure-reference", Run = ConstantClosureReference },
	{ Name = "deserializer/constants-independent-per-proto", Run = ConstantsIndependentPerProto },
	{ Name = "deserializer/constant-count-matches", Run = ConstantCountMatches },
	{ Name = "deserializer/constants-across-profiles", Run = ConstantsAcrossProfiles },
	{ Name = "deserializer/instruction-defaults", Run = InstructionDefaults },
	{ Name = "deserializer/instruction-jump-targets-are-instructions", Run = InstructionJumpTargetsAreInstructions },
	{ Name = "deserializer/instruction-negative-jumps-decode-signed", Run = InstructionNegativeJumpsDecodeSigned },
	{ Name = "deserializer/instruction-large-negative-jump", Run = InstructionLargeNegativeJump },
	{ Name = "deserializer/instruction-large-positive-jump", Run = InstructionLargePositiveJump },
	{ Name = "deserializer/instruction-jumpx-positive-and-negative", Run = InstructionJumpXPositiveAndNegative },
	{ Name = "deserializer/instruction-register-operands-above-signed-range", Run = InstructionRegisterOperandsAboveSignedRange },
	{ Name = "deserializer/instruction-aux-shape", Run = InstructionAuxShape },
	{ Name = "deserializer/instruction-aux-entry-is-inert", Run = InstructionAuxEntryIsInert },
	{ Name = "deserializer/instruction-aux-ops-metadata", Run = InstructionAuxOpsMetadata },
	{ Name = "deserializer/instruction-opcode-and-name", Run = InstructionOpcodeAndName },
	{ Name = "deserializer/instruction-debug-code-includes-aux", Run = InstructionDebugCodeIncludesAux },
	{ Name = "deserializer/instruction-loadkx-for-huge-constant-tables", Run = InstructionLoadkxForHugeConstantTables },
	{ Name = "deserializer/kmode-aux", Run = KModeAux },
	{ Name = "deserializer/kmode-aux-matches-constant-table", Run = KModeAuxMatchesConstantTable },
	{ Name = "deserializer/kmode-c", Run = KModeC },
	{ Name = "deserializer/kmode-d", Run = KModeD },
	{ Name = "deserializer/kmode-d-closure", Run = KModeDClosure },
	{ Name = "deserializer/kmode-d-table", Run = KModeDTable },
	{ Name = "deserializer/kmode-import-count-one", Run = KModeImportCountOne },
	{ Name = "deserializer/kmode-import-count-two", Run = KModeImportCountTwo },
	{ Name = "deserializer/kmode-import-count-three", Run = KModeImportCountThree },
	{ Name = "deserializer/kmode-import-count-matches-aux-bits", Run = KModeImportCountMatchesAuxBits },
	{ Name = "deserializer/kmode-import-leaves-k-unset-by-default", Run = KModeImportLeavesKUnsetByDefault },
	{ Name = "deserializer/kmode-import-resolved-with-static-environment", Run = KModeImportResolvedWithStaticEnvironment },
	{ Name = "deserializer/kmode-jumpx-equality", Run = KModeJumpXEquality },
	{ Name = "deserializer/kmode-jumpx-kinds", Run = KModeJumpXKinds },
	{ Name = "deserializer/kmode-b", Run = KModeB },
	{ Name = "deserializer/kmode-forgloop-count", Run = KModeForgloopCount },
	{ Name = "deserializer/kmode-forgloop-flag-masked", Run = KModeForgloopFlagMasked },
	{ Name = "deserializer/kmode-none", Run = KModeNone },
	{ Name = "deserializer/profiles-match-stock", Run = ProfilesMatchStock },
	{ Name = "deserializer/profiles-feedback-and-fastpcall", Run = ProfilesFeedbackAndFastpcall },
	{ Name = "deserializer/profiles-skip-debug-info", Run = ProfilesSkipDebugInfo },
	{ Name = "deserializer/profiles-skip-type-info", Run = ProfilesSkipTypeInfo },
	{ Name = "deserializer/profiles-bytecode-sizes-differ", Run = ProfilesBytecodeSizesDiffer },
	{ Name = "deserializer/profiles-optimization-changes-code", Run = ProfilesOptimizationChangesCode },
	{ Name = "deserializer/profiles-stock-and-ours-agree", Run = ProfilesStockAndOursAgree },
	{ Name = "deserializer/profiles-string-input-and-buffer-input-agree", Run = ProfilesStringInputAndBufferInputAgree },
}

return Tests
