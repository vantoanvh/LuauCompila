--!strict
--!optimize 2
--!native

--[[
	Compile-time constant values and the questions several passes ask about them.

	Design Notes
		Constant kinds keep upstream's order: Unknown 0, Nil 1, Boolean 2, Number 3, Vectorf 4, String 6, Table 7.
		`value` holds the boolean, number, string, the first three vector components as a `vector` (`w` is the fourth),
		or a table constant's `{ [string]: Constant }` fields.
]]

const Syntax = require("../Ast/Syntax")

--// node kinds, see `Syntax`
const ExprGroup = 1
const ExprTypeAssertion = 15
const StatBlock = 38
const StatIf = 39
const StatBreak = 42
const StatContinue = 43
const StatReturn = 44

-- from ConstantFolding.h:Constant
export type Constant = {
	kind: number,
	value: unknown,
	w: number?,
}

-- from Utils.h:isConstantTrue
const function IsConstantTrue(Constants: { [number]: Constant }, Id: number): boolean
	const Found = Constants[Id]

	return Found ~= nil and Found.kind ~= 0 and Found.kind ~= 1 and not (Found.kind == 2 and Found.value == false)
end

-- from Utils.h:isConstantFalse
const function IsConstantFalse(Constants: { [number]: Constant }, Id: number): boolean
	const Found = Constants[Id]

	return Found ~= nil and (Found.kind == 1 or (Found.kind == 2 and Found.value == false))
end

--// true when every path through the statement ends in return, break or continue
-- from Utils.h:alwaysTerminates
const function AlwaysTerminates(Tree: Syntax.Tree, Constants: { [number]: Constant }, Id: number): boolean
	const Data = Tree.nodes[Id]
	const Kind = Data.x

	if Kind == StatBlock then
		const Lists = Tree.lists
		const Body = Data.y

		for At = Body + 1, Body + Lists[Body] do
			if AlwaysTerminates(Tree, Constants, Lists[At]) then
				return true
			end
		end

		return false
	elseif Kind == StatReturn or Kind == StatBreak or Kind == StatContinue then
		return true
	elseif Kind == StatIf then
		const Condition = Data.y
		const ThenBody = Data.z
		const ElseBody = Tree.nodes[Id + 1].x

		if IsConstantTrue(Constants, Condition) then
			return AlwaysTerminates(Tree, Constants, ThenBody)
		elseif ElseBody == 0 then
			return false
		elseif IsConstantFalse(Constants, Condition) then
			return AlwaysTerminates(Tree, Constants, ElseBody)
		end

		return AlwaysTerminates(Tree, Constants, ThenBody) and AlwaysTerminates(Tree, Constants, ElseBody)
	end

	return false
end

--// the expression of the given kind behind any groups and type assertions, or 0
-- from Utils.h:unwrapExprOfType
const function UnwrapExprOfKind(Tree: Syntax.Tree, Id: number, Kind: number): number
	const Data = Tree.nodes[Id]

	if Data.x == Kind then
		return Id
	elseif Data.x == ExprGroup or Data.x == ExprTypeAssertion then
		return UnwrapExprOfKind(Tree, Data.y, Kind)
	end

	return 0
end

return {
	IsConstantTrue = IsConstantTrue,
	IsConstantFalse = IsConstantFalse,
	AlwaysTerminates = AlwaysTerminates,
	UnwrapExprOfKind = UnwrapExprOfKind,
}
