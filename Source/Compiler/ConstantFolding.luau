--!strict
--!optimize 2
--!native

--[[
	Determines which expressions and locals are compile-time constants, with an undo log for the speculative
	folding that inlining and loop unrolling do.

	Invariants
		A constant record is shared between map entries and change logs: replace an entry, never edit its record.
		An entry of kind Unknown is not the same as no entry: a speculative fold leaves one behind where it found
		nothing, and upstream's table lookups tell the two apart.
		A fold without change logs is given empty result maps.

	Owned State
		The tree arrays, maps, change logs and table locals of the fold in progress. `FoldConstants` sets them up and is
		not reentrant.

	Design Notes
		A table constant's `value` is its `{ [string]: Constant }` fields, and it equals only a constant sharing them.
		Table constants never reach the result maps.
		Table constant kinds: ConstantTable 0, NotConstant 1.
]]

const BuiltinFolding = require("./BuiltinFolding")
const Constants = require("./Constants")
const Syntax = require("../Ast/Syntax")
const ValueTracking = require("./ValueTracking")
const CreateWalker = require("../Ast/Visit")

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
const StatLocal = 46

const ConstantUnknown = 0
const ConstantNil = 1
const ConstantBoolean = 2
const ConstantNumber = 3
const ConstantVectorf = 4
const ConstantString = 6
const ConstantTable = 7

--// syntax operators, see `Syntax`
const UnaryNot = 0
const UnaryMinus = 1
const UnaryLen = 2
const BinaryAdd = 0
const BinarySub = 1
const BinaryMul = 2
const BinaryDiv = 3
const BinaryFloorDiv = 4
const BinaryMod = 5
const BinaryPow = 6
const BinaryConcat = 7
const BinaryCompareNe = 8
const BinaryCompareEq = 9
const BinaryCompareLt = 10
const BinaryCompareLe = 11
const BinaryCompareGt = 12
const BinaryCompareGe = 13
const BinaryAnd = 14

const TableKindConstant = 0
const FoldStringLimit = 4096

-- from ConstantFolding.h:Constant
type Constant = Constants.Constant

-- from ConstantFolding.h:ExprConstantChange, LocalConstantChange
export type Change<Key> = { key: Key, oldValue: Constant?, wasAbsent: boolean }

--// records are immutable, so every unknown, nil and boolean can share these
-- from ConstantFolding.h:Constant
const Unknown = { kind = ConstantUnknown } :: Constant
-- from ConstantFolding.h:Constant
const Nil = { kind = ConstantNil } :: Constant
-- from ConstantFolding.h:Constant
const True = { kind = ConstantBoolean, value = true } :: Constant
-- from ConstantFolding.h:Constant
const False = { kind = ConstantBoolean, value = false } :: Constant
const NoArguments: { Constant } = {}

local Nodes: { vector } = {}
local Lists: { number } = {}
local Strings: { string } = {}
local Numbers: { number } = {}
local Walk: (Id: number) -> ()

local ExprConstants: { [number]: Constant } = {}
local LocalConstants: { [number]: Constant } = {}
local TableConstantMap: { [number]: number } = {}
local TableLocals: { [number]: Constant } = {}
local WrittenLocals: { boolean } = {}
local ConstantLocals: { boolean } = {}
local Builtins: { [number]: number }? = nil
local ExprChanges: { Change<number> }? = nil
local LocalChanges: { Change<number> }? = nil
local FoldLibraryConstants = false
local MayHoldEntries = false

-- from ConstantFolding.h:Constant::isTruthful
const function IsTruthful(Value: Constant): boolean
	return Value.kind ~= ConstantNil and not (Value.kind == ConstantBoolean and Value.value == false)
end

-- from ConstantFolding.cpp:constantsEqual
const function ConstantsEqual(Left: Constant, Right: Constant): boolean
	const Kind = Left.kind

	if Kind ~= Right.kind then
		return false
	elseif Kind == ConstantNil then
		return true
	elseif Kind == ConstantVectorf then
		return Left.value == Right.value and Left.w == Right.w
	end

	return Left.value == Right.value
end

--// `w` is invisible to a runtime with three-component vectors
-- from ConstantFolding.cpp:vectorsDifferOnlyInW
const function VectorsDifferOnlyInW(Left: Constant, Right: Constant): boolean
	return Left.kind == ConstantVectorf and Right.kind == ConstantVectorf and Left.value == Right.value and Left.w ~= Right.w
end

--// a float operation on two NaNs keeps one of them by operand order, which is the host compiler's choice for sums
--// and products; `Preferred` is the operand whose NaN upstream's x86-64 build keeps in each lane
const function KeepNaN(Preferred: vector, Computed: vector): vector
	if Preferred == Preferred then
		return Computed
	end

	const X = Preferred.x
	const Y = Preferred.y
	const Z = Preferred.z

	return vector.create(if X ~= X then X else Computed.x, if Y ~= Y then Y else Computed.y, if Z ~= Z then Z else Computed.z)
end

--// vector arithmetic, where at least one operand is a vector. Components use the host's float operations; `w` is
--// computed in double and rounded to float, which gives the float result for these operations.
-- from ConstantFolding.cpp:foldBinary
const function FoldVectorArithmetic(Op: number, Left: Constant, Right: Constant): Constant
	local LeftXyz = vector.zero
	local RightXyz = vector.zero
	local LeftW = 0
	local RightW = 0
	local HadW = false

	if Left.kind == ConstantVectorf then
		LeftXyz = Left.value :: vector
		LeftW = Left.w :: number
		HadW = LeftW ~= 0
	elseif Left.kind == ConstantNumber and Op >= BinaryMul then
		const Scalar = Left.value :: number

		LeftXyz = vector.create(Scalar, Scalar, Scalar)
		LeftW = LeftXyz.x
	else
		return Unknown
	end

	if Right.kind == ConstantVectorf then
		RightXyz = Right.value :: vector
		RightW = Right.w :: number
		HadW = HadW or RightW ~= 0
	elseif Right.kind == ConstantNumber and Op >= BinaryMul then
		const Scalar = Right.value :: number

		RightXyz = vector.create(Scalar, Scalar, Scalar)
		RightW = RightXyz.x
	else
		return Unknown
	end

	if Op == BinaryAdd then
		const SumW = if RightW ~= RightW then RightW else vector.create(LeftW + RightW, 0, 0).x

		return { kind = ConstantVectorf, value = KeepNaN(RightXyz, LeftXyz + RightXyz), w = SumW }
	elseif Op == BinarySub then
		return { kind = ConstantVectorf, value = LeftXyz - RightXyz, w = vector.create(LeftW - RightW, 0, 0).x }
	end

	local ResultW = vector.create(if Op == BinaryMul then LeftW * RightW else LeftW / RightW, 0, 0).x

	if Op == BinaryFloorDiv then
		ResultW //= 1
	elseif Op == BinaryMul then
		--// the vector's `w` wins over a scalar's, and the left of two vectors
		const Preferred = if Left.kind == ConstantNumber then RightW else LeftW

		if Preferred ~= Preferred then
			ResultW = Preferred
		end
	end

	--// a nonzero `w` that no operand asked for would be lost at runtime
	if ResultW ~= 0 and not HadW then
		return Unknown
	end

	if Op == BinaryMul then
		--// in the other lanes the scalar wins over a vector, and the left of two vectors
		const Preferred = if Right.kind == ConstantNumber then RightXyz else LeftXyz

		return { kind = ConstantVectorf, value = KeepNaN(Preferred, LeftXyz * RightXyz), w = ResultW }
	elseif Op == BinaryDiv then
		return { kind = ConstantVectorf, value = LeftXyz / RightXyz, w = ResultW }
	end

	return { kind = ConstantVectorf, value = vector.floor(LeftXyz / RightXyz), w = ResultW }
end

-- from ConstantFolding.cpp:foldUnary
const function FoldUnary(Op: number, Argument: Constant): Constant
	const Kind = Argument.kind

	if Op == UnaryNot then
		return if IsTruthful(Argument) then False else True
	elseif Op == UnaryMinus then
		if Kind == ConstantNumber then
			return { kind = ConstantNumber, value = -(Argument.value :: number) }
		elseif Kind == ConstantVectorf then
			return { kind = ConstantVectorf, value = -(Argument.value :: vector), w = -(Argument.w :: number) }
		end
	elseif Op == UnaryLen and Kind == ConstantString then
		return { kind = ConstantNumber, value = #(Argument.value :: string) }
	end

	return Unknown
end

--// `Left` is known; only `and` and `or` can fold with `Right` unknown
-- from ConstantFolding.cpp:foldBinary
const function FoldBinary(Op: number, Left: Constant, Right: Constant): Constant
	const LeftKind = Left.kind
	const RightKind = Right.kind

	if Op <= BinaryPow then
		if LeftKind == ConstantNumber and RightKind == ConstantNumber then
			const X = Left.value :: number
			const Y = Right.value :: number
			local Result = 0

			--// x86-64 keeps the left NaN of a sum or product of two NaNs; a host may evaluate either with the operands swapped
			if Op == BinaryAdd then
				Result = if X ~= X then X else X + Y
			elseif Op == BinarySub then
				Result = X - Y
			elseif Op == BinaryMul then
				Result = if X ~= X then X else X * Y
			elseif Op == BinaryDiv then
				Result = X / Y
			elseif Op == BinaryFloorDiv then
				Result = X // Y
			elseif Op == BinaryMod then
				Result = X % Y
			else
				Result = X ^ Y
			end

			return { kind = ConstantNumber, value = Result }
		elseif Op < BinaryMod and (LeftKind == ConstantVectorf or RightKind == ConstantVectorf) then
			return FoldVectorArithmetic(Op, Left, Right)
		end
	elseif Op >= BinaryAnd then
		return if IsTruthful(Left) == (Op == BinaryAnd) then Right else Left
	elseif Op == BinaryConcat then
		if LeftKind == ConstantString and RightKind == ConstantString then
			const Head = Left.value :: string
			const Tail = Right.value :: string

			if #Head + #Tail <= FoldStringLimit then
				if Head == "" then
					return Right
				elseif Tail == "" then
					return Left
				end

				return { kind = ConstantString, value = `{Head}{Tail}` }
			end
		end
	elseif Op == BinaryCompareNe or Op == BinaryCompareEq then
		if RightKind ~= ConstantUnknown and not VectorsDifferOnlyInW(Left, Right) then
			return if ConstantsEqual(Left, Right) == (Op == BinaryCompareEq) then True else False
		end
	elseif LeftKind == ConstantNumber and RightKind == ConstantNumber then
		const X = Left.value :: number
		const Y = Right.value :: number
		local Holds = false

		if Op == BinaryCompareLt then
			Holds = X < Y
		elseif Op == BinaryCompareLe then
			Holds = X <= Y
		elseif Op == BinaryCompareGt then
			Holds = X > Y
		elseif Op == BinaryCompareGe then
			Holds = X >= Y
		end

		return if Holds then True else False
	end

	return Unknown
end

--// every interpolated expression must already be recorded as a string constant
-- from ConstantFolding.cpp:foldInterpString
const function FoldInterpString(Data: vector): Constant
	const Sections = Data.y
	const Expressions = Data.z
	const SectionCount = Lists[Sections]
	const ExpressionCount = Lists[Expressions]
	const Parts = table.create(SectionCount + ExpressionCount) :: { string }
	local Length = 0

	for Index = 1, SectionCount do
		const Text = Strings[Lists[Sections + Index]]

		table.insert(Parts, Text)
		Length += #Text

		if Index <= ExpressionCount then
			const Value = ExprConstants[Lists[Expressions + Index]].value :: string

			table.insert(Parts, Value)
			Length += #Value
		end
	end

	if Length > FoldStringLimit then
		return Unknown
	end

	return { kind = ConstantString, value = table.concat(Parts) }
end

--// table constants are never recorded; they only travel up the expression tree and into `TableLocals`
-- from ConstantFolding.cpp:recordConstant, logChange
const function RecordConstant<Key>(Values: { [Key]: Constant }, Changes: { Change<Key> }?, Target: Key, Value: Constant)
	const Kind = Value.kind

	if Kind ~= ConstantUnknown and Kind ~= ConstantTable then
		if Changes then
			const Old = Values[Target]

			table.insert(Changes, { key = Target, oldValue = Old, wasAbsent = Old == nil })
		end

			Values[Target] = Value
	elseif MayHoldEntries then
		if const Old = Values[Target] then
			if Changes then
				table.insert(Changes, { key = Target, oldValue = Old, wasAbsent = false })
			end

			Values[Target] = Unknown
		end
	end
end

-- from ConstantFolding.cpp:recordValue
const function RecordValue(Binding: number, Value: Constant)
	--// `TrackValues` has recorded every local that reaches here
	if WrittenLocals[Binding] then
		return
	end

	if Value.kind == ConstantTable then
		ConstantLocals[Binding] = false
		TableLocals[Binding] = Value
	else
		ConstantLocals[Binding] = Value.kind ~= ConstantUnknown
		RecordConstant(LocalConstants, LocalChanges, Binding, Value)
	end
end

--// folds an expression tree bottom up, recording every node's constant, and returns the root's
-- from ConstantFolding.cpp:analyze
const function Analyze(Id: number): Constant
	const Data = Nodes[Id]
	const Kind = Data.x
	local Result: Constant = Unknown

	if Kind == ExprLocal then
		const Binding = Data.y

		Result = LocalConstants[Binding] or TableLocals[Binding] or Unknown
	elseif Kind == ExprConstantString then
		Result = { kind = ConstantString, value = Strings[Data.y] } :: Constant
	elseif Kind == ExprConstantNumber then
		Result = { kind = ConstantNumber, value = Numbers[Data.y] } :: Constant
	elseif Kind == ExprIndexName then
		const Target = Data.y
		const Object = Analyze(Target)

		if Object.kind == ConstantTable then
			Result = (Object.value :: { [string]: Constant })[Strings[Data.z]] or Unknown
		elseif Object.kind == ConstantVectorf then
			const Components = Object.value :: vector
			const Name = Strings[Data.z]

			--// `w` is left alone: a runtime with three-component vectors has none
			if Name == "x" or Name == "X" then
				Result = { kind = ConstantNumber, value = Components.x } :: Constant
			elseif Name == "y" or Name == "Y" then
				Result = { kind = ConstantNumber, value = Components.y } :: Constant
			elseif Name == "z" or Name == "Z" then
				Result = { kind = ConstantNumber, value = Components.z } :: Constant
			end
		elseif FoldLibraryConstants and Nodes[Target].x == ExprGlobal and Strings[Nodes[Target].y] == "math" then
			Result = BuiltinFolding.FoldBuiltinMath(Strings[Data.z])
		end
	elseif Kind == ExprGlobal then
		--// never constant
	elseif Kind == ExprCall or Kind == ExprMethodCall then
		const Arguments = Data.z
		const Count = Lists[Arguments]

		Analyze(Data.y)

		const Builtin = if Builtins then Builtins[Id] else nil

		if Builtin and Builtin ~= 0 then
			local Values: { Constant }? = nil
			local CanFold = true

			for Position = 1, Count do
				const Value = Analyze(Lists[Arguments + Position])

				if not CanFold then
					continue
				end

				if Value.kind == ConstantUnknown or Value.kind == ConstantTable then
					CanFold = false
				else
					--// allocated late: most builtin calls have a first argument that is not constant
					if Values == nil then
						Values = table.create(Count) :: { Constant }
					end

					(Values :: { Constant })[Position] = Value
				end
			end

			if CanFold then
				Result = BuiltinFolding.FoldBuiltin(Builtin, Values or NoArguments, Count)
			end
		else
			for At = Arguments + 1, Arguments + Count do
				Analyze(Lists[At])
			end
		end
	elseif Kind >= FirstBinary and Kind < StatBlock then
		const Left = Analyze(Data.y)
		const Right = Analyze(Data.z)

		if Left.kind ~= ConstantUnknown then
			Result = FoldBinary(Kind - FirstBinary, Left, Right)
		end
	elseif Kind == ExprFunction then
		Walk(Data.y)
	elseif Kind == ExprTable then
		const Items = Data.y
		const Entries = Lists[Items]
		local Fields: { [string]: Constant }? = nil
		local FieldCount = 0

		for At = Items + 1, Items + Entries, 3 do
			const Value = Analyze(Lists[At + 2])
			const Key = Lists[At + 1]

			if Key ~= 0 then
				const KeyValue = Analyze(Key)

				if KeyValue.kind == ConstantString and Value.kind ~= ConstantUnknown and Value.kind ~= ConstantTable and KeyValue.value ~= "" then
					const Name = KeyValue.value :: string

					if Fields == nil then
						Fields = {} :: { [string]: Constant }
					end

					if (Fields :: { [string]: Constant })[Name] == nil then
						FieldCount += 1
					end

					(Fields :: { [string]: Constant })[Name] = Value
				end
			end
		end

		--// constant only when every item contributed its own field
		if FieldCount * 3 == Entries then
			Result = { kind = ConstantTable, value = Fields or {} } :: Constant
		end
	elseif Kind == ExprIndexExpr then
		const Key = Analyze(Data.z)
		const Object = Analyze(Data.y)

		if Object.kind == ConstantTable and Key.kind == ConstantString then
			Result = (Object.value :: { [string]: Constant })[Key.value :: string] or Unknown
		end
	elseif Kind == ExprGroup or Kind == ExprTypeAssertion or Kind == ExprInstantiate then
		--// the three kinds keep their operand alike
		Result = Analyze(Data.y)
	elseif Kind >= FirstUnary and Kind < FirstBinary then
		const Argument = Analyze(Data.y)

		if Argument.kind ~= ConstantUnknown then
			Result = FoldUnary(Kind - FirstUnary, Argument)
		end
	elseif Kind == ExprConstantBool then
		Result = if Data.y == 1 then True else False
	elseif Kind == ExprConstantNil then
		Result = Nil
	elseif Kind == ExprIfElse then
		const Condition = Analyze(Data.y)
		const WhenTrue = Analyze(Data.z)
		const WhenFalse = Analyze(Nodes[Id + 1].x)

		if Condition.kind ~= ConstantUnknown then
			Result = if IsTruthful(Condition) then WhenTrue else WhenFalse
		end
	elseif Kind == ExprInterpString then
		const Expressions = Data.z
		local OnlyStrings = true

		for At = Expressions + 1, Expressions + Lists[Expressions] do
			if Analyze(Lists[At]).kind ~= ConstantString then
				OnlyStrings = false
			end
		end

		if OnlyStrings then
			Result = FoldInterpString(Data)
		end
	end

	RecordConstant(ExprConstants, ExprChanges, Id, Result)

	return Result
end

-- from ConstantFolding.cpp:recordLocal
const function RecordLocal(Binding: number, Value: number)
	const Folded = Analyze(Value)

	--// a table that could be mutated later is not a constant
	if Folded.kind == ConstantTable and TableConstantMap[Binding] ~= TableKindConstant then
		RecordValue(Binding, Unknown)
	else
		RecordValue(Binding, Folded)
	end
end

-- from ConstantFolding.cpp:ConstantVisitor::visit
const function Visitor(Id: number, Data: vector): boolean
	const Kind = Data.x

	--// `Analyze` walks expression trees itself, since it needs the value of every subexpression
	if Kind < StatBlock then
		--// as upstream, only an `if` expression the walk reaches directly records its condition local
		if Kind == ExprIfElse then
			const Binding = Nodes[Id + 1].y

			if Binding ~= 0 then
				RecordLocal(Binding, Data.y)
			end
		end

		Analyze(Id)

		return false
	elseif Kind == StatLocal then
		const Targets = Data.y
		const Values = Data.z
		const TargetCount = Lists[Targets]
		const ValueCount = Lists[Values]

		for Index = 1, math.min(TargetCount, ValueCount) do
			RecordLocal(Lists[Targets + Index], Lists[Values + Index])
		end

		if TargetCount > ValueCount then
			const LastKind = if ValueCount > 0 then Nodes[Lists[Values + ValueCount]].x else 0

			--// trailing variables are nil unless the last value can return several
			if LastKind ~= ExprCall and LastKind ~= ExprMethodCall and LastKind ~= ExprVarargs then
				for Index = ValueCount + 1, TargetCount do
					RecordValue(Lists[Targets + Index], Nil)
				end
			end
		else
			for Index = TargetCount + 1, ValueCount do
				Analyze(Lists[Values + Index])
			end
		end

		return false
	elseif Kind == StatIf then
		const Extra = Nodes[Id + 1]
		const Binding = Extra.y

		if Binding ~= 0 then
			const ElseBody = Extra.x

			RecordLocal(Binding, Data.y)
			Walk(Data.z)

			if ElseBody ~= 0 then
				Walk(ElseBody)
			end

			return false
		end
	end

	return true
end

--// restores the entries logged after the first `Offset` changes and drops those changes
-- from ConstantFolding.cpp:undoChanges
const function UndoChanges<Key>(Values: { [Key]: Constant }, Changes: { Change<Key> }, Offset: number)
	for Index = #Changes, Offset + 1, -1 do
		const Change = Changes[Index]

		if not Change.wasAbsent then
			Values[Change.key] = Change.oldValue :: Constant
		elseif Values[Change.key] then
			Values[Change.key] = Unknown
		end

		Changes[Index] = nil
	end
end

--// `FoldedBuiltins` is nil when builtin calls must not be folded; the logs are given only for speculative folding
-- from ConstantFolding.cpp:foldConstants
const function FoldConstants(
	Tree: Syntax.Tree,
	Exprs: { [number]: Constant },
	Variables: ValueTracking.Variables,
	Locals: { [number]: Constant },
	FoldedBuiltins: { [number]: number }?,
	FoldLibrary: boolean,
	Root: number,
	TableConstants: { [number]: number },
	ExprLog: { Change<number> }?,
	LocalLog: { Change<number> }?
)
	Nodes = Tree.nodes
	Lists = Tree.lists
	Strings = Tree.strings
	Numbers = Tree.numbers
	Walk = CreateWalker(Tree, Visitor)
	ExprConstants = Exprs
	WrittenLocals = Variables.written
	ConstantLocals = Variables.constant
	LocalConstants = Locals
	Builtins = FoldedBuiltins
	FoldLibraryConstants = FoldLibrary
	TableConstantMap = TableConstants
	ExprChanges = ExprLog
	LocalChanges = LocalLog

	--// replaced, not cleared: this runs for every inlined call, and `table.clear` costs the largest size ever held
	if next(TableLocals) ~= nil then
		TableLocals = {}
	end

	--// only the fold without logs starts with empty maps, and a single pass over those leaves nothing stale to clear
	MayHoldEntries = ExprLog ~= nil

	Walk(Root)
end

return {
	UndoChanges = UndoChanges,
	FoldConstants = FoldConstants,
}
