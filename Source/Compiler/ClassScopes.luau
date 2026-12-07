--!strict
--!optimize 2
--!native

--[[
	Finds the classes each function must capture to reach private class fields, and the offset of every private member.

	Design Notes
		Classes are class record indices, see `Syntax`. A private member's entry holds the aux bits of its access: the
		offset, plus 256 for methods, which are static.
		As upstream, once a function reaches a private field, every function finished later inside the same outermost
		class captures too.
]]

const Syntax = require("../Ast/Syntax")
const Visit = require("../Ast/Visit")

--// node kinds, see `Syntax`
const ExprIndexName = 11
const ExprFunction = 13
const StatClass = 76

-- from Compiler.cpp:kMaxClassNest
const MaxClassNest = 256

--// fills `EnclosingClasses`, by function node: the classes around it, outermost first; and `PrivateOffsets`, by class
--// record, for classes with private members
-- from Compiler.cpp:ClassVisitor
const function FindClassScopes(Tree: Syntax.Tree, EnclosingClasses: { [number]: { number } }, PrivateOffsets: { [number]: { [string]: number } })
	const Classes = Tree.classes
	const PrivateAccess = Tree.privateAccess
	const Locations = Tree.locations
	const ClassStack: { number } = {}
	local ShouldCapture = false
	local Walk: (Id: number) -> ()

	Walk = Visit(Tree, function(Id: number, Data: vector): boolean
		const Kind = Data.x

		if Kind == StatClass then
			const Record = Data.y
			const Class = Classes[Record]

			if Class.super ~= 0 then
				Walk(Class.super)
			end

			table.insert(ClassStack, Record)

			if #ClassStack > MaxClassNest then
				const Location = Locations[Id]

				Syntax.Raise("CompileError", Tree.lineStarts, Location.x, Location.z, `Class nest exceeded the maximum depth of {MaxClassNest}`)
			end

			const Offsets: { [string]: number } = {}
			local InstanceCount = 0
			local StaticCount = 0

			for _, Member in Class.members do
				if Member.func == 0 then
					if Member.private then
						Offsets[Member.name] = InstanceCount
						InstanceCount += 1
					end
				else
					if Member.private then
						Offsets[Member.name] = StaticCount + 256
						StaticCount += 1
					end

					Walk(Member.func)
				end
			end

			if InstanceCount + StaticCount > 0 then
				PrivateOffsets[Record] = Offsets
			end

			table.remove(ClassStack)

			if #ClassStack == 0 then
				ShouldCapture = false
			end

			return false
		elseif Kind == ExprFunction then
			Walk(Data.y)

			if ShouldCapture then
				EnclosingClasses[Id] = table.clone(ClassStack)
			end

			return false
		elseif Kind == ExprIndexName and PrivateAccess[Id] then
			ShouldCapture = true
		end

		return true
	end)

	Walk(Tree.root)
end

return FindClassScopes
