--!optimize 2
--!strict

--[[
	Collects every differential case. Each category module returns a list of cases; names must be unique across categories.
]]

const Types = require("./Types")

const Categories: { { Types.Case } } = {
	require("@self/Basics"),
	require("@self/Arithmetic"),
	require("@self/Comparison"),
	require("@self/Logic"),
	require("@self/Strings"),
	require("@self/Vectors"),
	require("@self/Tables"),
	require("@self/Iteration"),
	require("@self/Closures"),
	require("@self/Calls"),
	require("@self/Varargs"),
	require("@self/Globals"),
	require("@self/Errors"),
	require("@self/Metatables"),
	require("@self/Coroutines"),
	require("@self/Builtins"),
	require("@self/Classes"),
}

const Cases: { Types.Case } = {}
const Seen: { [string]: boolean } = {}

for _, Category in Categories do
	for _, Case in Category do
		assert(not Seen[Case.Name], `duplicate case name {Case.Name}`)

		Seen[Case.Name] = true
		table.insert(Cases, Case)
	end
end

return Cases
