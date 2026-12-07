--!strict
--!optimize 2
--!native

--[[
	Walks statements and expressions in upstream `AstVisitor` order, for the compiler's analysis passes.

	Design Notes
		A visitor returning true descends into the node's children; one that walks them itself returns false.
		It receives the node's id and `nodes[Id]`.
		Types are not walked: no compiler pass reads them through a visitor.
		Kinds are tested by how often they occur. The common childless ones come first: they are about half of all
		nodes, and would otherwise fail every comparison.
]]

const Syntax = require("./Syntax")

--// node kinds, see `Syntax`
const ExprGroup = 1
const ExprConstantNumber = 4
const ExprConstantString = 5
const ExprLocal = 6
const ExprGlobal = 7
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
const StatReturn = 44
const StatExpr = 45
const StatLocal = 46
const StatFor = 47
const StatForIn = 48
const StatAssign = 49
const StatFunction = 50
const StatLocalFunction = 51
const StatTypeFunction = 53
const FirstCompound = 54
const TypeReference = 62
const StatClass = 76

-- from Ast.cpp:visit
const function CreateWalker(Tree: Syntax.Tree, Visitor: (Id: number, Data: vector) -> boolean): (Id: number) -> ()
	const Nodes = Tree.nodes
	const Lists = Tree.lists
	const Classes = Tree.classes

	const function Walk(Id: number)
		const Data = Nodes[Id]

		if not Visitor(Id, Data) then
			return
		end

		const Kind = Data.x

		if Kind == ExprLocal or Kind == ExprConstantNumber or Kind == ExprConstantString or Kind == ExprGlobal then
			return
		elseif Kind == ExprIndexName then
			Walk(Data.y)
		elseif Kind == ExprCall or Kind == ExprMethodCall then
			Walk(Data.y)

			const Arguments = Data.z

			for At = Arguments + 1, Arguments + Lists[Arguments] do
				Walk(Lists[At])
			end
		elseif Kind >= FirstBinary and Kind < StatBlock then
			Walk(Data.y)
			Walk(Data.z)
		elseif Kind == StatBlock or Kind == StatReturn then
			const Entries = Data.y

			for At = Entries + 1, Entries + Lists[Entries] do
				Walk(Lists[At])
			end
		elseif Kind == StatAssign then
			const Targets = Data.y
			const Values = Data.z

			for At = Targets + 1, Targets + Lists[Targets] do
				Walk(Lists[At])
			end

			for At = Values + 1, Values + Lists[Values] do
				Walk(Lists[At])
			end
		elseif Kind == StatLocal then
			const Values = Data.z

			for At = Values + 1, Values + Lists[Values] do
				Walk(Lists[At])
			end
		elseif Kind == ExprIndexExpr then
			Walk(Data.y)
			Walk(Data.z)
		elseif Kind == StatExpr or (Kind >= FirstUnary and Kind < FirstBinary) or Kind == ExprGroup or Kind == ExprTypeAssertion or Kind == ExprInstantiate then
			Walk(Data.y)
		elseif Kind == StatIf then
			Walk(Data.y)
			Walk(Data.z)

			const ElseBody = Nodes[Id + 1].x

			if ElseBody ~= 0 then
				Walk(ElseBody)
			end
		elseif Kind == ExprFunction then
			Walk(Data.y)
		elseif Kind == ExprTable then
			const Items = Data.y

			for At = Items + 1, Items + Lists[Items], 3 do
				const Key = Lists[At + 1]

				if Key ~= 0 then
					Walk(Key)
				end

				Walk(Lists[At + 2])
			end
		elseif Kind == ExprIfElse then
			Walk(Data.y)
			Walk(Data.z)
			Walk(Nodes[Id + 1].x)
		elseif Kind == ExprInterpString then
			const Expressions = Data.z

			for At = Expressions + 1, Expressions + Lists[Expressions] do
				Walk(Lists[At])
			end
		elseif Kind == StatFor then
			const Rest = Nodes[Id + 1]

			Walk(Data.z)
			Walk(Rest.x)

			if Rest.y ~= 0 then
				Walk(Rest.y)
			end

			Walk(Rest.z)
		elseif Kind == StatForIn then
			const Values = Data.z

			for At = Values + 1, Values + Lists[Values] do
				Walk(Lists[At])
			end

			Walk(Nodes[Id + 1].x)
		elseif Kind == StatWhile or Kind == StatFunction or (Kind >= FirstCompound and Kind < TypeReference) then
			Walk(Data.y)
			Walk(Data.z)
		elseif Kind == StatRepeat then
			Walk(Data.z)
			Walk(Data.y)
		elseif Kind == StatLocalFunction then
			Walk(Data.z)
		elseif Kind == StatTypeFunction then
			Walk(Data.y)
		elseif Kind == StatClass then
			const Class = Classes[Data.y]

			if Class.nameExpr ~= 0 then
				Walk(Class.nameExpr)
			end

			if Class.super ~= 0 then
				Walk(Class.super)
			end

			for _, Member in Class.members do
				if Member.func ~= 0 then
					Walk(Member.func)
				end
			end
		end
	end

	return Walk
end

return CreateWalker
