--!strict
--!optimize 2
--!native

--[[
	Records which locals and globals are written, each local's initial value, and what is exported.

	Design Notes
		`Variables` holds one array per fact, indexed by local id. `tracked` tells the locals upstream has a record for;
		the other arrays hold their defaults everywhere else.
		Global states: absent or Default 0, Mutable 1, Written 2.
		Other analyses that only need to see every node share this walk: they hand in a handler per node kind, which
		runs before the node's children. Locals are leaves and are not offered.
]]

const Syntax = require("../Ast/Syntax")
const Visit = require("../Ast/Visit")

--// node kinds, see `Syntax`
const ExprLocal = 6
const ExprGlobal = 7
const ExprFunction = 13
const ExprIfElse = 16
const StatBlock = 38
const StatIf = 39
const StatLocal = 46
const StatAssign = 49
const StatFunction = 50
const StatLocalFunction = 51
const FirstCompound = 54
const TypeReference = 62
const StatClass = 76

--// class declaration modifiers, see `Syntax`
const DeclareNone = 0

-- from ValueTracking.h:Global
const GlobalWritten = 2

--// `init`, `owner` and `lastUsed` are node ids, 0 for none; `constant` is set by constant folding
-- from ValueTracking.h:Variable
export type Variables = {
	tracked: { boolean },
	init: { number },
	owner: { number },
	lastUsed: { number },
	written: { boolean },
	constant: { boolean },
	nonLexicalUse: { boolean },
}

--// handlers by node kind
export type Observers = { [number]: (Id: number) -> () }

const NoObservers: Observers = {}

-- from ValueTracking.h:Variable
const function CreateVariables(LocalCount: number): Variables
	return {
		tracked = table.create(LocalCount, false) :: { boolean },
		init = table.create(LocalCount, 0) :: { number },
		owner = table.create(LocalCount, 0) :: { number },
		lastUsed = table.create(LocalCount, 0) :: { number },
		written = table.create(LocalCount, false) :: { boolean },
		constant = table.create(LocalCount, false) :: { boolean },
		nonLexicalUse = table.create(LocalCount, false) :: { boolean },
	}
end

--// `ExportedFunctions` has no order; `ExportedVariables` lists the same functions in declaration order
--// `OutsideTargets` is not offered the nodes inside assignment targets and function names
-- from ValueTracking.cpp:trackValues, ValueVisitor
const function TrackValues(
	Tree: Syntax.Tree,
	Globals: { [string]: number },
	Variables: Variables,
	ExportedFunctions: { [number]: boolean },
	ExportedVariables: { number },
	Everywhere: Observers,
	OutsideTargets: Observers
)
	const LocalExported = Tree.localExported
	const Records = Tree.functionRecords
	const Classes = Tree.classes
	const Strings = Tree.strings
	const Nodes = Tree.nodes
	const Lists = Tree.lists
	const Tracked = Variables.tracked
	const Inits = Variables.init
	const Owners = Variables.owner
	const LastUsed = Variables.lastUsed
	const Written = Variables.written
	const NonLexicalUse = Variables.nonLexicalUse
	local BlockOwner = 0
	local Outside = OutsideTargets
	local Walk: (Id: number) -> ()

	-- from ValueTracking.cpp:visit, assign
	const function RecordUse(Id: number, Data: vector): number
		const Binding = Data.y

		Tracked[Binding] = true
		LastUsed[Binding] = Id

		if Data.z == 1 or LocalExported[Binding] then
			NonLexicalUse[Binding] = true
		end

		return Binding
	end

	-- from ValueTracking.cpp:assign
	const function Assign(Target: number)
		const Data = Nodes[Target]
		const Kind = Data.x

		if Kind == ExprLocal then
			Written[RecordUse(Target, Data)] = true
		elseif Kind == ExprGlobal then
			Globals[Strings[Data.y]] = GlobalWritten
		else
			--// a target can hold assignments of its own, as in `t[function() t = nil end] = 5`
			Walk(Target)
		end
	end

	-- from ValueTracking.cpp:visit
	const function Visitor(Id: number, Data: vector): boolean
		const Kind = Data.x

		if Kind == ExprLocal then
			RecordUse(Id, Data)

			return false
		end

		if const Observe = Everywhere[Kind] then
			Observe(Id)
		end

		if const Observe = Outside[Kind] then
			Observe(Id)
		end

		if Kind == StatBlock then
			const OuterOwner = BlockOwner
			const Body = Data.y

			BlockOwner = Id

			for At = Body + 1, Body + Lists[Body] do
				Walk(Lists[At])
			end

			BlockOwner = OuterOwner

			return false
		elseif Kind == StatLocal then
			const Bindings = Data.y
			const Values = Data.z
			const ValueCount = Lists[Values]

			for Index = 1, Lists[Bindings] do
				const Binding = Lists[Bindings + Index]

				Tracked[Binding] = true
				Inits[Binding] = if Index <= ValueCount then Lists[Values + Index] else 0
				Owners[Binding] = BlockOwner

				if LocalExported[Binding] then
					table.insert(ExportedVariables, Binding)
				end
			end
		elseif Kind == ExprFunction then
			const Arguments = Records[Data.z].args

			for At = Arguments + 1, Arguments + Lists[Arguments] do
				const Argument = Lists[At]

				Tracked[Argument] = true
				Inits[Argument] = 0
			end
		elseif Kind == StatIf or Kind == ExprIfElse then
			--// both kinds keep the condition and the bound local alike
			const Binding = Nodes[Id + 1].y

			if Binding ~= 0 then
				Tracked[Binding] = true
				Inits[Binding] = Data.y
			end
		elseif Kind == StatAssign then
			const Targets = Data.y
			const Values = Data.z
			const Offered = Outside

			Outside = NoObservers

			for At = Targets + 1, Targets + Lists[Targets] do
				Assign(Lists[At])
			end

			Outside = Offered

			for At = Values + 1, Values + Lists[Values] do
				Walk(Lists[At])
			end

			return false
		elseif Kind >= FirstCompound and Kind < TypeReference then
			Assign(Data.y)
			Walk(Data.z)

			return false
		elseif Kind == StatLocalFunction then
			const Binding = Data.y

			Tracked[Binding] = true
			Inits[Binding] = Data.z
			Owners[Binding] = BlockOwner

			if LocalExported[Binding] then
				NonLexicalUse[Binding] = true
				ExportedFunctions[Binding] = true
				table.insert(ExportedVariables, Binding)
			end
		elseif Kind == StatFunction then
			const Offered = Outside

			Outside = NoObservers
			Assign(Data.y)
			Outside = Offered
			Walk(Data.z)

			return false
		elseif Kind == StatClass then
			const Class = Classes[Data.y]

			if Class.modifier == DeclareNone then
				Assign(Class.nameExpr)
			end

			if Class.super ~= 0 then
				Walk(Class.super)
			end

			for _, Member in Class.members do
				if Member.func ~= 0 then
					Walk(Member.func)
				end
			end

			return false
		end

		return true
	end

	Walk = Visit(Tree, Visitor)
	Walk(Tree.root)
end

return { CreateVariables = CreateVariables, TrackValues = TrackValues }
