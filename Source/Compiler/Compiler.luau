--!strict
--!optimize 2
--!native

--[[
	Turns a parse result into bytecode: resolves options, runs the analysis passes, and compiles every
	function's expressions and statements.

	Invariants
		Throws upstream's first compile error as `(line,column): CompileError: message`, one-based.

	Owned State
		One compilation at a time: analysis maps, per-function register, local and jump state. `CompileOrThrow`
		resets all of it, so a failed compilation leaves nothing behind.

	Design Notes
		Ports upstream's `Compiler` struct with every `Luau*` flag on. Debug remarks and coverage are left out.
		The `userDefinedClasses` option compiles as upstream does with `DebugLuauUserDefinedClasses`.
		An l-value travels as five values (kind, register, index, name, location) instead of a struct.
		Nodes, lists and locals are ids into the flat tree, see `Syntax`; 0 is none.
		Statement and function compilers, and the functions that close a recursion cycle, live on `Compiler`: a chunk
		holds at most 200 locals.
		L-value kinds: Local 0, Upvalue 1, Global 2, IndexName 3, IndexNumber 4, IndexExpr 5, PrivateField 6.
		Return kinds: None 0, Expression 1, Parameter 2, Local 3, Unknown 4.
		A function that reaches a private class field captures its enclosing classes as its first upvalues, which
		are 0 in its upvalue list.
]]

const Builder = require("./BytecodeBuilder")
const Builtins = require("./Builtins")
const ClassScopes = require("./ClassScopes")
const ConstantFolding = require("./ConstantFolding")
const Constants = require("./Constants")
const CostModel = require("./CostModel")
const Syntax = require("../Ast/Syntax")
const TableMutations = require("./TableMutations")
const TableShape = require("./TableShape")
const Types = require("./Types")
const ValueTracking = require("./ValueTracking")
const Visit = require("../Ast/Visit")

const DefaultAllocPc = -1
const InvalidReg = 255
const MaxRegisterCount = 255
const MaxUpvalueCount = 200
const MaxLocalCount = 200
const MaxInstructionCount = 1000000000
const MaxTableShapeLength = 32

const ConstantLimitMessage = "Exceeded constant limit; simplify the code to compile"
const JumpLimitMessage = "Exceeded jump distance limit; simplify the code to compile"

--// values of `LuauOpcode`
const LopLoadNil = 2
const LopLoadB = 3
const LopLoadN = 4
const LopLoadK = 5
const LopMove = 6
const LopGetGlobal = 7
const LopSetGlobal = 8
const LopGetUpval = 9
const LopSetUpval = 10
const LopCloseUpvals = 11
const LopGetImport = 12
const LopGetTable = 13
const LopSetTable = 14
const LopGetTableKS = 15
const LopSetTableKS = 16
const LopGetTableN = 17
const LopSetTableN = 18
const LopNewClosure = 19
const LopNamecall = 20
const LopCall = 21
const LopReturn = 22
const LopJump = 23
const LopJumpBack = 24
const LopJumpIf = 25
const LopJumpIfNot = 26
const LopJumpIfEq = 27
const LopJumpIfLe = 28
const LopJumpIfLt = 29
const LopJumpIfNotEq = 30
const LopJumpIfNotLe = 31
const LopJumpIfNotLt = 32
const LopAdd = 33
const LopAddK = 39
const LopAnd = 45
const LopOr = 46
const LopAndK = 47
const LopOrK = 48
const LopConcat = 49
const LopNot = 50
const LopNewTable = 53
const LopDupTable = 54
const LopSetList = 55
const LopForNPrep = 56
const LopForNLoop = 57
const LopForGLoop = 58
const LopForGPrepINext = 59
const LopFastCall3 = 60
const LopForGPrepNext = 61
const LopGetVarargs = 63
const LopDupClosure = 64
const LopPrepVarargs = 65
const LopLoadKX = 66
const LopFastCall = 68
const LopCapture = 70
const LopSubRK = 71
const LopDivRK = 72
const LopFastCall1 = 73
const LopFastCall2 = 74
const LopFastCall2K = 75
const LopForGPrep = 76
const LopJumpXEqKNil = 77
const LopJumpXEqKB = 78
const LopJumpXEqKN = 79
const LopJumpXEqKS = 80
const LopIDiv = 81
const LopIDivK = 82
const LopNewClassMember = 86
const LopCallFB = 87
const LopFastPCall = 89
const LopNewClass = 90
const LopConstruct = 91
const LopFinConstruct = 92
const LopGetPrivateField = 93
const LopSetPrivateField = 94

--// values of `LuauProtoFlag`
const ProtoNativeModule = 1
const ProtoNativeCold = 2
const ProtoNativeFunction = 4
const ProtoInlinable = 8
const ProtoUsesExport = 16

--// values of `LuauBytecodeType`
const TypeNumber = 2
const TypeTable = 4
const TypeVector = 8
const TypeAny = 15

--// values of `LuauCaptureType`
const CaptureVal = 0
const CaptureRef = 1
const CaptureUpval = 2

--// values of `LuauClassMemberVisibility`
const ClassMemberPublic = 0
const ClassMemberPrivate = 1

--// values of `LuauBuiltinFunction` and `BuiltinInfo::Flags`
const BuiltinBit32Extract = 34
const BuiltinSelectVararg = 57
const BuiltinBit32ExtractK = 59
const BuiltinNoneSafe = 1

--// constant kinds, global states and table constant kinds, see `Constants`, `ValueTracking`, `ConstantFolding`
const ConstantUnknown = 0
const ConstantNil = 1
const ConstantBoolean = 2
const ConstantNumber = 3
const ConstantVectorf = 4
const ConstantVectord = 5
const ConstantString = 6
const GlobalDefault = 0
const GlobalMutable = 1
const GlobalWritten = 2
const TableConstantKind = 0

--// syntax operators and table item kinds, see `Syntax`
const UnaryNot = 0
const BinaryAdd = 0
const BinarySub = 1
const BinaryMul = 2
const BinaryDiv = 3
const BinaryFloorDiv = 4
const BinaryPow = 6
const BinaryConcat = 7
const BinaryCompareNe = 8
const BinaryCompareEq = 9
const BinaryCompareLt = 10
const BinaryCompareGt = 12
const BinaryCompareGe = 13
const BinaryAnd = 14
const ItemList = 0
const ItemRecord = 1

--// node kinds, see `Syntax`
const ExprGroup = 1
const ExprConstantNil = 2
const ExprConstantBool = 3
const ExprConstantNumber = 4
const ExprConstantString = 5
const ExprLocal = 6
const ExprGlobal = 7
const ExprVarargs = 8
const ExprCall = 9
const ExprMethodCall = 10
const ExprIndexName = 11
const ExprIndexExpr = 12
const ExprFunction = 13
const ExprTable = 14
const ExprTypeAssertion = 15
const ExprIfElse = 16
const ExprInterpString = 17
const ExprInstantiate = 18
const FirstUnary = 19
const FirstBinary = 22
const StatBlock = 38
const StatIf = 39
const StatWhile = 40
const StatRepeat = 41
const StatBreak = 42
const StatContinue = 43
const StatReturn = 44
const StatExpr = 45
const StatLocal = 46
const StatFor = 47
const StatForIn = 48
const StatAssign = 49
const StatFunction = 50
const StatLocalFunction = 51
const StatTypeAlias = 52
const FirstCompound = 54
const TypeReference = 62
const StatClass = 76
const ExprUnaryNot = FirstUnary + UnaryNot
const ExprBinaryConcat = FirstBinary + BinaryConcat
const ExprBinaryAnd = FirstBinary + BinaryAnd

--// class declaration modifiers, see `Syntax`
const DeclareNone = 0
const DeclareExport = 3

const LValueLocal = 0
const LValueUpvalue = 1
const LValueGlobal = 2
const LValueIndexName = 3
const LValueIndexNumber = 4
const LValueIndexExpr = 5
const LValuePrivateField = 6

const ReturnNone = 0
const ReturnExpression = 1
const ReturnParameter = 2
const ReturnLocal = 3
const ReturnUnknown = 4

const LoopJumpBreak = 0
const LoopJumpContinue = 1

--// `FInt::LuauCompileInline*` and `FInt::LuauCompileLoopUnroll*` at their defaults
const InlineThreshold = 25
const InlineThresholdMaxBoost = 300
const InlineDepth = 5
const LoopUnrollThreshold = 25
const LoopUnrollThresholdMaxBoost = 300

-- from Compiler.h:CompileOptions
export type Options = {
	optimizationLevel: number?,
	debugLevel: number?,
	typeInfoLevel: number?,
	vectorLib: string?,
	vectorCtor: string?,
	vectorType: string?,
	--// upstream's `DebugLuauUserDefinedClasses`
	userDefinedClasses: boolean?,
}

type Constant = Constants.Constant

-- from Compiler.cpp:Function
type FunctionInfo = {
	id: number,
	--// local ids
	upvals: { number },
	costModel: buffer?,
	stackSize: number,
	canInline: boolean,
	returnsOne: boolean,
	returnKind: number,
	--// local id, 0 for none
	returnLocal: number,
	returnLocalCaptured: boolean,
}

--// `continueUsed` is the first `continue` statement compiled in the loop, 0 for none
-- from Compiler.cpp:Loop
type Loop = { localOffset: number, localOffsetContinue: number, continueUsed: number }

--// `func` is the inlined function's node, `resultLocal` a local id or 0
-- from Compiler.cpp:InlineFrame
type InlineFrame = {
	func: number,
	localOffset: number,
	target: number,
	targetCount: number,
	resultLocal: number,
	returnJumps: { number },
}

-- from Compiler.cpp:FreeLocal
type FreeLocal = { reg: number, debugpc: number, allocpc: number, astLocal: number, isArgument: boolean }

--// `init` is a node id, 0 for none
-- from Compiler.cpp:InlineArg
type InlineArg = { localVar: number, reg: number, value: Constant?, allocpc: number, init: number }

--// the functions that call each other in cycles
type Mutual = {
	CompileExpr: (Id: number, Target: number, TargetTemp: boolean) -> (),
	CompileExprCall: (Id: number, Target: number, TargetCount: number, TargetTop: boolean, MultRet: boolean) -> (),
	CompileStat: (Id: number) -> (),
	CompileInlineReturn: (Stat: number) -> (),
	CompileUnrolledFor: (Stat: number, TripCount: number, From: number, Step: number) -> (),
	TryCompileUnrolledFor: (Stat: number) -> boolean,
	IsStatBreak: (Id: number) -> boolean,
	ExtractStatContinue: (Block: number) -> number,
	CompileStatIfLocal: (Stat: number) -> (),
	CompileStatIf: (Stat: number) -> (),
	CompileStatWhileLocal: (Stat: number) -> (),
	CompileStatWhile: (Stat: number) -> (),
	ValidateContinueUntil: (Continue: number, Condition: number, Body: number, Start: number) -> (),
	CompileStatRepeat: (Stat: number) -> (),
	CompileStatReturn: (Stat: number) -> (),
	AreLocalsRedundant: (Vars: number, Values: number) -> boolean,
	CompileStatLocal: (Stat: number) -> (),
	CompileStatFor: (Stat: number) -> (),
	CompileStatForIn: (Stat: number) -> (),
	ResolveAssignConflicts: (Stat: number, Kinds: { number }, Regs: { number }, Indices: { number }, Values: number) -> { number },
	CompileStatAssign: (Stat: number) -> (),
	CompileStatCompoundAssign: (Stat: number) -> (),
	CompileStatFunction: (Stat: number) -> (),
	CompileStatLocalFunction: (Stat: number) -> (),
	CompileExportTable: () -> (),
	CompileFunction: (Func: number, InitialFlags: number) -> (number, number),
	ComputePrivateFieldInfo: (Name: string, Location: vector) -> (number, number),
	CompilePrivateFieldAccess: (Expr: number, Target: number, Source: number, Namecall: boolean) -> (),
	CompileClassObject: (Stat: number, Dest: number) -> (),
	CompileClassDeclaration: (Stat: number) -> (),
}

local OptimizationLevel = 1
local DebugLevel = 1
local TypeInfoLevel = 0
local LineStarts: { number } = {}

--// the tree being compiled and its arrays
local Tree = {} :: Syntax.Tree
local Nodes: { vector } = {}
local Locations: { vector } = {}
local Lists: { number } = {}
local Strings: { string } = {}
local Records: { Syntax.FunctionRecord } = {}
local LocalNames: { string } = {}
local LocalExported: { boolean } = {}

--// by function node id
local Functions: { [number]: FunctionInfo } = {}
--// upstream's `Compiler::Local`, one array per field by local id; the export table local follows the tree's locals
local LocalRegs: { number } = {}
local LocalAllocated: { boolean } = {}
local LocalCaptured: { boolean } = {}
local LocalReused: { boolean } = {}
local LocalDebugPcs: { number } = {}
local LocalAllocPcs: { number } = {}
local Globals: { [string]: number } = {}
local Variables = ValueTracking.CreateVariables(0)
--// the arrays of `Variables`
local Tracked: { boolean } = {}
local Inits: { number } = {}
local Owners: { number } = {}
local LastUses: { number } = {}
local Written: { boolean } = {}
local ConstantLocals: { boolean } = {}
local NonLexicalUse: { boolean } = {}
--// keyed by node id, or local id for `Locstants`, `TableConstants` and `LocalTypes`
local ExprConstants: { [number]: Constant } = {}
local Locstants: { [number]: Constant } = {}
local TableConstants: { [number]: number } = {}
local TableShapes: { [number]: TableShape.Shape } = {}
local BuiltinCalls: { [number]: number } = {}
local FunctionTypes: { [number]: string } = {}
local LocalTypes: { [number]: number } = {}
local ExprTypes: { [number]: number } = {}
local BuiltinsFold: { [number]: number }? = nil
local BuiltinsFoldLibraryK = false
local VectorLib: string? = nil
local VectorCtor: string? = nil

--// the undo logs of speculative constant folding, see `ConstantFolding.UndoChanges`
local ExprChanges: { ConstantFolding.Change<number> } = {}
local LocalChanges: { ConstantFolding.Change<number> } = {}
local InlineBuiltinsBackup: { [number]: number } = {}

local RegTop = 0
local StackSize = 0
local ArgCount = 0
local HasLoops = false
local HasMultiRet = false
local HasRequire = false
--// the depth of the function being compiled, -1 between functions
local CurrentDepth = -1
local BlockDepth = 0
local GetfenvUsed = false
local SetfenvUsed = false

local LocalStack: { number } = {}
--// per `LocalStack` entry, the offset a statement must start after for `PopStatLocals` to release the local;
--// huge when it never can. Statements are many and most release nothing.
local LocalReleaseOffsets: { number } = {}
local LocalStackSize = 0
local ActiveLocals = 0
const RegCaptured = buffer.create(256)
const LocalUses = buffer.create(256)

local Upvals: { number } = {}
local LoopJumpTypes: { number } = {}
local LoopJumpLabels: { number } = {}
local LoopJumpCount = 0
local Loops: { Loop } = {}
local InlineFrames: { InlineFrame } = {}
local FreeLocalRegs: { FreeLocal } = {}

--// scratch for `CompileExprFunction`, which is not reentrant
const CaptureTypes: { number } = {}
const CaptureData: { number } = {}
local CaptureCount = 0

--// scratch for `ResolveAssignConflicts`
const AssignedRegs = buffer.create(256)
const ConflictRegs = buffer.create(256)

--// state of the visitors, each used by one function at a time; local ids are 0 for none
local UndefinedCandidates: { [number]: boolean } = {}
local UndefinedLocal = 0
--// the argument list of the function `ReturnVisitor` looks at
local ReturnArgs = 1
local ReturnsOne = true
local ReturnKindFound = ReturnNone
local ReturnLocalFound = 0
local RegisterUseTarget = 0
local RegisterUsed = false

--// walkers over the current tree, created by `CompileOrThrow`
local WalkRegisterUse: (Id: number) -> ()
local WalkUndefinedLocal: (Id: number) -> ()
local WalkAssignConflicts: (Id: number) -> ()
local WalkReturns: (Id: number) -> ()

--// a local id past the tree's locals; upstream's `Exports::exportTableLocal`, named "__EXP"
local ExportTableLocal = 0
local ExportedFunctions: { [number]: boolean } = {}
local ExportedVariables: { number } = {}
local ExportedTableCid = -1
local HasExports = false
local HasTypeExports = false
local HasModuleReturn = false

--// one table, since the chunk's locals are at their limit
-- from Compiler.cpp:Compiler
const ClassState = {
	--// upstream's `DebugLuauUserDefinedClasses`
	userDefinedClasses = false,
	--// by function node id: the class records around a function that reaches private fields, outermost first
	enclosingClasses = {} :: { [number]: { number } },
	--// by class record: the aux bits of each private member, see `ClassScopes`
	classPrivateFieldOffsets = {} :: { [number]: { [string]: number } },
	--// `enclosingClasses` of the function being compiled, or of the function inlined there
	currClasses = nil :: { number }?,
	--// exported class locals in declaration order, and their registers
	exportedClasses = {} :: { number },
	exportedClassRegs = {} :: { [number]: number },
}

const Compiler: Mutual = {} :: Mutual

-- from Compiler.cpp:CompileError::raise
const function RaiseAt(Location: vector, Message: string): never
	return Syntax.Raise("CompileError", LineStarts, Location.x, Location.z, Message)
end

--// the export table local has no entry in the tree
const function GetLocalName(Local: number): string
	return if Local == ExportTableLocal then "__EXP" else LocalNames[Local]
end

-- from Compiler.cpp:setDebugLine
const function SetDebugLine(Location: vector)
	if DebugLevel >= 1 then
		Builder.SetDebugLine(Location.z + 1)
	end
end

-- from Compiler.cpp:setDebugLineEnd
const function SetDebugLineEnd(Location: vector)
	if DebugLevel >= 1 then
		const Line = Location.z
		const NextStart = LineStarts[Line + 2]

		--// most nodes end on their first line, which needs no search
		if NextStart == nil or Location.y < NextStart then
			Builder.SetDebugLine(Line + 1)
		else
			Builder.SetDebugLine(Syntax.GetLine(LineStarts, Location.y) + 1)
		end
	end
end

-- from Compiler.cpp:allocReg
const function AllocReg(Node: number, Count: number): number
	const Top = RegTop

	if Top + Count > MaxRegisterCount then
		RaiseAt(Locations[Node], `Out of registers when trying to allocate {Count} registers: exceeded limit {MaxRegisterCount}`)
	end

	RegTop = Top + Count

	if RegTop > StackSize then
		StackSize = RegTop
	end

	return Top
end

-- from Compiler.cpp:getLocalReg
const function GetLocalReg(Local: number): number
	return if LocalAllocated[Local] then LocalRegs[Local] else -1
end

--// the `ExprLocal` node, 0 for none
-- from Compiler.cpp:getExprLocal
const function GetExprLocal(Id: number): number
	local Current = Id

	while true do
		const Data = Nodes[Current]
		const Kind = Data.x

		if Kind == ExprLocal then
			return Current
		elseif Kind == ExprGroup or Kind == ExprTypeAssertion then
			Current = Data.y
		else
			return 0
		end
	end
end

-- from Compiler.cpp:getExprLocalReg
const function GetExprLocalReg(Id: number): number
	const Expr = GetExprLocal(Id)

	if Expr == 0 then
		return -1
	end

	return GetLocalReg(Nodes[Expr].y)
end

-- from Compiler.cpp:getUpval
const function GetUpval(Local: number): number
	const Count = #Upvals

	for Index = 1, Count do
		if Upvals[Index] == Local then
			return Index - 1
		end
	end

	if Count >= MaxUpvalueCount then
		const Location = if Local == ExportTableLocal then vector.zero else Tree.localLocations[Local]

		RaiseAt(Location, `Out of upvalue registers when trying to allocate {GetLocalName(Local)}: exceeded limit {MaxUpvalueCount}`)
	end

	if Written[Local] then
		LocalCaptured[Local] = true

		if LocalAllocated[Local] then
			buffer.writeu8(RegCaptured, LocalRegs[Local], 1)
		end
	end

	Upvals[Count + 1] = Local

	return Count
end

-- from Compiler.cpp:atTopLevel
const function AtTopLevel(): boolean
	return CurrentDepth == 0 and BlockDepth == 0 and #Loops == 0
end

-- from Compiler.cpp:checkExportedLocal
const function CheckExportedLocal(Local: number, Location: vector)
	if LocalExported[Local] and not AtTopLevel() then
		RaiseAt(Location, "'export' may only be applied to top-level statements")
	end
end

-- from Compiler.cpp:pushLocal
const function PushLocal(Local: number, Reg: number, AllocPc: number)
	if ActiveLocals >= MaxLocalCount then
		const Location = if Local == ExportTableLocal then vector.zero else Tree.localLocations[Local]

		RaiseAt(Location, `Out of local registers when trying to allocate {GetLocalName(Local)}: exceeded limit {MaxLocalCount}`)
	end

	LocalStackSize += 1
	LocalStack[LocalStackSize] = Local
	ActiveLocals += 1

	local ReleaseOffset = math.huge

	if Tracked[Local] and Owners[Local] ~= 0 and not NonLexicalUse[Local] then
		const LastUsed = LastUses[Local]

		ReleaseOffset = if LastUsed ~= 0 then Locations[LastUsed].y else -1
	end

	LocalReleaseOffsets[LocalStackSize] = ReleaseOffset

	const DebugPc = Builder.GetDebugPc()

	LocalRegs[Local] = Reg
	LocalAllocated[Local] = true
	LocalDebugPcs[Local] = DebugPc
	LocalAllocPcs[Local] = if AllocPc == DefaultAllocPc then DebugPc else AllocPc

	buffer.writeu8(RegCaptured, Reg, if LocalCaptured[Local] then 1 else 0)
	buffer.writeu8(LocalUses, Reg, buffer.readu8(LocalUses, Reg) + 1)
end

-- from Compiler.cpp:ensureExportTable
const function EnsureExportTable(Node: number)
	HasExports = true

	--// only this pushes the export table local, at the main function's top level, and it stays allocated there
	if LocalAllocated[ExportTableLocal] then
		return
	end

	const TableReg = AllocReg(Node, 1)

	if ExportedTableCid ~= -1 and ExportedTableCid < 32768 then
		Builder.EmitAD(LopDupTable, TableReg, ExportedTableCid)
	else
		Builder.EmitABC(LopNewTable, TableReg, 0, 0)
		Builder.EmitAux(0)
	end

	PushLocal(ExportTableLocal, TableReg, DefaultAllocPc)
end

-- from Compiler.cpp:getExportTableReg
const function GetExportTableReg(Node: number): number
	const Found = GetLocalReg(ExportTableLocal)

	if Found >= 0 then
		return Found
	end

	const Upval = GetUpval(ExportTableLocal)
	const Reg = AllocReg(Node, 1)

	Builder.EmitABC(LopGetUpval, Reg, Upval, 0)

	return Reg
end

--// every exported function is also an exported variable
-- from Compiler.cpp:Exports::isEmpty
const function IsExportsEmpty(): boolean
	return not HasExports and #ExportedVariables == 0
end

-- from ConstantFolding.h:Constant::isTruthful
const function IsTruthful(Value: Constant): boolean
	return Value.kind ~= ConstantNil and not (Value.kind == ConstantBoolean and Value.value == false)
end

-- from Compiler.cpp:isConstant
const function IsConstant(Id: number): boolean
	const Found = ExprConstants[Id]

	return Found ~= nil and Found.kind ~= ConstantUnknown
end

-- from Compiler.cpp:isConstantVector
const function IsConstantVector(Id: number): boolean
	const Found = ExprConstants[Id]

	return Found ~= nil and (Found.kind == ConstantVectorf or Found.kind == ConstantVectord)
end

-- from Compiler.cpp:emitLoadK
const function EmitLoadK(Target: number, Cid: number)
	if Cid < 32768 then
		Builder.EmitAD(LopLoadK, Target, Cid)
	else
		Builder.EmitAD(LopLoadKX, Target, 0)
		Builder.EmitAux(Cid)
	end
end

--// adds the constant to the pool; -1 when the pool is full or the constant has no pool entry
-- from Compiler.cpp:getConstantIndex
const function AddConstant(Value: Constant): number
	const Kind = Value.kind

	if Kind == ConstantNil then
		return Builder.AddConstantNil()
	elseif Kind == ConstantBoolean then
		return Builder.AddConstantBoolean(Value.value :: boolean)
	elseif Kind == ConstantNumber then
		return Builder.AddConstantNumber(Value.value :: number)
	elseif Kind == ConstantVectorf then
		return Builder.AddConstantVector(Value.value :: vector, Value.w :: number)
	elseif Kind == ConstantString then
		return Builder.AddConstantString(Value.value :: string)
	end

	return -1
end

-- from Compiler.cpp:getConstantIndex
const function GetConstantIndex(Id: number): number
	const Found = ExprConstants[Id]

	if Found == nil or Found.kind == ConstantUnknown then
		return -1
	end

	const Cid = AddConstant(Found)

	if Cid < 0 then
		RaiseAt(Locations[Id], ConstantLimitMessage)
	end

	return Cid
end

-- from Compiler.cpp:getConstantNumber
const function GetConstantNumber(Id: number): number
	const Found = ExprConstants[Id]

	if Found and Found.kind == ConstantNumber then
		const Cid = Builder.AddConstantNumber(Found.value :: number)

		if Cid < 0 then
			RaiseAt(Locations[Id], ConstantLimitMessage)
		end

		return Cid
	end

	return -1
end

-- from Compiler.cpp:buildExportTableShape
const function BuildExportTableShape()
	if #ExportedVariables >= MaxTableShapeLength then
		return
	end

	const Keys: { number } = {}
	const Values: { number } = {}
	local HasConstants = false

	for _, ExportedLocal in ExportedVariables do
		if not Tracked[ExportedLocal] then
			RaiseAt(Tree.localLocations[ExportedLocal], "Local does not have corresponding variable")
		end

		const KeyCid = Builder.AddConstantString(LocalNames[ExportedLocal])

		if KeyCid < 0 then
			return
		end

		local ValueCid = -1

		if ConstantLocals[ExportedLocal] and not Written[ExportedLocal] then
			const Init = Inits[ExportedLocal]

			ValueCid = if Init ~= 0 then GetConstantIndex(Init) else -1

			if ValueCid < 0 then
				return
			end

			HasConstants = true
		end

		table.insert(Keys, KeyCid)
		table.insert(Values, ValueCid)
	end

	if #Keys > 0 then
		ExportedTableCid = Builder.AddConstantTable({ keys = Keys, constants = Values, hasConstants = HasConstants })
	end
end

-- from Compiler.cpp:alwaysTerminates
const function AlwaysTerminates(Id: number): boolean
	return Constants.AlwaysTerminates(Tree, ExprConstants, Id)
end

-- from Compiler.cpp:recordLocalDebugInfo
const function RecordLocalDebugInfo(AstLocal: number, Reg: number, DebugPc: number, AllocPc: number, IsArgument: boolean, EndPc: number)
	if DebugLevel >= 2 then
		Builder.PushDebugLocal(GetLocalName(AstLocal), Reg, DebugPc, EndPc)
	end

	if TypeInfoLevel >= 1 and not IsArgument then
		Builder.PushLocalTypeInfo(LocalTypes[AstLocal] or TypeAny, Reg, AllocPc, EndPc)
	end
end

-- from Compiler.cpp:releaseLocal
const function ReleaseLocal(Local: number): boolean
	const Reg = LocalRegs[Local]
	const Uses = buffer.readu8(LocalUses, Reg) - 1

	LocalAllocated[Local] = false
	ActiveLocals -= 1

	buffer.writeu8(RegCaptured, Reg, 0)
	buffer.writeu8(LocalUses, Reg, Uses)

	return Uses == 0
end

--// first index of `FreeLocalRegs` whose register is not below `Reg`
-- from Compiler.cpp:popLocals
const function LowerBoundFreeLocal(Reg: number): number
	local Low = 1
	local High = #FreeLocalRegs + 1

	while Low < High do
		const Middle = (Low + High) // 2

		if FreeLocalRegs[Middle].reg < Reg then
			Low = Middle + 1
		else
			High = Middle
		end
	end

	return Low
end

-- from Compiler.cpp:popLocals
const function PopLocals(Start: number)
	for Index = Start + 1, LocalStackSize do
		const AstLocal = LocalStack[Index]
		const Reg = LocalRegs[AstLocal]

		if LocalReused[AstLocal] then
			const Position = LowerBoundFreeLocal(Reg)
			const Free = FreeLocalRegs[Position]

			if Free and Free.reg == Reg then
				RecordLocalDebugInfo(Free.astLocal, Free.reg, Free.debugpc, Free.allocpc, Free.isArgument, Builder.GetDebugPc())
				table.remove(FreeLocalRegs, Position)
			end

			LocalAllocated[AstLocal] = false
			LocalReused[AstLocal] = false
		elseif LocalAllocated[AstLocal] then
			ReleaseLocal(AstLocal)
			RecordLocalDebugInfo(AstLocal, Reg, LocalDebugPcs[AstLocal], LocalAllocPcs[AstLocal], Index <= ArgCount, Builder.GetDebugPc())
		end

		LocalStack[Index] = nil
	end

	LocalStackSize = Start
end

-- from Compiler.cpp:popStatLocals
const function PopStatLocals(Owner: number, BeforeStat: number, Start: number)
	if OptimizationLevel == 0 then
		return
	end

	--// offsets order like upstream's (line, column) positions
	const Position = Locations[BeforeStat].x

	for Index = Start + 1, LocalStackSize do
		if Position <= LocalReleaseOffsets[Index] then
			continue
		end

		const AstLocal = LocalStack[Index]

		if not LocalAllocated[AstLocal] or LocalReused[AstLocal] or LocalCaptured[AstLocal] then
			continue
		end

		if Owners[AstLocal] ~= Owner then
			continue
		end

		const Reg = LocalRegs[AstLocal]

		if ReleaseLocal(AstLocal) then
			const Free = { reg = Reg, debugpc = LocalDebugPcs[AstLocal], allocpc = LocalAllocPcs[AstLocal], astLocal = AstLocal, isArgument = Index <= ArgCount }

			table.insert(FreeLocalRegs, LowerBoundFreeLocal(Reg), Free)
			LocalReused[AstLocal] = true
		else
			RecordLocalDebugInfo(AstLocal, Reg, LocalDebugPcs[AstLocal], LocalAllocPcs[AstLocal], Index <= ArgCount, Builder.GetDebugPc())
		end
	end
end

-- from Compiler.cpp:areLocalsCaptured
const function AreLocalsCaptured(Start: number): boolean
	for Index = Start + 1, LocalStackSize do
		if LocalCaptured[LocalStack[Index]] then
			return true
		end
	end

	return false
end

-- from Compiler.cpp:closeLocals
const function CloseLocals(Start: number)
	local Captured = false
	local CaptureReg = 255

	for Index = Start + 1, LocalStackSize do
		const Local = LocalStack[Index]

		if LocalCaptured[Local] then
			Captured = true
			CaptureReg = math.min(CaptureReg, LocalRegs[Local])
		end
	end

	if Captured then
		Builder.EmitABC(LopCloseUpvals, CaptureReg, 0, 0)
	end
end

--// the freed register now holding the local, or -1
-- from Compiler.cpp:tryReuseLocalReg
const function TryReuseLocalReg(Local: number): number
	if LocalExported[Local] or #FreeLocalRegs == 0 then
		return -1
	end

	if not Tracked[Local] or LocalCaptured[Local] then
		return -1
	end

	const Free = table.remove(FreeLocalRegs) :: FreeLocal

	RecordLocalDebugInfo(Free.astLocal, Free.reg, Free.debugpc, Free.allocpc, Free.isArgument, Builder.GetDebugPc())

	return Free.reg
end

-- from Compiler.cpp:patchJump
const function PatchJump(Node: number, Label: number, Target: number)
	if not Builder.PatchJumpD(Label, Target) then
		RaiseAt(Locations[Node], JumpLimitMessage)
	end
end

-- from Compiler.cpp:patchJumps
const function PatchJumps(Node: number, Labels: { number }, Target: number)
	for _, Label in Labels do
		PatchJump(Node, Label, Target)
	end
end

-- from Compiler.cpp:patchLoopJumps
const function PatchLoopJumps(Node: number, OldJumps: number, EndLabel: number, ContLabel: number)
	for Index = OldJumps + 1, LoopJumpCount do
		if LoopJumpTypes[Index] == LoopJumpBreak then
			PatchJump(Node, LoopJumpLabels[Index], EndLabel)
		else
			PatchJump(Node, LoopJumpLabels[Index], ContLabel)
		end
	end
end

--// `loopJumps.push_back`
const function PushLoopJump(Kind: number, Label: number)
	LoopJumpCount += 1
	LoopJumpTypes[LoopJumpCount] = Kind
	LoopJumpLabels[LoopJumpCount] = Label
end

-- from Compiler.cpp:hintTemporaryRegType
const function HintTemporaryRegType(Expr: number, Reg: number, ExpectedType: number, InstLength: number)
	const Found = ExprTypes[Expr]

	if Found and Found ~= ExpectedType then
		const DebugPc = Builder.GetDebugPc()

		Builder.PushLocalTypeInfo(Found, Reg, DebugPc - InstLength, DebugPc)
	end
end

-- from Compiler.cpp:hintTemporaryExprRegType
const function HintTemporaryExprRegType(Expr: number, Reg: number, ExpectedType: number, InstLength: number)
	--// the type lookup goes first: it is cheaper, and the map is empty without type information
	if ExprTypes[Expr] ~= nil and GetExprLocal(Expr) == 0 then
		HintTemporaryRegType(Expr, Reg, ExpectedType, InstLength)
	end
end

-- from Compiler.cpp:canImport
const function CanImport(Name: string): boolean
	return OptimizationLevel >= 1 and (Globals[Name] or GlobalDefault) ~= GlobalWritten
end

-- from Compiler.cpp:canImportChain
const function CanImportChain(Name: string): boolean
	return OptimizationLevel >= 1 and (Globals[Name] or GlobalDefault) == GlobalDefault
end

--// the value of the constant table's field `Data` indexes, 0 for none; `Data` is an `ExprIndexName`
-- from Compiler.cpp:tryIndexConstantTable
const function TryIndexConstantTable(Data: vector): number
	const TableLocal = Constants.UnwrapExprOfKind(Tree, Data.y, ExprLocal)

	if TableLocal == 0 then
		return 0
	end

	const Binding = Nodes[TableLocal].y
	const Init = Inits[Binding]

	if Written[Binding] or Init == 0 then
		return 0
	end

	if TableConstants[Binding] ~= TableConstantKind then
		return 0
	end

	const Table = Constants.UnwrapExprOfKind(Tree, Init, ExprTable)

	if Table == 0 then
		return 0
	end

	const Index = Strings[Data.z]
	const Items = Nodes[Table].y
	local Match = 0

	for At = Items + 1, Items + Lists[Items], 3 do
		if Lists[At] ~= ItemList then
			const KeyConstant = ExprConstants[Lists[At + 1]]

			if KeyConstant == nil then
				Match = 0
			elseif KeyConstant.kind == ConstantString and KeyConstant.value ~= "" and KeyConstant.value == Index then
				Match = Lists[At + 2]
			end
		end
	end

	return Match
end

--// the `ExprFunction` node, 0 for none
-- from Compiler.cpp:getFunctionExpr
const function GetFunctionExpr(Id: number): number
	const Data = Nodes[Id]
	const Kind = Data.x

	if Kind == ExprLocal then
		const Binding = Data.y
		const Init = Inits[Binding]

		if Written[Binding] or Init == 0 then
			return 0
		end

		return GetFunctionExpr(Init)
	elseif Kind == ExprIndexName then
		if Tree.privateAccess[Id] then
			return 0
		end

		const Value = TryIndexConstantTable(Data)

		return if Value ~= 0 then GetFunctionExpr(Value) else 0
	elseif Kind == ExprGroup or Kind == ExprTypeAssertion or Kind == ExprInstantiate then
		return GetFunctionExpr(Data.y)
	elseif Kind == ExprFunction then
		return Id
	end

	return 0
end

-- from Compiler.cpp:isExprMultRet
const function IsExprMultRet(Id: number): boolean
	const Data = Nodes[Id]
	const Kind = Data.x

	if Kind ~= ExprCall and Kind ~= ExprMethodCall then
		return Kind == ExprVarargs
	end

	if OptimizationLevel <= 1 then
		return true
	end

	if IsConstant(Id) then
		return false
	end

	if OptimizationLevel >= 2 then
		const Bfid = BuiltinCalls[Id]

		if Bfid and Bfid ~= 0 then
			const Results = select(2, Builtins.GetBuiltinInfo(Bfid))

			return Results ~= 1
		end
	end

	const Func = GetFunctionExpr(Data.y)
	const Info = if Func ~= 0 then Functions[Func] else nil

	if Info and Info.returnsOne then
		return false
	end

	return true
end

-- from Compiler.cpp:shouldShareClosure
const function ShouldShareClosure(Func: number): boolean
	const Info = Functions[Func]

	if Info == nil then
		return false
	end

	--// the classes are captured by value
	if ClassState.enclosingClasses[Func] then
		return false
	end

	for _, Upvalue in Info.upvals do
		if not Tracked[Upvalue] or Written[Upvalue] then
			return false
		end

		const Depths = Tree.localDepths[Upvalue]

		if Depths.x ~= 0 or Depths.y ~= 0 then
			const Init = Inits[Upvalue]
			const UpvalueFunction = if Init ~= 0 and Nodes[Init].x == ExprFunction then Init else 0

			if UpvalueFunction == 0 then
				return false
			end

			if UpvalueFunction ~= Func and not ShouldShareClosure(UpvalueFunction) then
				return false
			end
		end
	end

	return true
end

-- from Compiler.cpp:getBinaryOpArith
const function GetBinaryOpArith(Op: number, K: boolean): number
	if Op == BinaryFloorDiv then
		return if K then LopIDivK else LopIDiv
	end

	--// Add, Sub, Mul, Div, Mod and Pow are consecutive opcodes in both forms; FloorDiv sits between Div and Mod in the syntax
	const Offset = if Op > BinaryFloorDiv then Op - 1 else Op

	return (if K then LopAddK else LopAdd) + Offset
end

-- from Compiler.cpp:getJumpOpCompare
const function GetJumpOpCompare(Op: number, Not: boolean): number
	if Op == BinaryCompareNe then
		return if Not then LopJumpIfEq else LopJumpIfNotEq
	elseif Op == BinaryCompareEq then
		return if Not then LopJumpIfNotEq else LopJumpIfEq
	elseif Op == BinaryCompareLt or Op == BinaryCompareGt then
		return if Not then LopJumpIfNotLt else LopJumpIfLt
	end

	return if Not then LopJumpIfNotLe else LopJumpIfLe
end

-- from Compiler.cpp:encodeHashSize
const function EncodeHashSize(HashSize: number): number
	if HashSize == 0 then
		return 0
	end

	local HashSizeLog2 = 0

	while bit32.lshift(1, HashSizeLog2) < HashSize do
		HashSizeLog2 += 1
	end

	return HashSizeLog2 + 1
end

-- from Compiler.cpp:compileExprConstant
const function CompileExprConstant(Node: number, Value: Constant, Target: number)
	const Kind = Value.kind

	if Kind == ConstantNil then
		Builder.EmitABC(LopLoadNil, Target, 0, 0)
	elseif Kind == ConstantBoolean then
		Builder.EmitABC(LopLoadB, Target, if Value.value then 1 else 0, 0)
	elseif Kind == ConstantNumber then
		const Number = Value.value :: number

		if Number >= -32768 and Number <= 32767 and Number % 1 == 0 and not (Number == 0 and 1 / Number < 0) then
			Builder.EmitAD(LopLoadN, Target, Number)
		else
			const Cid = Builder.AddConstantNumber(Number)

			if Cid < 0 then
				RaiseAt(Locations[Node], ConstantLimitMessage)
			end

			EmitLoadK(Target, Cid)
		end
	elseif Kind == ConstantVectorf or Kind == ConstantString then
		const Cid = AddConstant(Value)

		if Cid < 0 then
			RaiseAt(Locations[Node], ConstantLimitMessage)
		end

		EmitLoadK(Target, Cid)
	end
end

-- from Compiler.cpp:compileExprGlobal
const function CompileExprGlobal(Expr: number, Target: number)
	const Name = Strings[Nodes[Expr].y]

	if CanImport(Name) then
		const Id0 = Builder.AddConstantString(Name)

		if Id0 < 0 then
			RaiseAt(Locations[Expr], ConstantLimitMessage)
		end

		if Id0 < 1024 then
			const Iid = Builder.GetImportId(Id0)
			const Cid = Builder.AddImport(Iid)

			if Cid >= 0 and Cid < 32768 then
				Builder.EmitAD(LopGetImport, Target, Cid)
				Builder.EmitAux(Iid)

				return
			end
		end
	end

	const Cid = Builder.AddConstantString(Name)

	if Cid < 0 then
		RaiseAt(Locations[Expr], ConstantLimitMessage)
	end

	Builder.EmitABC(LopGetGlobal, Target, 0, Builder.GetStringHash(Name))
	Builder.EmitAux(Cid)
end

-- from Compiler.cpp:compileExprVarargs
const function CompileExprVarargs(Expr: number, Target: number, TargetCount: number, MultRet: boolean)
	SetDebugLine(Locations[Expr])

	Builder.EmitABC(LopGetVarargs, Target, if MultRet then 0 else TargetCount + 1, 0)
end

--// records a capture of `CompileExprFunction`
const function PushCapture(Kind: number, Data: number)
	CaptureCount += 1
	CaptureTypes[CaptureCount] = Kind
	CaptureData[CaptureCount] = Data
end

--// `ClassReg` holds the class a method is compiled for
-- from Compiler.cpp:compileExprFunction
const function CompileExprFunction(Expr: number, Target: number, ClassReg: number?)
	const OldTop = RegTop
	const Info = Functions[Expr]
	const Pid = Builder.AddChildFunction(Info.id)

	if Pid < 0 then
		RaiseAt(Locations[Expr], "Exceeded closure limit; simplify the code to compile")
	end

	CaptureCount = 0

	const Upvalues = Info.upvals
	local FirstUpvalue = 1

	--// each class keeps the upvalue index of its nesting level
	if const Classes = ClassState.enclosingClasses[Expr] then
		const ClassCount = #Classes

		for Index = 0, ClassCount - 2 do
			PushCapture(CaptureUpval, Index)
		end

		if ClassReg then
			PushCapture(CaptureVal, ClassReg)
		else
			PushCapture(CaptureUpval, ClassCount - 1)
		end

		FirstUpvalue = ClassCount + 1
	end

	for Index = FirstUpvalue, #Upvalues do
		const Upvalue = Upvalues[Index]
		const Reg = GetLocalReg(Upvalue)

		if Reg >= 0 then
			PushCapture(if Written[Upvalue] then CaptureRef else CaptureVal, Reg)
		else
			const Value = Locstants[Upvalue]

			if Value and Value.kind ~= ConstantUnknown then
				const Temp = AllocReg(Expr, 1)

				CompileExprConstant(Expr, Value, Temp)
				PushCapture(CaptureVal, Temp)
			else
				PushCapture(CaptureUpval, GetUpval(Upvalue))
			end
		end
	end

	if ClassState.userDefinedClasses and CaptureCount >= MaxUpvalueCount then
		RaiseAt(Locations[Expr], `Out of upvalue registers when trying to allocate {Records[Nodes[Expr].z].debugname or "(null)"}: exceeded limit {MaxUpvalueCount}`)
	end

	local Shared = -1

	if OptimizationLevel >= 1 and ShouldShareClosure(Expr) and not SetfenvUsed then
		const Cid = Builder.AddConstantClosure(Info.id)

		if Cid >= 0 and Cid < 32768 then
			Shared = Cid
		end
	end

	if Shared >= 0 then
		Builder.EmitAD(LopDupClosure, Target, Shared)
	else
		Builder.EmitAD(LopNewClosure, Target, Pid)
	end

	for Index = 1, CaptureCount do
		Builder.EmitABC(LopCapture, CaptureTypes[Index], CaptureData[Index], 0)
	end

	RegTop = OldTop
end

-- from Compiler.cpp:compileExprTemp
const function CompileExprTemp(Node: number, Target: number)
	Compiler.CompileExpr(Node, Target, true)
end

-- from Compiler.cpp:compileExprAutoTemp
const function CompileExprAutoTemp(Node: number, Target: number, ForbiddenSourceReg: number): number
	if OptimizationLevel == 0 then
		CompileExprTemp(Node, Target)

		return Target
	end

	const Marker = Builder.EmitLabel()

	CompileExprTemp(Node, Target)

	if Builder.EmitLabel() == Marker + 1 then
		const Instruction = Builder.LastInstruction()

		if bit32.band(Instruction, 0xff) == LopMove and bit32.extract(Instruction, 8, 8) == Target then
			const Source = bit32.extract(Instruction, 16, 8)

			if buffer.readu8(RegCaptured, Source) == 0 and Source ~= ForbiddenSourceReg then
				Builder.UndoEmit(LopMove)

				return Source
			end
		end
	end

	return Target
end

--// the register is owned by the caller's register scope
-- from Compiler.cpp:compileExprAuto
const function CompileExprAuto(Node: number): number
	const Reg = GetExprLocalReg(Node)

	if Reg >= 0 then
		return Reg
	end

	return CompileExprAutoTemp(Node, AllocReg(Node, 1), InvalidReg)
end

-- from Compiler.cpp:compileExprTempTop
const function CompileExprTempTop(Node: number, Target: number)
	const OldTop = RegTop

	RegTop = Target + 1
	CompileExprTemp(Node, Target)
	RegTop = OldTop
end

-- from Compiler.cpp:compileExprSide
const function CompileExprSide(Node: number)
	const Kind = Nodes[Node].x

	if Kind == ExprLocal or Kind == ExprGlobal or Kind == ExprVarargs or Kind == ExprFunction or IsConstant(Node) then
		return
	end

	const OldTop = RegTop

	CompileExprAuto(Node)
	RegTop = OldTop
end

-- from Compiler.cpp:compileExprTempMultRet
const function CompileExprTempMultRet(Node: number, Target: number): boolean
	const Kind = Nodes[Node].x

	if Kind == ExprCall or Kind == ExprMethodCall then
		if OptimizationLevel >= 2 and not IsExprMultRet(Node) then
			CompileExprTemp(Node, Target)

			return false
		end

		const OldTop = RegTop

		RegTop = Target
		Compiler.CompileExprCall(Node, Target, 0, true, true)
		RegTop = OldTop

		return true
	elseif Kind == ExprVarargs then
		const OldTop = RegTop

		RegTop = Target
		CompileExprVarargs(Node, Target, 0, true)
		RegTop = OldTop

		return true
	end

	CompileExprTemp(Node, Target)

	return false
end

-- from Compiler.cpp:compileExprTempN
const function CompileExprTempN(Node: number, Target: number, TargetCount: number, TargetTop: boolean)
	if TargetCount == 255 then
		RaiseAt(Locations[Node], "Exceeded result count limit; simplify the code to compile")
	end

	const Kind = Nodes[Node].x

	if Kind == ExprCall or Kind == ExprMethodCall then
		Compiler.CompileExprCall(Node, Target, TargetCount, TargetTop, false)
	elseif Kind == ExprVarargs then
		CompileExprVarargs(Node, Target, TargetCount, false)
	else
		CompileExprTemp(Node, Target)

		for Index = 1, TargetCount - 1 do
			Builder.EmitABC(LopLoadNil, Target + Index, 0, 0)
		end
	end
end

-- from Compiler.cpp:compileExprListTemp
const function CompileExprListTemp(List: number, Target: number, TargetCount: number, TargetTop: boolean)
	const Count = Lists[List]

	if Count == TargetCount then
		for Index = 1, Count do
			CompileExprTemp(Lists[List + Index], Target + Index - 1)
		end
	elseif Count > TargetCount then
		for Index = 1, TargetCount do
			CompileExprTemp(Lists[List + Index], Target + Index - 1)
		end

		for Index = TargetCount + 1, Count do
			CompileExprSide(Lists[List + Index])
		end
	elseif Count > 0 then
		for Index = 1, Count - 1 do
			CompileExprTemp(Lists[List + Index], Target + Index - 1)
		end

		CompileExprTempN(Lists[List + Count], Target + Count - 1, TargetCount - (Count - 1), TargetTop)
	else
		for Index = 0, TargetCount - 1 do
			Builder.EmitABC(LopLoadNil, Target + Index, 0, 0)
		end
	end
end

-- from Compiler.cpp:compileCompareJump
const function CompileCompareJump(Expr: number, Not: boolean): number
	const Data = Nodes[Expr]
	const OldTop = RegTop
	const Op = Data.x - FirstBinary
	const IsEq = Op == BinaryCompareEq or Op == BinaryCompareNe

	local Left = Data.y
	local Right = Data.z
	local OperandIsConstant = IsConstant(Right)

	if IsEq and not OperandIsConstant then
		OperandIsConstant = IsConstant(Left)

		if OperandIsConstant then
			Left, Right = Right, Left
		end
	end

	if OperandIsConstant and IsConstantVector(Right) then
		OperandIsConstant = false
	end

	const Rl = CompileExprAuto(Left)

	if IsEq and OperandIsConstant then
		const Value = ExprConstants[Right] :: Constant
		const Kind = Value.kind
		const Flip = if (Op == BinaryCompareEq) == Not then 0x80000000 else 0

		local Opcode = 0
		local Cid = -1

		if Kind == ConstantNil then
			Opcode = LopJumpXEqKNil
			Cid = 0
		elseif Kind == ConstantBoolean then
			Opcode = LopJumpXEqKB
			Cid = if Value.value then 1 else 0
		elseif Kind == ConstantNumber then
			Opcode = LopJumpXEqKN
			Cid = GetConstantIndex(Right)
		elseif Kind == ConstantString then
			Opcode = LopJumpXEqKS
			Cid = GetConstantIndex(Right)
		end

		if Cid < 0 then
			RaiseAt(Locations[Expr], ConstantLimitMessage)
		end

		const JumpLabel = Builder.EmitLabel()

		Builder.EmitAD(Opcode, Rl, 0)
		Builder.EmitAux(bit32.bor(Cid, Flip))
		RegTop = OldTop

		return JumpLabel
	end

	const Opcode = GetJumpOpCompare(Op, Not)
	const Rr = CompileExprAuto(Right)
	const JumpLabel = Builder.EmitLabel()

	if Op == BinaryCompareGt or Op == BinaryCompareGe then
		Builder.EmitAD(Opcode, Rr, 0)
		Builder.EmitAux(Rl)
	else
		Builder.EmitAD(Opcode, Rl, 0)
		Builder.EmitAux(Rr)
	end

	RegTop = OldTop

	return JumpLabel
end

--// jumps via `SkipJump` when the value (or its negation, without `OnlyTruth`) is truthy, and falls through otherwise
-- from Compiler.cpp:compileConditionValue
const function CompileConditionValue(Node: number, Target: number?, SkipJump: { number }, OnlyTruth: boolean)
	const Value = ExprConstants[Node]

	if Value and Value.kind ~= ConstantUnknown then
		if IsTruthful(Value) == OnlyTruth then
			if Target then
				CompileExprTemp(Node, Target)
			end

			table.insert(SkipJump, Builder.EmitLabel())
			Builder.EmitAD(LopJump, 0, 0)
		end

		return
	end

	const Data = Nodes[Node]
	const Kind = Data.x

	if Kind >= FirstBinary and Kind < StatBlock then
		const Op = Kind - FirstBinary

		if Op == BinaryAnd or Op > BinaryAnd then
			if OnlyTruth == (Op == BinaryAnd) then
				const ElseJump: { number } = {}

				CompileConditionValue(Data.y, nil, ElseJump, not OnlyTruth)
				CompileConditionValue(Data.z, Target, SkipJump, OnlyTruth)

				const ElseLabel = Builder.EmitLabel()

				PatchJumps(Node, ElseJump, ElseLabel)
			else
				CompileConditionValue(Data.y, Target, SkipJump, OnlyTruth)
				CompileConditionValue(Data.z, Target, SkipJump, OnlyTruth)
			end

			return
		elseif Op >= BinaryCompareNe then
			if Target then
				Builder.EmitABC(LopLoadB, Target, if OnlyTruth then 1 else 0, 0)
			end

			table.insert(SkipJump, CompileCompareJump(Node, not OnlyTruth))

			return
		end
	elseif Kind >= FirstUnary and Kind < FirstBinary then
		if Target == nil and Kind == ExprUnaryNot then
			CompileConditionValue(Data.y, Target, SkipJump, not OnlyTruth)

			return
		end
	elseif Kind == ExprGroup then
		CompileConditionValue(Data.y, Target, SkipJump, OnlyTruth)

		return
	end

	const OldTop = RegTop
	local Reg = 0

	if Target then
		Reg = Target
		CompileExprTemp(Node, Reg)
	else
		Reg = CompileExprAuto(Node)
	end

	table.insert(SkipJump, Builder.EmitLabel())
	Builder.EmitAD(if OnlyTruth then LopJumpIf else LopJumpIfNot, Reg, 0)
	RegTop = OldTop
end

-- from Compiler.cpp:isConditionFast
const function IsConditionFast(Node: number): boolean
	if IsConstant(Node) then
		return true
	end

	const Data = Nodes[Node]
	const Kind = Data.x

	if Kind >= FirstBinary and Kind < StatBlock then
		--// comparisons, `and` and `or` are the operators from CompareNe on
		return Kind - FirstBinary >= BinaryCompareNe
	elseif Kind == ExprGroup then
		return IsConditionFast(Data.y)
	end

	return false
end

-- from Compiler.cpp:compileExprAndOr
const function CompileExprAndOr(Expr: number, Target: number, TargetTemp: boolean)
	const Data = Nodes[Expr]
	const And = Data.x == ExprBinaryAnd
	const Left = Data.y
	const Right = Data.z
	const OldTop = RegTop
	const LeftConstant = ExprConstants[Left]

	if LeftConstant and LeftConstant.kind ~= ConstantUnknown then
		Compiler.CompileExpr(if And == IsTruthful(LeftConstant) then Right else Left, Target, TargetTemp)
		RegTop = OldTop

		return
	end

	if not IsConditionFast(Left) then
		const RightReg = GetExprLocalReg(Right)

		if RightReg >= 0 then
			const Lr = CompileExprAuto(Left)

			Builder.EmitABC(if And then LopAnd else LopOr, Target, Lr, RightReg)
			RegTop = OldTop

			return
		end

		const Cid = GetConstantIndex(Right)

		if Cid >= 0 and Cid <= 255 then
			const Lr = CompileExprAuto(Left)

			Builder.EmitABC(if And then LopAndK else LopOrK, Target, Lr, Cid)
			RegTop = OldTop

			return
		end
	end

	const Reg = if TargetTemp then Target else AllocReg(Expr, 1)
	const SkipJump: { number } = {}

	CompileConditionValue(Left, Reg, SkipJump, not And)
	CompileExprTemp(Right, Reg)

	const MoveLabel = Builder.EmitLabel()

	PatchJumps(Expr, SkipJump, MoveLabel)

	if Target ~= Reg then
		Builder.EmitABC(LopMove, Target, Reg, 0)
	end

	RegTop = OldTop
end

-- from Compiler.cpp:compileExprUnary, getUnaryOp
const function CompileExprUnary(Expr: number, Target: number)
	const Data = Nodes[Expr]
	const OldTop = RegTop
	const Re = CompileExprAuto(Data.y)

	--// Not, Minus and Len map to consecutive opcodes
	Builder.EmitABC(LopNot + Data.x - FirstUnary, Target, Re, 0)
	RegTop = OldTop
end

-- from Compiler.cpp:unrollConcats
const function UnrollConcats(Args: { number })
	while true do
		const Last = Nodes[Args[#Args]]

		if Last.x ~= ExprBinaryConcat then
			break
		end

		Args[#Args] = Last.y
		table.insert(Args, Last.z)
	end
end

-- from Compiler.cpp:compileExprBinary
const function CompileExprBinary(Expr: number, Target: number, TargetTemp: boolean)
	const Data = Nodes[Expr]
	const OldTop = RegTop
	const Op = Data.x - FirstBinary
	const Left = Data.y
	const Right = Data.z

	if Op <= BinaryPow then
		const Rc = GetConstantNumber(Right)

		if Rc >= 0 and Rc <= 255 then
			const Rl = CompileExprAuto(Left)

			Builder.EmitABC(GetBinaryOpArith(Op, true), Target, Rl, Rc)
			HintTemporaryExprRegType(Left, Rl, TypeNumber, 1)
		else
			if Op == BinarySub or Op == BinaryDiv then
				const Lc = GetConstantNumber(Left)

				if Lc >= 0 and Lc <= 255 then
					const Rr = CompileExprAuto(Right)

					Builder.EmitABC(if Op == BinarySub then LopSubRK else LopDivRK, Target, Lc, Rr)
					HintTemporaryExprRegType(Right, Rr, TypeNumber, 1)
					RegTop = OldTop

					return
				end
			elseif OptimizationLevel >= 2 and (Op == BinaryAdd or Op == BinaryMul) then
				const Found = ExprTypes[Expr]

				if Found and (Found == TypeNumber or (Found == TypeVector and Op == BinaryMul)) then
					const Lc = GetConstantNumber(Left)

					if Lc >= 0 and Lc <= 255 then
						const Rr = CompileExprAuto(Right)

						Builder.EmitABC(GetBinaryOpArith(Op, true), Target, Rr, Lc)
						HintTemporaryExprRegType(Right, Rr, TypeNumber, 1)
						RegTop = OldTop

						return
					end
				end
			end

			const Rl = CompileExprAuto(Left)
			const Rr = CompileExprAuto(Right)

			Builder.EmitABC(GetBinaryOpArith(Op, false), Target, Rl, Rr)
			HintTemporaryExprRegType(Left, Rl, TypeNumber, 1)
			HintTemporaryExprRegType(Right, Rr, TypeNumber, 1)
		end
	elseif Op == BinaryConcat then
		const Args = { Left, Right }

		UnrollConcats(Args)

		const Regs = AllocReg(Expr, #Args)

		for Index, Argument in Args do
			CompileExprTempTop(Argument, Regs + Index - 1)
		end

		Builder.EmitABC(LopConcat, Target, Regs, Regs + #Args - 1)
	elseif Op <= BinaryCompareGe then
		const JumpLabel = CompileCompareJump(Expr, false)

		Builder.EmitABC(LopLoadB, Target, 0, 1)

		const ThenLabel = Builder.EmitLabel()

		Builder.EmitABC(LopLoadB, Target, 1, 0)
		PatchJump(Expr, JumpLabel, ThenLabel)
	else
		CompileExprAndOr(Expr, Target, TargetTemp)
	end

	RegTop = OldTop
end

-- from Compiler.cpp:compileExprIfElseAndOr
const function CompileExprIfElseAndOr(And: boolean, Creg: number, Other: number, Target: number)
	const Cid = GetConstantIndex(Other)

	if Cid >= 0 and Cid <= 255 then
		Builder.EmitABC(if And then LopAndK else LopOrK, Target, Creg, Cid)
	else
		const OldTop = RegTop
		const Oreg = CompileExprAuto(Other)

		Builder.EmitABC(if And then LopAnd else LopOr, Target, Creg, Oreg)
		RegTop = OldTop
	end
end

-- from Compiler.cpp:compileExprIfElseLocal
const function CompileExprIfElseLocal(Expr: number, Target: number, TargetTemp: boolean)
	const Data = Nodes[Expr]
	const Rest = Nodes[Expr + 1]
	const Condition = Data.y
	const SkipElse = Constants.IsConstantTrue(ExprConstants, Condition)
	const OldLocals = LocalStackSize
	const OldTop = RegTop
	local ElseJump = 0

	const Reg = AllocReg(Expr, 1)
	const AllocPc = Builder.GetDebugPc()

	CompileExprTemp(Condition, Reg)
	PushLocal(Rest.y, Reg, AllocPc)

	if not SkipElse then
		ElseJump = Builder.EmitLabel()
		Builder.EmitAD(LopJumpIfNot, Reg, 0)
	end

	Compiler.CompileExpr(Data.z, Target, TargetTemp)
	CloseLocals(OldLocals)
	PopLocals(OldLocals)
	RegTop = OldTop

	if SkipElse then
		return
	end

	const ThenLabel = Builder.EmitLabel()

	Builder.EmitAD(LopJump, 0, 0)

	const ElseLabel = Builder.EmitLabel()

	Compiler.CompileExpr(Rest.x, Target, TargetTemp)

	const EndLabel = Builder.EmitLabel()

	PatchJump(Expr, ElseJump, ElseLabel)
	PatchJump(Expr, ThenLabel, EndLabel)
end

-- from Compiler.cpp:compileExprIfElse
const function CompileExprIfElse(Expr: number, Target: number, TargetTemp: boolean)
	const Rest = Nodes[Expr + 1]

	if Rest.y ~= 0 then
		CompileExprIfElseLocal(Expr, Target, TargetTemp)

		return
	end

	const Data = Nodes[Expr]
	const Condition = Data.y
	const TrueExpr = Data.z
	const FalseExpr = Rest.x

	if IsConstant(Condition) then
		if Constants.IsConstantTrue(ExprConstants, Condition) then
			Compiler.CompileExpr(TrueExpr, Target, TargetTemp)
		else
			Compiler.CompileExpr(FalseExpr, Target, TargetTemp)
		end

		return
	end

	const Creg = GetExprLocalReg(Condition)

	if Creg >= 0 then
		if Creg == GetExprLocalReg(TrueExpr) and (GetExprLocalReg(FalseExpr) >= 0 or IsConstant(FalseExpr)) then
			CompileExprIfElseAndOr(false, Creg, FalseExpr, Target)

			return
		elseif Creg == GetExprLocalReg(FalseExpr) and (GetExprLocalReg(TrueExpr) >= 0 or IsConstant(TrueExpr)) then
			CompileExprIfElseAndOr(true, Creg, TrueExpr, Target)

			return
		end
	end

	const ElseJump: { number } = {}

	CompileConditionValue(Condition, nil, ElseJump, false)
	Compiler.CompileExpr(TrueExpr, Target, TargetTemp)

	const ThenLabel = Builder.EmitLabel()

	Builder.EmitAD(LopJump, 0, 0)

	const ElseLabel = Builder.EmitLabel()

	Compiler.CompileExpr(FalseExpr, Target, TargetTemp)

	const EndLabel = Builder.EmitLabel()

	PatchJumps(Expr, ElseJump, ElseLabel)
	PatchJump(Expr, ThenLabel, EndLabel)
end

-- from Compiler.cpp:compileExprInterpString, escapeAndAppend
const function CompileExprInterpString(Expr: number, Target: number, TargetTemp: boolean)
	const Data = Nodes[Expr]
	const Sections = Data.y
	const Expressions = Data.z
	const ExpressionCount = Lists[Expressions]
	const Parts: { string } = {}
	local SkippedSubExpr = 0

	for Index = 1, Lists[Sections] do
		table.insert(Parts, (string.gsub(Strings[Lists[Sections + Index]], "%%", "%%%%")))

		if Index <= ExpressionCount then
			const Value = ExprConstants[Lists[Expressions + Index]]

			if Value and Value.kind == ConstantString then
				table.insert(Parts, (string.gsub(Value.value :: string, "%%", "%%%%")))
				SkippedSubExpr += 1
			else
				table.insert(Parts, "%*")
			end
		end
	end

	const FormatStringIndex = Builder.AddConstantString(table.concat(Parts))

	if FormatStringIndex < 0 then
		RaiseAt(Locations[Expr], ConstantLimitMessage)
	end

	const OldTop = RegTop
	const RegCount = 2 + ExpressionCount - SkippedSubExpr
	const TargetTop = TargetTemp and Target == RegTop - 1
	const BaseReg = if TargetTop then AllocReg(Expr, RegCount - 1) - 1 else AllocReg(Expr, RegCount)

	EmitLoadK(BaseReg, FormatStringIndex)

	local Skipped = 0

	for Index = 1, ExpressionCount do
		const Expression = Lists[Expressions + Index]
		const Value = ExprConstants[Expression]

		if Value == nil or Value.kind ~= ConstantString then
			CompileExprTempTop(Expression, BaseReg + 1 + Index - Skipped)
		else
			Skipped += 1
		end
	end

	const FormatMethodIndex = Builder.AddConstantString("format")

	if FormatMethodIndex < 0 then
		RaiseAt(Locations[Expr], ConstantLimitMessage)
	end

	Builder.EmitABC(LopNamecall, BaseReg, BaseReg, Builder.GetStringHash("format"))
	Builder.EmitAux(FormatMethodIndex)
	Builder.EmitABC(LopCall, BaseReg, ExpressionCount + 2 - SkippedSubExpr, 2)

	if Target ~= BaseReg then
		Builder.EmitABC(LopMove, Target, BaseReg, 0)
	end

	RegTop = OldTop
end

-- from Compiler.cpp:compileLValueIndex
const function CompileLValueIndex(Reg: number, Index: number): (number, number, number, string, vector)
	const Value = ExprConstants[Index]

	if Value and Value.kind == ConstantNumber then
		const Number = Value.value :: number

		if Number >= 1 and Number <= 256 and Number % 1 == 0 then
			return LValueIndexNumber, Reg, Number - 1, "", Locations[Index]
		end
	elseif Value and Value.kind == ConstantString then
		return LValueIndexName, Reg, 0, Value.value :: string, Locations[Index]
	end

	return LValueIndexExpr, Reg, CompileExprAuto(Index), "", Locations[Index]
end

-- from Compiler.cpp:compileLValue
const function CompileLValue(Node: number): (number, number, number, string, vector)
	const Location = Locations[Node]

	SetDebugLine(Location)

	const Data = Nodes[Node]
	const Kind = Data.x

	if Kind == ExprLocal then
		const Local = Data.y

		if LocalExported[Local] and not ExportedFunctions[Local] then
			return LValueIndexName, GetExportTableReg(Node), 0, LocalNames[Local], Location
		end

		const Reg = GetLocalReg(Local)

		if Reg >= 0 then
			return LValueLocal, Reg, 0, "", Location
		end

		return LValueUpvalue, 0, GetUpval(Local), "", Location
	elseif Kind == ExprGlobal then
		return LValueGlobal, 0, 0, Strings[Data.y], Location
	elseif Kind == ExprIndexName then
		return if Tree.privateAccess[Node] then LValuePrivateField else LValueIndexName, CompileExprAuto(Data.y), 0, Strings[Data.z], Location
	end

	return CompileLValueIndex(CompileExprAuto(Data.y), Data.z)
end

--// `TargetExpr` is the assigned expression, 0 for none
-- from Compiler.cpp:compileLValueUse
const function CompileLValueUse(Kind: number, Reg: number, Index: number, Name: string, Location: vector, Source: number, Set: boolean, TargetExpr: number)
	SetDebugLine(Location)

	if Kind == LValueLocal then
		if Set then
			Builder.EmitABC(LopMove, Reg, Source, 0)
		else
			Builder.EmitABC(LopMove, Source, Reg, 0)
		end
	elseif Kind == LValueUpvalue then
		Builder.EmitABC(if Set then LopSetUpval else LopGetUpval, Source, Index, 0)
	elseif Kind == LValueGlobal then
		const Cid = Builder.AddConstantString(Name)

		if Cid < 0 then
			RaiseAt(Location, ConstantLimitMessage)
		end

		Builder.EmitABC(if Set then LopSetGlobal else LopGetGlobal, Source, 0, Builder.GetStringHash(Name))
		Builder.EmitAux(Cid)
	elseif Kind == LValueIndexName then
		const Cid = Builder.AddConstantString(Name)

		if Cid < 0 then
			RaiseAt(Location, ConstantLimitMessage)
		end

		Builder.EmitABC(if Set then LopSetTableKS else LopGetTableKS, Source, Reg, Builder.GetStringHash(Name))
		Builder.EmitAux(Cid)

		if TargetExpr ~= 0 then
			const Target = Nodes[TargetExpr]

			if Target.x == ExprIndexName then
				HintTemporaryExprRegType(Target.y, Reg, TypeTable, 2)
			end
		end
	elseif Kind == LValueIndexNumber then
		Builder.EmitABC(if Set then LopSetTableN else LopGetTableN, Source, Reg, Index)

		if TargetExpr ~= 0 then
			const Target = Nodes[TargetExpr]

			if Target.x == ExprIndexExpr then
				HintTemporaryExprRegType(Target.y, Reg, TypeTable, 1)
			end
		end
	elseif Kind == LValuePrivateField then
		const Bits, Level = Compiler.ComputePrivateFieldInfo(Name, Location)

		if Bits >= 256 and Set then
			RaiseAt(Location, "Attempt to assign static field of a class")
		end

		Builder.EmitABC(if Set then LopSetPrivateField else LopGetPrivateField, Source, Reg, Level)
		Builder.EmitAux(Bits % 256)
	else
		Builder.EmitABC(if Set then LopSetTable else LopGetTable, Source, Reg, Index)

		if TargetExpr ~= 0 then
			const Target = Nodes[TargetExpr]

			if Target.x == ExprIndexExpr then
				HintTemporaryExprRegType(Target.y, Reg, TypeTable, 1)
				HintTemporaryExprRegType(Target.z, Index, TypeNumber, 1)
			end
		end
	end
end

-- from Compiler.cpp:compileAssign
const function CompileAssign(Kind: number, Reg: number, Index: number, Name: string, Location: vector, Source: number, TargetExpr: number)
	CompileLValueUse(Kind, Reg, Index, Name, Location, Source, true, TargetExpr)
end

--// `ConstructReg` holds the class a template table constructs an object of
-- from Compiler.cpp:compileExprTable
const function CompileExprTable(Expr: number, Target: number, TargetTemp: boolean, ConstructReg: number?)
	const Items = Nodes[Expr].y
	const ItemsEnd = Items + Lists[Items]

	if ItemsEnd == Items then
		const Shape = TableShapes[Expr]

		Builder.EmitABC(LopNewTable, Target, EncodeHashSize(if Shape then Shape.hashSize else 0), 0)
		Builder.EmitAux(if Shape then Shape.arraySize else 0)

		return
	end

	local ArraySize = 0
	local HashSize = 0
	local RecordSize = 0
	local IndexSize = 0

	for At = Items + 1, ItemsEnd, 3 do
		const ItemKind = Lists[At]

		if ItemKind == ItemList then
			ArraySize += 1
		else
			HashSize += 1
		end

		if ItemKind == ItemRecord then
			RecordSize += 1
		end
	end

	if ArraySize == 0 and HashSize > 0 then
		for At = Items + 2, ItemsEnd, 3 do
			const Key = ExprConstants[Lists[At]]

			if Key and Key.kind == ConstantNumber and Key.value == IndexSize + 1 then
				IndexSize += 1
			end
		end

		if HashSize == RecordSize + IndexSize then
			HashSize = RecordSize
		else
			IndexSize = 0
		end
	end

	const EncodedHashSize = EncodeHashSize(HashSize)
	const OldTop = RegTop
	const Reg = if TargetTemp then Target else AllocReg(Expr, 1)

	--// `lastKeyVal`: the constant index of the last value of each key, nil unless the template was emitted
	local LastKeyValues: { [number]: number }? = nil

	if ArraySize == 0 and IndexSize == 0 and HashSize == RecordSize and RecordSize >= 1 and RecordSize <= MaxTableShapeLength then
		const KeyOrder: { number } = {}
		const LastValues: { [number]: number } = {}

		for At = Items + 1, ItemsEnd, 3 do
			--// every item is a record, keyed by an `ExprConstantString`
			const Key = Lists[At + 1]
			const KeyCid = Builder.AddConstantString(Strings[Nodes[Key].y])

			if KeyCid < 0 then
				RaiseAt(Locations[Key], ConstantLimitMessage)
			end

			const ValueCid = GetConstantIndex(Lists[At + 2])
			const Previous = LastValues[KeyCid]

			if Previous == -1 then
				continue
			end

			if Previous == nil then
				table.insert(KeyOrder, KeyCid)
			end

			LastValues[KeyCid] = ValueCid
		end

		const ShapeConstants: { number } = {}
		local HasConstants = false

		for Index, KeyCid in KeyOrder do
			const ValueCid = LastValues[KeyCid]

			ShapeConstants[Index] = ValueCid

			if ValueCid >= 0 then
				HasConstants = true
			end
		end

		const Tid = Builder.AddConstantTable({ keys = KeyOrder, constants = ShapeConstants, hasConstants = HasConstants })

		if Tid < 0 then
			RaiseAt(Locations[Expr], ConstantLimitMessage)
		end

		if ConstructReg then
			const FeedbackSlot = Builder.AddConstructSlot(Tid)

			Builder.EmitABC(LopConstruct, Reg, ConstructReg, 0)
			Builder.EmitAux(FeedbackSlot)
			LastKeyValues = LastValues
		elseif Tid < 32768 then
			Builder.EmitAD(LopDupTable, Reg, Tid)
			LastKeyValues = LastValues
		else
			Builder.EmitABC(LopNewTable, Reg, EncodedHashSize, 0)
			Builder.EmitAux(0)
		end
	else
		const TrailingVarargs = Lists[ItemsEnd - 2] == ItemList and Nodes[Lists[ItemsEnd]].x == ExprVarargs
		const ArrayAllocation = ArraySize - (if TrailingVarargs then 1 else 0) + IndexSize

		Builder.EmitABC(LopNewTable, Reg, EncodedHashSize, 0)
		Builder.EmitAux(ArrayAllocation)
	end

	const ArrayChunkSize = math.min(16, ArraySize)
	const ArrayChunkReg = AllocReg(Expr, ArrayChunkSize)
	local ArrayChunkCurrent = 0
	local ArrayIndex = 1
	local MultRet = false

	for At = Items + 1, ItemsEnd, 3 do
		const Key = Lists[At + 1]
		const Value = Lists[At + 2]

		if LastKeyValues and Key ~= 0 then
			const KeyData = Nodes[Key]

			if KeyData.x == ExprConstantString then
				const ValueCid = LastKeyValues[Builder.AddConstantString(Strings[KeyData.y])]

				if ValueCid and ValueCid >= 0 then
					continue
				end
			end
		end

		SetDebugLine(Locations[Value])

		if ArrayChunkCurrent > 0 and (Key ~= 0 or ArrayChunkCurrent == ArrayChunkSize) then
			Builder.EmitABC(LopSetList, Reg, ArrayChunkReg, ArrayChunkCurrent + 1)
			Builder.EmitAux(ArrayIndex)
			ArrayIndex += ArrayChunkCurrent
			ArrayChunkCurrent = 0
		end

		if Key ~= 0 then
			const ItemTop = RegTop
			const Kind, LvReg, LvIndex, LvName, LvLocation = CompileLValueIndex(Reg, Key)
			const Rv = CompileExprAuto(Value)

			CompileAssign(Kind, LvReg, LvIndex, LvName, LvLocation, Rv, 0)
			RegTop = ItemTop
		else
			const Temp = ArrayChunkReg + ArrayChunkCurrent

			if At + 2 == ItemsEnd then
				MultRet = CompileExprTempMultRet(Value, Temp)
			else
				CompileExprTempTop(Value, Temp)
			end

			ArrayChunkCurrent += 1
		end
	end

	if ArrayChunkCurrent > 0 then
		Builder.EmitABC(LopSetList, Reg, ArrayChunkReg, if MultRet then 0 else ArrayChunkCurrent + 1)
		Builder.EmitAux(ArrayIndex)
	end

	if Target ~= Reg then
		Builder.EmitABC(LopMove, Target, Reg, 0)
	end

	RegTop = OldTop
end

-- from Compiler.cpp:compileExprIndexName
const function CompileExprIndexName(Expr: number, Target: number, TargetTemp: boolean)
	SetDebugLine(Locations[Expr])

	const Data = Nodes[Expr]
	const Inner = Data.y
	const InnerData = Nodes[Inner]
	--// the import chain: the root global's node, then the string ids of up to two names, 0 for none
	local ImportRoot = 0
	local Import1 = Data.z
	local Import2 = 0

	if InnerData.x == ExprIndexName then
		if Nodes[InnerData.y].x == ExprGlobal then
			ImportRoot = InnerData.y
		end

		Import1 = InnerData.z
		Import2 = Data.z
	elseif InnerData.x == ExprGlobal then
		ImportRoot = Inner
	end

	if ImportRoot ~= 0 then
		const RootName = Strings[Nodes[ImportRoot].y]

		if CanImportChain(RootName) then
			if Tree.privateAccess[Expr] or (InnerData.x == ExprIndexName and Tree.privateAccess[Inner]) then
				RaiseAt(Locations[Expr], "Attempt to access private field of a global")
			end

			const Id0 = Builder.AddConstantString(RootName)
			const Id1 = Builder.AddConstantString(Strings[Import1])
			const Id2 = if Import2 ~= 0 then Builder.AddConstantString(Strings[Import2]) else -1

			if Id0 < 0 or Id1 < 0 or (Import2 ~= 0 and Id2 < 0) then
				RaiseAt(Locations[Expr], ConstantLimitMessage)
			end

			if Id0 < 1024 and Id1 < 1024 and Id2 < 1024 then
				const Iid = if Import2 ~= 0 then Builder.GetImportId(Id0, Id1, Id2) else Builder.GetImportId(Id0, Id1)
				const Cid = Builder.AddImport(Iid)

				if Cid >= 0 and Cid < 32768 then
					Builder.EmitAD(LopGetImport, Target, Cid)
					Builder.EmitAux(Iid)

					return
				end
			end
		end
	end

	const OldTop = RegTop
	local Reg = GetExprLocalReg(Inner)

	if Reg < 0 then
		Reg = if TargetTemp then CompileExprAutoTemp(Inner, Target, InvalidReg) else CompileExprAuto(Inner)
	end

	--// the slot after an `ExprIndexName` holds the location of its index
	SetDebugLine(Nodes[Expr + 1])

	if Tree.privateAccess[Expr] then
		Compiler.CompilePrivateFieldAccess(Expr, Target, Reg, false)
		RegTop = OldTop

		return
	end

	const Name = Strings[Data.z]
	const Cid = Builder.AddConstantString(Name)

	if Cid < 0 then
		RaiseAt(Locations[Expr], ConstantLimitMessage)
	end

	Builder.EmitABC(LopGetTableKS, Target, Reg, Builder.GetStringHash(Name))
	Builder.EmitAux(Cid)
	HintTemporaryExprRegType(Inner, Reg, TypeTable, 2)
	RegTop = OldTop
end

-- from Compiler.cpp:compileExprIndexExpr
const function CompileExprIndexExpr(Expr: number, Target: number)
	const Data = Nodes[Expr]
	const Object = Data.y
	const Index = Data.z
	const OldTop = RegTop
	const Value = ExprConstants[Index]
	const Kind = if Value then Value.kind else ConstantUnknown
	const Number = if Value and Kind == ConstantNumber then Value.value :: number else 0

	if Kind == ConstantNumber and Number >= 1 and Number <= 256 and Number % 1 == 0 then
		const Rt = CompileExprAuto(Object)

		SetDebugLine(Locations[Index])
		Builder.EmitABC(LopGetTableN, Target, Rt, Number - 1)
		HintTemporaryExprRegType(Object, Rt, TypeTable, 1)
	elseif Value and Kind == ConstantString then
		const Name = Value.value :: string
		const Cid = Builder.AddConstantString(Name)

		if Cid < 0 then
			RaiseAt(Locations[Expr], ConstantLimitMessage)
		end

		const Rt = CompileExprAuto(Object)

		SetDebugLine(Locations[Index])
		Builder.EmitABC(LopGetTableKS, Target, Rt, Builder.GetStringHash(Name))
		Builder.EmitAux(Cid)
		HintTemporaryExprRegType(Object, Rt, TypeTable, 2)
	else
		const Rt = CompileExprAuto(Object)
		const Ri = CompileExprAuto(Index)

		Builder.EmitABC(LopGetTable, Target, Rt, Ri)
		HintTemporaryExprRegType(Object, Rt, TypeTable, 1)
		HintTemporaryExprRegType(Index, Ri, TypeNumber, 1)
	end

	RegTop = OldTop
end

--// moves the results into place when they were not computed at the target
-- from Compiler.cpp:compileExprCall
const function MoveCallResults(Target: number, TargetCount: number, TargetTop: boolean, Regs: number)
	if not TargetTop then
		for Index = 0, TargetCount - 1 do
			Builder.EmitABC(LopMove, Target + Index, Regs + Index, 0)
		end
	end
end

-- from Compiler.cpp:compileExprSelectVararg
const function CompileExprSelectVararg(Expr: number, Target: number, TargetCount: number, TargetTop: boolean, MultRet: boolean, Regs: number)
	const Data = Nodes[Expr]
	const Arg = Lists[Data.z + 1]
	local ArgReg = GetExprLocalReg(Arg)

	if ArgReg < 0 then
		ArgReg = Regs + 1
		CompileExprTempTop(Arg, ArgReg)
	end

	const FastcallLabel = Builder.EmitLabel()

	Builder.EmitABC(LopFastCall1, BuiltinSelectVararg, ArgReg, 0)
	CompileExprTemp(Data.y, Regs)

	if ArgReg ~= Regs + 1 then
		Builder.EmitABC(LopMove, Regs + 1, ArgReg, 0)
	end

	Builder.EmitABC(LopGetVarargs, Regs + 2, 0, 0)

	const CallLabel = Builder.EmitLabel()

	if not Builder.PatchSkipC(FastcallLabel, CallLabel) then
		RaiseAt(Locations[Data.y], JumpLimitMessage)
	end

	Builder.EmitABC(LopCall, Regs, 0, if MultRet then 0 else TargetCount + 1)
	MoveCallResults(Target, TargetCount, TargetTop, Regs)
end

-- from Compiler.cpp:compileExprFastcallN
const function CompileExprFastcallN(Expr: number, Target: number, TargetCount: number, TargetTop: boolean, MultRet: boolean, Regs: number, Bfid: number, BfK: number)
	const Data = Nodes[Expr]
	const Args = Data.z
	const Count = Lists[Args]
	local Opcode = LopFastCall3

	if Count == 1 then
		Opcode = LopFastCall1
	elseif BfK >= 0 or (Count == 2 and IsConstant(Lists[Args + 2])) then
		Opcode = LopFastCall2K
	elseif Count == 2 then
		Opcode = LopFastCall2
	end

	const ArgValues = { 0, 0, 0 }

	for Index = 1, Count do
		const Argument = Lists[Args + Index]

		if Index > 1 and Opcode == LopFastCall2K then
			const Cid = GetConstantIndex(Argument)

			if Cid < 0 then
				RaiseAt(Locations[Expr], ConstantLimitMessage)
			end

			ArgValues[Index] = Cid
		else
			const Reg = GetExprLocalReg(Argument)

			if Reg >= 0 then
				ArgValues[Index] = Reg
			else
				const Temp = Regs + Index
				const OldTop = RegTop

				RegTop = Temp + 1
				ArgValues[Index] = CompileExprAutoTemp(Argument, Temp, InvalidReg)
				RegTop = OldTop
			end
		end
	end

	const FastcallLabel = Builder.EmitLabel()

	Builder.EmitABC(Opcode, Bfid, ArgValues[1], 0)

	if Opcode == LopFastCall3 then
		Builder.EmitAux(ArgValues[2] + ArgValues[3] * 256)
	elseif Opcode ~= LopFastCall1 then
		Builder.EmitAux(if BfK >= 0 then BfK else ArgValues[2])
	end

	for Index = 1, Count do
		if Index > 1 and Opcode == LopFastCall2K then
			EmitLoadK(Regs + Index, ArgValues[Index])
		elseif ArgValues[Index] ~= Regs + Index then
			Builder.EmitABC(LopMove, Regs + Index, ArgValues[Index], 0)
		end
	end

	CompileExprTemp(Data.y, Regs)

	const CallLabel = Builder.EmitLabel()

	if not Builder.PatchSkipC(FastcallLabel, CallLabel) then
		RaiseAt(Locations[Data.y], JumpLimitMessage)
	end

	Builder.EmitABC(LopCall, Regs, Count + 1, if MultRet then 0 else TargetCount + 1)
	MoveCallResults(Target, TargetCount, TargetTop, Regs)
end

--// C integer division, which truncates toward zero
const function DivideInteger(Dividend: number, Divisor: number): number
	const Quotient = Dividend / Divisor
	const Truncated = math.abs(Quotient) // 1

	return if Quotient < 0 then -Truncated else Truncated
end

--// upstream copies constants by value; a shared table would let one map's reset or undo change another map
-- from ConstantFolding.h:Constant
const function CopyConstant(Value: Constant): Constant
	return { kind = Value.kind, value = Value.value, w = Value.w }
end

--// `locstants[local].type = Constant::Type_Unknown` for an existing entry, by replacement instead of mutation
-- from Compiler.cpp:compileInlinedCall
const function ForgetLocalConstant(Local: number)
	if Locstants[Local] ~= nil then
		Locstants[Local] = { kind = ConstantUnknown, value = nil, w = nil }
	end
end

-- from Compiler.cpp:FindRegisterUseByLocal
const function RegisterUseVisitor(_: number, Data: vector): boolean
	if Data.x == ExprLocal then
		if GetLocalReg(Data.y) == RegisterUseTarget then
			RegisterUsed = true
		end

		return not RegisterUsed
	end

	return true
end

--// `Arg` is the argument at `StartArg`, 0 when the call has fewer arguments
-- from Compiler.cpp:isRegisterUsedInCallArguments
const function IsRegisterUsedInCallArguments(Expr: number, Arg: number, StartArg: number, Reg: number): boolean
	const Args = Nodes[Expr].z

	RegisterUseTarget = Reg
	RegisterUsed = false

	if Arg ~= 0 and GetExprLocalReg(Arg) ~= Reg then
		WalkRegisterUse(Arg)
	end

	for Index = StartArg + 1, Lists[Args] do
		if RegisterUsed then
			break
		end

		WalkRegisterUse(Lists[Args + Index])
	end

	return RegisterUsed
end

-- from Compiler.cpp:costModelInlinedCall
const function CostModelInlinedCall(Expr: number, Func: number): buffer
	const FuncData = Nodes[Func]
	const Params = Records[FuncData.z].args
	const ParamCount = Lists[Params]
	const Args = Nodes[Expr].z
	const ArgumentCount = Lists[Args]

	for Index = 1, ParamCount do
		const Var = Lists[Params + Index]
		const Arg = if Index <= ArgumentCount then Lists[Args + Index] else 0

		if Index == ArgumentCount and ParamCount > ArgumentCount and IsExprMultRet(Arg) then
			break
		end

		if Written[Var] then
			continue
		end

		if Arg == 0 then
			Locstants[Var] = { kind = ConstantNil, value = nil, w = nil }
		else
			const Value = ExprConstants[Arg]

			if Value and Value.kind ~= ConstantUnknown then
				Locstants[Var] = CopyConstant(Value)
			end
		end
	end

	const ExprChangeSize = #ExprChanges
	const LocalChangeSize = #LocalChanges
	const Body = FuncData.y

	ConstantFolding.FoldConstants(Tree, ExprConstants, Variables, Locstants, BuiltinsFold, BuiltinsFoldLibraryK, Body, TableConstants, ExprChanges, LocalChanges)

	const Parameters = table.move(Lists, Params + 1, Params + ParamCount, 1, table.create(ParamCount) :: { number })
	const Cost = CostModel.ModelCost(Tree, Body, Parameters, BuiltinCalls, ExprConstants)

	for Index = 1, ParamCount do
		ForgetLocalConstant(Lists[Params + Index])
	end

	ConstantFolding.UndoChanges(ExprConstants, ExprChanges, ExprChangeSize)
	ConstantFolding.UndoChanges(Locstants, LocalChanges, LocalChangeSize)

	return Cost
end

-- from Compiler.cpp:compileInlinedCall
const function CompileInlinedCall(Expr: number, Func: number, OriginalTarget: number, TargetCount: number)
	const Info = Functions[Func]
	const OldTop = RegTop
	local Target = OriginalTarget

	for Index = 0, TargetCount - 1 do
		if buffer.readu8(RegCaptured, OriginalTarget + Index) ~= 0 then
			Target = AllocReg(Expr, TargetCount)

			break
		end
	end

	const NoTargetMoveElision = Info.returnLocalCaptured or TargetCount == 0 or buffer.readu8(RegCaptured, Target) ~= 0
	const OldLocals = LocalStackSize
	const FuncData = Nodes[Func]
	const Params = Records[FuncData.z].args
	const ParamCount = Lists[Params]
	const Args = Nodes[Expr].z
	const ArgumentCount = Lists[Args]
	const Inlined: { InlineArg } = {}

	for Index = 1, ParamCount do
		const Var = Lists[Params + Index]
		const Arg = if Index <= ArgumentCount then Lists[Args + Index] else 0
		const CanUseParameterTarget = Info.returnKind == ReturnParameter and Info.returnLocal == Var and not NoTargetMoveElision

		if Index == ArgumentCount and ParamCount > ArgumentCount and IsExprMultRet(Arg) then
			const Tail = ParamCount - ArgumentCount + 1
			const Reg = AllocReg(Arg, Tail)
			const AllocPc = Builder.GetDebugPc()
			const ArgKind = Nodes[Arg].x

			if ArgKind == ExprCall or ArgKind == ExprMethodCall then
				Compiler.CompileExprCall(Arg, Reg, Tail, true, false)
			else
				CompileExprVarargs(Arg, Reg, Tail, false)
			end

			for Rest = Index, ParamCount do
				table.insert(Inlined, { localVar = Lists[Params + Rest], reg = Reg + Rest - Index, value = nil, allocpc = AllocPc, init = 0 })
			end

			break
		elseif Written[Var] then
			if CanUseParameterTarget and not IsRegisterUsedInCallArguments(Expr, Arg, Index, Target) then
				if Arg ~= 0 then
					CompileExprTemp(Arg, Target)
				else
					Builder.EmitABC(LopLoadNil, Target, 0, 0)
				end

				table.insert(Inlined, { localVar = Var, reg = Target, value = nil, allocpc = DefaultAllocPc, init = 0 })
			else
				--// upstream passes the missing argument, which it only reads to report an error
				const Reg = AllocReg(if Arg ~= 0 then Arg else Expr, 1)
				const AllocPc = Builder.GetDebugPc()

				if Arg ~= 0 then
					CompileExprTemp(Arg, Reg)
				else
					Builder.EmitABC(LopLoadNil, Reg, 0, 0)
				end

				table.insert(Inlined, { localVar = Var, reg = Reg, value = nil, allocpc = AllocPc, init = 0 })
			end
		elseif Arg == 0 then
			table.insert(Inlined, { localVar = Var, reg = InvalidReg, value = { kind = ConstantNil, value = nil, w = nil }, allocpc = DefaultAllocPc, init = 0 })
		else
			const Value = ExprConstants[Arg]

			if Value and Value.kind ~= ConstantUnknown then
				table.insert(Inlined, { localVar = Var, reg = InvalidReg, value = CopyConstant(Value), allocpc = DefaultAllocPc, init = 0 })
			else
				const Le = GetExprLocal(Arg)
				const Reg = if Le ~= 0 then GetExprLocalReg(Le) else -1
				const Binding = if Le ~= 0 then Nodes[Le].y else 0

				if Reg >= 0 and not Written[Binding] then
					table.insert(Inlined, { localVar = Var, reg = Reg, value = nil, allocpc = DefaultAllocPc, init = Inits[Binding] })
				elseif CanUseParameterTarget and not IsRegisterUsedInCallArguments(Expr, Arg, Index, Target) then
					CompileExprTemp(Arg, Target)
					table.insert(Inlined, { localVar = Var, reg = Target, value = nil, allocpc = DefaultAllocPc, init = 0 })
				else
					const Temp = AllocReg(Arg, 1)
					const AllocPc = Builder.GetDebugPc()

					table.insert(Inlined, { localVar = Var, reg = CompileExprAutoTemp(Arg, Temp, Target), value = nil, allocpc = AllocPc, init = Arg })
				end
			end
		end
	end

	for Index = ParamCount + 1, ArgumentCount do
		CompileExprSide(Lists[Args + Index])
	end

	for _, Entry in Inlined do
		const Var = Entry.localVar

		if const Value = Entry.value then
			Locstants[Var] = Value
		else
			PushLocal(Var, Entry.reg, Entry.allocpc)

			if Entry.init ~= 0 and Tracked[Var] then
				Inits[Var] = Entry.init
			end
		end
	end

	const Frame = {
		func = Func,
		localOffset = OldLocals,
		target = Target,
		targetCount = TargetCount,
		resultLocal = if Info.returnKind == ReturnLocal and not NoTargetMoveElision then Info.returnLocal else 0,
		returnJumps = {} :: { number },
	}

	table.insert(InlineFrames, Frame)

	const Body = FuncData.y
	const InlineBuiltins: { [number]: number } = {}

	Builtins.AnalyzeBuiltins(Tree, InlineBuiltins, Globals, Variables, VectorLib, VectorCtor, Body)

	for CallExpr, Bfid in InlineBuiltins do
		const Previous = BuiltinCalls[CallExpr] or 0

		if Bfid ~= Previous then
			InlineBuiltinsBackup[CallExpr] = Previous
			BuiltinCalls[CallExpr] = Bfid
		end
	end

	const ExprChangeSize = #ExprChanges
	const LocalChangeSize = #LocalChanges

	ConstantFolding.FoldConstants(Tree, ExprConstants, Variables, Locstants, BuiltinsFold, BuiltinsFoldLibraryK, Body, TableConstants, ExprChanges, LocalChanges)

	const Statements = Nodes[Body].y
	const ReturnJumps = Frame.returnJumps
	const CallerClasses = ClassState.currClasses
	local TerminatesEarly = false

	if const CalleeClasses = ClassState.enclosingClasses[Func] then
		ClassState.currClasses = CalleeClasses
	end

	for At = Statements + 1, Statements + Lists[Statements] do
		const Statement = Lists[At]

		PopStatLocals(Body, Statement, OldLocals)
		Compiler.CompileStat(Statement)

		if AlwaysTerminates(Statement) then
			TerminatesEarly = true

			if #ReturnJumps > 0 and ReturnJumps[#ReturnJumps] == Builder.EmitLabel() - 1 then
				Builder.UndoEmit(LopJump)
				table.remove(ReturnJumps)
			end

			break
		end
	end

	ClassState.currClasses = CallerClasses

	if not TerminatesEarly then
		for Index = 0, TargetCount - 1 do
			Builder.EmitABC(LopLoadNil, Target + Index, 0, 0)
		end

		CloseLocals(OldLocals)
	end

	PopLocals(OldLocals)
	PatchJumps(Expr, ReturnJumps, Builder.EmitLabel())
	table.remove(InlineFrames)

	if Target ~= OriginalTarget then
		for Index = 0, TargetCount - 1 do
			Builder.EmitABC(LopMove, OriginalTarget + Index, Target + Index, 0)
		end
	end

	for Index = 1, ParamCount do
		const Var = Lists[Params + Index]

		ForgetLocalConstant(Var)

		if Tracked[Var] then
			Inits[Var] = 0
		end
	end

	if next(InlineBuiltinsBackup) ~= nil then
		for CallExpr, Bfid in InlineBuiltinsBackup do
			BuiltinCalls[CallExpr] = Bfid
		end

		InlineBuiltinsBackup = {}
	end

	ConstantFolding.UndoChanges(ExprConstants, ExprChanges, ExprChangeSize)
	ConstantFolding.UndoChanges(Locstants, LocalChanges, LocalChangeSize)
	RegTop = OldTop
end

-- from Compiler.cpp:tryCompileInlinedCall
const function TryCompileInlinedCall(Expr: number, Func: number, Target: number, TargetCount: number, MultRet: boolean): boolean
	const Info = Functions[Func]

	if RegTop > 128 or Info.stackSize > 32 then
		return false
	end

	if #InlineFrames >= InlineDepth then
		return false
	end

	for _, Frame in InlineFrames do
		if Frame.func == Func then
			return false
		end
	end

	--// the inlined body reads class objects from the caller's class upvalues, which agree only for a prefix
	if const CalleeClasses = ClassState.enclosingClasses[Func] then
		const CallerClasses = ClassState.currClasses

		if CallerClasses == nil or #CalleeClasses > #CallerClasses then
			return false
		end

		for Index, Class in CalleeClasses do
			if CallerClasses[Index] ~= Class then
				return false
			end
		end
	end

	if MultRet then
		return false
	end

	const Data = Nodes[Expr]
	const ParamCount = Lists[Records[Nodes[Func].z].args]
	const Args = Data.z
	const ArgumentCount = Lists[Args]
	const ConstantVariables = table.create(math.min(ParamCount, 8), false)
	local HasConstant = false

	for Index = 1, math.min(ParamCount, ArgumentCount, 8) do
		if IsConstant(Lists[Args + Index]) then
			ConstantVariables[Index] = true
			HasConstant = true
		end
	end

	if ArgumentCount ~= 0 and not IsExprMultRet(Lists[Args + ArgumentCount]) then
		for Index = ArgumentCount + 1, math.min(ParamCount, 8) do
			ConstantVariables[Index] = true
			HasConstant = true
		end
	end

	const BaseCost = Info.costModel :: buffer
	const CallCost = if HasConstant then CostModelInlinedCall(Expr, Func) else BaseCost
	const InlinedCost = CostModel.ComputeCost(CallCost, ConstantVariables)
	const BaselineCost = CostModel.ComputeCost(BaseCost, {}) + 3
	const InlineProfit = if InlinedCost == 0 then InlineThresholdMaxBoost else math.min(InlineThresholdMaxBoost, DivideInteger(100 * BaselineCost, InlinedCost))
	const Threshold = DivideInteger(InlineThreshold * InlineProfit, 100)

	if InlinedCost > Threshold and Constants.UnwrapExprOfKind(Tree, Data.y, ExprFunction) == 0 then
		return false
	end

	CompileInlinedCall(Expr, Func, Target, TargetCount)

	return true
end

-- from Compiler.cpp:UndefinedLocalVisitor, UndefinedLocalVisitor::check
const function UndefinedLocalVisitor(Id: number, Data: vector): boolean
	const Kind = Data.x

	if Kind == ExprLocal then
		if Data.z == 0 and UndefinedLocal == 0 and UndefinedCandidates[Data.y] then
			UndefinedLocal = Data.y
		end

		return false
	elseif Kind == ExprFunction then
		const Depth = Records[Data.z].functionDepth - 1
		const LocalDepths = Tree.localDepths

		for _, Upvalue in Functions[Id].upvals do
			--// candidates go first: the export table local has no depth
			if UndefinedLocal == 0 and UndefinedCandidates[Upvalue] and LocalDepths[Upvalue].x == Depth then
				UndefinedLocal = Upvalue
			end
		end

		return false
	end

	return true
end

-- from Compiler.cpp:resolveAssignConflicts
const function AssignConflictVisitor(_: number, Data: vector): boolean
	if Data.x == ExprLocal then
		const Reg = GetLocalReg(Data.y)

		if Reg >= 0 and buffer.readu8(AssignedRegs, Reg) ~= 0 then
			buffer.writeu8(ConflictRegs, Reg, 1)
		end
	end

	return true
end

-- from Compiler.cpp:ReturnVisitor
const function ReturnVisitor(_: number, Data: vector): boolean
	const Kind = Data.x

	if Kind == StatReturn then
		const List = Data.y

		if Lists[List] == 1 and not IsExprMultRet(Lists[List + 1]) then
			const Returned = Constants.UnwrapExprOfKind(Tree, Lists[List + 1], ExprLocal)

			if Returned ~= 0 then
				const ReturnedData = Nodes[Returned]
				local Found = ReturnLocal
				local Local = ReturnedData.y

				for At = ReturnArgs + 1, ReturnArgs + Lists[ReturnArgs] do
					if Lists[At] == Local then
						Found = ReturnParameter

						break
					end
				end

				if ReturnedData.z == 1 then
					Found = ReturnExpression
					Local = 0
				end

				if ReturnKindFound == ReturnNone then
					ReturnKindFound = Found
					ReturnLocalFound = Local
				elseif ReturnKindFound ~= Found or ReturnLocalFound ~= Local then
					ReturnKindFound = ReturnUnknown
					ReturnLocalFound = 0
				end
			elseif ReturnKindFound == ReturnNone then
				ReturnKindFound = ReturnExpression
			elseif ReturnKindFound ~= ReturnExpression then
				ReturnKindFound = ReturnUnknown
				ReturnLocalFound = 0
			end
		else
			ReturnsOne = false
			ReturnKindFound = ReturnUnknown
			ReturnLocalFound = 0
		end

		return false
	end

	--// expressions are not entered
	return Kind >= StatBlock
end

-- from Compiler.cpp:FenvVisitor
const function FenvVisitor(_: number, Data: vector): boolean
	if Data.x == ExprGlobal then
		const Name = Strings[Data.y]

		if Name == "getfenv" then
			GetfenvUsed = true
		end

		if Name == "setfenv" then
			SetfenvUsed = true
		end

		return false
	end

	return true
end

--// `atoi`: optional leading whitespace and sign, then digits; 0 without digits
const function ParseInteger(Text: string): number
	const Sign, Digits = string.match(Text, "^%s*([+-]?)(%d+)")

	if Digits == nil then
		return 0
	end

	const Value = tonumber(Digits) :: number

	return if Sign == "-" then -Value else Value
end

--// points the module at a new tree and clears every map and counter, so a compilation never sees state left by an
--// earlier, possibly failed, one
const function ResetState(Source: Syntax.Tree)
	const NodeCount = #Source.nodes
	const LocalCount = #Source.localNames

	Tree = Source
	Nodes = Source.nodes
	Locations = Source.locations
	Lists = Source.lists
	Strings = Source.strings
	Records = Source.functionRecords
	LocalNames = Source.localNames
	LocalExported = Source.localExported
	LineStarts = Source.lineStarts

	WalkRegisterUse = Visit(Source, RegisterUseVisitor)
	WalkUndefinedLocal = Visit(Source, UndefinedLocalVisitor)
	WalkAssignConflicts = Visit(Source, AssignConflictVisitor)
	WalkReturns = Visit(Source, ReturnVisitor)

	Functions = {}
	LocalRegs = table.create(LocalCount + 1, 0)
	LocalAllocated = table.create(LocalCount + 1, false)
	LocalCaptured = table.create(LocalCount + 1, false)
	LocalReused = table.create(LocalCount + 1, false)
	LocalDebugPcs = table.create(LocalCount + 1, 0)
	LocalAllocPcs = table.create(LocalCount + 1, 0)
	Globals = {}
	Variables = ValueTracking.CreateVariables(LocalCount)
	Tracked = Variables.tracked
	Inits = Variables.init
	Owners = Variables.owner
	LastUses = Variables.lastUsed
	Written = Variables.written
	ConstantLocals = Variables.constant
	NonLexicalUse = Variables.nonLexicalUse
	ExprConstants = table.create(NodeCount) :: { Constant }
	Locstants = table.create(LocalCount) :: { Constant }
	TableConstants = table.create(LocalCount) :: { number }
	TableShapes = {}
	BuiltinCalls = table.create(NodeCount) :: { number }
	FunctionTypes = {}
	LocalTypes = table.create(LocalCount) :: { number }
	ExprTypes = table.create(NodeCount) :: { number }
	BuiltinsFold = nil
	BuiltinsFoldLibraryK = false
	ExprChanges = {}
	LocalChanges = {}
	InlineBuiltinsBackup = {}

	RegTop = 0
	StackSize = 0
	ArgCount = 0
	HasLoops = false
	HasMultiRet = false
	HasRequire = false
	CurrentDepth = -1
	BlockDepth = 0
	GetfenvUsed = false
	SetfenvUsed = false

	LocalStack = {}
	LocalReleaseOffsets = {}
	LocalStackSize = 0
	ActiveLocals = 0
	buffer.fill(RegCaptured, 0, 0)
	buffer.fill(LocalUses, 0, 0)

	Upvals = {}
	LoopJumpTypes = {}
	LoopJumpLabels = {}
	LoopJumpCount = 0
	Loops = {}
	InlineFrames = {}
	FreeLocalRegs = {}

	ExportTableLocal = LocalCount + 1
	ExportedFunctions = {}
	ExportedVariables = {}
	ExportedTableCid = -1
	HasExports = false
	HasTypeExports = false
	HasModuleReturn = false

	ClassState.enclosingClasses = {}
	ClassState.classPrivateFieldOffsets = {}
	ClassState.currClasses = nil
	ClassState.exportedClasses = {}
	ClassState.exportedClassRegs = {}
end

-- from Compiler.cpp:compileOrThrow, setCompileOptionsForNativeCompilation
const function CompileOrThrow(Source: Syntax.Tree, Given: Options?): buffer
	local Optimization = 1
	local Debug = 1
	local TypeInfo = 0
	local GivenVectorLib: string? = nil
	local GivenVectorCtor: string? = nil
	local VectorType: string? = nil
	local Classes = false

	if Given then
		Optimization = Given.optimizationLevel or 1
		Debug = Given.debugLevel or 1
		TypeInfo = Given.typeInfoLevel or 0
		GivenVectorLib = Given.vectorLib
		GivenVectorCtor = Given.vectorCtor
		VectorType = Given.vectorType
		Classes = Given.userDefinedClasses == true
	end

	local MainFlags = 0

	for _, Comment in Source.hotComments do
		if string.sub(Comment, 1, 9) == "optimize " then
			Optimization = math.clamp(ParseInteger(string.sub(Comment, 10)), 0, 2)
		end

		if Comment == "native" then
			MainFlags = bit32.bor(MainFlags, ProtoNativeModule)
			Optimization = 2
			TypeInfo = 1
		end
	end

	ResetState(Source)
	Builder.Reset()

	const Root = Source.root

	--// `Source.functions` is what upstream's `FunctionVisitor` gathers: inner functions before outer ones
	for _, Func in Source.functions do
		if Records[Nodes[Func].z].native then
			Optimization = 2
			TypeInfo = 1
		end
	end

	OptimizationLevel = Optimization
	DebugLevel = Debug
	TypeInfoLevel = TypeInfo
	VectorLib = GivenVectorLib
	VectorCtor = GivenVectorCtor
	ClassState.userDefinedClasses = Classes

	Globals["_G"] = GlobalMutable

	--// the table analyses look at every node, so they ride along with value tracking
	const Escaped: { [number]: boolean } = table.create(#LocalNames) :: { boolean }
	local Mutations: ValueTracking.Observers = {}
	local Shapes: ValueTracking.Observers = {}

	if OptimizationLevel >= 1 then
		Mutations = TableMutations.Observe(Source, Escaped, Variables)
		Shapes = TableShape(Source, TableShapes)
	end

	ValueTracking.TrackValues(Source, Globals, Variables, ExportedFunctions, ExportedVariables, Mutations, Shapes)

	--// the parser saw every global's name, so a source without either skips the walk
	if OptimizationLevel >= 1 and Source.mentionsFenv then
		Visit(Source, FenvVisitor)(Root)
	end

	if OptimizationLevel >= 2 and not GetfenvUsed and not SetfenvUsed then
		BuiltinsFold = BuiltinCalls

		--// upstream also requires the name `math` in the source; the flag only folds `math.*` members, which contain it
		if (Globals["math"] or GlobalDefault) == GlobalDefault then
			BuiltinsFoldLibraryK = true
		end
	end

	if OptimizationLevel >= 1 then
		Builtins.AnalyzeCalls(Source, BuiltinCalls, Globals, Variables, VectorLib, VectorCtor, Source.calls)
		TableMutations.Select(Source, TableConstants, Variables, Escaped)
		ConstantFolding.FoldConstants(Source, ExprConstants, Variables, Locstants, BuiltinsFold, BuiltinsFoldLibraryK, Root, TableConstants, nil, nil)
	end

	if TypeInfoLevel >= 1 or OptimizationLevel >= 2 then
		Types(Source, FunctionTypes, LocalTypes, ExprTypes, Root, VectorType, BuiltinCalls, Globals)
	end

	if ClassState.userDefinedClasses then
		ClassScopes(Source, ClassState.enclosingClasses, ClassState.classPrivateFieldOffsets)
	end

	for _, Func in Source.functions do
		ClassState.currClasses = ClassState.enclosingClasses[Func]

		const ProtoFlags = select(2, Compiler.CompileFunction(Func, 0))

		ClassState.currClasses = nil

		if bit32.btest(ProtoFlags, ProtoNativeFunction) and not bit32.btest(MainFlags, ProtoNativeModule) then
			MainFlags = bit32.bor(MainFlags, ProtoNativeFunction)
		end
	end

	const MainId = Compiler.CompileFunction(Source.main, MainFlags)

	Builder.SetMainFunction(MainId)

	return Builder.Finalize(ClassState.userDefinedClasses)
end

-- from Compiler.cpp:compileInlineReturn
function Compiler.CompileInlineReturn(Stat: number)
	SetDebugLine(Locations[Stat])

	const Frame = InlineFrames[#InlineFrames]

	CompileExprListTemp(Nodes[Stat].y, Frame.target, Frame.targetCount, false)
	CloseLocals(Frame.localOffset)

	const JumpLabel = Builder.EmitLabel()

	Builder.EmitAD(LopJump, 0, 0)
	table.insert(Frame.returnJumps, JumpLabel)
end

-- from Compiler.cpp:compileUnrolledFor
function Compiler.CompileUnrolledFor(Stat: number, TripCount: number, From: number, Step: number)
	const Var = Nodes[Stat].y
	const Body = Nodes[Stat + 1].z
	const OldLocals = LocalStackSize
	const OldJumps = LoopJumpCount

	table.insert(Loops, { localOffset = OldLocals, localOffsetContinue = OldLocals, continueUsed = 0 })

	const ExprChangeSize = #ExprChanges
	const LocalChangeSize = #LocalChanges

	for Iteration = 0, TripCount - 1 do
		--// the first iteration keeps `From` exactly, so that a -0 start survives
		Locstants[Var] = { kind = ConstantNumber, value = if Iteration == 0 then From else From + Iteration * Step, w = nil }
		ConstantFolding.FoldConstants(Tree, ExprConstants, Variables, Locstants, BuiltinsFold, BuiltinsFoldLibraryK, Stat, TableConstants, ExprChanges, LocalChanges)

		const IterationJumps = LoopJumpCount

		Compiler.CompileStat(Body)

		const ContLabel = Builder.EmitLabel()

		for Index = IterationJumps + 1, LoopJumpCount do
			if LoopJumpTypes[Index] == LoopJumpContinue then
				PatchJump(Stat, LoopJumpLabels[Index], ContLabel)
			end
		end
	end

	const EndLabel = Builder.EmitLabel()

	for Index = OldJumps + 1, LoopJumpCount do
		if LoopJumpTypes[Index] == LoopJumpBreak then
			PatchJump(Stat, LoopJumpLabels[Index], EndLabel)
		end
	end

	LoopJumpCount = OldJumps
	table.remove(Loops)
	Locstants[Var] = { kind = ConstantUnknown, value = nil, w = nil }
	ConstantFolding.UndoChanges(ExprConstants, ExprChanges, ExprChangeSize)
	ConstantFolding.UndoChanges(Locstants, LocalChanges, LocalChangeSize)
end

-- from Compiler.cpp:tryCompileUnrolledFor
function Compiler.TryCompileUnrolledFor(Stat: number): boolean
	const Data = Nodes[Stat]
	const Rest = Nodes[Stat + 1]
	const Var = Data.y
	const FromValue = ExprConstants[Data.z]
	const ToValue = ExprConstants[Rest.x]
	const Step = Rest.y
	const StepValue = if Step ~= 0 then ExprConstants[Step] else nil
	local TripCount = -1
	local From = 0
	local StepNumber = 1

	if FromValue and FromValue.kind == ConstantNumber and ToValue and ToValue.kind == ConstantNumber and (Step == 0 or (StepValue and StepValue.kind == ConstantNumber)) then
		From = FromValue.value :: number
		StepNumber = if StepValue then StepValue.value :: number else 1
		TripCount = CostModel.GetTripCount(From, ToValue.value :: number, StepNumber)
	end

	if TripCount < 0 then
		return false
	end

	if TripCount == 0 then
		return true
	end

	if TripCount > LoopUnrollThreshold then
		return false
	end

	if Written[Var] then
		return false
	end

	const Cost = CostModel.ModelCost(Tree, Rest.z, { Var }, BuiltinCalls, ExprConstants)
	const UnrolledCost = CostModel.ComputeCost(Cost, { true }) * TripCount
	const BaselineCost = (CostModel.ComputeCost(Cost, {}) + 1) * TripCount
	const UnrollProfit = if UnrolledCost == 0 then LoopUnrollThresholdMaxBoost else math.min(LoopUnrollThresholdMaxBoost, DivideInteger(100 * BaselineCost, UnrolledCost))

	if UnrolledCost > DivideInteger(LoopUnrollThreshold * UnrollProfit, 100) then
		return false
	end

	Compiler.CompileUnrolledFor(Stat, TripCount, From, StepNumber)

	return true
end

-- from Compiler.cpp:isStatBreak
function Compiler.IsStatBreak(Id: number): boolean
	const Data = Nodes[Id]

	if Data.x == StatBlock then
		const Body = Data.y

		return Lists[Body] == 1 and Nodes[Lists[Body + 1]].x == StatBreak
	end

	return Data.x == StatBreak
end

--// the block's only statement when it is a `continue`, 0 otherwise
-- from Compiler.cpp:extractStatContinue
function Compiler.ExtractStatContinue(Block: number): number
	const Body = Nodes[Block].y

	if Lists[Body] == 1 and Nodes[Lists[Body + 1]].x == StatContinue then
		return Lists[Body + 1]
	end

	return 0
end

-- from Compiler.cpp:compileStatIfLocal
function Compiler.CompileStatIfLocal(Stat: number)
	const Data = Nodes[Stat]
	const Rest = Nodes[Stat + 1]
	const Condition = Data.y
	const ThenBody = Data.z
	const ElseBody = Rest.x
	const ThenTerminates = AlwaysTerminates(ThenBody)
	const SkipElse = Constants.IsConstantTrue(ExprConstants, Condition)
	const OldLocals = LocalStackSize
	const OldTop = RegTop
	local ElseJump = 0

	const Reg = AllocReg(Stat, 1)
	const AllocPc = Builder.GetDebugPc()

	CompileExprTemp(Condition, Reg)
	PushLocal(Rest.y, Reg, AllocPc)

	if not SkipElse then
		ElseJump = Builder.EmitLabel()
		Builder.EmitAD(LopJumpIfNot, Reg, 0)
	end

	Compiler.CompileStat(ThenBody)

	if not ThenTerminates then
		CloseLocals(OldLocals)
	end

	PopLocals(OldLocals)
	RegTop = OldTop

	if SkipElse then
		return
	end

	if ElseBody ~= 0 then
		if ThenTerminates then
			const ElseLabel = Builder.EmitLabel()

			Compiler.CompileStat(ElseBody)
			PatchJump(Stat, ElseJump, ElseLabel)
		else
			const ThenLabel = Builder.EmitLabel()

			Builder.EmitAD(LopJump, 0, 0)

			const ElseLabel = Builder.EmitLabel()

			Compiler.CompileStat(ElseBody)

			const EndLabel = Builder.EmitLabel()

			PatchJump(Stat, ElseJump, ElseLabel)
			PatchJump(Stat, ThenLabel, EndLabel)
		end
	else
		PatchJump(Stat, ElseJump, Builder.EmitLabel())
	end
end

-- from Compiler.cpp:compileStatIf
function Compiler.CompileStatIf(Stat: number)
	const Data = Nodes[Stat]
	const Rest = Nodes[Stat + 1]
	const Condition = Data.y
	const ThenBody = Data.z
	const ElseBody = Rest.x

	if Constants.IsConstantFalse(ExprConstants, Condition) then
		if ElseBody ~= 0 then
			Compiler.CompileStat(ElseBody)
		end

		return
	end

	const ConditionData = Nodes[Condition]

	if ConditionData.x == ExprBinaryAnd and Constants.IsConstantFalse(ExprConstants, ConditionData.z) then
		CompileExprSide(ConditionData.y)

		if ElseBody ~= 0 then
			Compiler.CompileStat(ElseBody)
		end

		return
	end

	if Rest.y ~= 0 then
		Compiler.CompileStatIfLocal(Stat)

		return
	end

	if ElseBody == 0 and Compiler.IsStatBreak(ThenBody) and not AreLocalsCaptured(Loops[#Loops].localOffset) then
		const ElseJump: { number } = {}

		CompileConditionValue(Condition, nil, ElseJump, true)

		for _, Jump in ElseJump do
			PushLoopJump(LoopJumpBreak, Jump)
		end

		return
	end

	const ContinueStatement = Compiler.ExtractStatContinue(ThenBody)

	if ElseBody == 0 and ContinueStatement ~= 0 and not AreLocalsCaptured(Loops[#Loops].localOffsetContinue) then
		const Loop = Loops[#Loops]

		if Loop.continueUsed == 0 then
			Loop.continueUsed = ContinueStatement
		end

		const ElseJump: { number } = {}

		CompileConditionValue(Condition, nil, ElseJump, true)

		for _, Jump in ElseJump do
			PushLoopJump(LoopJumpContinue, Jump)
		end

		return
	end

	const ElseJump: { number } = {}

	CompileConditionValue(Condition, nil, ElseJump, false)
	Compiler.CompileStat(ThenBody)

	if ElseBody ~= 0 and #ElseJump > 0 then
		if AlwaysTerminates(ThenBody) then
			const ElseLabel = Builder.EmitLabel()

			Compiler.CompileStat(ElseBody)
			PatchJumps(Stat, ElseJump, ElseLabel)
		else
			const ThenLabel = Builder.EmitLabel()

			Builder.EmitAD(LopJump, 0, 0)

			const ElseLabel = Builder.EmitLabel()

			Compiler.CompileStat(ElseBody)

			const EndLabel = Builder.EmitLabel()

			PatchJumps(Stat, ElseJump, ElseLabel)
			PatchJump(Stat, ThenLabel, EndLabel)
		end
	else
		PatchJumps(Stat, ElseJump, Builder.EmitLabel())
	end
end

-- from Compiler.cpp:compileStatWhileLocal
function Compiler.CompileStatWhileLocal(Stat: number)
	const Data = Nodes[Stat]
	const Condition = Data.y

	if Constants.IsConstantFalse(ExprConstants, Condition) then
		return
	end

	const OldTop = RegTop
	const OldJumps = LoopJumpCount
	const OldLocals = LocalStackSize

	table.insert(Loops, { localOffset = OldLocals, localOffsetContinue = OldLocals, continueUsed = 0 })
	HasLoops = true

	const Reg = AllocReg(Stat, 1)
	const AllocPc = Builder.GetDebugPc()
	const LoopLabel = Builder.EmitLabel()

	CompileExprTemp(Condition, Reg)
	PushLocal(Nodes[Stat + 1].x, Reg, AllocPc)

	const ExitJump = Builder.EmitLabel()

	Builder.EmitAD(LopJumpIfNot, Reg, 0)
	Compiler.CompileStat(Data.z)
	CloseLocals(OldLocals)
	PopLocals(OldLocals)

	const ContLabel = Builder.EmitLabel()
	const BackLabel = Builder.EmitLabel()

	SetDebugLine(Locations[Condition])
	Builder.EmitAD(LopJumpBack, 0, 0)

	const EndLabel = Builder.EmitLabel()

	PatchJump(Stat, BackLabel, LoopLabel)
	PatchJump(Stat, ExitJump, EndLabel)
	PatchLoopJumps(Stat, OldJumps, EndLabel, ContLabel)
	LoopJumpCount = OldJumps
	table.remove(Loops)
	RegTop = OldTop
end

-- from Compiler.cpp:compileStatWhile
function Compiler.CompileStatWhile(Stat: number)
	if Nodes[Stat + 1].x ~= 0 then
		Compiler.CompileStatWhileLocal(Stat)

		return
	end

	const Data = Nodes[Stat]
	const Condition = Data.y

	if Constants.IsConstantFalse(ExprConstants, Condition) then
		return
	end

	const OldJumps = LoopJumpCount
	const OldLocals = LocalStackSize

	table.insert(Loops, { localOffset = OldLocals, localOffsetContinue = OldLocals, continueUsed = 0 })
	HasLoops = true

	const LoopLabel = Builder.EmitLabel()
	const ElseJump: { number } = {}

	CompileConditionValue(Condition, nil, ElseJump, false)
	Compiler.CompileStat(Data.z)

	const ContLabel = Builder.EmitLabel()
	const BackLabel = Builder.EmitLabel()

	SetDebugLine(Locations[Condition])
	Builder.EmitAD(LopJumpBack, 0, 0)

	const EndLabel = Builder.EmitLabel()

	PatchJump(Stat, BackLabel, LoopLabel)
	PatchJumps(Stat, ElseJump, EndLabel)
	PatchLoopJumps(Stat, OldJumps, EndLabel, ContLabel)
	LoopJumpCount = OldJumps
	table.remove(Loops)
end

--// `Start` is the index in `Body` of the first statement the `continue` jumps over
-- from Compiler.cpp:validateContinueUntil
function Compiler.ValidateContinueUntil(Continue: number, Condition: number, Body: number, Start: number)
	const Statements = Nodes[Body].y

	UndefinedCandidates = {}
	UndefinedLocal = 0

	for Index = Start, Lists[Statements] do
		const Data = Nodes[Lists[Statements + Index]]
		const Kind = Data.x

		if Kind == StatLocal then
			const Vars = Data.y

			for At = Vars + 1, Vars + Lists[Vars] do
				UndefinedCandidates[Lists[At]] = true
			end
		elseif Kind == StatLocalFunction then
			UndefinedCandidates[Data.y] = true
		elseif Kind == StatClass then
			const Class = Tree.classes[Data.y]

			if Class.modifier ~= DeclareNone then
				UndefinedCandidates[Class.nameLocal] = true
			end
		end
	end

	WalkUndefinedLocal(Condition)

	if UndefinedLocal ~= 0 then
		RaiseAt(Locations[Condition], `Local {LocalNames[UndefinedLocal]} used in the repeat..until condition is undefined because continue statement on line {Locations[Continue].z + 1} jumps over it`)
	end
end

-- from Compiler.cpp:compileStatRepeat
function Compiler.CompileStatRepeat(Stat: number)
	const OldJumps = LoopJumpCount
	const OldLocals = LocalStackSize
	const Loop = { localOffset = OldLocals, localOffsetContinue = OldLocals, continueUsed = 0 }

	table.insert(Loops, Loop)
	HasLoops = true

	const LoopLabel = Builder.EmitLabel()
	const Data = Nodes[Stat]
	const Condition = Data.y
	const Body = Data.z
	const Statements = Nodes[Body].y
	const StatementCount = Lists[Statements]
	const OldTop = RegTop
	local ContinueValidated = false
	local ConditionLocals = 0

	for Index = 1, StatementCount do
		const Statement = Lists[Statements + Index]

		PopStatLocals(Body, Statement, OldLocals)
		Compiler.CompileStat(Statement)

		const ContinueUsed = Loop.continueUsed

		if ContinueUsed == 0 then
			Loop.localOffsetContinue = LocalStackSize
		elseif not ContinueValidated then
			Compiler.ValidateContinueUntil(ContinueUsed, Condition, Body, Index + 1)
			ContinueValidated = true
			ConditionLocals = LocalStackSize
		end
	end

	if ContinueValidated then
		SetDebugLineEnd(Locations[Lists[Statements + StatementCount]])
		CloseLocals(ConditionLocals)
		PopLocals(ConditionLocals)
	end

	const ContLabel = Builder.EmitLabel()
	local EndLabel = 0

	SetDebugLine(Locations[Condition])

	if Constants.IsConstantTrue(ExprConstants, Condition) then
		CloseLocals(OldLocals)
		EndLabel = Builder.EmitLabel()
	else
		const SkipJump: { number } = {}

		CompileConditionValue(Condition, nil, SkipJump, true)
		CloseLocals(OldLocals)

		const BackLabel = Builder.EmitLabel()

		Builder.EmitAD(LopJumpBack, 0, 0)

		const SkipLabel = Builder.EmitLabel()

		CloseLocals(OldLocals)
		EndLabel = Builder.EmitLabel()
		PatchJump(Stat, BackLabel, LoopLabel)
		PatchJumps(Stat, SkipJump, SkipLabel)
	end

	PopLocals(OldLocals)
	RegTop = OldTop
	PatchLoopJumps(Stat, OldJumps, EndLabel, ContLabel)
	LoopJumpCount = OldJumps
	table.remove(Loops)
end

-- from Compiler.cpp:compileStatReturn
function Compiler.CompileStatReturn(Stat: number)
	const List = Nodes[Stat].y
	const Count = Lists[List]

	if Count >= 255 then
		RaiseAt(Locations[Stat], "Exceeded return count limit; simplify the code to compile")
	end

	if CurrentDepth == 0 and #InlineFrames == 0 then
		HasModuleReturn = true
	end

	const OldTop = RegTop
	local Temp = 0
	local Consecutive = false
	local MultRet = false
	const FirstReg = if Count > 0 then GetExprLocalReg(Lists[List + 1]) else -1

	if FirstReg >= 0 then
		Temp = FirstReg
		Consecutive = true

		for Index = 2, Count do
			if GetExprLocalReg(Lists[List + Index]) ~= Temp + Index - 1 then
				Consecutive = false

				break
			end
		end
	end

	if not Consecutive and Count > 1 then
		local AllLocals = true

		for Index = 1, Count do
			if GetExprLocalReg(Lists[List + Index]) == -1 then
				AllLocals = false
			end
		end

		if AllLocals then
			const Base = GetExprLocalReg(Lists[List + 1])
			local Prefix = 1

			while Prefix < Count and GetExprLocalReg(Lists[List + Prefix + 1]) == Base + Prefix do
				Prefix += 1
			end

			if Base + Prefix == RegTop then
				AllocReg(Stat, Count - Prefix)

				for Index = Prefix, Count - 1 do
					Builder.EmitABC(LopMove, Base + Index, GetExprLocalReg(Lists[List + Index + 1]), 0)
				end

				Temp = Base
				Consecutive = true
			end
		end
	end

	if not Consecutive and Count == 1 and not IsExprMultRet(Lists[List + 1]) then
		Temp = CompileExprAutoTemp(Lists[List + 1], AllocReg(Stat, 1), InvalidReg)
	elseif not Consecutive and Count > 0 then
		Temp = AllocReg(Stat, Count)

		for Index = 1, Count do
			const Expression = Lists[List + Index]

			if Index == Count then
				MultRet = CompileExprTempMultRet(Expression, Temp + Index - 1)
			else
				CompileExprTempTop(Expression, Temp + Index - 1)
			end
		end
	end

	CloseLocals(0)

	if MultRet then
		HasMultiRet = true
	end

	Builder.EmitABC(LopReturn, Temp, if MultRet then 0 else Count + 1, 0)
	RegTop = OldTop
end

-- from Compiler.cpp:areLocalsRedundant
function Compiler.AreLocalsRedundant(Vars: number, Values: number): boolean
	if Lists[Values] > Lists[Vars] then
		return false
	end

	for At = Vars + 1, Vars + Lists[Vars] do
		const Local = Lists[At]

		if not ConstantLocals[Local] then
			return false
		end

		if LocalExported[Local] and ExportedTableCid == -1 then
			return false
		end
	end

	return true
end

-- from Compiler.cpp:compileStatLocal
function Compiler.CompileStatLocal(Stat: number)
	const Data = Nodes[Stat]
	const Vars = Data.y
	const Values = Data.z
	const VarCount = Lists[Vars]

	if OptimizationLevel >= 1 and Compiler.AreLocalsRedundant(Vars, Values) then
		return
	end

	if OptimizationLevel >= 1 and VarCount == 1 and Lists[Values] == 1 then
		const Local = Lists[Vars + 1]
		const Value = Lists[Values + 1]
		const Re = GetExprLocal(Value)

		if Re ~= 0 then
			const Binding = Nodes[Re].y
			const Reg = GetLocalReg(Binding)

			if Reg >= 0 and not Written[Local] and not Written[Binding] and not LocalExported[Local] and not LocalExported[Binding] then
				PushLocal(Local, Reg, DefaultAllocPc)

				return
			end
		end

		const Frame = InlineFrames[#InlineFrames]

		if Frame and Frame.resultLocal == Local then
			CompileExprTemp(Value, Frame.target)
			PushLocal(Local, Frame.target, DefaultAllocPc)

			return
		end

		const Reused = TryReuseLocalReg(Local)

		if Reused >= 0 then
			const AllocPc = Builder.GetDebugPc()

			CompileExprTemp(Value, Reused)
			PushLocal(Local, Reused, AllocPc)

			return
		end
	end

	const VarsReg = AllocReg(Stat, VarCount)
	const AllocPc = Builder.GetDebugPc()

	CompileExprListTemp(Values, VarsReg, VarCount, true)

	for Index = 1, VarCount do
		const Local = Lists[Vars + Index]

		if LocalExported[Local] and (not ConstantLocals[Local] or ExportedTableCid == -1) then
			EnsureExportTable(Stat)

			const Name = LocalNames[Local]
			const Cid = Builder.AddConstantString(Name)

			if Cid < 0 then
				RaiseAt(Tree.localLocations[Local], ConstantLimitMessage)
			end

			const TableReg = GetExportTableReg(Stat)

			Builder.EmitABC(LopSetTableKS, VarsReg + Index - 1, TableReg, Builder.GetStringHash(Name))
			Builder.EmitAux(Cid)
		else
			PushLocal(Local, VarsReg + Index - 1, AllocPc)
		end
	end
end

-- from Compiler.cpp:compileStatFor
function Compiler.CompileStatFor(Stat: number)
	const Data = Nodes[Stat]
	const Rest = Nodes[Stat + 1]
	const Var = Data.y
	const From = Data.z
	const To = Rest.x
	const Step = Rest.y
	const OldTop = RegTop

	if OptimizationLevel >= 2 and IsConstant(To) and IsConstant(From) and (Step == 0 or IsConstant(Step)) then
		if Compiler.TryCompileUnrolledFor(Stat) then
			RegTop = OldTop

			return
		end
	end

	const OldLocals = LocalStackSize
	const OldJumps = LoopJumpCount

	table.insert(Loops, { localOffset = OldLocals, localOffsetContinue = OldLocals, continueUsed = 0 })
	HasLoops = true

	const Regs = AllocReg(Stat, 3)
	local VarReg = Regs + 2
	const VarRegAllocPc = Builder.GetDebugPc()

	if Written[Var] then
		VarReg = AllocReg(Stat, 1)
	end

	CompileExprTemp(From, Regs + 2)
	CompileExprTemp(To, Regs)

	if Step ~= 0 then
		CompileExprTemp(Step, Regs + 1)
	else
		Builder.EmitABC(LopLoadN, Regs + 1, 1, 0)
	end

	const ForLabel = Builder.EmitLabel()

	Builder.EmitAD(LopForNPrep, Regs, 0)

	const LoopLabel = Builder.EmitLabel()

	if VarReg ~= Regs + 2 then
		Builder.EmitABC(LopMove, VarReg, Regs + 2, 0)
	end

	PushLocal(Var, VarReg, VarRegAllocPc)
	Compiler.CompileStat(Rest.z)
	CloseLocals(OldLocals)
	PopLocals(OldLocals)
	SetDebugLine(Locations[Stat])

	const ContLabel = Builder.EmitLabel()
	const BackLabel = Builder.EmitLabel()

	Builder.EmitAD(LopForNLoop, Regs, 0)

	const EndLabel = Builder.EmitLabel()

	PatchJump(Stat, ForLabel, EndLabel)
	PatchJump(Stat, BackLabel, LoopLabel)
	PatchLoopJumps(Stat, OldJumps, EndLabel, ContLabel)
	LoopJumpCount = OldJumps
	table.remove(Loops)
	RegTop = OldTop
end

-- from Compiler.cpp:compileStatForIn
function Compiler.CompileStatForIn(Stat: number)
	const OldTop = RegTop
	const OldLocals = LocalStackSize
	const OldJumps = LoopJumpCount
	const Data = Nodes[Stat]
	const Vars = Data.y
	const Values = Data.z
	const VarCount = Lists[Vars]
	const ValueCount = Lists[Values]

	table.insert(Loops, { localOffset = OldLocals, localOffsetContinue = OldLocals, continueUsed = 0 })
	HasLoops = true

	const Regs = AllocReg(Stat, 3)

	CompileExprListTemp(Values, Regs, 3, true)

	const VarsReg = AllocReg(Stat, math.max(VarCount, 2))
	const VarsAllocPc = Builder.GetDebugPc()
	local SkipOp = LopForGPrep

	if OptimizationLevel >= 1 and VarCount <= 2 then
		const First = Lists[Values + 1]
		const FirstData = Nodes[First]

		if ValueCount == 1 and (FirstData.x == ExprCall or FirstData.x == ExprMethodCall) then
			const Found = Builtins.GetBuiltin(Tree, FirstData.y, Globals, Variables)

			if Found.object == nil and Found.method == "ipairs" then
				SkipOp = LopForGPrepINext
			elseif Found.object == nil and Found.method == "pairs" then
				SkipOp = LopForGPrepNext
			end
		elseif ValueCount == 2 and not GetfenvUsed and not SetfenvUsed then
			const Found = Builtins.GetBuiltin(Tree, First, Globals, Variables)

			if Found.object == nil and Found.method == "next" then
				SkipOp = LopForGPrepNext
			end
		end
	end

	const SkipLabel = Builder.EmitLabel()

	Builder.EmitAD(SkipOp, Regs, 0)

	const LoopLabel = Builder.EmitLabel()

	for Index = 1, VarCount do
		PushLocal(Lists[Vars + Index], VarsReg + Index - 1, VarsAllocPc)
	end

	Compiler.CompileStat(Nodes[Stat + 1].x)
	CloseLocals(OldLocals)
	PopLocals(OldLocals)
	SetDebugLine(Locations[Stat])

	const ContLabel = Builder.EmitLabel()
	const BackLabel = Builder.EmitLabel()

	Builder.EmitAD(LopForGLoop, Regs, 0)
	Builder.EmitAux((if SkipOp == LopForGPrepINext then 0x80000000 else 0) + VarCount)

	const EndLabel = Builder.EmitLabel()

	PatchJump(Stat, SkipLabel, BackLabel)
	PatchJump(Stat, BackLabel, LoopLabel)
	PatchLoopJumps(Stat, OldJumps, EndLabel, ContLabel)
	LoopJumpCount = OldJumps
	table.remove(Loops)
	RegTop = OldTop
end

--// returns the conflict register of each target, `InvalidReg` when it has none; `Values` is a list
-- from Compiler.cpp:resolveAssignConflicts
function Compiler.ResolveAssignConflicts(Stat: number, Kinds: { number }, Regs: { number }, Indices: { number }, Values: number): { number }
	const VarCount = #Kinds
	const ValueCount = Lists[Values]

	buffer.fill(AssignedRegs, 0, 0)
	buffer.fill(ConflictRegs, 0, 0)

	for Index = 1, VarCount do
		if Kinds[Index] == LValueLocal then
			if Index <= ValueCount then
				WalkAssignConflicts(Lists[Values + Index])
			end

			buffer.writeu8(AssignedRegs, Regs[Index], 1)
		end
	end

	for Index = 1, VarCount do
		if Kinds[Index] ~= LValueLocal and Index <= ValueCount then
			WalkAssignConflicts(Lists[Values + Index])
		end
	end

	for Index = VarCount + 1, ValueCount do
		WalkAssignConflicts(Lists[Values + Index])
	end

	for Index = 1, VarCount do
		const Kind = Kinds[Index]

		if (Kind == LValueIndexName or Kind == LValueIndexNumber or Kind == LValueIndexExpr or Kind == LValuePrivateField) and buffer.readu8(AssignedRegs, Regs[Index]) ~= 0 then
			buffer.writeu8(ConflictRegs, Regs[Index], 1)
		end

		if Kind == LValueIndexExpr and buffer.readu8(AssignedRegs, Indices[Index]) ~= 0 then
			buffer.writeu8(ConflictRegs, Indices[Index], 1)
		end
	end

	const Conflicts: { number } = {}

	for Index = 1, VarCount do
		if Kinds[Index] == LValueLocal and buffer.readu8(ConflictRegs, Regs[Index]) ~= 0 then
			Conflicts[Index] = AllocReg(Stat, 1)
		else
			Conflicts[Index] = InvalidReg
		end
	end

	return Conflicts
end

-- from Compiler.cpp:compileStatAssign
function Compiler.CompileStatAssign(Stat: number)
	const Data = Nodes[Stat]
	const OldTop = RegTop
	const Targets = Data.y
	const Values = Data.z
	const VarCount = Lists[Targets]
	const ValueCount = Lists[Values]

	if VarCount == 1 and ValueCount == 1 then
		const Target = Lists[Targets + 1]
		const Kind, Reg, Index, Name, Location = CompileLValue(Target)

		if Kind == LValueLocal then
			Compiler.CompileExpr(Lists[Values + 1], Reg, false)
		else
			const Source = CompileExprAuto(Lists[Values + 1])

			SetDebugLine(Locations[Target])
			CompileAssign(Kind, Reg, Index, Name, Location, Source, Target)
		end

		RegTop = OldTop

		return
	end

	const Kinds: { number } = {}
	const Regs: { number } = {}
	const Indices: { number } = {}
	const Names: { string } = {}
	const LvLocations: { vector } = {}
	const ValueRegs: { number } = {}

	for Index = 1, VarCount do
		Kinds[Index], Regs[Index], Indices[Index], Names[Index], LvLocations[Index] = CompileLValue(Lists[Targets + Index])
	end

	const Conflicts = Compiler.ResolveAssignConflicts(Stat, Kinds, Regs, Indices, Values)

	for Index = 1, math.min(VarCount, ValueCount) do
		const Value = Lists[Values + Index]

		if Index == ValueCount and VarCount > ValueCount then
			const Rest = VarCount - ValueCount + 1
			const Temp = AllocReg(Stat, Rest)

			CompileExprTempN(Value, Temp, Rest, true)

			for Other = Index, VarCount do
				ValueRegs[Other] = Temp + Other - Index
			end
		elseif Kinds[Index] == LValueLocal then
			ValueRegs[Index] = if Conflicts[Index] == InvalidReg then Regs[Index] else Conflicts[Index]
			Compiler.CompileExpr(Value, ValueRegs[Index], false)
		else
			ValueRegs[Index] = CompileExprAuto(Value)
		end
	end

	for Index = VarCount + 1, ValueCount do
		CompileExprSide(Lists[Values + Index])
	end

	for Index = 1, VarCount do
		if Kinds[Index] ~= LValueLocal then
			SetDebugLine(LvLocations[Index])
			CompileAssign(Kinds[Index], Regs[Index], Indices[Index], Names[Index], LvLocations[Index], ValueRegs[Index], Lists[Targets + Index])
		end
	end

	for Index = 1, VarCount do
		if Kinds[Index] == LValueLocal and ValueRegs[Index] ~= Regs[Index] then
			Builder.EmitABC(LopMove, Regs[Index], ValueRegs[Index], 0)
		end
	end

	RegTop = OldTop
end

-- from Compiler.cpp:compileStatCompoundAssign
function Compiler.CompileStatCompoundAssign(Stat: number)
	const Data = Nodes[Stat]
	const Var = Data.y
	const Value = Data.z
	const OldTop = RegTop
	const Kind, Reg, Index, Name, Location = CompileLValue(Var)
	const Target = if Kind == LValueLocal then Reg else AllocReg(Stat, 1)
	const Op = Data.x - FirstCompound

	if Op <= BinaryPow then
		if Kind ~= LValueLocal then
			CompileLValueUse(Kind, Reg, Index, Name, Location, Target, false, Var)
		end

		const Rc = GetConstantNumber(Value)

		if Rc >= 0 and Rc <= 255 then
			Builder.EmitABC(GetBinaryOpArith(Op, true), Target, Target, Rc)
		else
			const Rr = CompileExprAuto(Value)

			Builder.EmitABC(GetBinaryOpArith(Op, false), Target, Target, Rr)

			if Kind ~= LValueLocal then
				HintTemporaryRegType(Var, Target, TypeNumber, 1)
			end

			HintTemporaryExprRegType(Value, Rr, TypeNumber, 1)
		end
	else
		const Args = { Value }

		UnrollConcats(Args)

		const Regs = AllocReg(Stat, 1 + #Args)

		CompileLValueUse(Kind, Reg, Index, Name, Location, Regs, false, Var)

		for ArgIndex, Argument in Args do
			CompileExprTempTop(Argument, Regs + ArgIndex)
		end

		Builder.EmitABC(LopConcat, Target, Regs, Regs + #Args)
	end

	if Kind ~= LValueLocal then
		CompileAssign(Kind, Reg, Index, Name, Location, Target, Var)
	end

	RegTop = OldTop
end

-- from Compiler.cpp:compileStatFunction
function Compiler.CompileStatFunction(Stat: number)
	const Data = Nodes[Stat]
	const Target = Data.y
	const Func = Data.z
	const LocalReg = GetExprLocalReg(Target)

	if LocalReg >= 0 then
		Compiler.CompileExpr(Func, LocalReg, false)

		return
	end

	const OldTop = RegTop
	const Reg = AllocReg(Stat, 1)

	CompileExprTemp(Func, Reg)

	const Kind, LvReg, Index, Name, Location = CompileLValue(Target)

	CompileAssign(Kind, LvReg, Index, Name, Location, Reg, Target)
	RegTop = OldTop
end

-- from Compiler.cpp:compileStat
function Compiler.CompileStatLocalFunction(Stat: number)
	const Data = Nodes[Stat]
	const Binding = Data.y
	local Var = TryReuseLocalReg(Binding)

	if Var < 0 then
		Var = AllocReg(Stat, 1)
	end

	PushLocal(Binding, Var, DefaultAllocPc)
	CompileExprFunction(Data.z, Var)

	LocalDebugPcs[Binding] = Builder.GetDebugPc()
end

--// returns the member's offset plus 256 when it is static, and the class's nesting level in `ClassState.currClasses`
-- from Compiler.cpp:computePrivateFieldInfo
function Compiler.ComputePrivateFieldInfo(Name: string, Location: vector): (number, number)
	const Classes = ClassState.currClasses :: { number }

	for Level = #Classes, 1, -1 do
		const Offsets = ClassState.classPrivateFieldOffsets[Classes[Level]]

		if Offsets then
			if const Bits = Offsets[Name] then
				return Bits, Level - 1
			end
		end
	end

	return RaiseAt(Location, "Attempt to access undefined private field"), 0
end

-- from Compiler.cpp:compilePrivateFieldAccess
function Compiler.CompilePrivateFieldAccess(Expr: number, Target: number, Source: number, Namecall: boolean)
	const Bits, Level = Compiler.ComputePrivateFieldInfo(Strings[Nodes[Expr].z], Locations[Expr])

	Builder.EmitABC(LopGetPrivateField, Target, Source, Level)
	Builder.EmitAux(if Namecall then Bits + 512 else Bits)
end

-- from Compiler.cpp:compileClassObject
function Compiler.CompileClassObject(Stat: number, Dest: number)
	const OldTop = RegTop
	const Class = Tree.classes[Nodes[Stat].y]
	const Super = Class.super
	--// the low bit of C tells an open class
	const OpenBit = if Class.open then 1 else 0

	if Super ~= 0 then
		const SuperReg = GetExprLocalReg(Super)
		const SuperDest = AllocReg(Stat, if SuperReg < 0 then 1 else 0)

		if SuperReg >= 0 then
			Builder.EmitABC(LopNewClass, Dest, SuperReg, OpenBit)
		else
			Compiler.CompileExpr(Super, SuperDest, false)
			Builder.EmitABC(LopNewClass, Dest, SuperDest, OpenBit)
		end
	else
		Builder.EmitABC(LopNewClass, Dest, InvalidReg, OpenBit)
	end

	--// the shape constant is patched in once every member is known
	const AuxLabel = Builder.EmitLabel()

	Builder.EmitAux(0xDEADBEEF)

	const ClassName = Builder.AddConstantString(Class.name)

	if ClassName < 0 then
		RaiseAt(if Class.nameExpr ~= 0 then Locations[Class.nameExpr] else Tree.localLocations[Class.nameLocal], ConstantLimitMessage)
	end

	const Temp = AllocReg(Stat, 1)
	const PropertyNames: { number } = {}
	const MethodNames: { number } = {}
	local PrivateInstanceCount = 0
	local PrivateStaticCount = 0
	local HasExplicitConstructor = false

	for _, Member in Class.members do
		const Func = Member.func

		if Func == 0 then
			if Member.private then
				PrivateInstanceCount += 1
			else
				const Cid = Builder.AddConstantString(Member.name)

				if Cid < 0 then
					RaiseAt(Member.location, ConstantLimitMessage)
				end

				table.insert(PropertyNames, Cid)
			end

			continue
		end

		CompileExprFunction(Func, Temp, Dest)

		if Member.private then
			Builder.EmitABC(LopNewClassMember, Dest, ClassMemberPrivate, Temp)
			Builder.EmitAux(PrivateStaticCount)
			PrivateStaticCount += 1
		else
			const Cid = Builder.AddConstantString(Member.name)

			if Cid < 0 then
				RaiseAt(Locations[Func], ConstantLimitMessage)
			end

			table.insert(MethodNames, Cid)
			Builder.EmitABC(LopNewClassMember, Dest, ClassMemberPublic, Temp)
			Builder.EmitAux(Cid)
		end

		if Member.name == "__init" then
			HasExplicitConstructor = true
		end
	end

	--// every class has a constructor
	if not HasExplicitConstructor then
		const Cid = Builder.AddConstantString("__init")

		if Cid < 0 then
			RaiseAt(Locations[Stat], ConstantLimitMessage)
		end

		table.insert(MethodNames, Cid)
	end

	const Shape = Builder.AddClassShape(ClassName, PrivateInstanceCount, PrivateStaticCount, PropertyNames, MethodNames)

	if Shape < 0 then
		RaiseAt(Locations[Stat], ConstantLimitMessage)
	end

	Builder.PatchAux(AuxLabel, Shape)
	RegTop = OldTop
end

-- from Compiler.cpp:compileClassDeclaration
function Compiler.CompileClassDeclaration(Stat: number)
	const Class = Tree.classes[Nodes[Stat].y]
	const Modifier = Class.modifier

	if Modifier == DeclareNone then
		const NameExpr = Class.nameExpr
		const Reg = GetExprLocalReg(NameExpr)

		--// the class can be built in the local's register unless the superclass lives there
		if Reg >= 0 and (Class.super == 0 or Reg ~= GetExprLocalReg(Class.super)) then
			Compiler.CompileClassObject(Stat, Reg)

			return
		end

		const OldTop = RegTop
		const Source = AllocReg(Stat, 1)

		Compiler.CompileClassObject(Stat, Source)

		const Kind, LvReg, LvIndex, LvName, LvLocation = CompileLValue(NameExpr)

		CompileAssign(Kind, LvReg, LvIndex, LvName, LvLocation, Source, NameExpr)
		RegTop = OldTop

		return
	end

	const Local = Class.nameLocal
	const Reg = AllocReg(Stat, 1)

	PushLocal(Local, Reg, DefaultAllocPc)

	if Modifier == DeclareExport then
		CheckExportedLocal(Local, Locations[Stat])
		EnsureExportTable(Stat)
		table.insert(ClassState.exportedClasses, Local)
		ClassState.exportedClassRegs[Local] = Reg
	end

	Compiler.CompileClassObject(Stat, Reg)
end

-- from Compiler.cpp:compileExportTable
--// runs for the main function only
function Compiler.CompileExportTable()
	const LocNode = Tree.main
	local TableReg = 0

	if not IsExportsEmpty() then
		EnsureExportTable(LocNode)
		TableReg = GetLocalReg(ExportTableLocal)

		--// upstream walks a map hashed by node address; this uses declaration order
		for _, ClassLocal in ClassState.exportedClasses do
			const Name = LocalNames[ClassLocal]
			const Cid = Builder.AddConstantString(Name)

			if Cid < 0 then
				RaiseAt(Locations[LocNode], ConstantLimitMessage)
			end

			Builder.EmitABC(LopSetTableKS, ClassState.exportedClassRegs[ClassLocal], TableReg, Builder.GetStringHash(Name))
			Builder.EmitAux(Cid)
		end

		--// upstream walks a set hashed by node address, so its order varies between runs; this uses declaration order
		for _, FuncLocal in ExportedVariables do
			if not ExportedFunctions[FuncLocal] then
				continue
			end

			const Name = LocalNames[FuncLocal]
			const Cid = Builder.AddConstantString(Name)

			if Cid < 0 then
				RaiseAt(Tree.localLocations[FuncLocal], ConstantLimitMessage)
			end

			Builder.EmitABC(LopSetTableKS, bit32.band(GetLocalReg(FuncLocal), 0xff), TableReg, Builder.GetStringHash(Name))
			Builder.EmitAux(Cid)
		end
	else
		TableReg = AllocReg(LocNode, 1)
		Builder.EmitABC(LopNewTable, TableReg, 0, 0)
		Builder.EmitAux(0)
	end

	const FreezeReg = AllocReg(LocNode, 2)
	const FreezeCid = Builder.AddConstantString("freeze")

	if FreezeCid < 0 then
		RaiseAt(Locations[LocNode], ConstantLimitMessage)
	end

	const TableCid = Builder.AddConstantString("table")

	if TableCid < 0 then
		RaiseAt(Locations[LocNode], ConstantLimitMessage)
	end

	local GetGlobalFallback = true

	if TableCid < 1024 and FreezeCid < 1024 then
		const Iid = Builder.GetImportId(TableCid, FreezeCid)
		const Cid = Builder.AddImport(Iid)

		if Cid >= 0 and Cid < 32768 then
			Builder.EmitAD(LopGetImport, FreezeReg, Cid)
			Builder.EmitAux(Iid)
			GetGlobalFallback = false
		end
	end

	if GetGlobalFallback then
		Builder.EmitABC(LopGetGlobal, FreezeReg, 0, Builder.GetStringHash("table"))
		Builder.EmitAux(TableCid)
		Builder.EmitABC(LopGetTableKS, FreezeReg, FreezeReg, Builder.GetStringHash("freeze"))
		Builder.EmitAux(FreezeCid)
	end

	Builder.EmitABC(LopMove, FreezeReg + 1, TableReg, 0)
	Builder.EmitABC(LopCall, FreezeReg, 2, 2)
	CloseLocals(0)
	Builder.EmitABC(LopReturn, FreezeReg, 2, 0)
end

--// returns the function id and its proto flags
-- from Compiler.cpp:compileFunction
function Compiler.CompileFunction(Func: number, InitialFlags: number): (number, number)
	const Data = Nodes[Func]
	const Record = Records[Data.z]
	const Location = Locations[Func]
	const Depth = Record.functionDepth
	local ProtoFlags = InitialFlags

	CurrentDepth = Depth

	if AtTopLevel() then
		BuildExportTableShape()
	end

	--// the enclosing classes take the first upvalue indices
	if const Classes = ClassState.enclosingClasses[Func] then
		for _ = 1, #Classes do
			table.insert(Upvals, 0)
		end
	end

	const OldTop = RegTop
	const Args = Record.args
	const ParamCount = Lists[Args]
	const SelfLocal = Record.self
	const SelfCount = if SelfLocal ~= 0 then 1 else 0
	const Fid = Builder.BeginFunction(SelfCount + ParamCount, Record.vararg)

	SetDebugLine(Location)

	if Record.vararg then
		Builder.EmitABC(LopPrepVarargs, SelfCount + ParamCount, 0, 0)
	end

	const ArgsReg = AllocReg(Func, SelfCount + ParamCount)

	if SelfLocal ~= 0 then
		PushLocal(SelfLocal, ArgsReg, DefaultAllocPc)
	end

	for Index = 1, ParamCount do
		PushLocal(Lists[Args + Index], ArgsReg + SelfCount + Index - 1, DefaultAllocPc)
	end

	ArgCount = LocalStackSize

	const Body = Data.y
	const Statements = Nodes[Body].y
	local TerminatesEarly = false

	for At = Statements + 1, Statements + Lists[Statements] do
		const BodyStat = Lists[At]

		PopStatLocals(Body, BodyStat, 0)
		Compiler.CompileStat(BodyStat)

		if AlwaysTerminates(BodyStat) then
			TerminatesEarly = true

			break
		end
	end

	SetDebugLineEnd(Locations[Body])

	if not IsExportsEmpty() and AtTopLevel() then
		Compiler.CompileExportTable()
	elseif HasTypeExports and not HasModuleReturn and AtTopLevel() then
		Compiler.CompileExportTable()
	elseif not TerminatesEarly then
		CloseLocals(0)
		Builder.EmitABC(LopReturn, 0, 1, 0)
	end

	Builder.SetDebugFunctionLineDefined(Location.z + 1)

	if DebugLevel >= 1 then
		if const DebugName = Record.debugname then
			Builder.SetDebugFunctionName(DebugName)
		end
	end

	if DebugLevel >= 2 then
		const Classes = ClassState.enclosingClasses[Func]

		for Index, Upvalue in Upvals do
			Builder.PushDebugUpvalue(if Upvalue == 0 then Tree.classes[(Classes :: { number })[Index]].name else GetLocalName(Upvalue))
		end
	end

	if TypeInfoLevel >= 1 then
		for _, Upvalue in Upvals do
			Builder.PushUpvalueTypeInfo(LocalTypes[Upvalue] or TypeAny)
		end
	end

	if OptimizationLevel >= 1 then
		Builder.FoldJumps()
	end

	const HasLongJumpError = select(2, Builder.ExpandJumps())

	if HasLongJumpError then
		RaiseAt(Location, JumpLimitMessage)
	end

	PopLocals(0)

	if Builder.GetInstructionCount() > MaxInstructionCount then
		RaiseAt(Location, "Exceeded function instruction limit; split the function into parts to compile")
	end

	if const FunctionType = FunctionTypes[Func] then
		Builder.SetFunctionTypeInfo(FunctionType)
	end

	if Depth == 0 and not HasLoops then
		ProtoFlags = bit32.bor(ProtoFlags, ProtoNativeCold)
	end

	if Record.native then
		ProtoFlags = bit32.bor(ProtoFlags, ProtoNativeFunction)
	end

	if not IsExportsEmpty() and Depth == 0 then
		ProtoFlags = bit32.bor(ProtoFlags, ProtoUsesExport)
	end

	if HasTypeExports and not HasModuleReturn and Depth == 0 then
		ProtoFlags = bit32.bor(ProtoFlags, ProtoUsesExport)
	end

	const IsInlinable = not HasMultiRet and not GetfenvUsed and not SetfenvUsed and not HasRequire and not Record.noInline
	const Parameters = table.move(Lists, Args + 1, Args + ParamCount, 1, table.create(ParamCount) :: { number })
	local Cost: buffer? = nil

	if IsInlinable and #Upvals == 0 then
		ProtoFlags = bit32.bor(ProtoFlags, ProtoInlinable)
		Cost = CostModel.ModelCost(Tree, Body, Parameters, BuiltinCalls, ExprConstants)
	end

	Builder.EndFunction(StackSize, #Upvals, ProtoFlags, Cost)

	const Info = {
		id = Fid,
		upvals = Upvals,
		costModel = nil :: buffer?,
		stackSize = 0,
		canInline = false,
		returnsOne = false,
		returnKind = ReturnNone,
		returnLocal = 0,
		returnLocalCaptured = false,
	}

	Functions[Func] = Info

	if OptimizationLevel >= 2 and not Record.vararg and SelfLocal == 0 and not GetfenvUsed and not SetfenvUsed then
		Info.canInline = not Record.noInline
		Info.stackSize = StackSize
		Info.costModel = Cost or CostModel.ModelCost(Tree, Body, Parameters, BuiltinCalls, ExprConstants)

		if AlwaysTerminates(Body) then
			ReturnArgs = Args
			ReturnsOne = true
			ReturnKindFound = ReturnNone
			ReturnLocalFound = 0
			WalkReturns(Body)
			Info.returnsOne = ReturnsOne
			Info.returnKind = ReturnKindFound
			Info.returnLocal = ReturnLocalFound

			if ReturnLocalFound ~= 0 and LocalCaptured[ReturnLocalFound] then
				Info.returnLocalCaptured = true
			end
		end
	end

	Upvals = {}
	StackSize = 0
	FreeLocalRegs = {}
	ArgCount = 0
	HasLoops = false
	HasMultiRet = false
	HasRequire = false
	CurrentDepth = -1
	RegTop = OldTop

	return Fid, ProtoFlags
end

-- from Compiler.cpp:compileExprCall
function Compiler.CompileExprCall(Expr: number, Target: number, TargetCount: number, TargetTop: boolean, MultRet: boolean)
	SetDebugLine(Locations[Expr])

	const Data = Nodes[Expr]
	const Func = Data.y
	const FuncData = Nodes[Func]
	const IsSelf = Data.x == ExprMethodCall

	if not IsSelf and FuncData.x == ExprGlobal and Strings[FuncData.y] == "require" then
		HasRequire = true
	end

	if OptimizationLevel >= 2 and not IsSelf then
		const Inlined = GetFunctionExpr(Func)
		const Info = if Inlined ~= 0 then Functions[Inlined] else nil

		if Info and Info.canInline and TryCompileInlinedCall(Expr, Inlined, Target, TargetCount, MultRet) then
			return
		end
	end

	const OldTop = RegTop
	const Args = Data.z
	const ArgumentCount = Lists[Args]
	const SelfCount = if IsSelf then 1 else 0
	const RegCount = math.max(1 + SelfCount + ArgumentCount, TargetCount)
	const Regs = if TargetTop then AllocReg(Expr, RegCount - TargetCount) - TargetCount else AllocReg(Expr, RegCount)
	local SelfReg = 0
	local Bfid = -1

	if OptimizationLevel >= 1 and not IsSelf then
		const Found = BuiltinCalls[Expr]

		if Found and Found ~= 0 then
			Bfid = Found
		end
	end

	if Bfid == BuiltinSelectVararg then
		if not MultRet and TargetCount == 1 then
			CompileExprSelectVararg(Expr, Target, TargetCount, TargetTop, MultRet, Regs)
			RegTop = OldTop

			return
		end

		Bfid = -1
	end

	if Bfid == BuiltinBit32Extract and ArgumentCount == 3 and IsConstant(Lists[Args + 2]) and IsConstant(Lists[Args + 3]) then
		const Fc = ExprConstants[Lists[Args + 2]] :: Constant
		const Wc = ExprConstants[Lists[Args + 3]] :: Constant
		const Fi = if Fc.kind == ConstantNumber then math.modf(Fc.value :: number) else -1
		const Wi = if Wc.kind == ConstantNumber then math.modf(Wc.value :: number) else -1

		if Fi >= 0 and Wi > 0 and Fi + Wi <= 32 then
			const Cid = Builder.AddConstantNumber(Fi + (Wi - 1) * 32)

			if Cid < 0 then
				RaiseAt(Locations[Expr], ConstantLimitMessage)
			end

			CompileExprFastcallN(Expr, Target, TargetCount, TargetTop, MultRet, Regs, BuiltinBit32ExtractK, Cid)
			RegTop = OldTop

			return
		end
	end

	local MaxFastcallArgs = 2

	if Bfid >= 0 and ArgumentCount == 3 then
		for At = Args + 1, Args + ArgumentCount do
			if GetExprLocalReg(Lists[At]) >= 0 then
				MaxFastcallArgs = 3

				break
			end
		end
	end

	if Bfid >= 0 and ArgumentCount >= 1 and ArgumentCount <= MaxFastcallArgs then
		if not IsExprMultRet(Lists[Args + ArgumentCount]) then
			CompileExprFastcallN(Expr, Target, TargetCount, TargetTop, MultRet, Regs, Bfid, -1)
			RegTop = OldTop

			return
		elseif OptimizationLevel >= 2 then
			const Params = Builtins.GetBuiltinInfo(Bfid)
			const Flags = select(3, Builtins.GetBuiltinInfo(Bfid))

			if ArgumentCount == Params and bit32.btest(Flags, BuiltinNoneSafe) then
				CompileExprFastcallN(Expr, Target, TargetCount, TargetTop, MultRet, Regs, Bfid, -1)
				RegTop = OldTop

				return
			end
		end
	end

	local FastPcallId = -1

	if OptimizationLevel >= 1 and not IsSelf and FuncData.x == ExprGlobal then
		const Name = Strings[FuncData.y]

		if CanImport(Name) then
			if Name == "pcall" and ArgumentCount >= 1 then
				FastPcallId = 0
			elseif Name == "xpcall" and ArgumentCount >= 2 then
				FastPcallId = 1
			end
		end
	end

	if IsSelf then
		const Object = FuncData.y
		const Reg = GetExprLocalReg(Object)

		if Reg >= 0 then
			SelfReg = Reg
		else
			SelfReg = Regs
			CompileExprTempTop(Object, SelfReg)
		end
	elseif Bfid < 0 and FastPcallId < 0 then
		CompileExprTempTop(Func, Regs)
	end

	local MultCall = false
	local ConstructCall = false

	if ClassState.userDefinedClasses and not IsSelf and Bfid < 0 and FastPcallId < 0 and Tree.tableCalls[Expr] then
		const CallTop = RegTop

		--// registers past the argument are scratch
		RegTop = Regs + 2
		CompileExprTable(Lists[Args + 1], Regs + 1, true, Regs)
		RegTop = CallTop
		ConstructCall = true
	else
		for Index = 1, ArgumentCount do
			const Argument = Lists[Args + Index]

			if Index == ArgumentCount then
				MultCall = CompileExprTempMultRet(Argument, Regs + SelfCount + Index)
			else
				CompileExprTempTop(Argument, Regs + SelfCount + Index)
			end
		end
	end

	SetDebugLineEnd(Locations[Func])

	if IsSelf then
		--// the method is an `ExprIndexName`, whose next slot holds the location of its index
		const Name = Strings[FuncData.z]

		SetDebugLine(Nodes[Func + 1])

		if Tree.privateAccess[Func] then
			Compiler.CompilePrivateFieldAccess(Func, Regs, SelfReg, true)
		else
			const Cid = Builder.AddConstantString(Name)

			if Cid < 0 then
				RaiseAt(Locations[Func], ConstantLimitMessage)
			end

			Builder.EmitABC(LopNamecall, Regs, SelfReg, Builder.GetStringHash(Name))
			Builder.EmitAux(Cid)
			HintTemporaryExprRegType(FuncData.y, SelfReg, TypeTable, 2)
		end
	elseif Bfid >= 0 or FastPcallId >= 0 then
		const FastcallLabel = Builder.EmitLabel()

		if FastPcallId >= 0 then
			Builder.EmitABC(LopFastPCall, FastPcallId, ArgumentCount - (if MultCall then 1 else 0), 0)
		else
			Builder.EmitABC(LopFastCall, Bfid, 0, 0)
		end

		CompileExprTemp(Func, Regs)

		const CallLabel = Builder.EmitLabel()

		if not Builder.PatchSkipC(FastcallLabel, CallLabel) then
			RaiseAt(Locations[Func], JumpLimitMessage)
		end
	end

	const JumpLabel = Builder.EmitLabel()

	if ConstructCall then
		Builder.EmitABC(LopFinConstruct, Regs + 1, 0, 0)
	end

	const CallLabel = Builder.EmitLabel()
	const ArgumentsOperand = if MultCall then 0 else SelfCount + ArgumentCount + 1
	const ResultsOperand = if MultRet then 0 else TargetCount + 1
	const CanInline = CurrentDepth ~= 0 and not MultCall and not MultRet

	if Bfid < 0 and FastPcallId < 0 and CanInline and not ConstructCall then
		const FeedbackSlot = Builder.AddCallTargetSlot(Builder.GetInstructionCount())

		Builder.EmitABC(LopCallFB, Regs, ArgumentsOperand, ResultsOperand)
		Builder.EmitAux(FeedbackSlot)
	else
		Builder.EmitABC(LopCall, Regs, ArgumentsOperand, ResultsOperand)
	end

	--// `FINCONSTRUCT` holds the distance to its call
	if ConstructCall and not Builder.PatchSkipC(JumpLabel, CallLabel) then
		RaiseAt(Locations[Expr], JumpLimitMessage)
	end

	MoveCallResults(Target, TargetCount, TargetTop, Regs)
	RegTop = OldTop
end

-- from Compiler.cpp:compileExpr
function Compiler.CompileExpr(Node: number, Target: number, TargetTemp: boolean)
	SetDebugLine(Locations[Node])

	const Value = ExprConstants[Node]

	if Value and Value.kind ~= ConstantUnknown then
		CompileExprConstant(Node, Value, Target)

		return
	end

	const Data = Nodes[Node]
	const Kind = Data.x

	if Kind == ExprLocal then
		const Local = Data.y

		if LocalExported[Local] and not ClassState.exportedClassRegs[Local] and not ExportedFunctions[Local] then
			const Name = LocalNames[Local]
			const Cid = Builder.AddConstantString(Name)

			if Cid < 0 then
				RaiseAt(Locations[Node], ConstantLimitMessage)
			end

			const TableReg = GetLocalReg(ExportTableLocal)

			if TableReg >= 0 then
				Builder.EmitABC(LopGetTableKS, Target, TableReg, Builder.GetStringHash(Name))
				Builder.EmitAux(Cid)
			else
				Builder.EmitABC(LopGetUpval, Target, GetUpval(ExportTableLocal), 0)
				Builder.EmitABC(LopGetTableKS, Target, Target, Builder.GetStringHash(Name))
				Builder.EmitAux(Cid)
			end
		else
			const Reg = GetLocalReg(Local)

			if Reg >= 0 then
				if OptimizationLevel == 0 or Target ~= Reg then
					Builder.EmitABC(LopMove, Target, Reg, 0)
				end
			else
				Builder.EmitABC(LopGetUpval, Target, GetUpval(Local), 0)
			end
		end
	elseif Kind == ExprCall or Kind == ExprMethodCall then
		Compiler.CompileExprCall(Node, Target, 1, TargetTemp and Target == RegTop - 1, false)
	elseif Kind == ExprIndexName then
		CompileExprIndexName(Node, Target, TargetTemp)
	elseif Kind == ExprConstantString then
		const Cid = Builder.AddConstantString(Strings[Data.y])

		if Cid < 0 then
			RaiseAt(Locations[Node], ConstantLimitMessage)
		end

		EmitLoadK(Target, Cid)
	elseif Kind == ExprConstantNumber then
		const Cid = Builder.AddConstantNumber(Tree.numbers[Data.y])

		if Cid < 0 then
			RaiseAt(Locations[Node], ConstantLimitMessage)
		end

		EmitLoadK(Target, Cid)
	elseif Kind == ExprGlobal then
		CompileExprGlobal(Node, Target)
	elseif Kind >= FirstBinary and Kind < StatBlock then
		CompileExprBinary(Node, Target, TargetTemp)
	elseif Kind == ExprConstantNil then
		Builder.EmitABC(LopLoadNil, Target, 0, 0)
	elseif Kind == ExprConstantBool then
		Builder.EmitABC(LopLoadB, Target, Data.y, 0)
	elseif Kind == ExprFunction then
		CompileExprFunction(Node, Target)
	elseif Kind == ExprTable then
		CompileExprTable(Node, Target, TargetTemp)
	elseif Kind == ExprGroup or Kind == ExprTypeAssertion or Kind == ExprInstantiate then
		Compiler.CompileExpr(Data.y, Target, TargetTemp)
	elseif Kind == ExprIndexExpr then
		CompileExprIndexExpr(Node, Target)
	elseif Kind >= FirstUnary and Kind < FirstBinary then
		CompileExprUnary(Node, Target)
	elseif Kind == ExprVarargs then
		CompileExprVarargs(Node, Target, 1, false)
	elseif Kind == ExprIfElse then
		CompileExprIfElse(Node, Target, TargetTemp)
	elseif Kind == ExprInterpString then
		CompileExprInterpString(Node, Target, TargetTemp)
	end
end

-- from Compiler.cpp:compileStat
function Compiler.CompileStat(Node: number)
	SetDebugLine(Locations[Node])

	const Data = Nodes[Node]
	const Kind = Data.x

	if Kind == StatExpr then
		const Expression = Data.y
		const ExpressionKind = Nodes[Expression].x

		if ExpressionKind == ExprCall or ExpressionKind == ExprMethodCall then
			Compiler.CompileExprCall(Expression, RegTop, 0, false, false)
		else
			CompileExprSide(Expression)
		end
	elseif Kind == StatLocal then
		const Vars = Data.y
		const Location = Locations[Node]

		for At = Vars + 1, Vars + Lists[Vars] do
			CheckExportedLocal(Lists[At], Location)
		end

		Compiler.CompileStatLocal(Node)
	elseif Kind == StatAssign then
		Compiler.CompileStatAssign(Node)
	elseif Kind == StatIf then
		Compiler.CompileStatIf(Node)
	elseif Kind == StatReturn then
		if OptimizationLevel >= 2 and #InlineFrames > 0 then
			Compiler.CompileInlineReturn(Node)
		else
			Compiler.CompileStatReturn(Node)
		end
	elseif Kind == StatBlock then
		const Body = Data.y
		const OldTop = RegTop
		const OldLocals = LocalStackSize
		local TerminatesEarly = false

		BlockDepth += 1

		for At = Body + 1, Body + Lists[Body] do
			const BodyStat = Lists[At]

			PopStatLocals(Node, BodyStat, 0)
			Compiler.CompileStat(BodyStat)

			if AlwaysTerminates(BodyStat) then
				TerminatesEarly = true

				break
			end
		end

		BlockDepth -= 1

		if not TerminatesEarly then
			CloseLocals(OldLocals)
		end

		PopLocals(OldLocals)
		RegTop = OldTop
	elseif Kind >= FirstCompound and Kind < TypeReference then
		Compiler.CompileStatCompoundAssign(Node)
	elseif Kind == StatFunction then
		Compiler.CompileStatFunction(Node)
	elseif Kind == StatLocalFunction then
		Compiler.CompileStatLocalFunction(Node)
	elseif Kind == StatFor then
		Compiler.CompileStatFor(Node)
	elseif Kind == StatForIn then
		Compiler.CompileStatForIn(Node)
	elseif Kind == StatWhile then
		Compiler.CompileStatWhile(Node)
	elseif Kind == StatRepeat then
		Compiler.CompileStatRepeat(Node)
	elseif Kind == StatBreak then
		CloseLocals(Loops[#Loops].localOffset)

		const Label = Builder.EmitLabel()

		Builder.EmitAD(LopJump, 0, 0)
		PushLoopJump(LoopJumpBreak, Label)
	elseif Kind == StatContinue then
		const Loop = Loops[#Loops]

		if Loop.continueUsed == 0 then
			Loop.continueUsed = Node
		end

		CloseLocals(Loop.localOffsetContinue)

		const Label = Builder.EmitLabel()

		Builder.EmitAD(LopJump, 0, 0)
		PushLoopJump(LoopJumpContinue, Label)
	elseif Kind == StatTypeAlias then
		if Tree.aliases[Data.y].exported and AtTopLevel() then
			HasTypeExports = true
		end
	elseif Kind == StatClass then
		Compiler.CompileClassDeclaration(Node)
	end
end

return CompileOrThrow
