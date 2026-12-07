--!optimize 2
--!strict

--[[
	Collects engine-specific API tests (settings, hooks, deserializer errors) that have no stock Luau equivalent to diff against.
]]

const Types = require("./Types")

const Groups: { { Types.Test } } = {
	require("@self/Settings"),
	require("@self/Hooks"),
	require("@self/Deserializer"),
	require("@self/Coverage"),
}

const Tests: { Types.Test } = {}
const Seen: { [string]: boolean } = {}

for _, Group in Groups do
	for _, Test in Group do
		assert(not Seen[Test.Name], `duplicate test name {Test.Name}`)

		Seen[Test.Name] = true
		table.insert(Tests, Test)
	end
end

return Tests
