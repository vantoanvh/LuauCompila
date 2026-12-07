--!optimize 2
--!strict

--[[
	Deserializes Luau bytecode and interprets it as ordinary Luau closures. Typed baseline engine for the tests, derived from Fiu
	(github.com/rce-incorporated/Fiu, MIT; see THIRD_PARTY_NOTICES.md).

	Paradigm
		Bytecode is decoded once into Proto tables; every closure then runs a register-machine loop over them.

	Invariants
		Registers are zero-based because parameters occupy stack index 0.
		Instruction lists keep the AUX word as its own entry so indices match the bytecode word layout.
		Open upvalues point at the register stack; closing one makes it point at itself.
]]

--// Environment changes in the VM are not supposed to alter the behaviour of the VM so we localise globals beforehand

const Type = type
const Typeof = typeof
const Pcall = pcall
const Error = error
const Tonumber = tonumber
const Assert = assert
const Rawequal = rawequal

const MathSqrt = math.sqrt

const TablePack = table.pack
const TableCreate = table.create
const TableMove = table.move
const TableUnpack = table.unpack
const TableRemove = table.remove
const TableConcat = table.concat

const CoroutineYield = coroutine.yield
const CoroutineResume = coroutine.resume
const CoroutineCreate = coroutine.create
const CoroutineClose = coroutine.close

const BufferFromString = buffer.fromstring
const BufferReadU8 = buffer.readu8
const BufferReadU32 = buffer.readu32
const BufferReadF32 = buffer.readf32
const BufferReadF64 = buffer.readf64
const BufferReadString = buffer.readstring
const BufferLen = buffer.len

const Bit32Bor = bit32.bor
const Bit32LShift = bit32.lshift
const Bit32Band = bit32.band
const Bit32BTest = bit32.btest
const Bit32RShift = bit32.rshift
const Bit32Extract = bit32.extract

const LuaMultRet = -1
const GeneralizedTerminator = -2

-- // OpList contains information about each instruction, indexed by opcode + 1.
-- // Mode specifies what type of registers the instruction uses if any
--		0 = NONE
--		1 = A
--		2 = AB
--		3 = ABC
--		4 = AD
--		5 = AE
-- // KMode specifies if the instruction has a register that holds a constant table index, which will be directly converted to the constant in the 2nd pass
--		0 = NONE
--		1 = AUX
--		2 = C
--		3 = D
--		4 = AUX import
--		5 = AUX boolean low 1 bit
--		6 = AUX number low 24 bits
--		7 = B
--		8 = AUX number low 8 bits
--		9 = AUX constant low 16 bits
-- // HasAux specifies whether the instruction is followed up with an AUX word, which may be used to execute the instruction.
const OpList = {
	{ Name = "NOP", Mode = 0, KMode = 0, HasAux = false },
	{ Name = "BREAK", Mode = 0, KMode = 0, HasAux = false },
	{ Name = "LOADNIL", Mode = 1, KMode = 0, HasAux = false },
	{ Name = "LOADB", Mode = 3, KMode = 0, HasAux = false },
	{ Name = "LOADN", Mode = 4, KMode = 0, HasAux = false },
	{ Name = "LOADK", Mode = 4, KMode = 3, HasAux = false },
	{ Name = "MOVE", Mode = 2, KMode = 0, HasAux = false },
	{ Name = "GETGLOBAL", Mode = 1, KMode = 1, HasAux = true },
	{ Name = "SETGLOBAL", Mode = 1, KMode = 1, HasAux = true },
	{ Name = "GETUPVAL", Mode = 2, KMode = 0, HasAux = false },
	{ Name = "SETUPVAL", Mode = 2, KMode = 0, HasAux = false },
	{ Name = "CLOSEUPVALS", Mode = 1, KMode = 0, HasAux = false },
	{ Name = "GETIMPORT", Mode = 4, KMode = 4, HasAux = true },
	{ Name = "GETTABLE", Mode = 3, KMode = 0, HasAux = false },
	{ Name = "SETTABLE", Mode = 3, KMode = 0, HasAux = false },
	{ Name = "GETTABLEKS", Mode = 3, KMode = 1, HasAux = true },
	{ Name = "SETTABLEKS", Mode = 3, KMode = 1, HasAux = true },
	{ Name = "GETTABLEN", Mode = 3, KMode = 0, HasAux = false },
	{ Name = "SETTABLEN", Mode = 3, KMode = 0, HasAux = false },
	{ Name = "NEWCLOSURE", Mode = 4, KMode = 0, HasAux = false },
	{ Name = "NAMECALL", Mode = 3, KMode = 1, HasAux = true },
	{ Name = "CALL", Mode = 3, KMode = 0, HasAux = false },
	{ Name = "RETURN", Mode = 2, KMode = 0, HasAux = false },
	{ Name = "JUMP", Mode = 4, KMode = 0, HasAux = false },
	{ Name = "JUMPBACK", Mode = 4, KMode = 0, HasAux = false },
	{ Name = "JUMPIF", Mode = 4, KMode = 0, HasAux = false },
	{ Name = "JUMPIFNOT", Mode = 4, KMode = 0, HasAux = false },
	{ Name = "JUMPIFEQ", Mode = 4, KMode = 0, HasAux = true },
	{ Name = "JUMPIFLE", Mode = 4, KMode = 0, HasAux = true },
	{ Name = "JUMPIFLT", Mode = 4, KMode = 0, HasAux = true },
	{ Name = "JUMPIFNOTEQ", Mode = 4, KMode = 0, HasAux = true },
	{ Name = "JUMPIFNOTLE", Mode = 4, KMode = 0, HasAux = true },
	{ Name = "JUMPIFNOTLT", Mode = 4, KMode = 0, HasAux = true },
	{ Name = "ADD", Mode = 3, KMode = 0, HasAux = false },
	{ Name = "SUB", Mode = 3, KMode = 0, HasAux = false },
	{ Name = "MUL", Mode = 3, KMode = 0, HasAux = false },
	{ Name = "DIV", Mode = 3, KMode = 0, HasAux = false },
	{ Name = "MOD", Mode = 3, KMode = 0, HasAux = false },
	{ Name = "POW", Mode = 3, KMode = 0, HasAux = false },
	{ Name = "ADDK", Mode = 3, KMode = 2, HasAux = false },
	{ Name = "SUBK", Mode = 3, KMode = 2, HasAux = false },
	{ Name = "MULK", Mode = 3, KMode = 2, HasAux = false },
	{ Name = "DIVK", Mode = 3, KMode = 2, HasAux = false },
	{ Name = "MODK", Mode = 3, KMode = 2, HasAux = false },
	{ Name = "POWK", Mode = 3, KMode = 2, HasAux = false },
	{ Name = "AND", Mode = 3, KMode = 0, HasAux = false },
	{ Name = "OR", Mode = 3, KMode = 0, HasAux = false },
	{ Name = "ANDK", Mode = 3, KMode = 2, HasAux = false },
	{ Name = "ORK", Mode = 3, KMode = 2, HasAux = false },
	{ Name = "CONCAT", Mode = 3, KMode = 0, HasAux = false },
	{ Name = "NOT", Mode = 2, KMode = 0, HasAux = false },
	{ Name = "MINUS", Mode = 2, KMode = 0, HasAux = false },
	{ Name = "LENGTH", Mode = 2, KMode = 0, HasAux = false },
	{ Name = "NEWTABLE", Mode = 2, KMode = 0, HasAux = true },
	{ Name = "DUPTABLE", Mode = 4, KMode = 3, HasAux = false },
	{ Name = "SETLIST", Mode = 3, KMode = 0, HasAux = true },
	{ Name = "FORNPREP", Mode = 4, KMode = 0, HasAux = false },
	{ Name = "FORNLOOP", Mode = 4, KMode = 0, HasAux = false },
	{ Name = "FORGLOOP", Mode = 4, KMode = 8, HasAux = true },
	{ Name = "FORGPREP_INEXT", Mode = 4, KMode = 0, HasAux = false },
	{ Name = "FASTCALL3", Mode = 3, KMode = 1, HasAux = true },
	{ Name = "FORGPREP_NEXT", Mode = 4, KMode = 0, HasAux = false },
	{ Name = "NATIVECALL", Mode = 0, KMode = 0, HasAux = false },
	{ Name = "GETVARARGS", Mode = 2, KMode = 0, HasAux = false },
	{ Name = "DUPCLOSURE", Mode = 4, KMode = 3, HasAux = false },
	{ Name = "PREPVARARGS", Mode = 1, KMode = 0, HasAux = false },
	{ Name = "LOADKX", Mode = 1, KMode = 1, HasAux = true },
	{ Name = "JUMPX", Mode = 5, KMode = 0, HasAux = false },
	{ Name = "FASTCALL", Mode = 3, KMode = 0, HasAux = false },
	{ Name = "COVERAGE", Mode = 5, KMode = 0, HasAux = false },
	{ Name = "CAPTURE", Mode = 2, KMode = 0, HasAux = false },
	{ Name = "SUBRK", Mode = 3, KMode = 7, HasAux = false },
	{ Name = "DIVRK", Mode = 3, KMode = 7, HasAux = false },
	{ Name = "FASTCALL1", Mode = 3, KMode = 0, HasAux = false },
	{ Name = "FASTCALL2", Mode = 3, KMode = 0, HasAux = true },
	{ Name = "FASTCALL2K", Mode = 3, KMode = 1, HasAux = true },
	{ Name = "FORGPREP", Mode = 4, KMode = 0, HasAux = false },
	{ Name = "JUMPXEQKNIL", Mode = 4, KMode = 5, HasAux = true },
	{ Name = "JUMPXEQKB", Mode = 4, KMode = 5, HasAux = true },
	{ Name = "JUMPXEQKN", Mode = 4, KMode = 6, HasAux = true },
	{ Name = "JUMPXEQKS", Mode = 4, KMode = 6, HasAux = true },
	{ Name = "IDIV", Mode = 3, KMode = 0, HasAux = false },
	{ Name = "IDIVK", Mode = 3, KMode = 2, HasAux = false },
	{ Name = "GETUDATAKS", Mode = 3, KMode = 9, HasAux = true },
	{ Name = "SETUDATAKS", Mode = 3, KMode = 9, HasAux = true },
	{ Name = "NAMECALLUDATA", Mode = 3, KMode = 9, HasAux = true },
	{ Name = "NEWCLASSMEMBER", Mode = 3, KMode = 1, HasAux = true },
	{ Name = "CALLFB", Mode = 3, KMode = 0, HasAux = true },
	{ Name = "CMPPROTO", Mode = 4, KMode = 0, HasAux = true },
	{ Name = "FASTPCALL", Mode = 3, KMode = 0, HasAux = false },
	{ Name = "NEWCLASS", Mode = 3, KMode = 0, HasAux = true },
	{ Name = "CONSTRUCT", Mode = 3, KMode = 0, HasAux = true },
	{ Name = "FINCONSTRUCT", Mode = 3, KMode = 0, HasAux = false },
}

const EmptyStore: Store = {}

type Store = { [unknown]: unknown }

type Registers = { unknown }

type Upvalue = {
	Value: unknown,
	Index: number | string,
	Store: Store,
}

type Instruction = {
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

type Proto = {
	MaxStackSize: number,
	ParamCount: number,
	UpvalueCount: number,
	IsVararg: boolean,
	LineDefined: number,
	DebugName: string,
	CodeSize: number,
	Code: { Instruction },
	DebugCode: { number },
	ConstantCount: number,
	Constants: { unknown },
	ProtoCount: number,
	Protos: { number },
	LineInfoEnabled: boolean,
	InstructionLineInfo: { number },
	BytecodeId: number,
}

type Module = {
	StringList: { string },
	ProtoList: { Proto },
	MainProto: Proto,
	TypesVersion: number,
}

type Debugging = {
	Pc: number,
	Top: number,
	Name: string,
}

type Varargs = {
	Len: number,
	List: { unknown },
}

type CachedClosure = {
	Closure: (...unknown) -> ...unknown,
	Upvalues: { Upvalue },
}

type CallHooks = {
	BreakHook: ((Registers, Debugging, Proto, Module, { Upvalue }) -> (unknown, ...unknown))?,
	StepHook: ((Registers, Debugging, Proto, Module, { Upvalue }) -> ())?,
	InterruptHook: ((Registers, Debugging, Proto, Module, { Upvalue }) -> ())?,
	PanicHook: ((unknown, Registers, Debugging, Proto, Module, { Upvalue }) -> ())?,
}

type Settings = {
	VectorCtor: (...number) -> unknown,
	VectorSize: number,
	UseNativeNamecall: boolean,
	NamecallHandler: (string, ...unknown) -> (boolean, ...unknown),
	Extensions: Store,
	CallHooks: CallHooks,
	ErrorHandling: boolean,
	GeneralizedIteration: boolean,
	AllowProxyErrors: boolean,
	UseImportConstants: boolean,
	ReuseClosures: boolean,
	StaticEnvironment: Store,
	DecodeOp: (number) -> number,
}

const function MissingVectorCtor(...: number): unknown
	return Error("VectorCtor was not provided")
end

const function MissingNamecallHandler(Name: string, ...: unknown): (boolean, ...unknown)
	return Error("Native __namecall handler was not provided")
end

const function IdentityDecodeOp(Op: number): number
	return Op
end

const function NewSettings(): Settings
	return {
		VectorCtor = MissingVectorCtor,
		VectorSize = 4,
		UseNativeNamecall = false,
		NamecallHandler = MissingNamecallHandler,
		Extensions = {},
		CallHooks = {},
		ErrorHandling = true,
		GeneralizedIteration = true,
		AllowProxyErrors = false,
		UseImportConstants = false,
		ReuseClosures = true,
		StaticEnvironment = {},
		DecodeOp = IdentityDecodeOp,
	}
end

const function ValidateSettings(Config: Settings)
	Assert(Type(Config) == "table", "Config should be a table")
	Assert(Type(Config.VectorCtor) == "function", "Config.VectorCtor should be a function")
	Assert(Type(Config.VectorSize) == "number", "Config.VectorSize should be a number")
	Assert(Type(Config.UseNativeNamecall) == "boolean", "Config.UseNativeNamecall should be a boolean")
	Assert(Type(Config.NamecallHandler) == "function", "Config.NamecallHandler should be a function")
	Assert(Type(Config.Extensions) == "table", "Config.Extensions should be a table")
	Assert(Type(Config.CallHooks) == "table", "Config.CallHooks should be a table of functions")
	Assert(Type(Config.ErrorHandling) == "boolean", "Config.ErrorHandling should be a boolean")
	Assert(Type(Config.GeneralizedIteration) == "boolean", "Config.GeneralizedIteration should be a boolean")
	Assert(Type(Config.AllowProxyErrors) == "boolean", "Config.AllowProxyErrors should be a boolean")
	Assert(Type(Config.StaticEnvironment) == "table", "Config.StaticEnvironment should be a table")
	Assert(Type(Config.UseImportConstants) == "boolean", "Config.UseImportConstants should be a boolean")
	Assert(Type(Config.ReuseClosures) == "boolean", "Config.ReuseClosures should be a boolean")
	Assert(Type(Config.DecodeOp) == "function", "Config.DecodeOp should be a function")
end

const function GetMaxLine(Module: Module, ProtoId: number?): number
	const Proto = if ProtoId == nil then Module.MainProto else Module.ProtoList[ProtoId]

	Assert(Proto.LineInfoEnabled, "proto must have debug enabled")

	local Size = -1

	for Pc = 1, Proto.CodeSize do
		Size = math.max(Size, Proto.InstructionLineInfo[Pc])
	end

	for _, SubId in Proto.Protos do
		Size = math.max(Size, GetMaxLine(Module, SubId))
	end

	return Size
end

const function CollectCoverage(Module: Module, ProtoId: number?, Depth: number, Callback: (string, number, number, { [number]: number }, number) -> (), Size: number)
	const Proto = if ProtoId == nil then Module.MainProto else Module.ProtoList[ProtoId]

	Assert(Proto.LineInfoEnabled, "proto must have debug enabled")

	const Hits: { [number]: number } = {}

	for Pc = 1, Proto.CodeSize do
		const Inst = Proto.Code[Pc]
		const Line = Proto.InstructionLineInfo[Pc]

		if Inst.Opcode ~= 69 then --[[ COVERAGE ]]
			continue
		end

		Hits[Line] = math.max(Hits[Line] or 0, Inst.E)
	end

	Callback(Proto.DebugName, Proto.LineDefined, Depth, Hits, Size)

	for _, SubId in Proto.Protos do
		CollectCoverage(Module, SubId, Depth + 1, Callback, Size)
	end
end

const function ResolveImportConstant(Static: Store, Count: number, K0: unknown, K1: unknown, K2: unknown): unknown
	local Result = Static[K0]

	if Count < 2 or Result == nil then
		return Result
	end

	Result = (Result :: Store)[K1]

	if Count < 3 or Result == nil then
		return Result
	end

	return (Result :: Store)[K2]
end

const function NewInstruction(Opcode: number, OpName: string, OpMode: number, KMode: number, UsesAux: boolean): Instruction
	return {
		Opcode = Opcode,
		OpName = OpName,
		OpMode = OpMode,
		KMode = KMode,
		UsesAux = UsesAux,
		A = 0,
		B = 0,
		C = 0,
		D = 0,
		E = 0,
		Aux = 0,
		K = nil,
		K0 = nil,
		K1 = nil,
		K2 = nil,
		KC = 0,
		KN = false,
	}
end

const function CloseUpvalue(Captured: Upvalue)
	Captured.Value = Captured.Store[Captured.Index]
	Captured.Store = (Captured :: unknown) :: Store
	Captured.Index = "Value"
end

const function NewClosedUpvalue(Value: unknown): Upvalue
	const Captured: Upvalue = {
		Value = Value,
		Index = "Value",
		Store = EmptyStore,
	}

	Captured.Store = (Captured :: unknown) :: Store

	return Captured
end

const function CreateFrame(Proto: Proto, ...: unknown): (Registers, Varargs)
	const Passed = TablePack(...)
	const Stack = TableCreate(Proto.MaxStackSize)
	const List: { unknown } = {}
	local Len = 0

	for Index = 1, Proto.ParamCount do
		Stack[Index - 1] = Passed[Index]
	end

	if Proto.ParamCount < Passed.n then
		const Start = Proto.ParamCount + 1

		Len = Passed.n - Proto.ParamCount
		TableMove(Passed, Start, Start + Len - 1, 1, List)
	end

	return Stack, { Len = Len, List = List }
end

const function GenerateIterator(...: (unknown, unknown) -> ...unknown)
	for R1, R2, R3, R4, R5, R6, R7, R8, R9, R10, R11, R12, R13, R14, R15, R16, R17, R18, R19, R20, R21, R22, R23, R24, R25, R26, R27, R28, R29, R30, R31, R32, R33, R34, R35, R36, R37, R38, R39, R40, R41, R42, R43, R44, R45, R46, R47, R48, R49, R50, R51, R52, R53, R54, R55, R56, R57, R58, R59, R60, R61, R62, R63, R64, R65, R66, R67, R68, R69, R70, R71, R72, R73, R74, R75, R76, R77, R78, R79, R80, R81, R82, R83, R84, R85, R86, R87, R88, R89, R90, R91, R92, R93, R94, R95, R96, R97, R98, R99, R100, R101, R102, R103, R104, R105, R106, R107, R108, R109, R110, R111, R112, R113, R114, R115, R116, R117, R118, R119, R120, R121, R122, R123, R124, R125, R126, R127, R128, R129, R130, R131, R132, R133, R134, R135, R136, R137, R138, R139, R140, R141, R142, R143, R144, R145, R146, R147, R148, R149, R150, R151, R152, R153, R154, R155, R156, R157, R158, R159, R160, R161, R162, R163, R164, R165, R166, R167, R168, R169, R170, R171, R172, R173, R174, R175, R176, R177, R178, R179, R180, R181, R182, R183, R184, R185, R186, R187, R188, R189, R190, R191, R192, R193, R194, R195, R196, R197, R198, R199, R200 in ... do
		CoroutineYield({ R1, R2, R3, R4, R5, R6, R7, R8, R9, R10, R11, R12, R13, R14, R15, R16, R17, R18, R19, R20, R21, R22, R23, R24, R25, R26, R27, R28, R29, R30, R31, R32, R33, R34, R35, R36, R37, R38, R39, R40, R41, R42, R43, R44, R45, R46, R47, R48, R49, R50, R51, R52, R53, R54, R55, R56, R57, R58, R59, R60, R61, R62, R63, R64, R65, R66, R67, R68, R69, R70, R71, R72, R73, R74, R75, R76, R77, R78, R79, R80, R81, R82, R83, R84, R85, R86, R87, R88, R89, R90, R91, R92, R93, R94, R95, R96, R97, R98, R99, R100, R101, R102, R103, R104, R105, R106, R107, R108, R109, R110, R111, R112, R113, R114, R115, R116, R117, R118, R119, R120, R121, R122, R123, R124, R125, R126, R127, R128, R129, R130, R131, R132, R133, R134, R135, R136, R137, R138, R139, R140, R141, R142, R143, R144, R145, R146, R147, R148, R149, R150, R151, R152, R153, R154, R155, R156, R157, R158, R159, R160, R161, R162, R163, R164, R165, R166, R167, R168, R169, R170, R171, R172, R173, R174, R175, R176, R177, R178, R179, R180, R181, R182, R183, R184, R185, R186, R187, R188, R189, R190, R191, R192, R193, R194, R195, R196, R197, R198, R199, R200 })
	end

	CoroutineYield(GeneralizedTerminator)
end

const function Deserialize(Bytecode: string | buffer, Config: Settings?)
	if Config ~= nil then
		ValidateSettings(Config)
	end

	const Active = Config or NewSettings()
	const Stream = if Type(Bytecode) == "string" then BufferFromString(Bytecode :: string) else Bytecode :: buffer
	local Cursor = 0

	const function ReadByte(): number
		const Byte = BufferReadU8(Stream, Cursor)

		Cursor += 1

		return Byte
	end

	const function ReadWord(): number
		const Word = BufferReadU32(Stream, Cursor)

		Cursor += 4

		return Word
	end

	const function ReadFloat(): number
		const Float = BufferReadF32(Stream, Cursor)

		Cursor += 4

		return Float
	end

	const function ReadDouble(): number
		const Double = BufferReadF64(Stream, Cursor)

		Cursor += 8

		return Double
	end

	const function ReadVarInt(): number
		local Result = 0

		for Index = 0, 4 do
			const Value = ReadByte()

			Result = Bit32Bor(Result, Bit32LShift(Bit32Band(Value, 0x7F), Index * 7))

			if not Bit32BTest(Value, 0x80) then
				break
			end
		end

		return Result
	end

	const function ReadString(): string
		const Size = ReadVarInt()
		const Text = BufferReadString(Stream, Cursor, Size)

		Cursor += Size

		return Text
	end

	const LuauVersion = ReadByte()
	local TypesVersion = 0

	if LuauVersion == 0 then
		Error(BufferReadString(Stream, 1, BufferLen(Stream) - 1), 0)
	elseif LuauVersion == 100 then
		Error("bytecode version 100 is unsupported", 0)
	elseif LuauVersion < 3 or LuauVersion > 14 then
		Error("the version of the provided bytecode is unsupported", 0)
	elseif LuauVersion >= 4 then
		TypesVersion = ReadByte()
	end

	const StringCount = ReadVarInt()
	const StringList: { string } = {}

	for Index = 1, StringCount do
		StringList[Index] = ReadString()
	end

	const function ReadInstruction(Code: { Instruction }, Index: number): boolean
		const Word = ReadWord()
		const Opcode = Bit32Band(Active.DecodeOp(Word), 0xFF)
		const Info = OpList[Opcode + 1]
		const Inst = NewInstruction(Opcode, Info.Name, Info.Mode, Info.KMode, Info.HasAux)

		Code[Index] = Inst

		if Info.Mode == 1 then --[[ A ]]
			Inst.A = Bit32Band(Bit32RShift(Word, 8), 0xFF)
		elseif Info.Mode == 2 then --[[ AB ]]
			Inst.A = Bit32Band(Bit32RShift(Word, 8), 0xFF)
			Inst.B = Bit32Band(Bit32RShift(Word, 16), 0xFF)
		elseif Info.Mode == 3 then --[[ ABC ]]
			Inst.A = Bit32Band(Bit32RShift(Word, 8), 0xFF)
			Inst.B = Bit32Band(Bit32RShift(Word, 16), 0xFF)
			Inst.C = Bit32Band(Bit32RShift(Word, 24), 0xFF)
		elseif Info.Mode == 4 then --[[ AD ]]
			const Operand = Bit32Band(Bit32RShift(Word, 16), 0xFFFF)

			Inst.A = Bit32Band(Bit32RShift(Word, 8), 0xFF)
			Inst.D = if Operand < 0x8000 then Operand else Operand - 0x10000
		elseif Info.Mode == 5 then --[[ AE ]]
			const Operand = Bit32Band(Bit32RShift(Word, 8), 0xFFFFFF)

			Inst.E = if Operand < 0x800000 then Operand else Operand - 0x1000000
		end

		if Info.HasAux then
			const AuxWord = ReadWord()
			const AuxInst = NewInstruction(-1, "auxvalue", 0, 0, false)

			Inst.Aux = AuxWord
			AuxInst.Aux = AuxWord
			Code[Index + 1] = AuxInst
		end

		return Info.HasAux
	end

	const function ResolveConstants(Inst: Instruction, Constants: { unknown })
		const KMode = Inst.KMode

		if KMode == 1 then --// AUX
			Inst.K = Constants[Inst.Aux + 1]
		elseif KMode == 2 then --// C
			Inst.K = Constants[Inst.C + 1]
		elseif KMode == 3 then --// D
			Inst.K = Constants[Inst.D + 1]
		elseif KMode == 4 then --// AUX import
			const Count = Bit32RShift(Inst.Aux, 30)
			const Id0 = Bit32Band(Bit32RShift(Inst.Aux, 20), 0x3FF)

			Inst.K0 = Constants[Id0 + 1]
			Inst.KC = Count

			if Count == 2 then
				const Id1 = Bit32Band(Bit32RShift(Inst.Aux, 10), 0x3FF)

				Inst.K1 = Constants[Id1 + 1]
			elseif Count == 3 then
				const Id1 = Bit32Band(Bit32RShift(Inst.Aux, 10), 0x3FF)
				const Id2 = Bit32Band(Inst.Aux, 0x3FF)

				Inst.K1 = Constants[Id1 + 1]
				Inst.K2 = Constants[Id2 + 1]
			end

			if Active.UseImportConstants then
				Inst.K = ResolveImportConstant(Active.StaticEnvironment, Count, Inst.K0, Inst.K1, Inst.K2)
			end
		elseif KMode == 5 then --// AUX boolean low 1 bit
			Inst.K = Bit32Extract(Inst.Aux, 0, 1) == 1
			Inst.KN = Bit32Extract(Inst.Aux, 31, 1) == 1
		elseif KMode == 6 then --// AUX number low 24 bits
			Inst.K = Constants[Bit32Extract(Inst.Aux, 0, 24) + 1]
			Inst.KN = Bit32Extract(Inst.Aux, 31, 1) == 1
		elseif KMode == 7 then --// B
			Inst.K = Constants[Inst.B + 1]
		elseif KMode == 8 then --// AUX number low 8 bits
			Inst.K = Bit32Extract(Inst.Aux, 0, 8)
		elseif KMode == 9 then --// AUX constant low 16 bits
			Inst.K = Constants[Bit32Band(Inst.Aux, 0xFFFF) + 1]
		end
	end

	const function ReadProto(BytecodeId: number): Proto
		local ProtoSize = 0

		if LuauVersion >= 12 then
			ProtoSize = ReadVarInt()
		end

		const ProtoStart = Cursor
		const MaxStackSize = ReadByte()
		const ParamCount = ReadByte()
		const UpvalueCount = ReadByte()
		const IsVararg = ReadByte() ~= 0

		if LuauVersion >= 4 then
			ReadByte() --// flags

			const TypeSize = ReadVarInt()

			Cursor += TypeSize
		end

		const CodeSize = ReadVarInt()
		const Code: { Instruction } = {}
		local SkipNext = false

		for Index = 1, CodeSize do
			if SkipNext then
				SkipNext = false

				continue
			end

			SkipNext = ReadInstruction(Code, Index)
		end

		const DebugCode: { number } = {}

		for Index = 1, CodeSize do
			DebugCode[Index] = Code[Index].Opcode
		end

		const ConstantCount = ReadVarInt()
		const Constants: { unknown } = TableCreate(ConstantCount)

		for Index = 1, ConstantCount do
			const ConstantType = ReadByte()
			local Constant: unknown

			if ConstantType == 0 then --// Nil
				Constant = nil
			elseif ConstantType == 1 then --// Bool
				Constant = ReadByte() ~= 0
			elseif ConstantType == 2 then --// Number
				Constant = ReadDouble()
			elseif ConstantType == 3 then --// String
				Constant = StringList[ReadVarInt()]
			elseif ConstantType == 4 then --// Import
				Constant = ReadWord()
			elseif ConstantType == 5 then --// Table
				const DataLength = ReadVarInt()
				const Keys: { number } = {}

				for KeyIndex = 1, DataLength do
					Keys[KeyIndex] = ReadVarInt()
				end

				Constant = Keys
			elseif ConstantType == 6 then --// Closure
				Constant = ReadVarInt()
			elseif ConstantType == 7 then --// Vector
				const X = ReadFloat()
				const Y = ReadFloat()
				const Z = ReadFloat()
				const W = ReadFloat()

				if Active.VectorSize == 4 then
					Constant = Active.VectorCtor(X, Y, Z, W)
				else
					Constant = Active.VectorCtor(X, Y, Z)
				end
			elseif ConstantType == 8 then --// Table with pre-filled constants
				const Count = ReadVarInt()
				const Template: { number } = {}

				Template[1] = -1 --// Pre-filled table marker

				for TemplateIndex = 1, Count do
					const Key = ReadVarInt()
					const Value = ReadWord()

					Template[TemplateIndex * 2] = Key
					Template[TemplateIndex * 2 + 1] = if Value < 0x80000000 then Value else Value - 0x100000000
				end

				Constant = Template
			elseif ConstantType == 10 then --// Class shape
				const Name = Constants[ReadVarInt() + 1]
				const PropertyCount = ReadVarInt()
				const MethodCount = ReadVarInt()
				const Members: { unknown } = TableCreate(PropertyCount + MethodCount)

				for MemberIndex = 1, PropertyCount + MethodCount do
					Members[MemberIndex] = Constants[ReadVarInt() + 1]
				end

				Constant = { Name = Name, PropertyCount = PropertyCount, Members = Members }
			elseif ConstantType == 11 then --// Double-precision vector
				const X = ReadDouble()
				const Y = ReadDouble()
				const Z = ReadDouble()
				const W = ReadDouble()

				if Active.VectorSize == 4 then
					Constant = Active.VectorCtor(X, Y, Z, W)
				else
					Constant = Active.VectorCtor(X, Y, Z)
				end
			else
				Error(`unsupported bytecode constant type: {ConstantType}`)
			end

			Constants[Index] = Constant
		end

		-- // 2nd pass to replace constant references in the instruction
		for Index = 1, CodeSize do
			ResolveConstants(Code[Index], Constants)
		end

		const ProtoCount = ReadVarInt()
		const Protos: { number } = {}

		for Index = 1, ProtoCount do
			Protos[Index] = ReadVarInt() + 1
		end

		const LineDefined = ReadVarInt()
		const DebugNameIndex = ReadVarInt()
		const DebugName = if DebugNameIndex ~= 0 then StringList[DebugNameIndex] else "(??)"

		-- // lineinfo
		const LineInfoEnabled = ReadByte() ~= 0
		const InstructionLineInfo: { number } = {}

		if LineInfoEnabled then
			const LineGapLog2 = ReadByte()
			const Intervals = Bit32RShift(CodeSize - 1, LineGapLog2) + 1
			const LineInfo: { number } = {}
			const AbsLineInfo: { number } = {}
			local LastOffset = 0
			local LastLine = 0

			for Index = 1, CodeSize do
				LastOffset = (LastOffset + ReadByte()) % 256
				LineInfo[Index] = LastOffset
			end

			for Index = 1, Intervals do
				LastLine += ReadWord()
				AbsLineInfo[Index] = LastLine % 2 ^ 32
			end

			for Index = 1, CodeSize do
				--// p->abslineinfo[pc >> p->linegaplog2] + p->lineinfo[pc];
				InstructionLineInfo[Index] = AbsLineInfo[Bit32RShift(Index - 1, LineGapLog2) + 1] + LineInfo[Index]
			end
		end

		-- // debuginfo
		if ReadByte() ~= 0 then
			const LocalCount = ReadVarInt()

			for _ = 1, LocalCount do
				ReadVarInt()
				ReadVarInt()
				ReadVarInt()
				ReadByte()
			end

			const UpvalueNameCount = ReadVarInt()

			for _ = 1, UpvalueNameCount do
				ReadVarInt()
			end
		end

		if LuauVersion >= 11 then
			const FeedbackCount = ReadVarInt()

			for _ = 1, FeedbackCount do
				ReadByte() --// slot type
				ReadVarInt() --// instruction offset
			end
		end

		if LuauVersion >= 12 then
			Cursor = ProtoStart + ProtoSize
		end

		return {
			MaxStackSize = MaxStackSize,
			ParamCount = ParamCount,
			UpvalueCount = UpvalueCount,
			IsVararg = IsVararg,
			LineDefined = LineDefined,
			DebugName = DebugName,

			CodeSize = CodeSize,
			Code = Code,
			DebugCode = DebugCode,

			ConstantCount = ConstantCount,
			Constants = Constants,

			ProtoCount = ProtoCount,
			Protos = Protos,

			LineInfoEnabled = LineInfoEnabled,
			InstructionLineInfo = InstructionLineInfo,

			BytecodeId = BytecodeId,
		}
	end

	-- userdataRemapping (not used in VM, left unused)
	if TypesVersion == 3 then
		local Index = ReadByte()

		while Index ~= 0 do
			ReadVarInt()

			Index = ReadByte()
		end
	end

	const ProtoCount = ReadVarInt()
	const ProtoList: { Proto } = {}

	for Index = 1, ProtoCount do
		ProtoList[Index] = ReadProto(Index - 1)
	end

	const MainProto = ProtoList[ReadVarInt() + 1]

	Assert(Cursor == BufferLen(Stream), "deserializer cursor position mismatch")

	MainProto.DebugName = "(main)"

	const Result: Module = {
		StringList = StringList,
		ProtoList = ProtoList,

		MainProto = MainProto,

		TypesVersion = TypesVersion,
	}

	return Result
end

const function Load(Source: Module | string | buffer, Env: Store, Config: Settings?)
	if Config ~= nil then
		ValidateSettings(Config)
	end

	const Active = Config or NewSettings()
	const Module = if Type(Source) == "table" then Source :: Module else Deserialize(Source :: string | buffer, Active)
	const ProtoList = Module.ProtoList
	const MainProto = Module.MainProto
	const ClosureCache: { [Instruction]: CachedClosure } = {}

	const CallHooks = Active.CallHooks

	local Alive = true

	const function Close()
		Alive = false
	end

	const function WrapClosure(Proto: Proto, Upvals: { Upvalue }): (...unknown) -> ...unknown
		const function Execute(Debugging: Debugging, Stack: Registers, Varargs: Varargs): ...unknown
			const OpenUpvalues: { [number]: Upvalue } = {}
			const GeneralizedIterators: { [Instruction]: thread } = {}
			const Constants = Proto.Constants
			const DebugOpcodes = Proto.DebugCode
			const Extensions = Active.Extensions
			const Code = Proto.Code
			const BreakHook = CallHooks.BreakHook
			const StepHook = CallHooks.StepHook
			const InterruptHook = CallHooks.InterruptHook

			local Top = -1
			local Pc = 1
			local Inst = Code[1]
			local Op = Inst.Opcode
			local HandlingBreak = false

			while Alive do
				if not HandlingBreak then
					Inst = Code[Pc]
					Op = Inst.Opcode
				end

				HandlingBreak = false

				Debugging.Pc = Pc
				Debugging.Top = Top
				Debugging.Name = Inst.OpName

				Pc += 1

				if StepHook then
					StepHook(Stack, Debugging, Proto, Module, Upvals)
				end

				if Op == 0 then --[[ NOP ]]
					--// Do nothing
				elseif Op == 1 then --[[ BREAK ]]
					if BreakHook then
						const Results = TablePack(BreakHook(Stack, Debugging, Proto, Module, Upvals))

						if Results[1] then
							return TableUnpack(Results, 2, Results.n)
						end
					end

					Pc -= 1
					Op = DebugOpcodes[Pc]
					HandlingBreak = true
				elseif Op == 2 then --[[ LOADNIL ]]
					Stack[Inst.A] = nil
				elseif Op == 3 then --[[ LOADB ]]
					Stack[Inst.A] = Inst.B == 1
					Pc += Inst.C
				elseif Op == 4 then --[[ LOADN ]]
					Stack[Inst.A] = Inst.D
				elseif Op == 5 then --[[ LOADK ]]
					Stack[Inst.A] = Inst.K
				elseif Op == 6 then --[[ MOVE ]]
					Stack[Inst.A] = Stack[Inst.B]
				elseif Op == 7 then --[[ GETGLOBAL ]]
					const Name = Inst.K

					Stack[Inst.A] = Extensions[Name] or Env[Name]

					Pc += 1 --// adjust for aux
				elseif Op == 8 then --[[ SETGLOBAL ]]
					Env[Inst.K] = Stack[Inst.A]

					Pc += 1 --// adjust for aux
				elseif Op == 9 then --[[ GETUPVAL ]]
					const Captured = Upvals[Inst.B + 1]

					Stack[Inst.A] = Captured.Store[Captured.Index]
				elseif Op == 10 then --[[ SETUPVAL ]]
					const Captured = Upvals[Inst.B + 1]

					Captured.Store[Captured.Index] = Stack[Inst.A]
				elseif Op == 11 then --[[ CLOSEUPVALS ]]
					for Index, Captured in OpenUpvalues do
						if Index >= Inst.A then
							CloseUpvalue(Captured)
							OpenUpvalues[Index] = nil
						end
					end
				elseif Op == 12 then --[[ GETIMPORT ]]
					if Active.UseImportConstants and Inst.K ~= nil then
						Stack[Inst.A] = Inst.K
					else
						const Count = Inst.KC
						const Import = Extensions[Inst.K0] or Env[Inst.K0]

						if Count == 1 then
							Stack[Inst.A] = Import
						elseif Count == 2 then
							Stack[Inst.A] = (Import :: Store)[Inst.K1]
						elseif Count == 3 then
							Stack[Inst.A] = ((Import :: Store)[Inst.K1] :: Store)[Inst.K2]
						end
					end

					Pc += 1 --// adjust for aux
				elseif Op == 13 then --[[ GETTABLE ]]
					Stack[Inst.A] = (Stack[Inst.B] :: Store)[Stack[Inst.C]]
				elseif Op == 14 then --[[ SETTABLE ]]
					(Stack[Inst.B] :: Store)[Stack[Inst.C]] = Stack[Inst.A]
				elseif Op == 15 or Op == 83 then --[[ GETTABLEKS / GETUDATAKS ]]
					Stack[Inst.A] = (Stack[Inst.B] :: Store)[Inst.K]

					Pc += 1 --// adjust for aux
				elseif Op == 16 or Op == 84 then --[[ SETTABLEKS / SETUDATAKS ]]
					(Stack[Inst.B] :: Store)[Inst.K] = Stack[Inst.A]

					Pc += 1 --// adjust for aux
				elseif Op == 17 then --[[ GETTABLEN ]]
					Stack[Inst.A] = (Stack[Inst.B] :: Store)[Inst.C + 1]
				elseif Op == 18 then --[[ SETTABLEN ]]
					(Stack[Inst.B] :: Store)[Inst.C + 1] = Stack[Inst.A]
				elseif Op == 19 then --[[ NEWCLOSURE ]]
					const NewProto = ProtoList[Proto.Protos[Inst.D + 1]]
					const Upvalues: { Upvalue } = {}

					Stack[Inst.A] = WrapClosure(NewProto, Upvalues)

					for Index = 1, NewProto.UpvalueCount do
						const Pseudo = Code[Pc]

						Pc += 1

						if Pseudo.A == 0 then --// value
							Upvalues[Index] = NewClosedUpvalue(Stack[Pseudo.B])
						elseif Pseudo.A == 1 then --// reference
							const StackIndex = Pseudo.B
							const Existing = OpenUpvalues[StackIndex]

							if Existing == nil then
								const Opened: Upvalue = {
									Value = nil,
									Index = StackIndex,
									Store = (Stack :: unknown) :: Store,
								}

								OpenUpvalues[StackIndex] = Opened
								Upvalues[Index] = Opened
							else
								Upvalues[Index] = Existing
							end
						elseif Pseudo.A == 2 then --// upvalue
							Upvalues[Index] = Upvals[Pseudo.B + 1]
						end
					end
				elseif Op == 20 or Op == 85 then --[[ NAMECALL / NAMECALLUDATA ]]
					const A = Inst.A
					const Method = Inst.K
					const Target = Stack[Inst.B]
					local UseFallback = true

					Stack[A + 1] = Target

					Pc += 1 --// adjust for aux

					--// Special handling for native namecall behaviour
					if Active.UseNativeNamecall then
						const CallInst = Code[Pc]

						--// Copied from the CALL handler under
						const CallA = CallInst.A
						const CallB = CallInst.B
						const CallC = CallInst.C

						const Params = if CallB == 0 then Top - CallA else CallB - 1
						const Results = TablePack(Active.NamecallHandler(Method :: string, TableUnpack(Stack, CallA + 1, CallA + Params)))

						if Results[1] == true then
							UseFallback = false

							if StepHook then
								StepHook(Stack, Debugging, Proto, Module, Upvals)
							end

							if InterruptHook then
								InterruptHook(Stack, Debugging, Proto, Module, Upvals)
							end

							Pc += if CallInst.Opcode == 87 then 2 else 1 --// Skip CALL and its optional AUX

							Inst = CallInst
							Op = CallInst.Opcode
							Debugging.Pc = Pc
							Debugging.Name = Inst.OpName

							TableRemove(Results, 1)

							local ResultCount = Results.n - 1

							if CallC == 0 then
								Top = CallA + ResultCount - 1
							else
								ResultCount = CallC - 1
							end

							TableMove(Results, 1, ResultCount, CallA, Stack)
						end
					end

					if UseFallback then
						const Found = (Target :: Store)[Method]

						if Found == nil then
							Error(`attempt to call missing method '{Method}' of {Typeof(Target)}`)
						end

						Stack[A] = Found
					end
				elseif Op == 21 or Op == 87 then --[[ CALL / CALLFB ]]
					if Op == 87 then
						Pc += 1 --// adjust for aux
					end

					if InterruptHook then
						InterruptHook(Stack, Debugging, Proto, Module, Upvals)
					end

					const A = Inst.A
					const Params = if Inst.B == 0 then Top - A else Inst.B - 1
					const Func = Stack[A] :: (...unknown) -> ...unknown
					const Results = TablePack(Func(TableUnpack(Stack, A + 1, A + Params)))
					local ResultCount = Results.n

					if Inst.C == 0 then
						Top = A + ResultCount - 1
					else
						ResultCount = Inst.C - 1
					end

					TableMove(Results, 1, ResultCount, A, Stack)
				elseif Op == 22 then --[[ RETURN ]]
					if InterruptHook then
						InterruptHook(Stack, Debugging, Proto, Module, Upvals)
					end

					const A = Inst.A
					const ResultCount = if Inst.B - 1 == LuaMultRet then Top - A + 1 else Inst.B - 1

					return TableUnpack(Stack, A, A + ResultCount - 1)
				elseif Op == 23 then --[[ JUMP ]]
					Pc += Inst.D
				elseif Op == 24 then --[[ JUMPBACK ]]
					if InterruptHook then
						InterruptHook(Stack, Debugging, Proto, Module, Upvals)
					end

					Pc += Inst.D
				elseif Op == 25 then --[[ JUMPIF ]]
					if Stack[Inst.A] then
						Pc += Inst.D
					end
				elseif Op == 26 then --[[ JUMPIFNOT ]]
					if not Stack[Inst.A] then
						Pc += Inst.D
					end
				elseif Op == 27 then --[[ JUMPIFEQ ]]
					if Stack[Inst.A] == Stack[Inst.Aux] then
						Pc += Inst.D
					else
						Pc += 1
					end
				elseif Op == 28 then --[[ JUMPIFLE ]]
					if (Stack[Inst.A] :: number) <= (Stack[Inst.Aux] :: number) then
						Pc += Inst.D
					else
						Pc += 1
					end
				elseif Op == 29 then --[[ JUMPIFLT ]]
					if (Stack[Inst.A] :: number) < (Stack[Inst.Aux] :: number) then
						Pc += Inst.D
					else
						Pc += 1
					end
				elseif Op == 30 then --[[ JUMPIFNOTEQ ]]
					if Stack[Inst.A] == Stack[Inst.Aux] then
						Pc += 1
					else
						Pc += Inst.D
					end
				elseif Op == 31 then --[[ JUMPIFNOTLE ]]
					if (Stack[Inst.A] :: number) <= (Stack[Inst.Aux] :: number) then
						Pc += 1
					else
						Pc += Inst.D
					end
				elseif Op == 32 then --[[ JUMPIFNOTLT ]]
					if (Stack[Inst.A] :: number) < (Stack[Inst.Aux] :: number) then
						Pc += 1
					else
						Pc += Inst.D
					end
				elseif Op == 33 then --[[ ADD ]]
					Stack[Inst.A] = (Stack[Inst.B] :: number) + (Stack[Inst.C] :: number)
				elseif Op == 34 then --[[ SUB ]]
					Stack[Inst.A] = (Stack[Inst.B] :: number) - (Stack[Inst.C] :: number)
				elseif Op == 35 then --[[ MUL ]]
					Stack[Inst.A] = (Stack[Inst.B] :: number) * (Stack[Inst.C] :: number)
				elseif Op == 36 then --[[ DIV ]]
					Stack[Inst.A] = (Stack[Inst.B] :: number) / (Stack[Inst.C] :: number)
				elseif Op == 37 then --[[ MOD ]]
					Stack[Inst.A] = (Stack[Inst.B] :: number) % (Stack[Inst.C] :: number)
				elseif Op == 38 then --[[ POW ]]
					Stack[Inst.A] = (Stack[Inst.B] :: number) ^ (Stack[Inst.C] :: number)
				elseif Op == 39 then --[[ ADDK ]]
					Stack[Inst.A] = (Stack[Inst.B] :: number) + (Inst.K :: number)
				elseif Op == 40 then --[[ SUBK ]]
					Stack[Inst.A] = (Stack[Inst.B] :: number) - (Inst.K :: number)
				elseif Op == 41 then --[[ MULK ]]
					Stack[Inst.A] = (Stack[Inst.B] :: number) * (Inst.K :: number)
				elseif Op == 42 then --[[ DIVK ]]
					Stack[Inst.A] = (Stack[Inst.B] :: number) / (Inst.K :: number)
				elseif Op == 43 then --[[ MODK ]]
					Stack[Inst.A] = (Stack[Inst.B] :: number) % (Inst.K :: number)
				elseif Op == 44 then --[[ POWK ]]
					const Base = Stack[Inst.B]
					const Exponent = Inst.K :: number

					--// pow is slow, so the reference VM specializes ^2, ^0.5 and ^3 for numbers; results differ in the last digits
					if Type(Base) ~= "number" then
						Stack[Inst.A] = (Base :: number) ^ Exponent
					elseif Exponent == 2 then
						Stack[Inst.A] = (Base :: number) * (Base :: number)
					elseif Exponent == 0.5 then
						Stack[Inst.A] = MathSqrt(Base :: number)
					elseif Exponent == 3 then
						Stack[Inst.A] = (Base :: number) * (Base :: number) * (Base :: number)
					else
						Stack[Inst.A] = (Base :: number) ^ Exponent
					end
				elseif Op == 45 then --[[ AND ]]
					const Value = Stack[Inst.B]

					Stack[Inst.A] = if Value then Stack[Inst.C] else Value
				elseif Op == 46 then --[[ OR ]]
					const Value = Stack[Inst.B]

					Stack[Inst.A] = if Value then Value else Stack[Inst.C]
				elseif Op == 47 then --[[ ANDK ]]
					const Value = Stack[Inst.B]

					Stack[Inst.A] = if Value then Inst.K else Value
				elseif Op == 48 then --[[ ORK ]]
					const Value = Stack[Inst.B]

					Stack[Inst.A] = if Value then Value else Inst.K
				elseif Op == 49 then --[[ CONCAT ]]
					const B = Inst.B
					const C = Inst.C
					const Success, Joined = Pcall(TableConcat, (Stack :: unknown) :: { string }, "", B, C)

					if Success then
						Stack[Inst.A] = Joined
					else
						local Result = Stack[C] :: string

						for Index = C - 1, B, -1 do
							local Left = Stack[Index] :: string

							Left ..= Result
							Result = Left
						end

						Stack[Inst.A] = Result
					end
				elseif Op == 50 then --[[ NOT ]]
					Stack[Inst.A] = not Stack[Inst.B]
				elseif Op == 51 then --[[ MINUS ]]
					Stack[Inst.A] = -(Stack[Inst.B] :: number)
				elseif Op == 52 then --[[ LENGTH ]]
					Stack[Inst.A] = #(Stack[Inst.B] :: { unknown })
				elseif Op == 53 then --[[ NEWTABLE ]]
					Stack[Inst.A] = TableCreate(Inst.Aux)

					Pc += 1 --// adjust for aux
				elseif Op == 54 then --[[ DUPTABLE ]]
					const Template = Inst.K :: { number }
					const Serialized: Store = {}

					if Template[1] == -1 then
						for Index = 2, #Template, 2 do
							const ValueIndex = Template[Index + 1]

							Serialized[Constants[Template[Index] + 1]] = if ValueIndex >= 0 then Constants[ValueIndex + 1] else nil
						end
					end

					Stack[Inst.A] = Serialized
				elseif Op == 55 then --[[ SETLIST ]]
					const B = Inst.B
					local Count = Inst.C - 1

					if Count == LuaMultRet then
						Count = Top - B + 1
					end

					TableMove(Stack, B, B + Count - 1, Inst.Aux, Stack[Inst.A] :: { unknown })

					Pc += 1 --// adjust for aux
				elseif Op == 56 then --[[ FORNPREP ]]
					const A = Inst.A
					local Limit = Stack[A]
					local Step = Stack[A + 1]
					local Index = Stack[A + 2]

					if Type(Index) ~= "number" then
						Index = Tonumber(Index)

						if Index == nil then
							Error(`invalid 'for' initial value (number expected, got {Type(Stack[A + 2])})`)
						end

						Stack[A + 2] = Index
					end

					if Type(Limit) ~= "number" then
						Limit = Tonumber(Limit)

						if Limit == nil then
							Error(`invalid 'for' limit (number expected, got {Type(Stack[A])})`)
						end

						Stack[A] = Limit
					end

					if Type(Step) ~= "number" then
						Step = Tonumber(Step)

						if Step == nil then
							Error(`invalid 'for' step (number expected, got {Type(Stack[A + 1])})`)
						end

						Stack[A + 1] = Step
					end

					if (Step :: number) > 0 then
						if not ((Index :: number) <= (Limit :: number)) then
							Pc += Inst.D
						end
					elseif not ((Limit :: number) <= (Index :: number)) then
						Pc += Inst.D
					end
				elseif Op == 57 then --[[ FORNLOOP ]]
					if InterruptHook then
						InterruptHook(Stack, Debugging, Proto, Module, Upvals)
					end

					const A = Inst.A
					const Limit = Stack[A] :: number
					const Step = Stack[A + 1] :: number
					const Index = (Stack[A + 2] :: number) + Step

					Stack[A + 2] = Index

					if Step > 0 then
						if Index <= Limit then
							Pc += Inst.D
						end
					elseif Limit <= Index then
						Pc += Inst.D
					end
				elseif Op == 58 then --[[ FORGLOOP ]]
					if InterruptHook then
						InterruptHook(Stack, Debugging, Proto, Module, Upvals)
					end

					const A = Inst.A
					const ResultCount = Inst.K :: number
					const Iterator = Stack[A]

					Top = A + 6

					if not Active.GeneralizedIteration or Type(Iterator) == "function" then
						const Values = { (Iterator :: (...unknown) -> ...unknown)(Stack[A + 1], Stack[A + 2]) }

						TableMove(Values, 1, ResultCount, A + 3, Stack)

						if Stack[A + 3] ~= nil then
							Stack[A + 2] = Stack[A + 3]
							Pc += Inst.D
						else
							Pc += 1
						end
					else
						const Ok, Values = CoroutineResume(GeneralizedIterators[Inst], Iterator, Stack[A + 1], Stack[A + 2])

						if not Ok then
							Error(Values)
						end

						if Values == GeneralizedTerminator then
							GeneralizedIterators[Inst] = nil
							Pc += 1
						else
							TableMove(Values :: { unknown }, 1, ResultCount, A + 3, Stack)

							Stack[A + 2] = Stack[A + 3]
							Pc += Inst.D
						end
					end
				elseif Op == 59 then --[[ FORGPREP_INEXT ]]
					if Type(Stack[Inst.A]) ~= "function" then
						Error(`attempt to iterate over a {Type(Stack[Inst.A])} value`) -- FORGPREP_INEXT encountered non-function value
					end

					Pc += Inst.D
				elseif Op == 60 then --[[ FASTCALL3 ]]
					--[[ Skipped ]]
					Pc += 1 --// adjust for aux
				elseif Op == 61 then --[[ FORGPREP_NEXT ]]
					if Type(Stack[Inst.A]) ~= "function" then
						Error(`attempt to iterate over a {Type(Stack[Inst.A])} value`) -- FORGPREP_NEXT encountered non-function value
					end

					Pc += Inst.D
				elseif Op == 63 then --[[ GETVARARGS ]]
					const A = Inst.A
					local Count = Inst.B - 1

					if Count == LuaMultRet then
						Count = Varargs.Len
						Top = A + Count - 1
					end

					TableMove(Varargs.List, 1, Count, A, Stack)
				elseif Op == 64 then --[[ DUPCLOSURE ]]
					const A = Inst.A
					const NewProto = ProtoList[(Inst.K :: number) + 1]
					const UpvalueCount = NewProto.UpvalueCount
					const Cached = if Active.ReuseClosures then ClosureCache[Inst] else nil
					local CanReuse = Cached ~= nil

					if Cached then
						Stack[A] = Cached.Closure

						for Index = 1, UpvalueCount do
							const Pseudo = Code[Pc + Index - 1]
							const Previous = Cached.Upvalues[Index]

							if Pseudo.A == 0 then --// value capture
								if not Rawequal(Previous.Store[Previous.Index], Stack[Pseudo.B]) then
									CanReuse = false

									break
								end
							elseif Pseudo.A == 2 then --// upvalue capture
								if not Rawequal(Previous, Upvals[Pseudo.B + 1]) then
									CanReuse = false

									break
								end
							else
								CanReuse = false

								break
							end
						end
					end

					if CanReuse then
						Pc += UpvalueCount
					else
						const Upvalues: { Upvalue } = {}
						const Closure = WrapClosure(NewProto, Upvalues)

						Stack[A] = Closure

						for Index = 1, UpvalueCount do
							const Pseudo = Code[Pc]

							Pc += 1

							if Pseudo.A == 0 then --// value
								Upvalues[Index] = NewClosedUpvalue(Stack[Pseudo.B])
							elseif Pseudo.A == 2 then --// upvalue
								Upvalues[Index] = Upvals[Pseudo.B + 1]
							end --// references dont get handled by DUPCLOSURE
						end

						if Active.ReuseClosures and Cached == nil then
							ClosureCache[Inst] = { Closure = Closure, Upvalues = Upvalues }
						end
					end
				elseif Op == 65 then --[[ PREPVARARGS ]]
					--[[ Handled by wrapper ]]
				elseif Op == 66 then --[[ LOADKX ]]
					Stack[Inst.A] = Inst.K

					Pc += 1 --// adjust for aux
				elseif Op == 67 then --[[ JUMPX ]]
					if InterruptHook then
						InterruptHook(Stack, Debugging, Proto, Module, Upvals)
					end

					Pc += Inst.E
				elseif Op == 68 then --[[ FASTCALL ]]
					--[[ Skipped ]]
				elseif Op == 69 then --[[ COVERAGE ]]
					if Inst.E < 0x7FFFFF then
						Inst.E += 1
					end
				elseif Op == 70 then --[[ CAPTURE ]]
					--[[ Handled by CLOSURE ]]
					Error("encountered unhandled CAPTURE")
				elseif Op == 71 then --[[ SUBRK ]]
					Stack[Inst.A] = (Inst.K :: number) - (Stack[Inst.C] :: number)
				elseif Op == 72 then --[[ DIVRK ]]
					Stack[Inst.A] = (Inst.K :: number) / (Stack[Inst.C] :: number)
				elseif Op == 73 then --[[ FASTCALL1 ]]
					--[[ Skipped ]]
				elseif Op == 74 then --[[ FASTCALL2 ]]
					--[[ Skipped ]]
					Pc += 1 --// adjust for aux
				elseif Op == 75 then --[[ FASTCALL2K ]]
					--[[ Skipped ]]
					Pc += 1 --// adjust for aux
				elseif Op == 76 then --[[ FORGPREP ]]
					const Iterator = Stack[Inst.A]

					if Active.GeneralizedIteration and Type(Iterator) ~= "function" then
						const LoopInstruction = Code[Pc + Inst.D]

						if GeneralizedIterators[LoopInstruction] == nil then
							GeneralizedIterators[LoopInstruction] = CoroutineCreate(GenerateIterator)
						end
					end

					Pc += Inst.D
				elseif Op == 77 then --[[ JUMPXEQKNIL ]]
					if (Stack[Inst.A] == nil) ~= Inst.KN then
						Pc += Inst.D
					else
						Pc += 1
					end
				elseif Op == 78 then --[[ JUMPXEQKB ]]
					const Value = Stack[Inst.A]

					if (Type(Value) == "boolean" and Value == Inst.K) ~= Inst.KN then
						Pc += Inst.D
					else
						Pc += 1
					end
				elseif Op == 79 or Op == 80 then --[[ JUMPXEQKN / JUMPXEQKS ]]
					if (Stack[Inst.A] == Inst.K) ~= Inst.KN then
						Pc += Inst.D
					else
						Pc += 1
					end
				elseif Op == 81 then --[[ IDIV ]]
					Stack[Inst.A] = (Stack[Inst.B] :: number) // (Stack[Inst.C] :: number)
				elseif Op == 82 then --[[ IDIVK ]]
					Stack[Inst.A] = (Stack[Inst.B] :: number) // (Inst.K :: number)
				elseif Op == 86 then --[[ NEWCLASSMEMBER ]]
					(Stack[Inst.A] :: Store)[Inst.K] = Stack[Inst.C]

					Pc += 1 --// adjust for aux
				elseif Op == 88 then --[[ CMPPROTO ]]
					--// VM function IDs are unavailable to Fiu; take the guarded fallback.
					Pc += Inst.D --// AUX plus mismatch jump
				elseif Op == 89 then --[[ FASTPCALL ]]
					--// Execute the fallback instructions and CALL normally.
				else
					Error(`Unsupported Opcode: {Inst.OpName} op: {Op}`)
				end
			end

			for Index, Captured in OpenUpvalues do
				CloseUpvalue(Captured)
				OpenUpvalues[Index] = nil
			end

			for Key, Iterator in GeneralizedIterators do
				CoroutineClose(Iterator)
				GeneralizedIterators[Key] = nil
			end
		end

		if not Active.ErrorHandling then
			const function Direct(...: unknown): ...unknown
				const Stack, Varargs = CreateFrame(Proto, ...)

				return Execute({ Pc = 0, Top = -1, Name = "NONE" }, Stack, Varargs)
			end

			return Direct
		end

		const function Wrapped(...: unknown): ...unknown
			const Stack, Varargs = CreateFrame(Proto, ...)
			const Debugging: Debugging = { Pc = 0, Top = -1, Name = "NONE" }
			const Result = TablePack(Pcall(Execute, Debugging, Stack, Varargs))

			if Result[1] then
				return TableUnpack(Result, 2, Result.n)
			end

			local Message = Result[2]

			const PanicHook = CallHooks.PanicHook

			if PanicHook then
				PanicHook(Message, Stack, Debugging, Proto, Module, Upvals)
			end

			if Type(Message) ~= "string" then
				if Active.AllowProxyErrors then
					Error(Message, 0)
				else
					Message = Type(Message)
				end
			end

			if Proto.LineInfoEnabled then
				Error(`Fiu VM Error \{ Name: {Proto.DebugName} Line: {Proto.InstructionLineInfo[Debugging.Pc]} PC: {Debugging.Pc} Opcode: {Debugging.Name} \}: {Message}`, 0)
			end

			return Error(`Fiu VM Error \{ Name: {Proto.DebugName} PC: {Debugging.Pc} Opcode: {Debugging.Name} \}: {Message}`, 0)
		end

		return Wrapped
	end

	return WrapClosure(MainProto, {}), Close
end

const function GetCoverage(Module: Module, ProtoId: number?, Callback: (string, number, number, { [number]: number }, number) -> ())
	Assert(Type(Module) == "table", "Module must be a table")
	Assert(Type(ProtoId) == "number" or Type(ProtoId) == "nil", "ProtoId must be a number or nil")
	Assert(Type(Callback) == "function", "Callback must be a function")

	CollectCoverage(Module, ProtoId, 0, Callback, GetMaxLine(Module))
end

return {
	NewSettings = NewSettings,
	ValidateSettings = ValidateSettings,
	Deserialize = Deserialize,
	Load = Load,
	GetCoverage = GetCoverage,
}
