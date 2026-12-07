--!strict
--!optimize 2
--!native

--[[
	Estimates the array and hash sizes of tables from the assignments made to them.

	Design Notes
		`Observe` returns handlers for the walk of `ValueTracking`, to be run outside assignment targets: upstream does
		not walk those.
]]

const Syntax = require("../Ast/Syntax")
const ValueTracking = require("./ValueTracking")

--// node kinds, see `Syntax`
const ExprConstantNumber = 4
const ExprLocal = 6
const ExprGlobal = 7
const ExprCall = 9
const ExprIndexName = 11
const ExprIndexExpr = 12
const ExprTable = 14
const StatLocal = 46
const StatFor = 47
const StatAssign = 49
const StatFunction = 50

--// the largest loop bound trusted to establish an array size
-- from TableShape.cpp:kMaxLoopBound
const MaxLoopBound = 16

-- from TableShape.h:TableShape
export type Shape = { arraySize: number, hashSize: number }

--// records into `Shapes`, keyed by table node, what the walked assignments say about each table
-- from TableShape.cpp:predictTableShapes, ShapeVisitor
const function Observe(Tree: Syntax.Tree, Shapes: { [number]: Shape }): ValueTracking.Observers
	const Strings = Tree.strings
	const Numbers = Tree.numbers
	const Nodes = Tree.nodes
	const Lists = Tree.lists
	--// local to the table node it was declared with
	const Tables = table.create(#Tree.localNames) :: { [number]: number }
	const Fields = table.create(#Nodes) :: { [number]: { [string]: boolean } }
	--// loop variable to `k` of a `for i = 1, k` loop
	const LoopBounds = table.create(#Tree.localNames) :: { [number]: number }

	--// a table literal, bare or as the first of `setmetatable`'s two arguments; 0 for neither
	-- from TableShape.cpp:getTableHint
	const function GetTableHint(Id: number): number
		const Data = Nodes[Id]
		const Kind = Data.x

		if Kind == ExprTable then
			return Id
		elseif Kind ~= ExprCall then
			return 0
		end

		const Arguments = Data.z
		const Func = Nodes[Data.y]

		if Lists[Arguments] ~= 2 or Func.x ~= ExprGlobal or Strings[Func.y] ~= "setmetatable" then
			return 0
		end

		const First = Lists[Arguments + 1]

		return if Nodes[First].x == ExprTable then First else 0
	end

	const function GetShape(Table: number): Shape
		if const Existing = Shapes[Table] then
			return Existing
		end

		const Created = { arraySize = 0, hashSize = 0 }

		Shapes[Table] = Created

		return Created
	end

	--// the tracked table held by a local expression, or 0
	const function GetTable(Id: number): number
		const Data = Nodes[Id]

		return if Data.x == ExprLocal then Tables[Data.y] or 0 else 0
	end

	-- from TableShape.cpp:assign, assignField
	const function Assign(Target: number)
		const Data = Nodes[Target]
		const Kind = Data.x

		if Kind == ExprIndexName then
			const Table = GetTable(Data.y)

			if Table ~= 0 then
				const Name = Strings[Data.z]
				local Known = Fields[Table]

				if Known == nil then
					Known = {} :: { [string]: boolean }
					Fields[Table] = Known
				end

				if not Known[Name] then
					Known[Name] = true
					GetShape(Table).hashSize += 1
				end
			end
		elseif Kind == ExprIndexExpr then
			const Table = GetTable(Data.y)

			if Table ~= 0 then
				const Index = Nodes[Data.z]

				if Index.x == ExprConstantNumber then
					const Shape = GetShape(Table)

					if Numbers[Index.y] == Shape.arraySize + 1 then
						Shape.arraySize += 1
					end
				elseif Index.x == ExprLocal then
					if const Bound = LoopBounds[Index.y] then
						const Shape = GetShape(Table)

						if Shape.arraySize == 0 then
							Shape.arraySize = Bound
						end
					end
				end
			end
		end
	end

	const function OnStatLocal(Id: number)
		const Data = Nodes[Id]
		const Bindings = Data.y
		const Values = Data.z

		if Lists[Bindings] == 1 and Lists[Values] == 1 then
			const Table = GetTableHint(Lists[Values + 1])

			--// only a table literal without items
			if Table ~= 0 and Lists[Nodes[Table].y] == 0 then
				Tables[Lists[Bindings + 1]] = Table
			end
		end
	end

	const function OnStatAssign(Id: number)
		const Targets = Nodes[Id].y

		for At = Targets + 1, Targets + Lists[Targets] do
			Assign(Lists[At])
		end
	end

	const function OnStatFunction(Id: number)
		Assign(Nodes[Id].y)
	end

	const function OnStatFor(Id: number)
		const Data = Nodes[Id]
		const Rest = Nodes[Id + 1]
		const From = Nodes[Data.z]
		const To = Nodes[Rest.x]

		if From.x == ExprConstantNumber and To.x == ExprConstantNumber and Rest.y == 0 then
			const Bound = Numbers[To.y]

			if Numbers[From.y] == 1 and Bound >= 1 and Bound <= MaxLoopBound then
				LoopBounds[Data.y] = Bound // 1
			end
		end
	end

	return { [StatLocal] = OnStatLocal, [StatAssign] = OnStatAssign, [StatFunction] = OnStatFunction, [StatFor] = OnStatFor }
end

return Observe
