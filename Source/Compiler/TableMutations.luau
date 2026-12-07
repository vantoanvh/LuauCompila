--!strict
--!optimize 2
--!native

--[[
	Finds the locals initialized with a table that is never mutated and never escapes, which constant folding may treat
	as constants.

	Design Notes
		`Observe` returns handlers for the walk of `ValueTracking`. `Select` reads what they marked once that walk is
		over, when it is known which locals are ever written.
]]

const Constants = require("./Constants")
const Syntax = require("../Ast/Syntax")
const ValueTracking = require("./ValueTracking")

--// node kinds, see `Syntax`
const ExprGroup = 1
const ExprLocal = 6
const ExprCall = 9
const ExprMethodCall = 10
const ExprIndexName = 11
const ExprIndexExpr = 12
const ExprTable = 14
const ExprTypeAssertion = 15
const ExprIfElse = 16
const ExprInstantiate = 18
const FirstBinary = 22
const StatBlock = 38
const StatIf = 39
const StatWhile = 40
const StatReturn = 44
const StatLocal = 46
const StatForIn = 48
const StatAssign = 49
const StatFunction = 50
const FirstCompound = 54
const TypeReference = 62

--// syntax operators, see `Syntax`
const BinaryCompareNe = 8
const BinaryAnd = 14

--// table constant kind, see `ConstantFolding`
const TableKindConstant = 0

--// marks in `Escaped` the table locals that some node mutates or passes on
-- from ConstantFolding.cpp:TableMutationTracker
const function Observe(Tree: Syntax.Tree, Escaped: { [number]: boolean }, Variables: ValueTracking.Variables): ValueTracking.Observers
	const Inits = Variables.init
	const Nodes = Tree.nodes
	const Lists = Tree.lists

	-- from ConstantFolding.cpp:markEscaped
	const function MarkEscaped(Id: number)
		local Current = Id

		while true do
			const Data = Nodes[Current]
			const Kind = Data.x

			if Kind == ExprLocal then
				const Binding = Data.y

				--// the walk reaches a declaration before any use, so only locals with a value need a mark
				if Inits[Binding] ~= 0 then
					Escaped[Binding] = true
				end

				return
			elseif Kind == ExprGroup or Kind == ExprTypeAssertion or Kind == ExprInstantiate then
				Current = Data.y
			elseif Kind == ExprIfElse then
				MarkEscaped(Data.z)
				Current = Nodes[Current + 1].x
			elseif Kind >= FirstBinary + BinaryAnd and Kind < StatBlock then
				MarkEscaped(Data.y)
				Current = Data.z
			else
				return
			end
		end
	end

	-- from ConstantFolding.cpp:markEscapedTableIndex
	const function MarkEscapedTableIndex(Id: number)
		const Data = Nodes[Id]

		if Data.x == ExprIndexName or Data.x == ExprIndexExpr then
			MarkEscaped(Data.y)
		end
	end

	const function MarkList(List: number)
		for At = List + 1, List + Lists[List] do
			MarkEscaped(Lists[At])
		end
	end

	--// `if` statements and expressions keep the condition and the bound local alike
	const function OnIf(Id: number)
		if Nodes[Id + 1].y ~= 0 then
			MarkEscaped(Nodes[Id].y)
		end
	end

	const function OnStatWhile(Id: number)
		if Nodes[Id + 1].x ~= 0 then
			MarkEscaped(Nodes[Id].y)
		end
	end

	-- from ConstantFolding.cpp:TableMutationTracker::visit, markEscapedBinaryOp
	const function OnCall(Id: number)
		const Data = Nodes[Id]

		MarkList(Data.z)

		--// a method call passes the indexed table as `self`
		if Data.x == ExprMethodCall then
			MarkEscapedTableIndex(Data.y)
		end
	end

	--// only for operators that can hand an operand to a metamethod that mutates it: comparisons, `and` and `or` cannot
	const function OnArithmetic(Id: number)
		const Data = Nodes[Id]

		MarkEscaped(Data.y)
		MarkEscaped(Data.z)
	end

	const function OnExprIndexExpr(Id: number)
		MarkEscaped(Nodes[Id].z)
	end

	const function OnExprTable(Id: number)
		const Items = Nodes[Id].y

		for At = Items + 1, Items + Lists[Items], 3 do
			const Key = Lists[At + 1]

			if Key ~= 0 then
				MarkEscaped(Key)
			end

			MarkEscaped(Lists[At + 2])
		end
	end

	const function OnStatLocal(Id: number)
		const Data = Nodes[Id]
		const Values = Data.z

		for At = Values + 1, Values + math.min(Lists[Values], Lists[Data.y]) do
			MarkEscaped(Lists[At])
		end
	end

	const function OnStatAssign(Id: number)
		const Data = Nodes[Id]
		const Targets = Data.y

		MarkList(Data.z)

		for At = Targets + 1, Targets + Lists[Targets] do
			MarkEscapedTableIndex(Lists[At])
		end
	end

	const function OnCompoundAssign(Id: number)
		--// the operator of a compound assignment is arithmetic or concatenation
		const Data = Nodes[Id]
		const Target = Data.y

		MarkEscapedTableIndex(Target)
		MarkEscaped(Target)
		MarkEscaped(Data.z)
	end

	const function OnStatFunction(Id: number)
		MarkEscapedTableIndex(Nodes[Id].y)
	end

	const function OnStatForIn(Id: number)
		MarkList(Nodes[Id].z)
	end

	const function OnStatReturn(Id: number)
		MarkList(Nodes[Id].y)
	end

	const Observers = {
		[ExprCall] = OnCall,
		[ExprMethodCall] = OnCall,
		[ExprIndexExpr] = OnExprIndexExpr,
		[ExprTable] = OnExprTable,
		[ExprIfElse] = OnIf,
		[StatIf] = OnIf,
		[StatWhile] = OnStatWhile,
		[StatLocal] = OnStatLocal,
		[StatAssign] = OnStatAssign,
		[StatFunction] = OnStatFunction,
		[StatForIn] = OnStatForIn,
		[StatReturn] = OnStatReturn,
	}

	for Kind = FirstBinary, FirstBinary + BinaryCompareNe - 1 do
		Observers[Kind] = OnArithmetic
	end

	for Kind = FirstCompound, TypeReference - 1 do
		Observers[Kind] = OnCompoundAssign
	end

	return Observers
end

-- from ConstantFolding.cpp:buildTableConstantMap
const function Select(Tree: Syntax.Tree, Result: { [number]: number }, Variables: ValueTracking.Variables, Escaped: { [number]: boolean })
	const Written = Variables.written
	const Inits = Variables.init

	for Binding = 1, #Tree.localNames do
		const Init = Inits[Binding]

		if Init ~= 0 and not Written[Binding] and not Escaped[Binding] and Constants.UnwrapExprOfKind(Tree, Init, ExprTable) ~= 0 then
			Result[Binding] = TableKindConstant
		end
	end
end

return { Observe = Observe, Select = Select }
