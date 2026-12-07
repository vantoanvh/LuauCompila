--!optimize 2
--!strict

--[[
	Collects every benchmark workload. Each category module returns a list of workloads; names must be unique across categories.
]]

const Types = require("./Types")

const Categories = {
	require("@self/Calls"),
	require("@self/Tables"),
	require("@self/Loops"),
	require("@self/Strings"),
	require("@self/Arithmetic"),
	require("@self/Closures"),
	require("@self/Metatables"),
	require("@self/Coroutines"),
	require("@self/Realworld"),
}

const Workloads: { Types.Workload } = {}
const Seen: { [string]: boolean } = {}

for _, Category in Categories do
	for _, Workload in Category do
		assert(not Seen[Workload.Name], `duplicate workload name {Workload.Name}`)

		Seen[Workload.Name] = true
		table.insert(Workloads, Workload)
	end
end

return Workloads
